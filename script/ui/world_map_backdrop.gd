class_name WorldMapBackdrop
extends Control

## 选关地图底图（纯色块占位）。
##
## 形状：一整张"纸质地图" → 等高线 / 沙丘色块 / 太阳。颜色只来自世界数据
## （theme_sky / theme_ground / theme_accent），不引用任何贴图。
##
## 以后接 PvZ2 的地图美术时，这里就是**背景槽位**：
##   在场景里给本节点加一个 TextureRect / Sprite2D（或换掉本脚本），
##   地图逻辑（节点、路径、弹窗）只认 WorldMap 的布局，不认识这张底图。

## 有底图的世界（PvZ2 全景图）走贴图；没有的走下面的程序化"纸质地图"。
var _map_image: Texture2D = null

var _sky: Color = Color(0.45, 0.73, 0.92)
var _ground: Color = Color(0.35, 0.58, 0.26)
var _accent: Color = Color(1.0, 0.82, 0.30)

var _paper: Color = Color(0.82, 0.78, 0.62)
var _ink: Color = Color(0.16, 0.13, 0.08)

const SHEET_INSET := 10.0
const SHEET_RADIUS := 18

## 小径的两端（归一化坐标）：玩家小屋 → 下一世界的门。
## WorldMap 画路径时也用这两个点，保证"门口 → 关卡 → 门"是一条连续的线。
const START_POINT := Vector2(0.07, 0.72)
const END_POINT := Vector2(0.90, 0.36)


func configure(sky: Color, ground: Color, accent: Color) -> void:
	_sky = sky
	_ground = ground
	_accent = accent
	# 地图纸 = 地面色提亮后混一点天空色：摩登偏青绿、埃及偏沙黄，但都压成"纸"。
	_paper = ground.lightened(0.62).lerp(sky.lightened(0.45), 0.35)
	_ink = _ink_on(_paper)
	queue_redraw()


## 换世界时喂底图；`null` = 退回程序化纸质地图。
## 底图只负责"背景"，节点位置仍然只来自 `WorldDefinition.level_map_pos`。
func set_map_image(tex: Texture2D) -> void:
	_map_image = tex
	# 全景图偏暖偏亮：小径改用亮色描线（深墨压在金色路上看不见）。
	_ink = Color(1.0, 0.96, 0.82)
	queue_redraw()


## 地图纸上的墨色：路径 / 文字用它，换世界后自动跟着纸色走。
func ink_color() -> Color:
	return _ink


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w < 8.0 or h < 8.0:
		return
	if _map_image != null:
		_draw_map_image(w, h)
		return

	draw_rect(Rect2(0.0, 0.0, w, h), Color(0.05, 0.06, 0.05))

	var sheet := Rect2(SHEET_INSET, SHEET_INSET, w - SHEET_INSET * 2.0, h - SHEET_INSET * 2.0)
	var sheet_box := StyleBoxFlat.new()
	sheet_box.bg_color = _paper
	sheet_box.border_color = _paper.darkened(0.35)
	sheet_box.set_border_width_all(5)
	sheet_box.set_corner_radius_all(SHEET_RADIUS)
	draw_style_box(sheet_box, sheet)

	_draw_sun(w, h)
	_draw_dunes(w, h)
	_draw_landmarks(w, h)
	_draw_contours(w, h)
	_draw_start_house(w, h)
	_draw_world_gate(w, h)
	_draw_sheet_edges(sheet)


## 全景底图：等比铺满、居中裁切（cover），再压两条暗带托住顶栏与底部。
func _draw_map_image(w: float, h: float) -> void:
	# 底图是透明 PNG（世界浮在星空上），先垫一层深空色，避免露出纯黑。
	draw_rect(Rect2(0.0, 0.0, w, h), Color(0.04, 0.05, 0.09))
	draw_rect(Rect2(0.0, h * 0.25, w, h * 0.75), Color(0.06, 0.07, 0.12))
	var tex_size := Vector2(_map_image.get_size())
	if tex_size.x < 1.0 or tex_size.y < 1.0:
		return
	var scale: float = maxf(w / tex_size.x, h / tex_size.y)
	var draw_size := tex_size * scale
	var pos := (Vector2(w, h) - draw_size) * 0.5
	draw_texture_rect(_map_image, Rect2(pos, draw_size), false)
	draw_rect(Rect2(0.0, 0.0, w, 92.0), Color(0.0, 0.0, 0.0, 0.34))
	draw_rect(Rect2(0.0, h - 52.0, w, 52.0), Color(0.0, 0.0, 0.0, 0.22))


func _draw_sun(w: float, h: float) -> void:
	var center := Vector2(w * 0.80, h * 0.20)
	var r: float = minf(h * 0.16, 78.0)
	draw_circle(center, r, Color(_accent, 0.10))
	draw_circle(center, r * 0.66, Color(_accent, 0.12))
	draw_circle(center, r * 0.34, Color(1.0, 1.0, 1.0, 0.16))


## 沙丘/草坡：两片大的低对比色块，压在纸面上当地形。
func _draw_dunes(w: float, h: float) -> void:
	var base: float = h * 0.98

	var left := PackedVector2Array([
		Vector2(-10.0, base),
		Vector2(w * 0.06, h * 0.78),
		Vector2(w * 0.24, h * 0.70),
		Vector2(w * 0.42, h * 0.82),
		Vector2(w * 0.56, base),
	])
	draw_colored_polygon(left, Color(_paper.darkened(0.08), 0.9))

	var right := PackedVector2Array([
		Vector2(w * 0.46, base),
		Vector2(w * 0.62, h * 0.80),
		Vector2(w * 0.78, h * 0.72),
		Vector2(w * 0.94, h * 0.84),
		Vector2(w + 10.0, base),
	])
	draw_colored_polygon(right, Color(_paper.darkened(0.05), 0.9))


## 远山 + 树丛：给大片纸面一点地形，节点仍然压在最上层。
func _draw_landmarks(w: float, h: float) -> void:
	var hill := Color(_paper.darkened(0.14), 0.55)
	_triangle(Vector2(w * 0.30, h * 0.73), 210.0, 120.0, hill)
	_triangle(Vector2(w * 0.48, h * 0.70), 260.0, 150.0, Color(_paper.darkened(0.10), 0.5))
	_triangle(Vector2(w * 0.62, h * 0.75), 180.0, 100.0, hill)

	var tree := Color(_ground.darkened(0.18), 0.30)
	_tree(Vector2(w * 0.10, h * 0.32), 46.0, tree)
	_tree(Vector2(w * 0.16, h * 0.28), 34.0, tree)
	_tree(Vector2(w * 0.78, h * 0.64), 40.0, tree)
	_tree(Vector2(w * 0.84, h * 0.69), 52.0, tree)


func _triangle(base: Vector2, width: float, height: float, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([
		base + Vector2(-width * 0.5, 0.0),
		base + Vector2(0.0, -height),
		base + Vector2(width * 0.5, 0.0),
	]), color)


func _tree(center: Vector2, radius: float, color: Color) -> void:
	draw_rect(Rect2(center + Vector2(-3.0, 0.0), Vector2(6.0, radius * 0.9)), color.darkened(0.2))
	draw_circle(center + Vector2(0.0, -radius * 0.2), radius * 0.55, color)
	draw_circle(center + Vector2(-radius * 0.45, radius * 0.05), radius * 0.4, color)
	draw_circle(center + Vector2(radius * 0.45, radius * 0.05), radius * 0.4, color)


## 玩家小屋：小径起点。
func _draw_start_house(w: float, h: float) -> void:
	var c := Vector2(w * START_POINT.x, h * START_POINT.y)
	var wall := Color(_paper.darkened(0.32), 0.72)
	var roof := Color(_paper.darkened(0.48), 0.80)
	draw_rect(Rect2(c + Vector2(-34.0, -26.0), Vector2(68.0, 46.0)), wall)
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(-42.0, -26.0),
		c + Vector2(0.0, -58.0),
		c + Vector2(42.0, -26.0),
	]), roof)
	draw_rect(Rect2(c + Vector2(-9.0, -4.0), Vector2(18.0, 24.0)), Color(_paper.darkened(0.62), 0.85))
	draw_rect(Rect2(c + Vector2(-24.0, -16.0), Vector2(13.0, 12.0)), Color(_accent, 0.55))


## 下一世界的门：小径终点（纯装饰；换世界仍走 TopBar 的箭头）。
func _draw_world_gate(w: float, h: float) -> void:
	var c := Vector2(w * END_POINT.x, h * END_POINT.y)
	var stone := Color(_paper.darkened(0.40), 0.72)
	var dark := Color(_paper.darkened(0.58), 0.80)
	draw_rect(Rect2(c + Vector2(-46.0, -34.0), Vector2(18.0, 70.0)), stone)
	draw_rect(Rect2(c + Vector2(28.0, -34.0), Vector2(18.0, 70.0)), stone)
	draw_rect(Rect2(c + Vector2(-50.0, -46.0), Vector2(100.0, 16.0)), dark)
	draw_rect(Rect2(c + Vector2(-28.0, -30.0), Vector2(56.0, 66.0)), Color(_paper.darkened(0.50), 0.55))
	draw_rect(Rect2(c + Vector2(-50.0, 30.0), Vector2(100.0, 8.0)), dark)


## 等高线：两处同心椭圆，像老地图上的山丘记号。
func _draw_contours(w: float, h: float) -> void:
	var line_color := Color(_ink, 0.10)
	_contour(Vector2(w * 0.17, h * 0.80), 58.0, 34.0, line_color)
	_contour(Vector2(w * 0.17, h * 0.80), 96.0, 58.0, line_color)
	_contour(Vector2(w * 0.17, h * 0.80), 136.0, 82.0, line_color)
	_contour(Vector2(w * 0.74, h * 0.24), 68.0, 40.0, line_color)
	_contour(Vector2(w * 0.74, h * 0.24), 112.0, 66.0, line_color)
	_contour(Vector2(w * 0.74, h * 0.24), 158.0, 92.0, line_color)


func _contour(center: Vector2, rx: float, ry: float, color: Color) -> void:
	draw_polyline(_ellipse_points(center, rx, ry), color, 2.0, true)


func _draw_sheet_edges(sheet: Rect2) -> void:
	# 纸面内框：一条细亮线 + 一条细暗线，做出"压印"的边。
	var inner := Rect2(sheet.position + Vector2(7.0, 7.0), sheet.size - Vector2(14.0, 14.0))
	var highlight := StyleBoxFlat.new()
	highlight.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	highlight.border_color = Color(1.0, 1.0, 1.0, 0.22)
	highlight.set_border_width_all(1)
	highlight.set_corner_radius_all(SHEET_RADIUS - 4)
	draw_style_box(highlight, inner)


func _ellipse_points(center: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in 48:
		var angle: float = TAU * float(i) / 48.0
		points.append(center + Vector2(cos(angle) * rx, sin(angle) * ry))
	points.append(points[0])
	return points


func _ink_on(bg: Color) -> Color:
	if bg.get_luminance() > 0.45:
		return Color(0.16, 0.13, 0.08)
	return Color(0.96, 0.95, 0.88)
