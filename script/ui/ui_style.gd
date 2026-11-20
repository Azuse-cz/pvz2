class_name UiStyle
extends RefCounted

## UI 主题小工具：几个 StyleBox 工厂 + 一个文字色。
##
## 从 `world_map.gd` 抽出来的 —— 那文件原本 500 行里混着 30 行纯样式代码，
## 和"世界选择 / 关卡节点 / 弹窗"这些真正的逻辑挤在一起。
## 抽成 static 工具后，任何界面都能复用同一套圆角/描边，不用各写一份。

## 扁平面板：底色 + 底边描边（按钮底座的常见形状）。
static func flat(bg: Color, edge: Color, border_bottom: int, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = edge
	s.border_width_bottom = border_bottom
	s.set_corner_radius_all(radius)
	return s


## 键盘焦点框：透明底 + 白色描边。
static func focus(radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	s.border_color = Color(1.0, 1.0, 1.0, 0.70)
	s.set_border_width_all(2)
	s.set_corner_radius_all(radius)
	return s


## 纯色圆角块（色块剪影 / 分隔条）。
static func round_block(color: Color, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	return s


## 在某个底色上该用亮字还是暗字（简单亮度阈值）。
static func ink_on(bg: Color) -> Color:
	if bg.get_luminance() > 0.45:
		return Color(0.12, 0.10, 0.06)
	return Color(0.97, 0.96, 0.90)
