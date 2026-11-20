class_name WorldBanner
extends Control

## 选关界面的世界横幅（纯色块，没有贴图）。
##
## 只负责画：天空 → 太阳 → 远山 → 地面色带 → 草簇。
## 文字（世界名 / 进度）由 world_map.gd 填在场景里的 Label 上，
## 颜色来自 WorldDefinition.theme_sky / theme_ground。
##
## 为什么用 `_draw` 而不是 TextureRect：
##   参考工程这里是一整张插画，本项目不拿别人的美术；色块由数据颜色现画，
##   加一个世界只需要在数据表补三个颜色，不用进编辑器做图。

var _sky: Color = Color(0.45, 0.73, 0.92)
var _ground: Color = Color(0.35, 0.58, 0.26)

const CORNER := 16
const GROUND_H := 38.0
## 太阳用固定的暖黄色：它是通用装饰，不跟世界强调色走（否则埃及会顶个青色太阳）。
const SUN := Color(1.0, 0.90, 0.52)


func configure(sky: Color, ground: Color) -> void:
	_sky = sky
	_ground = ground
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w < 4.0 or h < 4.0:
		return

	# 1) 天空：整块圆角底色
	var sky_box := StyleBoxFlat.new()
	sky_box.bg_color = _sky
	sky_box.set_corner_radius_all(CORNER)
	draw_style_box(sky_box, Rect2(Vector2.ZERO, size))

	# 2) 太阳：三层同心圆（越里面越亮），压在远山后面
	var sun_pos := Vector2(w * 0.55, h * 0.34)
	var sun_r: float = minf(h * 0.26, 42.0)
	draw_circle(sun_pos, sun_r, Color(SUN, 0.36))
	draw_circle(sun_pos, sun_r * 0.66, Color(SUN, 0.72))
	draw_circle(sun_pos, sun_r * 0.32, Color(1.0, 1.0, 1.0, 0.26))

	var base_y: float = h - GROUND_H

	# 3) 远山：平的梯形色块（不是插画，是几何形）
	_hill(w * 0.52, w * 0.24, minf(h * 0.20, 34.0), base_y, _ground.darkened(0.30))
	_hill(w * 0.76, w * 0.26, minf(h * 0.28, 46.0), base_y, _ground.darkened(0.22))
	_hill(w * 0.98, w * 0.20, minf(h * 0.16, 26.0), base_y, _ground.darkened(0.30))

	# 4) 地面色带：只圆下边，和天空的圆角对齐
	var ground_box := StyleBoxFlat.new()
	ground_box.bg_color = _ground
	ground_box.corner_radius_bottom_left = CORNER
	ground_box.corner_radius_bottom_right = CORNER
	draw_style_box(ground_box, Rect2(0.0, base_y, w, GROUND_H))
	draw_rect(Rect2(0.0, base_y, w, 2.0), Color(1.0, 1.0, 1.0, 0.14))

	# 5) 草簇：一排小色块，给地面一点节奏
	var tuft := _ground.darkened(0.34)
	var count: int = 16
	for i in count:
		var x: float = 18.0 + (w - 36.0) * float(i) / float(count - 1)
		var tall: float = 4.0 + float(i % 3) * 2.0
		draw_rect(Rect2(x, base_y + GROUND_H - tall - 7.0, 2.6, tall), tuft)


func _hill(cx: float, half_w: float, height: float, base_y: float, color: Color) -> void:
	var points := PackedVector2Array([
		Vector2(cx - half_w, base_y),
		Vector2(cx - half_w * 0.56, base_y - height),
		Vector2(cx + half_w * 0.56, base_y - height),
		Vector2(cx + half_w, base_y),
	])
	draw_colored_polygon(points, color)
