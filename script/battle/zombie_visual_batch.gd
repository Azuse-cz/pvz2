class_name ZombieVisualBatch
extends RefCounted

## 僵尸视觉批量推进（T23 实验原型，**默认关闭**）。
##
## 要解决的问题（实测依据见 `docs/reports/PERF_TASKPACK_ROUND3_20261129.md`）：
## 1000 单位时 `visual` 组件每单位每 tick 实测 **21.1 µs**（占 tick 的 54%），
## 而它真正做的事只有"推进动画时钟 → 算帧号 → 采样根运动 → 写一个实例"。
## 21µs 里绝大部分不是数学，而是**逐单位的守卫链**：
## `tick()` → `_sa`/`_gpu_can_skip_ap()` → `_tick_gpu()`（gpu_anim / 数据解析 / 层指针 /
## 状态缓存 / `_set_art_hidden` / standalone 分支）→ `push()`（字典查 UnitRef / 读 z /
## 变体 key 比较 / `frames` 数组拆包）→ 三次 `PerfProbe` 开关。
##
## 本类把这套守卫**每单位每 tick 只做一次**（`batch_ready()` 的纯字段判断），
## 然后直接调 `VisualComponent.tick_batched()`，并把 tick 内不变的
## `clock.speed` 提到循环外只算一次。
##
## 与 T22（集中调度）的分工：
## - `ZombieSystem` 回答"谁来调度组件"；
## - 本类回答"视觉这一段的**每单位守卫**能不能只算一次"。
## 两者独立开关，可以单独 A/B。
##
## 所有权与安全边界：
## - 玩法状态仍在 `VisualComponent` 自己的字段里（`_sa_time` / `_sa_frame` / `_last_tint`）；
##   本类**不持有任何第二份可写状态**，只决定"这一 tick 由谁调用"。
## - 任何一条前提不满足（换动画、受击闪白、有方法事件、非循环、变体脏、已脱槽）
##   就**当帧退回** `VisualComponent.tick()` 原路径，所以行为与改动前一致。
## - 关闭时（`set_enabled(false)`）会把所有驱动标记清空，保证 `tick()` 不会被永久挡住。

## 生产默认值（T51 ship gate 通过后由 false 改为 true；改这一处即可整体回退）。
const DEFAULT_ENABLED := true

## 是否启用（调试 / 压测工具可临时切换）。
var enabled: bool = DEFAULT_ENABLED

## T31 实验开关：`false` = 按名单顺序遍历；`true` = 按 GPU 槽位（MultiMesh）连续遍历。
## 只改访问顺序，不改任何写入语义。
static var slot_major: bool = false

var _ctx: BattleContext = null
var _roster: ZombieRoster = null

## 诊断：上一 tick 真正走批量路径的单位数 / 退回原路径的单位数。
var batched_last: int = 0
var fallback_last: int = 0


func setup(ctx: BattleContext, roster: ZombieRoster) -> void:
	_ctx = ctx
	_roster = roster


func set_enabled(value: bool) -> void:
	if enabled == value:
		return
	enabled = value
	if not enabled:
		release_all()


## 清空所有"本 tick 由批次推进"的标记（关闭 / 场景重建时必须调）。
func release_all() -> void:
	if _roster == null:
		return
	var units := _roster.entities()
	for i in _roster.count:
		var z: ZombieBase = units[i]
		if z != null and z.visual != null:
			z.visual.batch_driver = null
	batched_last = 0
	fallback_last = 0


## 本 tick 的批量推进。必须在僵尸的 `EntityBase.tick()` **之前**调用：
## 它先给合格单位打上标记，`tick()` 里的 `visual` 就会直接返回。
func tick(delta: float) -> void:
	if not enabled or _roster == null or _ctx == null:
		return
	if slot_major:
		_tick_slot_major(delta)
		return
	var base: float = maxf(0.1, _ctx.clock.speed)
	var units := _roster.entities()
	var n: int = _roster.count
	var batched := 0
	var fallback := 0
	for i in n:
		var z: ZombieBase = units[i]
		if z == null or not z.alive or z.is_removed:
			continue
		var v: VisualComponent = z.visual
		if v == null or not v.enabled:
			continue
		if v.batch_ready():
			v.batch_driver = self
			v.tick_batched(delta, base)
			batched += 1
		else:
			# 退回原路径：标记必须清掉，否则 `tick()` 会一直早退、单位冻住。
			v.batch_driver = null
			fallback += 1
	batched_last = batched
	fallback_last = fallback


## T31：按槽位连续遍历（同一 MultiMesh 的单位相邻处理）。
##
## 目的：验证"访问顺序"本身有没有价值 —— 1000 个单位分散在 155 个 MultiMesh 里，
## 按名单顺序写实例会让 `set_instance_transform_2d` 在不同 buffer 之间来回跳。
##
## 语义与名单顺序完全一致：每个单位仍然每 tick 只被推进一次，不合格的照样退回原路径。
## 额外代价：要遍历槽位字典并对每个元素做 `as VisualComponent` 与 `kind_tag` 判断。
func _tick_slot_major(delta: float) -> void:
	var base: float = maxf(0.1, _ctx.clock.speed)
	var layer := _ctx.entity_root.get_node_or_null(GpuUnitAnim.LAYER_NAME) as GpuUnitAnim
	if layer == null:
		batched_last = 0
		fallback_last = 0
		return
	var slots: Dictionary = layer._slots
	var batched := 0
	var fallback := 0
	for key in slots:
		var slot: Dictionary = slots[key]
		var units: Array = slot["units"]
		var n: int = units.size()
		for i in n:
			# **结构性风险（T31 实测到的问题）**：`tick_batched → push` 在同一 tick 内
			# 可能因为 z_index 变化而 `_detach_slot / _attach_slot`，也就是**正在遍历的
			# 这个 units 数组会被改写**（尾交换 + remove_at）。所以这里必须每轮重读长度。
			# 正确做法应当是把换槽延迟到遍历之后 —— 那要多一层待处理队列，而实测没有收益
			# （见 R4 报告 §T31），因此本路径判定 NO-GO，只保留为对照实验。
			if i >= units.size():
				break
			var v := units[i] as VisualComponent
			if v == null or not is_instance_valid(v) or v.host == null:
				continue
			if v.host.kind_tag != GameEnums.KIND_ZOMBIE or not v.host.alive:
				continue
			if not v.enabled:
				continue
			if v.batch_ready():
				v.batch_driver = self
				v.tick_batched(delta, base)
				batched += 1
			else:
				v.batch_driver = null
				fallback += 1
	batched_last = batched
	fallback_last = fallback
