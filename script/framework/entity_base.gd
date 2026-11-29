class_name EntityBase
extends Node2D

## 实体基类：一个"组件容器"，只负责生命周期与 tick 编排。
##
## 组件从**场景树**里收集，而不是代码 new 出来：
## 在编辑器里把组件作为子节点摆进预制体，导出参数直接可见可调，
## 与 Godot 的常规工作流一致（也与参考项目 PvZ_HE 的 Prefab 做法一致）。
##
## 与参考项目的差异：
## - 参考项目的实体自己 _physics_process，各组件也各自 _physics_process，
##   更新顺序由引擎节点顺序决定，无法保证"先植物后僵尸"。
## - 这里关闭节点自身的 tick，改由 BattleContext 按阶段统一驱动，
##   顺序确定、可暂停、可倍速、将来做回放/联机也更容易。
##
## 约定：不发射业务信号。状态变化由调用方通过返回值 / 显式方法感知。

## 战斗上下文。实体访问外部系统的唯一通道。
var ctx: BattleContext = null

## 实体类别标签，用于注册表分桶（"plant" / "zombie" / "projectile" / "sun"）。
## 用 StringName 而不是 group 字符串，编译期能查出拼写问题（类里统一声明常量）。
var kind_tag: StringName = &"entity"

## **开发期调试开关**（默认 false = 数据表仍是唯一权威）。
##
## 预制体的组件上镜像了一份数据表数值，供编辑器里对照。默认关闭时工厂照旧
## 在 add_child 前无条件灌表，镜像值不参与运行，行为与改动前完全一致。
## 勾选后工厂跳过灌入，该实体直接用 Inspector 里那组数值 —— 改 dps / reach /
## max_hp 之类的手感不用改 `*_all.gd` 再重启，取消勾选即刻回到数据表。
## 这是显式选择，不是隐式优先级：没勾就永远以表为准。
@export var debug_use_editor_values: bool = false

## 逻辑格位。植物用它定位格子；僵尸用它表示"所在行/列"（x 会随移动更新）。
var grid_pos: Vector2i = Vector2i.ZERO

## 存活标记。置 false 后本帧不再 tick，下一帧统一回收。
var alive: bool = true

## 已被请求移除（防止重复入队）。
var is_removed: bool = false

## 生成时刻，便于做"存活了多久"这类判断。
var spawn_time: float = 0.0

## **逻辑速率**：本实体"多久做一次事"的倍率（1 = 标准，>1 = 更快）。
## 生成时随机取 0.95~1.05，让同批植物不齐射、向日葵不同时吐阳光。
##
## 只管**逻辑节奏**：开火间隔、产出间隔这类冷却推进（见 EmitComponent.tick）。
## **不管**动画、不管位移 —— 那两个归 `motion_rate()`（见下面"速率收口"）。
## 读取方也不要直接用 `rate`，用 `action_rate()`。
##
## 为什么不合成一个：位移和动画必须同源（否则滑步），而逻辑节奏不需要和
## 动画同步。两个旋钮各管一件事，调一个不会偷偷影响另一个。
## 不缩放确定量（血量、伤害、射程、dps）—— 那些是数值，不是速率。
var rate: float = 1.0

# ------------------------------------------------------------------
# 速率收口（减速 / 加速只走这两个方法，别处不要再自己乘倍率）
# ------------------------------------------------------------------
#
# 一个单位身上只允许存在**两个**倍率出口，其它系统一律读它们，不要去问 buff：
#
#   motion_rate()  表观速率 = 演出 + 位移。
#                  VisualComponent 拿它算 AnimationPlayer.speed_scale，
#                  而僵尸的位移（地面驱动）是读动画逐帧位移得来的 ——
#                  所以"动画多快 = 走多快"，减速时动作变慢、位移同比变慢，**不会滑步**。
#                  这正是 PVZ2 原版的做法（见 pvz2逆向结论/文档/07_僵尸移动与根运动.md）：
#                  加速/减速没有独立的位移倍率，唯一入口是推进速率。
#
#   action_rate()  逻辑节奏 = 开火 / 产出这类冷却推进（EmitComponent 读它）。
#
# 为什么分成两个而不是一个：位移必须和动画同源（否则滑步），而逻辑节奏不需要
# 跟动画同步（想调"走快了但射速不变"时不必拆代码）。**但这不代表可以由着性子乘**：
# 两个方法里各自把该乘的都乘完，调用方只读结果。
#
# 默认实现不含 buff（EntityBase 不认识 gameplay 的 BuffComponent）。
# CharacterBase 覆写成"乘上 BuffComponent 的倍率"，所有角色自动获得减速/加速。

var _components: Dictionary[StringName, ComponentBase] = {}
var _tick_order: Array[ComponentBase] = []
var _collected: bool = false

# ------------------------------------------------------------------
# 编译执行记录（T43 / T44 结论）：`_run_order`
# ------------------------------------------------------------------
#
# 背景：通用循环 `c.tick(delta)` 对每个组件都是一次逐对象虚调用；标准僵尸有 7 个组件，
# 其中 4 个（Health / Armor / Attack / DamageStage）用的是 `ComponentBase.tick` 空实现，
# 调用它们没有任何副作用 —— 1000 单位就是每 tick 4000 次纯浪费。
#
# T44 实测（同机同负载、模式轮换，见 `docs/reports/PERF_DISPATCH_T43_T50_20261128.md`）：
# - **操作码 + 类型化直调反而慢 9–13%**：`match` + 强制转换比 Godot 自己的动态派发更贵；
# - **只压缩执行记录**（本实现）7 次重建：100/300/500/1000 档 −2.66% / −2.47% / −3.87% / −4.71%。
# 所以生产默认只保留"去掉空 tick 组件"这一层，那个 typed 版本已删除。
#
# 等价性（必须可核对）：
# - `_run_order` 是 `_tick_order` 的**有序子序列**：同一个组件实例、相对顺序不变；
# - 被省略的只有"脚本没有覆写 tick"的组件（白名单见 `_component_ticks`，现场 grep 核对）；
# - `enabled` 执行时实时读；
# - `_on_tick` 不在记录里，仍在组件序列之后原位执行。
const MODE_GENERIC := 0
## 生产默认：紧凑执行记录。
const MODE_COMPACT := 1
static var dispatch_mode: int = MODE_COMPACT

var _run_order: Array[ComponentBase] = []


## 表观速率（演出 + 位移）。默认 1 = 不受任何增益影响。
func motion_rate() -> float:
	return 1.0


## 逻辑节奏倍率。默认等于 `rate`（生成时的 0.95~1.05 抖动）。
func action_rate() -> float:
	return rate


func _init() -> void:
	# 实体不接受引擎自动 tick，全部由 ctx 驱动。
	set_process(false)
	set_physics_process(false)


func _ready() -> void:
	# 预制体实例化后，子节点里的组件在此登记。
	_collect_scene_components()


# ------------------------------------------------------------------
# 生命周期
# ------------------------------------------------------------------

## 由工厂调用。顺序：instantiate 预制体 -> 设 data -> add_child -> spawn()。
func spawn(p_ctx: BattleContext, p_cell: Vector2i) -> void:
	assert(p_ctx != null, "实体必须注入 BattleContext，禁止依赖全局单例")
	ctx = p_ctx
	grid_pos = p_cell
	spawn_time = p_ctx.clock.time
	# 再收一次：防止调用方在 add_child 之前就 spawn()（幂等）。
	_collect_scene_components()
	# 先 _on_spawn 再刷 z：kind_tag 是子类在 _on_spawn 里填的（植物/僵尸/投射物各不相同），
	# 刷早了会按"entity"处理。
	_on_spawn()
	refresh_z()


## 子类在此初始化状态机、绑定可选组件引用。
func _on_spawn() -> void:
	pass


func tick(delta: float) -> void:
	if not alive or is_removed:
		return
	# 复制一份再遍历：允许组件在 tick 中给自己加组件（少见但要防）。
	PerfProbe.begin(&"ent 组件")
	# **组件级剖析分支（开发期，默认关闭）**：只给 T42 的探针打开，用来回答
	# "`ent 组件` 这 32ms 具体分给哪个组件"。关闭时走下面那条与原来完全一致的热路径，
	# 只多一次 `static bool` 读。打开时每个组件多两次 `Time.get_ticks_usec()`，
	# 计时器自身成本用"空组件（Health）µs/次"作为下限扣除，见 `tools/_perf_dispatch_profile.gd`。
	if PerfProbe.comp_profiling:
		for c in _tick_order:
			var slot: int = c._perf_slot
			if slot < 0:
				slot = PerfProbe.comp_slot(c.component_id)
				c._perf_slot = slot
			if not c.enabled:
				PerfProbe.comp_skip(slot)
				continue
			var t0: int = Time.get_ticks_usec()
			c.tick(delta)
			PerfProbe.comp_add(slot, Time.get_ticks_usec() - t0)
	elif dispatch_mode == MODE_COMPACT:
		# 紧凑执行记录：与 `_tick_order` 的相对顺序一致，只是不调度空 tick 组件。
		# 没有 match、没有类型转换，只省掉"没有覆写 tick 的组件"那次虚调用。
		for c in _run_order:
			if c.enabled:
				c.tick(delta)
	else:
		for c in _tick_order:
			# **不再每组件做 `is_instance_valid`**（2026-11-28，T15）：
			# 组件只经 `_collect_scene_components()` / `add_component()` 登记，没有单独的移除 API；
			# 它们是实体的子节点，随实体整棵出树，而实体销毁前一定先 `registry.remove()` +
			# `mark_removed()`（后者让本函数在入口就 return），所以数组里不可能出现失效引用。
			# 每单位 5 个组件 × 1000 单位 = 每 tick 5000 次有效性查询，实测约占 1%。
			if c.enabled:
				c.tick(delta)
	PerfProbe.end()
	PerfProbe.begin(&"ent _on_tick")
	_on_tick(delta)
	PerfProbe.end()


## 立刻把视觉推一帧（delta 0，不推进时间）。
##
## 给"生成时时钟还没跑"的单位用：预置植物在选卡 / "准备…" 阶段 ctx.clock 是暂停的，
## 没人 tick；GPU 独立模式只在 tick 里写实例，不预推的话 CPU 美术已删 = 整片隐形。
## 必须在**位置与 z 都摆好之后**调用（工厂负责），否则会以 (0,0) / z=0 入槽。
func prime_visual() -> void:
	var v := get_component(&"visual")
	if v != null and v.enabled:
		v.tick(0.0)


## 子类在此处理自身逻辑（须在 super._on_tick 之后或之前显式调用）。
func _on_tick(_delta: float) -> void:
	pass


# ------------------------------------------------------------------
# 状态机回调（默认空；CharacterBase 覆写）
# ------------------------------------------------------------------
#
# **必须是显式虚方法，StateChart 不要再用 has_method + call**：
# 这是每单位每帧都走的路径，动态查方法再按名字调用，在 1000 单位下就是几十毫秒。

func state_enter(_state: StringName) -> void:
	pass


func state_update(_state: StringName, _delta: float) -> void:
	pass


func state_exit(_state: StringName) -> void:
	pass


## 状态切换要播的动画名（默认没有；CharacterBase 转给 VisualComponent）。
func on_state_anim(_anim: StringName) -> void:
	pass


## 标记移除。真正的回收由 ctx 在帧末统一处理，避免遍历中改容器。
func mark_removed() -> void:
	if is_removed:
		return
	is_removed = true
	alive = false
	for c in _tick_order:
		if c != null and is_instance_valid(c):
			c.enabled = false
	_on_mark_removed()


func _on_mark_removed() -> void:
	pass


# ------------------------------------------------------------------
# 组件
# ------------------------------------------------------------------

## 把预制体里的组件子节点登记进来（按节点树顺序，即 tick 顺序）。
## 幂等：重复调用不会重复登记。
func _collect_scene_components() -> void:
	for child in get_children():
		if child is ComponentBase:
			var c := child as ComponentBase
			if not _components.has(c.component_id):
				_register_component(c)
	_collected = true


## 运行期补挂组件（预制体里没有、但要动态加的情况）。
## 绝大多数角色不需要它 —— 能力应该直接摆在预制体里。
func add_component(c: ComponentBase) -> ComponentBase:
	assert(c != null)
	if _components.has(c.component_id):
		push_warning("实体 %s 重复添加组件 %s，后添加的会覆盖前者" % [name, c.component_id])
	add_child(c)
	_register_component(c)
	return c


func _register_component(c: ComponentBase) -> void:
	c._bind(self)
	_components[c.component_id] = c
	_tick_order.append(c)
	_compile_step(c)


## 把一个组件追加到执行记录末尾（有实际 tick 的才追加，保持 `_tick_order` 的相对顺序）。
##
## 只在登记时执行一次；热路径不查类型、不查字典。
##
## 空 tick 组件：现场核对（`grep '^func tick' script/components script/framework`）只有
## `Visual / Move / Buff / Produce / Emit(Fire) / Punch` 覆写了 tick；Health / Armor / Attack /
## DamageStage 用的是 `ComponentBase.tick` 的空实现，调用没有副作用 → 不进执行记录。
## **未知组件一律进执行记录**（走通用 `c.tick()`），将来新增组件即使覆写 tick 也不会被误跳过。
func _compile_step(c: ComponentBase) -> void:
	if _component_ticks(c):
		_run_order.append(c)


## 该组件是否参与 tick（有实际副作用）。白名单之外的组件一律视为"参与"。
func _component_ticks(c: ComponentBase) -> bool:
	if c is HealthComponent or c is ArmorComponent or c is AttackComponent \
			or c is DamageStageComponent:
		return false
	return true


func get_component(p_id: StringName) -> ComponentBase:
	return _components.get(p_id)


## 执行记录（只读视图）：真正参与 tick 的组件，保持 `_tick_order` 的相对顺序。
##
## 给"集中调度"这类执行模型实验判断"能不能用缓存引用直调代替通用分发"用；
## 业务代码不应该拿它去逐个调 tick（那样就绕过了 `enabled` 与 `alive` 语义）。
func run_order() -> Array[ComponentBase]:
	return _run_order


func has_component(p_id: StringName) -> bool:
	return _components.has(p_id)


## 取带类型的组件。GDScript 不支持把类型当值传，这里用 id + 强转。
func get_typed_component(p_id: StringName) -> ComponentBase:
	var c: ComponentBase = _components.get(p_id)
	assert(c != null, "实体 %s 缺少组件 %s（检查预制体里是否摆了该组件）" % [name, p_id])
	return c


func set_component_enabled(p_id: StringName, value: bool) -> void:
	var c: ComponentBase = _components.get(p_id)
	if c != null:
		c.enabled = value


func component_enabled(p_id: StringName) -> bool:
	var c: ComponentBase = _components.get(p_id)
	return c != null and c.enabled


func all_components() -> Array[ComponentBase]:
	var out: Array[ComponentBase] = []
	for c in _tick_order:
		if is_instance_valid(c):
			out.append(c)
	return out


func disable_all_components() -> void:
	for c in _tick_order:
		if is_instance_valid(c):
			c.enabled = false


# ------------------------------------------------------------------
# 便捷属性
# ------------------------------------------------------------------

## 所在行（1 起）。僵尸/投射物都按行工作。
var line: int:
	get:
		return grid_pos.y


## 以格位换算的世界坐标中心点。
func cell_center() -> Vector2:
	return ctx.grid.cell_center(grid_pos)


## 同步格位（移动类组件在改变位置后调用），并刷新渲染层次。
func set_grid_pos(p_cell: Vector2i) -> void:
	if p_cell == grid_pos:
		return
	grid_pos = p_cell
	ctx.registry.update_index(self)
	refresh_z()


## 是不是"拿来看的"实例（种子面板画卡面时 instantiate 出来的那份）。
##
## 预览实例没有 `data`、不进注册表、也不由 ctx 驱动，所以组件上的数值校验对它放行：
## 它只负责显示美术，`max_hp = 0` 是正常的，不该被当成"数据表漏字段"。
## 标记由创建方打：`p.set_meta("is_preview", true)`（见 seed_panel.show_plant）。
func is_preview() -> bool:
	return has_meta(&"is_preview")


## 绘制层次缓存：z_index 一改会向下传播到几十个部件精灵，
## 所以由 ctx 每帧算、这里只在**真的变了**的时候才写。
var _depth_z: int = 0


## 由 ctx.refresh_zombie_depth() 调用（僵尸的层次是整行一起排的，单个实体自己算不出来）。
func set_depth_z(value: int) -> void:
	if value == _depth_z:
		return
	_depth_z = value
	z_index = value


## 渲染层次。
## **植物**：按列分带（相邻列差一档，见 BattleGrid.z_plant）—— 一格一株，但宽植物
##   （卷心菜 1.4 倍后 ~250px）会越过格线压到邻格，奇偶列分带才能「整株压住整株」。
## **僵尸**：不在这里算。它们要按"本行内的实际 x 排名"排（见 ctx.refresh_zombie_depth），
##   按格位算会让同格的两只撞成同一个 z，谁盖谁退化成子节点顺序 = 出怪顺序，重叠就穿模。
## **投射物**：ProjectileBase 自己覆盖本方法，固定在最上层。
func refresh_z() -> void:
	if ctx == null:
		return
	if kind_tag != GameEnums.KIND_PLANT:
		return
	set_depth_z(ctx.grid.z_plant(grid_pos.y, grid_pos.x))
