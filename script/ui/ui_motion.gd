class_name UiMotion
extends RefCounted

## 界面动效的公共入口：出现 / 压暗 / 点击回弹 / 选中 / 可用态。
##
## 参数**沿用项目已有节奏**，不另起一套：
##   - 回弹缩放 0.86 → 1.0、0.2s BACK：同 `BattleHud.play_center_sequence` 的开场字幕；
##   - 淡入 0.14s：同开场字幕；
##   - 压暗用 SINE：同 `scene_loading` 的 Dim。
## 各控件自己的 tween（卡片悬停、面板入场、菊花转场）保持原样，这里不接管。

## 回弹缩放的起点（与开场字幕一致）。
const POP_FROM_SCALE := 0.86
const POP_TIME := 0.2
const FADE_TIME := 0.14

## 点击回弹：按下缩到 0.94，松开回到基准（沿用 0.2s BACK，与开场字幕同节奏）。
const PRESS_TIME := 0.2
const PRESS_FACTOR := 0.94
## 选中态：铲子这类 toggle 按钮选中时，整钮微微放大。
const SELECTED_FACTOR := 1.06
## 可用 / 禁用态的颜色过渡时长（同淡入）。
const TINT_TIME := 0.14

## 挂在控件上的 tween：快速开/关时先杀掉，避免两个动画抢 scale / alpha。
const META_POP := &"_ui_motion_pop"
const META_FADE := &"_ui_motion_fade"
const META_PRESS := &"_ui_motion_press"
const META_BASE_SCALE := &"_ui_motion_base_scale"
const META_SELECTED := &"_ui_motion_selected"
const META_TINT := &"_ui_motion_tint"


## 以控件中心为轴心回弹出现；调用方负责先把 visible 置 true。
## `fade = false` 只做缩放，不覆盖外部设置的 modulate（例如开始按钮的禁用灰）。
static func pop_in(control: Control, delay: float = 0.0, fade: bool = true) -> Tween:
	if control == null:
		return null
	_kill(control, META_POP)
	control.pivot_offset = control.size * 0.5
	control.scale = Vector2(POP_FROM_SCALE, POP_FROM_SCALE)
	var tw := control.create_tween().set_parallel()
	tw.tween_property(control, "scale", Vector2.ONE, POP_TIME) \
		.set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if fade:
		control.modulate.a = 0.0
		tw.tween_property(control, "modulate:a", 1.0, FADE_TIME).set_delay(delay)
	control.set_meta(META_POP, tw)
	return tw


## 隐藏时立刻复位（不改 visible）：清掉回弹 / 按下留下的缩放与透明度。
static func reset(control: Control) -> void:
	if control == null:
		return
	_kill(control, META_POP)
	_kill(control, META_PRESS)
	_kill(control, META_TINT)
	var base: Vector2 = Vector2.ONE
	if control.has_meta(META_BASE_SCALE):
		base = control.get_meta(META_BASE_SCALE)
	control.scale = base
	control.modulate.a = 1.0


## ColorRect 压暗层淡到目标透明度。
static func fade_alpha(rect: ColorRect, to_alpha: float, time: float) -> Tween:
	if rect == null:
		return null
	_kill(rect, META_FADE)
	var tw := rect.create_tween()
	tw.tween_property(rect, "color:a", to_alpha, time).set_trans(Tween.TRANS_SINE)
	rect.set_meta(META_FADE, tw)
	return tw


## 给按钮接上点击回弹：按下缩到 PRESS_FACTOR，松开回到基准（或当前选中放大）。
## 基准缩放取绑定时的 `button.scale`，所以暂停（0.4）/ 加速（0.45）这类
## 场景里自带缩放的小按钮不会被按成原尺寸。禁用按钮不播放按下动画。
static func bind_press(button: BaseButton, press_factor: float = PRESS_FACTOR) -> void:
	if button == null or button.has_meta(META_BASE_SCALE):
		return
	# 缩放轴心必须在绑定时**一次定死**：暂停 / 加速按钮在场景里自带 0.4 / 0.45 的
	# scale，若等到按下才把 pivot_offset 改成中心，矩形左上角会瞬间挪动
	# (1 - scale) × size/2 —— 表现就是"点击后按钮位置突然偏移"。
	# 现在把 pivot 固定到中心，并反向补偿 position，使视觉中心在这一刻保持原位；
	# 之后 scale 怎么变，中心都不再动。
	var center := button.size * 0.5
	var old_pivot: Vector2 = button.pivot_offset
	if old_pivot != center:
		button.position -= (Vector2.ONE - button.scale) * (center - old_pivot)
		button.pivot_offset = center
	button.set_meta(META_BASE_SCALE, button.scale)
	button.set_meta(META_SELECTED, 1.0)
	button.button_down.connect(func() -> void:
		if not button.disabled:
			_animate_scale(button, press_factor))
	button.button_up.connect(func() -> void:
		_animate_scale(button, float(button.get_meta(META_SELECTED))))
	button.mouse_exited.connect(func() -> void:
		if not button.button_pressed:
			_animate_scale(button, float(button.get_meta(META_SELECTED))))


## 选中态：toggle 按钮（铲子）选中时整钮放大到 SELECTED_FACTOR，取消回到基准。
static func set_selected(button: BaseButton, on: bool, factor: float = SELECTED_FACTOR) -> void:
	if button == null or not button.has_meta(META_BASE_SCALE):
		return
	var f: float = factor if on else 1.0
	button.set_meta(META_SELECTED, f)
	_animate_scale(button, f)


## 可用 / 禁用态：颜色渐变（开始按钮的灰、提亮都用它）。
static func tint(control: Control, target: Color, time: float = TINT_TIME) -> Tween:
	if control == null:
		return null
	_kill(control, META_TINT)
	var tw := control.create_tween()
	tw.tween_property(control, "modulate", target, time).set_trans(Tween.TRANS_SINE)
	control.set_meta(META_TINT, tw)
	return tw


## 按基准缩放 × 系数缩放。pivot 由 `bind_press()` 固定，这里绝不再改：
## 改 pivot 会移动已缩放控件的矩形原点，造成点击时按钮跳位。
static func _animate_scale(button: BaseButton, factor: float) -> void:
	if button == null or not button.has_meta(META_BASE_SCALE):
		return
	_kill(button, META_PRESS)
	var base: Vector2 = button.get_meta(META_BASE_SCALE)
	var tw := button.create_tween()
	tw.tween_property(button, "scale", base * factor, PRESS_TIME) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	button.set_meta(META_PRESS, tw)


static func _kill(node: Node, key: StringName) -> void:
	if not node.has_meta(key):
		return
	var tw: Tween = node.get_meta(key) as Tween
	if tw != null and tw.is_valid():
		tw.kill()
	node.remove_meta(key)
