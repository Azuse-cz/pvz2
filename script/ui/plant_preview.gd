class_name PlantPreview
extends Node2D

## 手持植物卡时的半透明植物预览。
##
## 参考 `新建游戏项目/Scripts/Managers/Base/hand_manager.gd`：
## 用**真预制体实例**（而不是贴图）跟随鼠标，`set_meta("is_preview", true)`、
## `z_index=100`、`modulate.a=0.8`，悬停在格子上时吸附到该格的种植点。
##
## 参考工程靠 SignalBus 广播 card_selected / plant_spawned 来增删预览；本项目
## 业务层不写 signal，改由 battle 每帧把「当前期望的植物 id」喂给 sync()：
## id 没变就什么都不做，变了才重建 / 清除。取消手持、种下、切铲子、切叶绿素、
## 结算、重开这些状态切换都自动收敛到这一个入口，不怕漏清理。
##
## 预览刻意**不调 spawn()、不进注册表**：不会抢格、不 tick、不参与战斗。
## `is_preview` meta 让组件的数值校验放行（见 EntityBase.is_preview）。

const PREVIEW_ALPHA := 0.8
## 手头虚影更淡一点：它只负责"我手里拿着什么"，吸附虚影才是真正的落点提示。
const HAND_ALPHA := 0.35
const PREVIEW_Z := BattleGrid.Z_CURSOR_FIXED

var _grid: BattleGrid = null
## 预览需要 ctx 才能挂到战斗的 GPU 图层（向日葵等已没有 CPU 美术）。
var _ctx: BattleContext = null
## 手头虚影：**始终**跟随鼠标（草坪外 / 格被占用也显示），不吸附、不删除。
var _hand: PlantBase = null
## 吸附虚影：只有悬停在合法空格时**额外**出现，落在该格种植点。
var _snap: PlantBase = null
var _current_id: StringName = &""
## 吸附虚影当前是否处于显示状态（GPU 实例显隐要显式摘槽，不能只看 Node2D.visible）
var _snap_active: bool = false

## 当前预览的植物 id（测试 / 调试用）；空 = 没有预览。
var current_id: StringName:
	get:
		return _current_id

## 手头虚影（测试 / 调试用）。
var preview_node: PlantBase:
	get:
		return _hand

## 吸附虚影（测试 / 调试用）。
var snap_node: PlantBase:
	get:
		return _snap


func setup(p_grid: BattleGrid, p_ctx: BattleContext = null) -> void:
	_grid = p_grid
	_ctx = p_ctx


## 单点同步：只在 id 变化时重建 / 清除，可以每帧调用。
func sync(want_id: StringName) -> void:
	if want_id == _current_id:
		return
	clear()
	if want_id == &"":
		return
	var d: PlantDefinition = GameData.get_plant(want_id)
	if d == null or d.prefab == null:
		return
	_hand = _make_preview(d)
	_snap = _make_preview(d)
	_snap_active = false
	if _hand != null:
		_hand.modulate = Color(1, 1, 1, HAND_ALPHA)
	if _snap != null:
		_snap.modulate = Color(1, 1, 1, PREVIEW_ALPHA)
		_snap.visible = false
		# GPU 实例不跟 Node2D.visible：先摘掉，等悬停到合法空格再挂回来。
		_set_preview_active(_snap, false)
	_current_id = want_id


func _make_preview(d: PlantDefinition) -> PlantBase:
	var node := d.prefab.instantiate() as PlantBase
	if node == null:
		return null
	node.set_meta(&"is_preview", true)
	# 预览也要走 GPU：ctx 必须在 add_child 之前注入，`_on_bind` 才能识别战斗上下文。
	node.ctx = _ctx
	add_child(node)
	node.z_index = PREVIEW_Z
	var v := node.get_component(&"visual") as VisualComponent
	if v != null:
		# bind_for_preview 会按数据决定独立模式，并立刻 push 一帧静态 idle；
		# 没有 CPU 美术的单位（向日葵 / 僵尸）就靠它显示。
		v.bind_for_preview()
	node.prime_visual()
	return node


## 预览的显隐：Node2D.visible 只管场景节点，GPU 实例要经过组件摘/挂。
func _set_preview_active(node: PlantBase, active: bool) -> void:
	if node == null:
		return
	node.visible = active
	var v := node.get_component(&"visual") as VisualComponent
	if v != null:
		v.preview_set_active(active)


func clear() -> void:
	if is_instance_valid(_hand):
		_hand.queue_free()
	if is_instance_valid(_snap):
		_snap.queue_free()
	_hand = null
	_snap = null
	_current_id = &""


## 每帧：
##   - 手头虚影：永远跟随鼠标（草坪外也显示，不吸附、不删除）；
##   - 吸附虚影：只有合法空格才**额外**出现并吸到该格的种植点。
func follow(mouse_world: Vector2, cell: Vector2i, valid: bool) -> void:
	if _grid == null:
		return
	if is_instance_valid(_hand):
		_hand.visible = true
		_hand.global_position = mouse_world
		# 预览不 tick：每帧手动把 GPU 实例的 transform 写到现在的位置。
		_hand.prime_visual()
	if is_instance_valid(_snap):
		var on: bool = valid and _grid.is_inside(cell)
		if on:
			_snap.global_position = _grid.cell_plant_point(cell)
			if not _snap_active:
				_snap_active = true
				_set_preview_active(_snap, true)
			_snap.prime_visual()
		elif _snap_active:
			_snap_active = false
			_set_preview_active(_snap, false)
