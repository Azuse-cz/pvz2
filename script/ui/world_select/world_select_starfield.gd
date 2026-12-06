extends Control

## 世界选关的深空背景：暗色渐变 + 漩涡 + 星云 + 星星。
## 参考 Gardendless / 原版世界地图的“漂浮岛屿悬在星空里”构图。

const VORTEX := preload("res://assets/art/ui/world_select/vortex.png")
const NEBULA_A := preload("res://assets/art/ui/world_select/nebula_egypt_a.png")
const NEBULA_B := preload("res://assets/art/ui/world_select/nebula_egypt_b.png")

var _stars: Array[Dictionary] = []
var _time: float = 0.0


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261205
	for i in 170:
		_stars.append({
			"p": Vector2(rng.randf(), rng.randf()),
			"r": rng.randf_range(0.5, 2.1),
			"a": rng.randf_range(0.22, 0.9),
			"phase": rng.randf_range(0.0, TAU),
		})
	set_process(true)


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	# 纵向暗色渐变
	const BANDS := 24
	for i in BANDS:
		var t := float(i) / float(BANDS)
		var col := Color(0.015, 0.02, 0.055).lerp(Color(0.07, 0.035, 0.12), t)
		draw_rect(Rect2(0.0, size.y * t, size.x, size.y / BANDS + 1.0), col)

	# 漩涡底（cover 裁切）
	var tex_size := Vector2(VORTEX.get_size())
	if tex_size.x > 0.0 and tex_size.y > 0.0:
		var s: float = maxf(size.x / tex_size.x, size.y / tex_size.y)
		var draw_size := tex_size * s
		draw_texture_rect(VORTEX, Rect2((size - draw_size) * 0.5, draw_size), false,
			Color(0.42, 0.55, 0.98, 0.36))

	_draw_nebula(NEBULA_A, Vector2(size.x * 0.16, size.y * 0.24), size.x * 0.62, 0.38)
	_draw_nebula(NEBULA_B, Vector2(size.x * 0.76, size.y * 0.18), size.x * 0.56, 0.30)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.01, 0.01, 0.035, 0.30))

	for s: Dictionary in _stars:
		var p: Vector2 = (s.p as Vector2) * size
		var twinkle: float = 0.65 + 0.35 * sin(_time * 1.6 + float(s.phase))
		draw_circle(p, float(s.r), Color(0.78, 0.88, 1.0, float(s.a) * twinkle))

	# 少量亮星带十字光
	for i in 6:
		var sp: Vector2 = (Vector2(0.12 + 0.16 * i, 0.10 + 0.12 * ((i * 7) % 5)) * size)
		var a: float = 0.35 + 0.25 * sin(_time * 1.2 + float(i))
		draw_line(sp - Vector2(7, 0), sp + Vector2(7, 0), Color(0.9, 0.95, 1.0, a), 1.0)
		draw_line(sp - Vector2(0, 7), sp + Vector2(0, 7), Color(0.9, 0.95, 1.0, a), 1.0)


func _draw_nebula(tex: Texture2D, center: Vector2, width: float, alpha: float) -> void:
	var ts := Vector2(tex.get_size())
	if ts.x < 1.0:
		return
	var s := width / ts.x
	draw_set_transform(center, 0.0, Vector2(s, s))
	draw_texture(tex, -ts * 0.5, Color(0.62, 0.75, 1.0, alpha))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
