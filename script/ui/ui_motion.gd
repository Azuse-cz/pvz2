class_name UiMotion
extends RefCounted

## 界面动效的公共入口：只收「出现」和「压暗」两个动作。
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

## 挂在控件上的 tween：快速开/关时先杀掉，避免两个动画抢 scale / alpha。
const META_POP := &"_ui_motion_pop"
const META_FADE := &"_ui_motion_fade"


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


## 隐藏时立刻复位（不改 visible）：清掉回弹留下的缩放与透明度。
static func reset(control: Control) -> void:
	if control == null:
		return
	_kill(control, META_POP)
	control.scale = Vector2.ONE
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


static func _kill(node: Node, key: StringName) -> void:
	if not node.has_meta(key):
		return
	var tw: Tween = node.get_meta(key) as Tween
	if tw != null and tw.is_valid():
		tw.kill()
	node.remove_meta(key)
