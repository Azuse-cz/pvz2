class_name WorldSelectNode
extends Control

## 世界地图上的关卡徽标（自绘圆形奖章，不依赖图集）：
##   - 已通关：世界强调色环 + 勾；
##   - 当前：呼吸光环 + “开始”标签；
##   - 锁定：灰环 + 锁；
##   - Boss：红金环 + BOSS 标签。

enum State { LOCKED, CURRENT, CLEARED }

const SIZE := Vector2(92.0, 92.0)
const CENTER := Vector2(46.0, 46.0)
const COLOR_GREEN := Color(0.38, 0.70, 0.33)

var _state: int = State.LOCKED
var _boss: bool = false
var _accent: Color = Color(1.0, 0.84, 0.36)
var _hover: bool = false
var _on_press: Callable = Callable()
var _on_hover: Callable = Callable()
var _tag_tween: Tween = null
var _pulse: float = 0.0

@onready var _button: Button = $Button
@onready var _number: Label = $Number
@onready var _tag: PanelContainer = $StartTag
@onready var _tag_label: Label = $StartTag/Label
@onready var _boss_label: Label = $BossLabel


func _ready() -> void:
	_button.pressed.connect(_pressed)
	_button.mouse_entered.connect(_mouse_entered)
	_button.mouse_exited.connect(_mouse_exited)
	_button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_tag.visible = false
	_boss_label.visible = false


func configure(index: int, state: int, accent: Color, level_name: String, boss: bool,
		starting := false) -> void:
	_state = state
	_boss = boss
	_accent = accent
	_number.text = str(index)
	_number.add_theme_font_size_override("font_size", 23 if boss else 30)
	_number.add_theme_color_override("font_color", _number_color())
	_button.tooltip_text = level_name
	_button.disabled = state == State.LOCKED
	_boss_label.visible = boss
	_tag.visible = state == State.CURRENT or starting
	if state == State.CURRENT:
		_tag_label.text = "开始"
		_apply_tag_style(COLOR_GREEN)
		_start_tag_bounce()
	elif starting:
		_tag_label.text = "起始"
		_apply_tag_style(_accent)
		_stop_tag_bounce()
	else:
		_stop_tag_bounce()
	set_process(state == State.CURRENT)
	queue_redraw()


func _process(delta: float) -> void:
	_pulse += delta
	queue_redraw()


func set_on_press(callable: Callable) -> void:
	_on_press = callable


func set_on_hover(callable: Callable) -> void:
	_on_hover = callable


func _draw() -> void:
	var c := CENTER
	var ring := _ring_color()
	var inner := _inner_color()
	draw_circle(c + Vector2(0.0, 6.0), 40.0, Color(0.0, 0.0, 0.0, 0.45))

	if _state == State.CURRENT:
		var glow: float = 0.5 + 0.5 * sin(_pulse * 3.2)
		draw_circle(c, 46.0 + glow * 4.0, Color(ring, 0.16))
		draw_arc(c, 40.0 + glow * 2.0, 0.0, TAU, 48, Color(ring, 0.9), 2.5, true)
	elif _hover:
		draw_circle(c, 46.0, Color(ring, 0.14))

	draw_circle(c, 40.0, ring.darkened(0.40))
	draw_circle(c, 36.0, ring)
	draw_circle(c, 31.0, inner)
	draw_arc(c, 33.0, 0.0, TAU, 48, Color(1.0, 1.0, 1.0, 0.16), 1.0, true)

	# 外圈小刻度，让徽章更像奖章
	for i in 12:
		var a0 := float(i) * TAU / 12.0
		draw_arc(c, 38.5, a0 + 0.04, a0 + 0.18, 5, Color(0.0, 0.0, 0.0, 0.28), 1.5, true)

	if _state == State.CLEARED:
		_draw_check(c + Vector2(27.0, 27.0))
	elif _state == State.LOCKED:
		_draw_lock(c + Vector2(27.0, 27.0))


func _number_color() -> Color:
	match _state:
		State.LOCKED:
			return Color(0.60, 0.64, 0.62)
		_:
			return Color(1.0, 0.97, 0.86)


func _ring_color() -> Color:
	if _boss:
		return Color(1.0, 0.48, 0.26)
	if _state == State.LOCKED:
		return Color(0.38, 0.42, 0.44)
	return _accent


func _inner_color() -> Color:
	if _state == State.LOCKED:
		return Color(0.095, 0.105, 0.115)
	if _boss:
		return Color(0.22, 0.075, 0.045)
	if _state == State.CLEARED:
		return Color(0.10, 0.16, 0.10)
	return Color(0.20, 0.14, 0.05)


func _draw_check(p: Vector2) -> void:
	draw_circle(p, 11.0, Color(0.16, 0.34, 0.15))
	draw_arc(p, 11.0, 0.0, TAU, 20, Color(0.55, 0.82, 0.42), 1.5, true)
	draw_polyline(PackedVector2Array([
		p + Vector2(-5.0, 0.0), p + Vector2(-1.5, 4.5), p + Vector2(6.0, -5.0),
	]), Color(0.92, 1.0, 0.86), 2.6, true)


func _draw_lock(p: Vector2) -> void:
	var col := Color(0.72, 0.75, 0.72)
	draw_rect(Rect2(p + Vector2(-7.0, 0.0), Vector2(14.0, 11.0)), col)
	draw_rect(Rect2(p + Vector2(-7.0, 0.0), Vector2(14.0, 11.0)), Color(0.2, 0.22, 0.22), false, 1.0)
	draw_arc(p + Vector2(0.0, 0.0), 5.0, PI, TAU, 12, col, 2.2, true)
	draw_circle(p + Vector2(0.0, 5.0), 1.6, Color(0.2, 0.22, 0.22))


func _pressed() -> void:
	if _on_press.is_valid():
		_on_press.call()


func _mouse_entered() -> void:
	_hover = true
	if _on_hover.is_valid():
		_on_hover.call()
	queue_redraw()


func _mouse_exited() -> void:
	_hover = false
	queue_redraw()


func _apply_tag_style(color: Color) -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.border_color = color.darkened(0.35)
	s.set_border_width_all(2)
	s.set_corner_radius_all(9)
	s.content_margin_left = 10.0
	s.content_margin_right = 10.0
	s.content_margin_top = 1.0
	s.content_margin_bottom = 2.0
	_tag.add_theme_stylebox_override("panel", s)


func _start_tag_bounce() -> void:
	_stop_tag_bounce()
	_tag.position = Vector2(9.0, -18.0)
	_tag_tween = create_tween().set_loops()
	_tag_tween.tween_property(_tag, "position:y", -24.0, 0.55) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tag_tween.tween_property(_tag, "position:y", -18.0, 0.55) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _stop_tag_bounce() -> void:
	if _tag_tween != null and _tag_tween.is_valid():
		_tag_tween.kill()
	_tag_tween = null
	_tag.position = Vector2(9.0, -18.0)
