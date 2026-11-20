class_name WorldLevelNode
extends Control

## 地图上的一个关卡节点（PvZ2 风格底座 + 圆顶，纯色块绘制）。
##
## 结构：外层石环 → 内凹 → 圆顶（锁定灰 / 可玩世界色 / 已通关绿色）→ 数字，
## 当前关在上方挂一个跳动的「开始」小牌；已通关在右上角挂对勾。
##
## 视觉是占位：以后接 PvZ2 的 LevelButton 美术时，在本场景里加 Sprite2D 即可，
## 只有 `Button`（点击）、`Number`、`StartTag` 的节点名是 WorldMap 依赖的契约。

enum State { LOCKED, CURRENT, CLEARED }

const SIZE := Vector2(120.0, 110.0)
const CENTER := Vector2(60.0, 68.0)

const STONE_DARK := Color(0.47, 0.41, 0.31)
const STONE_LIGHT := Color(0.68, 0.61, 0.47)
const DOME_LOCKED := Color(0.44, 0.41, 0.36)
const DOME_CLEARED := Color(0.43, 0.67, 0.37)

var _number: int = 0
var _state: int = State.LOCKED
var _accent: Color = Color(0.28, 0.73, 0.72)
var _hover: bool = false
var _on_press: Callable = Callable()
var _bounce: Tween = null

@onready var _button: Button = $Button
@onready var _number_label: Label = $Number
@onready var _start_tag: PanelContainer = $StartTag
@onready var _start_label: Label = $StartTag/Label


func _ready() -> void:
	_button.pressed.connect(_pressed)
	_button.mouse_entered.connect(_on_mouse_entered)
	_button.mouse_exited.connect(_on_mouse_exited)
	_button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_start_tag.visible = false


func set_on_press(callable: Callable) -> void:
	_on_press = callable


func configure(index: int, state: int, accent: Color, level_name: String) -> void:
	_number = index
	_state = state
	_accent = accent
	_button.tooltip_text = level_name
	_button.disabled = state == State.LOCKED

	_number_label.text = str(index)
	_number_label.visible = state != State.LOCKED
	var dome: Color = _dome_color()
	var ink: Color = _ink_on(dome)
	_number_label.add_theme_color_override("font_color", ink)
	_number_label.add_theme_color_override("font_shadow_color",
		Color(1.0, 1.0, 1.0, 0.30) if ink.get_luminance() < 0.5 else Color(0.0, 0.0, 0.0, 0.35))

	_start_tag.visible = state == State.CURRENT
	if state == State.CURRENT:
		_apply_tag_style()
		_start_bounce()
	else:
		_stop_bounce()
	queue_redraw()


func _draw() -> void:
	var c: Vector2 = CENTER

	# 投影
	_ellipse(c + Vector2(0.0, 6.0), 53.0, 38.0, Color(0.0, 0.0, 0.0, 0.20))
	# 石环
	_ellipse(c, 53.0, 38.0, STONE_DARK)
	_ellipse(c + Vector2(0.0, -2.0), 49.0, 35.0, STONE_LIGHT)
	_ellipse(c + Vector2(0.0, -2.0), 42.0, 29.0, STONE_DARK.darkened(0.12))

	# 圆顶
	var dome: Color = _dome_color()
	_ellipse(c + Vector2(0.0, -4.0), 40.0, 27.0, dome)
	_ellipse(c + Vector2(-5.0, -8.0), 29.0, 17.0, dome.lightened(0.16))
	_ellipse(c + Vector2(-12.0, -13.0), 11.0, 6.0, Color(1.0, 1.0, 1.0, 0.30))
	_stroke_ellipse(c + Vector2(0.0, -4.0), 40.0, 27.0, dome.lightened(0.38), 2.0)

	# 当前 / 悬停的高亮环
	if _state == State.CURRENT:
		_stroke_ellipse(c, 59.0, 43.0, Color(_accent, 0.55), 4.0)
	elif _hover:
		_stroke_ellipse(c, 58.0, 42.0, Color(_accent, 0.45), 3.0)

	if _state == State.LOCKED:
		_draw_lock(c + Vector2(0.0, 0.0))
	elif _state == State.CLEARED:
		_draw_check_badge(c + Vector2(34.0, -21.0))

	# 当前关的上方小三角，指向节点
	if _state == State.CURRENT:
		draw_colored_polygon(PackedVector2Array([
			Vector2(52.0, 11.0), Vector2(68.0, 11.0), Vector2(60.0, 20.0),
		]), _accent)


func _ellipse(center: Vector2, rx: float, ry: float, color: Color) -> void:
	draw_colored_polygon(_ellipse_points(center, rx, ry), color)


func _stroke_ellipse(center: Vector2, rx: float, ry: float, color: Color, width: float) -> void:
	draw_polyline(_ellipse_points(center, rx, ry), color, width, true)


func _ellipse_points(center: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in 40:
		var angle: float = TAU * float(i) / 40.0
		points.append(center + Vector2(cos(angle) * rx, sin(angle) * ry))
	points.append(points[0])
	return points


func _draw_lock(center: Vector2) -> void:
	var ink: Color = _ink_on(DOME_LOCKED)
	# 锁梁（上半圆）
	draw_arc(center + Vector2(0.0, -3.0), 7.5, PI, TAU, 18, ink, 3.5, true)
	# 锁体
	draw_rect(Rect2(center + Vector2(-8.5, 0.0), Vector2(17.0, 14.0)), ink)
	draw_circle(center + Vector2(0.0, 6.0), 2.2, Color(0.42, 0.38, 0.32))
	draw_rect(Rect2(center + Vector2(-1.0, 6.0), Vector2(2.0, 3.5)), Color(0.42, 0.38, 0.32))


func _draw_check_badge(center: Vector2) -> void:
	draw_circle(center, 13.5, Color(0.24, 0.42, 0.20))
	draw_circle(center, 11.5, Color(0.47, 0.74, 0.38))
	draw_polyline(PackedVector2Array([
		center + Vector2(-6.0, 0.0),
		center + Vector2(-1.5, 5.0),
		center + Vector2(7.0, -6.0),
	]), Color(0.98, 1.0, 0.94), 3.5, true)


func _dome_color() -> Color:
	match _state:
		State.CLEARED:
			return DOME_CLEARED
		State.CURRENT:
			return _accent
		_:
			return DOME_LOCKED


func _apply_tag_style() -> void:
	var ink: Color = _ink_on(_accent)
	var s := StyleBoxFlat.new()
	s.bg_color = _accent
	s.border_color = _accent.darkened(0.35)
	s.set_border_width_all(2)
	s.set_corner_radius_all(9)
	s.content_margin_left = 10.0
	s.content_margin_right = 10.0
	s.content_margin_top = 1.0
	s.content_margin_bottom = 2.0
	_start_tag.add_theme_stylebox_override("panel", s)
	_start_label.add_theme_color_override("font_color", ink)
	_start_tag.reset_size()
	_start_tag.position.x = CENTER.x - _start_tag.size.x * 0.5


func _start_bounce() -> void:
	_stop_bounce()
	_start_tag.position = Vector2(CENTER.x - _start_tag.size.x * 0.5, -18.0)
	_bounce = create_tween().set_loops()
	_bounce.tween_property(_start_tag, "position:y", -24.0, 0.55) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_bounce.tween_property(_start_tag, "position:y", -18.0, 0.55) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _stop_bounce() -> void:
	if _bounce != null and _bounce.is_valid():
		_bounce.kill()
	_bounce = null
	_start_tag.position = Vector2(CENTER.x - _start_tag.size.x * 0.5, -18.0)


func _pressed() -> void:
	if _on_press.is_valid():
		_on_press.call(_number)


func _on_mouse_entered() -> void:
	_hover = true
	queue_redraw()


func _on_mouse_exited() -> void:
	_hover = false
	queue_redraw()


func _ink_on(bg: Color) -> Color:
	if bg.get_luminance() > 0.45:
		return Color(0.12, 0.10, 0.06)
	return Color(0.97, 0.96, 0.90)
