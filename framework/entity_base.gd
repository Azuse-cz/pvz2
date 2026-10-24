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

## 逻辑格位。植物用它定位格子；僵尸用它表示"所在行/列"（x 会随移动更新）。
var grid_pos: Vector2i = Vector2i.ZERO

## 存活标记。置 false 后本帧不再 tick，下一帧统一回收。
var alive: bool = true

## 已被请求移除（防止重复入队）。
var is_removed: bool = false

## 生成时刻，便于做"存活了多久"这类判断。
var spawn_time: float = 0.0

var _components: Dictionary[StringName, ComponentBase] = {}
var _tick_order: Array[ComponentBase] = []
var _collected: bool = false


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
	refresh_z()
	_on_spawn()


## 子类在此初始化状态机、绑定可选组件引用。
func _on_spawn() -> void:
	pass


func tick(delta: float) -> void:
	if not alive or is_removed:
		return
	# 复制一份再遍历：允许组件在 tick 中给自己加组件（少见但要防）。
	for c in _tick_order:
		if c != null and is_instance_valid(c) and c.enabled:
			c.tick(delta)
	_on_tick(delta)


## 子类在此处理自身逻辑（须在 super._on_tick 之后或之前显式调用）。
func _on_tick(_delta: float) -> void:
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


func get_component(p_id: StringName) -> ComponentBase:
	return _components.get(p_id)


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


## 渲染层次：行优先、列次之（见 BattleGrid.z_for）。
## 僵尸跨列移动时 z 会阶梯式变化 —— 右边的格子遮挡左边的。
func refresh_z() -> void:
	if ctx != null:
		z_index = ctx.grid.z_for(grid_pos)
