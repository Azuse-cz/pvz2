class_name SunMotion
extends RefCounted

## 阳光的**纯运动学**：管一条轨迹，不管状态、不管价值、不管 ctx。
##
## 三种轨迹：
##   FALL  从天而降，竖直下落到目标 y
##   POP   三次贝塞尔弹出（起点向上拱，落到地面）
##   FLY   被收集后飞向 HUD（目标每帧可变，缓出）
##
## 用法：begin_*() 设定轨迹，之后每逻辑帧 step(delta)，返回 true 表示"这一段走完了"。
## 位置写在 `position` 里，由宿主同步到节点 —— 本类不碰任何节点。

enum Kind { NONE, FALL, POP, FLY }

var position: Vector2 = Vector2.ZERO
var kind: Kind = Kind.NONE

var _target: Vector2 = Vector2.ZERO
var _fly_from: Vector2 = Vector2.ZERO
var _fall_speed: float = 160.0
var _t: float = 0.0
var _duration: float = 1.0
var _p0: Vector2 = Vector2.ZERO
var _p1: Vector2 = Vector2.ZERO
var _p2: Vector2 = Vector2.ZERO
var _p3: Vector2 = Vector2.ZERO


func begin_fall(p_from: Vector2, p_land_y: float, p_speed: float) -> void:
	kind = Kind.FALL
	position = p_from
	_target = Vector2(p_from.x, p_land_y)
	_fall_speed = maxf(p_speed, 1.0)
	_t = 0.0


func begin_pop(p_from: Vector2, p_to: Vector2, p_height: float, p_duration: float) -> void:
	kind = Kind.POP
	_p0 = p_from
	_p3 = p_to
	_p1 = p_from + Vector2(0.0, -p_height)
	_p2 = (p_from + p_to) * 0.5 + Vector2(0.0, -p_height * 0.6)
	position = p_from
	_t = 0.0
	_duration = maxf(p_duration, 0.05)


func begin_fly(p_from: Vector2, p_target: Vector2, p_duration: float) -> void:
	kind = Kind.FLY
	position = p_from
	_fly_from = p_from
	_target = p_target
	_t = 0.0
	_duration = maxf(p_duration, 0.05)


## 飞行目标可能每帧变化（HUD 图标位置随相机/布局变动）。
func set_target(p_target: Vector2) -> void:
	_target = p_target


func stop() -> void:
	kind = Kind.NONE
	_t = 0.0


func is_moving() -> bool:
	return kind != Kind.NONE


## 推进一步。返回 true 表示这一段轨迹结束（位置已吸附到终点）。
func step(delta: float) -> bool:
	match kind:
		Kind.FALL:
			position.y += _fall_speed * delta
			if position.y >= _target.y:
				position = _target
				return true
		Kind.POP:
			_t += delta / _duration
			if _t >= 1.0:
				position = _p3
				return true
			var t := _t
			var u := 1.0 - t
			position = u * u * u * _p0 + 3.0 * u * u * t * _p1 \
				+ 3.0 * u * t * t * _p2 + t * t * t * _p3
		Kind.FLY:
			_t += delta / _duration
			if _t >= 1.0:
				position = _target
				return true
			# 缓出：视觉上"被吸走"，而不是匀速平移。目标可能每帧变化，
			# 所以每帧从起点重新插值，避免目标移动时轨迹抖动。
			var eased := 1.0 - pow(1.0 - _t, 2.0)
			position = _fly_from.lerp(_target, eased)
	return false
