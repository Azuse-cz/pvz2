class_name WorldPath
extends Control

## 关卡小径（纯色块）：按世界地图里的关卡节点位置画一条虚线，像 PvZ2 地图上的路。
##
## 只认"一串点"：WorldMap 把节点中心按数据坐标算好交过来；这里不查 GameData，
## 不认识解锁状态。以后换地图美术时，虚线可以直接换成美术里的路，节点逻辑不动。

const DASH := 16.0
const GAP := 11.0
const WIDTH := 6.0

var _points: PackedVector2Array = PackedVector2Array()
var _color: Color = Color(0.22, 0.17, 0.10, 0.55)


func set_points(points: PackedVector2Array, color: Color) -> void:
	_points = _smooth(points)
	_color = color
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func _draw() -> void:
	if _points.size() < 2:
		return

	var dash_on: bool = true
	var remain: float = DASH
	for i in range(_points.size() - 1):
		var a: Vector2 = _points[i]
		var b: Vector2 = _points[i + 1]
		var seg: float = a.distance_to(b)
		if seg <= 0.001:
			continue
		var dir: Vector2 = (b - a) / seg
		var pos: float = 0.0
		while pos < seg:
			var step: float = minf(remain, seg - pos)
			if dash_on:
				var p0: Vector2 = a + dir * pos
				var p1: Vector2 = a + dir * (pos + step)
				draw_line(p0, p1, _color, WIDTH, true)
				# 圆头：让每段虚线像 PvZ2 地图上的短圆棒
				draw_circle(p0, WIDTH * 0.5, _color)
				draw_circle(p1, WIDTH * 0.5, _color)
			pos += step
			remain -= step
			if remain <= 0.001:
				dash_on = not dash_on
				remain = DASH if dash_on else GAP


## Chaikin 切角平滑：节点多了也不会出现硬折角（端点保持不变）。
func _smooth(src: PackedVector2Array) -> PackedVector2Array:
	if src.size() < 3:
		return src
	var pts: PackedVector2Array = src
	for _iteration in 2:
		var next := PackedVector2Array()
		next.append(pts[0])
		for i in range(pts.size() - 1):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			next.append(a.lerp(b, 0.25))
			next.append(a.lerp(b, 0.75))
		next.append(pts[pts.size() - 1])
		pts = next
	return pts
