class_name ShovelCursor
extends Node2D

## 铲子手持图标：三个参考工程的做法一致 ——
##   dream `main_game_item/real_shovel.gd`：`_process` 里
##     `global_position = get_global_mouse_position()`，`visible` 与 is_using 同步；
##   PvZ_HE `TowerDefenseMapControl`：`shovelSprite.global_position =
##     mousePos - Vector2(-35, 35)`（跟随 + 固定偏移），全局显示；
##   xw `code/tool_unit.gd`：`texture_rect.global_position = mp + Vector2(-40, -40)`。
##
## 即铲子是「手上的工具」：**纯跟随鼠标、全局显示、不吸附格子、不限于草坪**。
## 格子高亮的显隐（墓碑 / 弹坑判定）是另一条线，由
## `battle.gd._shovel_target_visible()` 管 `lawn.crosshair_cell`，两者分开。
## 由 battle.gd 代码创建，不改 .tscn。
##
## 手持时不再是「静止的禁止感」：叠加一段前后往复的小动态，
## 用 smoothstep 做慢-快-慢，节奏像提示箭头一样「突突突」。
## 节奏与幅度全在 tuning_all.gd 的 shovel_hint_*，这里不写第二份。

const ICON := preload("res://assets/art/ui/game/shovel_icon.png")
const CURSOR_SCALE := Vector2(0.8, 0.8)
const CURSOR_Z := BattleGrid.Z_CURSOR_FIXED
const CURSOR_ALPHA := 0.85
## 图标相对鼠标的偏移（让铲头对准指针；参考 xw 的 -40,-40）。
const CURSOR_OFFSET := Vector2(-35.0, -35.0)
## 素材里铲子本身画成斜的：按 alpha 轮廓实测「把手末端 → 铲尖」方向是 161.2°
## （屏幕坐标系 0=右、90=下）。所以想要铲尖指向某个方向，图标要倒扣掉这段。
const BLADE_REST_DEG := 161.2

var _icon: Sprite2D = null
var _active: bool = false
var _t: TuningDefinition = null
var _elapsed: float = 0.0
## 铲尖朝格子左下角时的图标基准角（弧度）；`_hint_rot` 叠在它上面。
var _base_rot: float = 0.0
var _hint_offset: Vector2 = Vector2.ZERO
var _hint_rot: float = 0.0

## 图标节点（测试 / 调试用）。
var icon_node: Sprite2D:
	get:
		return _icon

## 当前提示动效的位移偏移（测试 / 调试用）。
var hint_offset: Vector2:
	get:
		return _hint_offset


func _ready() -> void:
	_t = GameData.get_tuning()
	_recompute_blade()


## 慢-快-慢 的缓动：两端斜率 0（慢），中间最快。
## 抽成纯函数，回归测试可以直接验证节奏，不用等真实时间。
static func hint_ease(t: float) -> float:
	var x: float = clampf(t, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


## 铲尖朝向取自调参表 `shovel_blade_deg`（0 = 铲尖朝上、顺时针为正）。
## 素材本身画成斜的，所以图标 rotation 要倒扣掉 BLADE_REST_DEG。
## **不跟网格联动**：觉得角度不对就改表里那个数（或指令栏 `shovel blade`）。
func _recompute_blade() -> void:
	var deg: float = _t.shovel_blade_deg if _t != null else 0.0
	_base_rot = deg_to_rad(deg + 270.0 - BLADE_REST_DEG)
	if is_instance_valid(_icon):
		_icon.rotation = _base_rot + _hint_rot


## 当前基准角（弧度）= 铲尖朝 shovel_blade_deg 时的图标 rotation。
## 挥铲演出接着这个姿势开始，手持切演出不跳帧。
func blade_rotation() -> float:
	return _base_rot


## 当前铲尖朝向（度，0 = 朝上、顺时针为正），测试 / 调试用。
func blade_deg() -> float:
	return rad_to_deg(_base_rot) + BLADE_REST_DEG - 270.0


## 只在开关变化时创建 / 隐藏，可以每帧调用。
func sync(active: bool) -> void:
	if active and _icon == null:
		_icon = Sprite2D.new()
		_icon.name = "ShovelIcon"
		_icon.texture = ICON
		_icon.scale = CURSOR_SCALE
		_icon.z_index = CURSOR_Z
		_icon.modulate = Color(1, 1, 1, CURSOR_ALPHA)
		add_child(_icon)
		_icon.rotation = _base_rot
	if active and not _active:
		_elapsed = 0.0
	_active = active
	# 状态切走时立刻清干净，不依赖下一帧 _process 的调用顺序。
	if not active:
		_hint_offset = Vector2.ZERO
		_hint_rot = 0.0
	if is_instance_valid(_icon):
		_icon.visible = active
		if not active:
			_icon.rotation = _base_rot


## 每帧只算提示偏移；位置仍由 follow() 唯一写入，避免两处抢着写 transform。
func _process(delta: float) -> void:
	if not _active or _t == null:
		_hint_offset = Vector2.ZERO
		_hint_rot = 0.0
		return
	_elapsed += delta
	var cycle: float = maxf(_t.shovel_hint_cycle_time, 0.01)
	var pulses: int = maxi(1, _t.shovel_hint_pulses)
	var phase: float = fmod(_elapsed / cycle, 1.0) * float(pulses)
	var local: float = fmod(phase, 1.0)
	# 三角波 0→1→0 = 一推一收，再套 smoothstep 得「两端慢、中间快」。
	var tri: float = 1.0 - absf(2.0 * local - 1.0)
	var eased: float = hint_ease(tri)
	var dir: Vector2 = Vector2.RIGHT.rotated(deg_to_rad(_t.shovel_hint_dir_deg))
	_hint_offset = dir * (_t.shovel_hint_distance_px * eased)
	_hint_rot = deg_to_rad(_t.shovel_hint_tilt_deg) * (eased - 0.5) * 2.0


## 每帧：全局跟随鼠标（固定偏移）+ 提示动效，不吸附格子、不限于草坪内。
func follow(mouse_world: Vector2) -> void:
	if not is_instance_valid(_icon):
		return
	_icon.visible = _active
	_icon.global_position = mouse_world + CURSOR_OFFSET + _hint_offset
	_icon.rotation = _base_rot + _hint_rot
