class_name ShovelSwing
extends Node2D

## 铲除植物时的一次性挥铲演出：铲子沿一段圆弧扫过 n°，播完自毁。
##
## 方向契约（别改反了）：圆心落在**点击点上方**，极角从 90° 起递增，
## 铲子便从植物身上往**左上**扫过去 —— 是「把植物铲起来」，
## 不是「往下压着拍」。要换手感只调 shovel_swing_start_deg / arc_deg
## （arc 给负值 = 反向扫），别在这里写死第二份方向。
##
## 与手持图标（ShovelCursor）分开：点击后手持会立刻回空手，
## 这条演出独立拥有生命周期，不进注册表、不参与战斗、不碰场景结构。
## 参数在 tuning_all.gd 的 shovel_swing_*；n° 可用指令栏 `shovel <角度>`
## 实时覆盖（0 = 跟随数据表），调好之后再写回 tuning_all.gd。
## 表现层按真实时间走（同动画 / UI，不随战斗倍速缩放）。
##
## 两套角度别混：
##   · **弧线角**（start_deg / arc_deg）管铲子沿哪个圆走、走多远 —— 位移；
##   · **铲尖朝向**（shovel_blade_deg / blade_spin_deg）管铲子自己转到哪个姿势。
## 朝向是**一个直白的度数**（0 = 铲尖朝上、顺时针为正），和手持铲子共用同一个值，
## 不跟网格联动；要调就改调参表或指令栏 `shovel blade <朝向>`。

const ICON := preload("res://assets/art/ui/game/shovel_icon.png")
const SWING_SCALE := Vector2(0.8, 0.8)
const SWING_Z := BattleGrid.Z_CURSOR_FIXED
## 素材里铲子本身画成斜的：按 alpha 轮廓实测「把手末端 → 铲尖」方向是 161.2°
## （屏幕坐标系 0=右、90=下），所以「铲尖朝向」与 rotation 差 91.2°。
const BLADE_REST_DEG := 161.2

## 开发期实时调角度用；0 = 用 tuning 表的值。
static var arc_override_deg: float = 0.0
## 同上，实时覆盖铲尖朝向（度；0 = 跟随表）。
static var blade_start_override_deg: float = 0.0
## 同上，实时覆盖铲尖在一次挥铲里再转多少度。
static var blade_spin_override_deg: float = 0.0

var _icon: Sprite2D = null
var _center: Vector2 = Vector2.ZERO
var _start_rad: float = 0.0
var _arc_rad: float = 0.0
var _radius: float = 0.0
var _duration: float = 0.42
var _blade_rad: float = 0.0
var _blade_spin: float = 0.0
var _elapsed: float = 0.0


## 把「铲尖朝向」（0=朝上、顺时针为正）换成图标自身 rotation（弧度）。
static func blade_deg_to_rotation(blade_deg: float) -> float:
	return deg_to_rad(blade_deg + 270.0 - BLADE_REST_DEG)


## 反过来：图标 rotation（弧度）对应的铲尖朝向（度）。
static func rotation_to_blade_deg(rot_rad: float) -> float:
	return rad_to_deg(rot_rad) + BLADE_REST_DEG - 270.0


## 当前铲尖朝向（度，同 blade_start 的坐标），测试 / 调试观察用。
var blade_deg: float:
	get:
		if _icon == null:
			return 0.0
		return rotation_to_blade_deg(_icon.rotation)


## 在 at（鼠标世界坐标）处生成一段挥铲，返回节点方便测试观察。
static func spawn(parent: Node, at: Vector2) -> ShovelSwing:
	var s := ShovelSwing.new()
	parent.add_child(s)
	s._begin(at)
	return s


## 当前实际生效的弧线角度（测试 / 指令回显用）。
static func effective_arc_deg() -> float:
	if not is_zero_approx(arc_override_deg):
		return arc_override_deg
	var t: TuningDefinition = GameData.get_tuning()
	return t.shovel_swing_arc_deg if t != null else 0.0


## 当前实际生效的铲尖朝向（度；0 = 铲尖朝上、顺时针为正）。
## 和手持铲子共用调参表的 `shovel_blade_deg`，所以两边姿势永远一致。
static func effective_blade_deg() -> float:
	if not is_zero_approx(blade_start_override_deg):
		return blade_start_override_deg
	var t: TuningDefinition = GameData.get_tuning()
	return t.shovel_blade_deg if t != null else 0.0


## 当前实际生效的铲尖自转角度（度；正 = 顺时针多转）。
static func effective_blade_spin_deg() -> float:
	if not is_zero_approx(blade_spin_override_deg):
		return blade_spin_override_deg
	var t: TuningDefinition = GameData.get_tuning()
	return t.shovel_swing_blade_spin_deg if t != null else 0.0


func _begin(at: Vector2) -> void:
	var t: TuningDefinition = GameData.get_tuning()
	_arc_rad = deg_to_rad(effective_arc_deg())
	_start_rad = deg_to_rad(t.shovel_swing_start_deg) if t != null else 0.0
	_radius = t.shovel_swing_radius_px if t != null else 96.0
	_duration = maxf(t.shovel_swing_duration if t != null else 0.42, 0.05)
	_blade_rad = blade_deg_to_rotation(effective_blade_deg())
	_blade_spin = effective_blade_spin_deg()
	# 令 t=0 时铲子正好落在 at：圆心 = at - 半径 × 起始角方向。
	# start = 90° → 方向 (0, 1)（屏幕向下）→ 圆心在 at **正上方**；
	# 随后 ang 从 90° 往上加，落点从圆心正下方往左侧移动 = 往左上扫。
	# 若 start = -90°，圆心跑到 at 下方，落点会往右下压 = 「拍」，别用。
	_center = at - Vector2(cos(_start_rad), sin(_start_rad)) * _radius

	_icon = Sprite2D.new()
	_icon.name = "SwingIcon"
	_icon.texture = ICON
	_icon.scale = SWING_SCALE
	_icon.z_index = SWING_Z
	_icon.modulate = Color(1, 1, 1, 0.9)
	add_child(_icon)
	_apply(0.0)


func _process(delta: float) -> void:
	_elapsed += delta
	var t: float = clampf(_elapsed / _duration, 0.0, 1.0)
	_apply(ShovelCursor.hint_ease(t))
	if _elapsed >= _duration:
		queue_free()


## 沿圆弧插值位置，图标自身旋转跟着弧线走（慢-快-慢）。
## 姿态：从 blade_rot（接手持的「铲尖朝格子左下角」）再转 blade_spin_deg，
## spin 给负值 = 反向自转（想让它「拖着铲」而不是「领着铲」时用）。
func _apply(eased: float) -> void:
	var ang: float = _start_rad + _arc_rad * eased
	global_position = _center + Vector2(cos(ang), sin(ang)) * _radius
	if _icon != null:
		_icon.rotation = _blade_rad + deg_to_rad(_blade_spin) * eased
