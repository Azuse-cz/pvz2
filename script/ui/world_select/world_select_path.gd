class_name WorldSelectPath
extends Control

## 世界地图上的弧形虚线路径。点集来自关卡节点中心，弯曲量按段长自动计算。

var _points := PackedVector2Array()
var _color := Color(1.0, 0.92, 0.66)


func set_points(points: PackedVector2Array, color: Color) -> void:
	_points = points
	_color = color
	queue_redraw()


func _draw() -> void:
	if _points.size() < 2:
		return
	var baked := _bake()
	if baked.size() < 2:
		return

	draw_polyline(baked, Color(_color, 0.10), 20.0, true)
	draw_polyline(baked, Color(0.0, 0.0, 0.0, 0.38), 10.0, true)
	draw_polyline(baked, Color(_color, 0.38), 7.0, true)

	var walked: float = 0.0
	var next_dot: float = 10.0
	for i in baked.size() - 1:
		var a := baked[i]
		var b := baked[i + 1]
		var seg := a.distance_to(b)
		while next_dot <= walked + seg:
			var t := (next_dot - walked) / maxf(seg, 0.001)
			var p := a.lerp(b, t)
			draw_circle(p, 5.2, Color(0.0, 0.0, 0.0, 0.35))
			draw_circle(p, 3.3, _color)
			draw_circle(p, 1.5, Color(1.0, 1.0, 1.0, 0.92))
			next_dot += 17.0
		walked += seg


## 每段做二次贝塞尔，相邻段交替向两侧弯，形成参考里的蛇形弧线。
func _bake() -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in _points.size() - 1:
		var a := _points[i]
		var b := _points[i + 1]
		var d := b - a
		var normal := Vector2(-d.y, d.x).normalized()
		var bend: float = clampf(d.length() * 0.22, 30.0, 115.0)
		if i % 2 == 1:
			bend = -bend
		var control := (a + b) * 0.5 + normal * bend
		for s in 26:
			var t := float(s) / 26.0
			out.append(a * (1.0 - t) * (1.0 - t) + control * 2.0 * t * (1.0 - t) + b * t * t)
	out.append(_points[_points.size() - 1])
	return out
