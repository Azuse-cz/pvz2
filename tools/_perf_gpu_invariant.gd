extends Node

## GPU 实例一致性探针（开发期，不进游戏）—— T09 用的**程序化不变量**检查。
##
## 回答一个问题：`GpuUnitAnim` 的槽位数组、UnitRef 记录、MultiMesh 实例三者有没有错位。
## 专门覆盖 2026-11-28 的两处热路径改动：
##   - `UnitRef.mm`（T03）：直接引用必须与 `slot["mm"]` 一致，`idx` 必须指向自己；
##   - Transform 脏检查（T04）：跳过写入后，实例里的 Transform 仍必须等于宿主当前世界位置。
##
## 逐场景跑：铺单位 → 走/停/换动画/换槽/尾交换/扩容/销毁，每一步都全量校验一次。
##
## 运行（**必须开窗口**，headless 下 `MultiMesh.get_instance_*` 不可靠）：
##   "D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --path . res://tools/_perf_gpu_invariant.tscn

const PLANT_ID := &"sunflower"
const ZOMBIE_ID := &"zombie_basic"
const ZOMBIE_SPACING := 44.0
const EPS := 0.01
## 移动中允许的实例-宿主偏差上限（像素）。
##
## 为什么不是 0：`visual` 组件在实体 tick 顺序里排在 `move` 之前，实例位置天然滞后
## **一个 tick**（僵尸约 0.7–1.4 px）；另外个别单位会出现更长的滞后（实测最多 12.4 px，
## 改前文件同样存在、数值随运行波动），属既有行为，不是脏检查引入的。
##
## 所以这里分两档：
##   - 宿主位置自上次校验以来**没变** → 必须精确相等（T04 脏检查最怕的就是这种）；
##   - 位置变过 → 只要求不超过本上限（按实测既有滞后取 16，否则会把既有问题误报成回归）。
const MOVE_TOL := 16.0

var _battle: Node = null
var _ctx: BattleContext = null
var _gpu: GpuUnitAnim = null

var _checks := 0
var _fails := 0
var _tag := ""
## 上次校验时每个单位的世界位置（判断"这次有没有移动过"）
var _prev_pos: Dictionary = {}


func _ready() -> void:
	Engine.max_fps = 0
	print("== GPU 实例不变量探针 %s ==" % Time.get_datetime_string_from_system())
	print("   engine=%s  gpu=%s" % [
		Engine.get_version_info()["string"], RenderingServer.get_video_adapter_name()])

	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_battle.start_battle([PLANT_ID] as Array[StringName])
	await get_tree().process_frame
	_battle.set_process(false)
	_ctx.set_physics_process(false)
	for i in 10:
		await get_tree().process_frame

	await _scenario_basic()
	await _scenario_move_and_stop()
	await _scenario_anim_and_slot()
	await _scenario_tail_swap()
	await _scenario_capacity_growth()
	await _scenario_stop_all()
	await _scenario_bypass_free()
	await _scenario_teardown()

	print("\n== 结果：checks=%d fails=%d -> %s ==" % [
		_checks, _fails, "PASS" if _fails == 0 else "FAIL"])
	get_tree().quit(0 if _fails == 0 else 1)


# ------------------------------------------------------------------
# 场景
# ------------------------------------------------------------------

func _scenario_basic() -> void:
	_tag = "basic: 45 植物 + 100 僵尸首帧"
	await _spawn_plants()
	await _spawn_zombies(100, false)
	await _step(5)
	_check_all()


func _scenario_move_and_stop() -> void:
	_tag = "move: 僵尸前进 60 tick 后停下 30 tick"
	await _step(60)
	_check_all()
	var stopped := 0
	for e in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE):
		var z := e as ZombieBase
		if z != null and z.move != null and (stopped % 3) == 0:
			z.move.stop()
		stopped += 1
	await _step(30)
	_check_all()


func _scenario_anim_and_slot() -> void:
	_tag = "anim: 切 eat / 触发换槽（z 与变体）"
	var n := 0
	for e in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE):
		var z := e as ZombieBase
		if z == null or z.chart == null:
			continue
		if z.chart.has_state(&"eat") and (n % 4) == 0:
			z.chart.change(&"eat", true)
		n += 1
	await _step(20)
	_check_all()
	# 强制变体刷新（防具 / 皮肤类容器的显隐组合变化会换 mesh 与槽位 key）
	var m := 0
	for e in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE):
		var c := e as CharacterBase
		if c == null:
			continue
		var v := c.get_component(&"visual") as VisualComponent
		if v != null and (m % 5) == 0:
			v.invalidate_variant()
		m += 1
	await _step(10)
	_check_all()


func _scenario_tail_swap() -> void:
	_tag = "swap: 随机销毁 40 只僵尸（尾交换重写）"
	var n := 0
	for e in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE).duplicate():
		if not is_instance_valid(e):
			continue
		if (n % 5) == 0:
			_ctx._destroy(e)
		n += 1
	await _step(5)
	_check_all()


func _scenario_capacity_growth() -> void:
	_tag = "grow: 追加 300 只僵尸（槽位扩容重写）"
	await _spawn_zombies(300, false, 1000)
	await _step(5)
	_check_all()


## 关键场景：**所有单位停住**之后，实例位置必须与宿主精确相等。
## 这正是 Transform 脏检查唯一可能出错的地方（该写的没写 → 停在旧位置）。
func _scenario_stop_all() -> void:
	_tag = "stop: 全部停下 20 tick 后要求精确一致"
	for e in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE):
		var z := e as ZombieBase
		if z != null and z.move != null:
			z.move.stop()
	await _step(20)
	_check_all()


## T17：**旁路释放**——把实体从 registry 摘掉后直接 `queue_free()`，**不走 `ctx._destroy()`**。
## 这样只留下 `_exit_tree → _gpu_release → detach` 一条清理路径，
## 用来回答第一轮的怀疑：槽位数组会不会残留失效对象？
## （注意：如果连 registry 都不摘，`ctx._tick_entities` 会去 tick 已释放实体并报错中断——
## 那是"绕过整个销毁协议"的后果，不是槽位记账问题，不能拿来做本项结论。）
func _scenario_bypass_free() -> void:
	_tag = "bypass: 摘掉 registry 后直接 queue_free（只走 _exit_tree）"
	var n := 0
	var freed := 0
	for e in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE).duplicate():
		if not is_instance_valid(e):
			continue
		if (n % 3) == 0:
			_ctx.registry.remove(e)
			(e as Node).queue_free()
			freed += 1
		n += 1
	await get_tree().process_frame
	await get_tree().process_frame
	await _step(3)
	print("   [bypass] 直接释放 %d 只（registry 已摘除）" % freed)
	_check_all()


func _scenario_teardown() -> void:
	_tag = "teardown: 全部销毁后槽位应为空"
	for e in _ctx.registry.all().duplicate():
		if is_instance_valid(e):
			_ctx._destroy(e)
	await _step(3)
	_check_all()
	var left := 0
	for key in _gpu._slots.keys():
		var slot: Dictionary = _gpu._slots[key]
		left += (slot["units"] as Array).size()
	if left != 0 or not _gpu._units.is_empty():
		_fail("teardown 后仍有残留：slots_units=%d units=%d" % [left, _gpu._units.size()])


# ------------------------------------------------------------------
# 校验
# ------------------------------------------------------------------

func _check_all() -> void:
	if _gpu == null:
		_gpu = _ctx.entity_root.get_node_or_null(GpuUnitAnim.LAYER_NAME) as GpuUnitAnim
	if _gpu == null:
		_fail("%s：找不到 GPU 层" % _tag)
		return
	var total_units := 0
	for key in _gpu._slots.keys():
		var slot: Dictionary = _gpu._slots[key]
		var mm: MultiMesh = slot["mm"]
		var units: Array = slot["units"]
		total_units += units.size()
		_checks += 1
		if mm == null:
			_fail("%s：槽位 %s 没有 mm" % [_tag, String(key)])
			continue
		if mm.visible_instance_count != units.size():
			_fail("%s：槽 %s visible=%d 但 units=%d" % [
				_tag, String(key), mm.visible_instance_count, units.size()])
		if units.size() > mm.instance_count:
			_fail("%s：槽 %s 超出容量 units=%d cap=%d" % [
				_tag, String(key), units.size(), mm.instance_count])
		var seen: Dictionary = {}
		for i in units.size():
			var v: Variant = units[i]
			_checks += 1
			if not (v is VisualComponent) or not is_instance_valid(v):
				_fail("%s：槽 %s 索引 %d 不是有效 VisualComponent" % [_tag, String(key), i])
				continue
			var vis := v as VisualComponent
			var u: Variant = _gpu._units.get(vis)
			if u == null:
				_fail("%s：槽 %s 索引 %d 的单位没有 UnitRef" % [_tag, String(key), i])
				continue
			var ur := u as GpuUnitAnim.UnitRef
			if seen.has(i):
				_fail("%s：槽 %s 索引 %d 重复" % [_tag, String(key), i])
			seen[i] = true
			# 用 get() 读字段：本探针要能同时跑在"改动前"的文件上做对照，
			# 老版本没有 `mm` / `xf_valid` 字段时跳过对应检查，而不是报错中断。
			var mm_ref: Variant = ur.get("mm")
			if mm_ref != null and mm_ref != mm:
				_fail("%s：索引 %d 的 u.mm 与槽 mm 不一致" % [_tag, i])
			if ur.idx != i:
				_fail("%s：槽 %s 索引 %d 的 u.idx=%d" % [_tag, String(key), i, ur.idx])
			if ur.slot_key != String(key):
				_fail("%s：索引 %d 的 slot_key 不匹配" % [_tag, i])
			var xf_ok: Variant = ur.get("xf_valid")
			# 还没 push 过的单位：实例是零尺寸占位，跳过 Transform 比对。
			if xf_ok == null or bool(xf_ok):
				var vs: float = vis.visual_scale
				var want := Transform2D(Vector2(vs, 0.0), Vector2(0.0, vs), vis.host.global_position)
				var got := mm.get_instance_transform_2d(i)
				# 首次观察（没有历史）按"可能移动过"处理；只有确认位置与上次完全相同时才要求精确。
				var tol := MOVE_TOL
				if _prev_pos.has(vis) and (_prev_pos[vis] as Vector2) == want.origin:
					tol = EPS
				_prev_pos[vis] = want.origin
				if got.origin.distance_to(want.origin) > tol \
						or absf(got.x.x - vs) > EPS or absf(got.y.y - vs) > EPS:
					var lp: Variant = ur.get("last_pos")
					var lpv: Vector2 = lp as Vector2 if lp != null else Vector2.INF
					_fail("%s：索引 %d Transform 不同步 got=%s want=%s（tol=%.2f 缓存落后=%.3f）" % [
						_tag, i, str(got), str(want), tol,
						lpv.distance_to(want.origin) if lpv.is_finite() else -1.0])
			if ur.frame >= 0.0:
				var cd := mm.get_instance_custom_data(i)
				# **`custom.r` 不再总是等于 `u.frame`**（2026-11-29 M9 起）。
				#
				# 语义：`u.frame` 是**逻辑 tick 写入值**，`custom.r` 是实例上的当前值。
				# 渲染帧会把 `custom.r` 改写成"上一 tick → 本 tick"之间的插值结果
				# （僵尸批在 `ZombieVisualBatch.write_interpolated()`，非批单位在
				# `VisualComponent.pose_interpolate()`），此时它必然偏离 `u.frame` ——
				# 这是 M9 姿态插值的设计行为，不是失步。
				#
				# 真正要守的不变量是"没有跨帧累积漂移 / 没有写错实例"：
				# 本探针每轮先连 tick 若干次、才 `await` 一帧渲染，所以渲染帧写入**必然**
				# 落后 1–2 个 tick（插值窗口的一端）。窗口取 `[-3, +1]` 仍然能抓住真失步
				# —— 那类错误会差几十帧（历史实测 -12 帧、-2 帧以外还会伴随 Transform 不同步）。
				var drift: float = cd.r - ur.frame
				if drift < -3.0 or drift > 1.0:
					_fail("%s：索引 %d 帧号不同步 custom.r=%.3f u.frame=%.3f（漂移 %.3f 帧）" % [
						_tag, i, cd.r, ur.frame, drift])

	if total_units != _gpu._units.size():
		_fail("%s：槽内单位合计 %d 与 _units %d 不一致" % [
			_tag, total_units, _gpu._units.size()])
	print("   [%s] 槽=%d 单位=%d checks=%d fails=%d" % [
		_tag, _gpu._slots.size(), total_units, _checks, _fails])


func _fail(msg: String) -> void:
	_fails += 1
	if _fails <= 25:
		print("   FAIL %s" % msg)


# ------------------------------------------------------------------
# 搭建 / 步进
# ------------------------------------------------------------------

func _spawn_plants() -> void:
	var pre: Array = _ctx.level.pre_plants if _ctx.level != null else []
	for entry in pre:
		if entry == null:
			continue
		_ctx.spawn_plant(entry.plant_id, entry.cell, false)
	for i in 4:
		await get_tree().process_frame
	_gpu = _ctx.entity_root.get_node_or_null(GpuUnitAnim.LAYER_NAME) as GpuUnitAnim


func _spawn_zombies(count: int, inside: bool, offset: int = 0) -> void:
	var lines: int = _ctx.grid.rows
	var right: float = _ctx.grid.lawn_right()
	for i in count:
		var idx := offset + i
		var line := (idx % lines) + 1
		var x := right + 60.0 + float(idx / lines) * ZOMBIE_SPACING
		if inside:
			x = right - 20.0 - float(idx / lines) * ZOMBIE_SPACING
		_ctx.spawn_zombie(ZOMBIE_ID, line, x)
	for i in 4:
		await get_tree().process_frame
	_gpu = _ctx.entity_root.get_node_or_null(GpuUnitAnim.LAYER_NAME) as GpuUnitAnim


## 手动同步推进逻辑 tick（不依赖引擎物理步进，时间可复现）。
func _step(ticks: int) -> void:
	for i in ticks:
		_ctx._physics_process(1.0 / 60.0)
	await get_tree().process_frame
