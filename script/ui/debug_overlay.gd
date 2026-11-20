class_name DebugOverlay
extends Node2D

## 渲染调试层：把"看不见的判定"和"对齐用的参考线"画出来，平时全关。
##
## 指令栏 `debug` 切档（HUD 会提示当前档）：
##   OFF    关闭
##   GRID   格子 / 每行地面线 / 草坪外框 / 失败区（由 BattleLawn 自己画）
##   BOXES  碰撞盒：HurtBox（红）/ HitBox（蓝）
##   SUN    阳光系统：收集半径、过期进度、天降落点带、产出口
##   SPAWN  生成点/待命位：小推车待命位（青）/ 僵尸生成点（橙）
##   PLANT  植物落格点：每格种植锚点（绿十字）+ 列/行号（校草坪贴图用）
##   ALL    以上全开
##
## 分组的意义：调命中和调坐标是两件事，混在一起看不出谁是谁。
## 格子/地面/失败区属于"坐标参考"，开关状态写在 Lawn.show_debug 上，
## 本节点只负责切换；这样 Lawn 仍然是"画格子"的唯一地方。

enum Mode { OFF, GRID, BOXES, SUN, SPAWN, PLANT, ALL }

const MODE_NAMES: Array[String] = ["关闭", "格子/地面/失败区", "碰撞盒", "阳光区域", "生成点/待命位", "植物落格点", "全部"]
const FONT_SIZE: int = 12

var ctx: BattleContext = null
var lawn: BattleLawn = null
## 布局点（舞台数据第一行基准点按行距递推而来），由 battle 侧喂入：
## 小推车待命位（每行一辆的落点）/ 僵尸生成点（实际生效的生成坐标）。
var mower_points: PackedVector2Array = PackedVector2Array()
var spawn_points: PackedVector2Array = PackedVector2Array()

var mode: Mode = Mode.OFF:
	set(v):
		mode = v
		visible = v != Mode.OFF
		_apply_lawn()
		queue_redraw()


func setup(p_ctx: BattleContext, p_lawn: BattleLawn = null) -> void:
	ctx = p_ctx
	lawn = p_lawn
	_apply_lawn()
	visible = mode != Mode.OFF


## 喂入布局点（小推车待命位 / 僵尸生成点，世界坐标，按行序）。
func set_layout_points(p_mower: PackedVector2Array, p_spawn: PackedVector2Array) -> void:
	mower_points = p_mower
	spawn_points = p_spawn
	queue_redraw()


## 切到下一个模式，返回模式名（给 HUD 提示用）。
func cycle() -> String:
	var next: int = (int(mode) + 1) % (int(Mode.ALL) + 1)
	mode = next
	queue_redraw()
	return MODE_NAMES[next]


func shows_grid() -> bool:
	return mode == Mode.GRID or mode == Mode.ALL


func shows_boxes() -> bool:
	return mode == Mode.BOXES or mode == Mode.ALL


func shows_sun() -> bool:
	return mode == Mode.SUN or mode == Mode.ALL


func shows_spawn() -> bool:
	return mode == Mode.SPAWN or mode == Mode.ALL


func shows_plant() -> bool:
	return mode == Mode.PLANT or mode == Mode.ALL


func _apply_lawn() -> void:
	if lawn != null:
		lawn.show_debug = shows_grid()


func _process(_d: float) -> void:
	if mode != Mode.OFF:
		queue_redraw()


func _draw() -> void:
	if ctx == null or mode == Mode.OFF:
		return
	if shows_boxes():
		_draw_boxes()
	if shows_sun():
		_draw_sun_areas()
	if shows_spawn():
		_draw_spawn_points()
	if shows_plant():
		_draw_plant_points()


# ------------------------------------------------------------------
# 植物落格点
# ------------------------------------------------------------------

## 每格的种植锚点（`grid.cell_plant_point`，植物脚底落在哪就是哪）+ 列/行号。
## 用途：草坪是画在贴图里的（单图格式）时，对着看格子锚点是否压在本图草坪上。
func _draw_plant_points() -> void:
	if ctx == null or ctx.grid == null:
		return
	var grid := ctx.grid
	var color := Color(0.45, 1.0, 0.45, 0.9)
	for line in range(1, grid.rows + 1):
		for col in range(1, grid.columns + 1):
			var p := to_local(grid.cell_plant_point(Vector2i(col, line)))
			draw_line(p + Vector2(-6, 0), p + Vector2(6, 0), color, 1.5)
			draw_line(p + Vector2(0, -6), p + Vector2(0, 6), color, 1.5)
			draw_circle(p, 2.0, color)
			if line == 1:
				draw_string(ThemeDB.fallback_font, p + Vector2(-4, 14), str(col),
					HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, Color(color, 0.8))
			if col == 1:
				draw_string(ThemeDB.fallback_font, p + Vector2(-18, 4), str(line),
					HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, Color(color, 0.8))


# ------------------------------------------------------------------
# 生成点 / 待命位
# ------------------------------------------------------------------

## 小推车待命位（青）与僵尸生成点（橙）：方块 + 行号标注。
## 用途：对齐舞台数据基准点与美术贴图 —— 点该落在哪行一目了然。
func _draw_spawn_points() -> void:
	var mower_color := Color(0.3, 0.9, 1.0, 0.9)
	var spawn_color := Color(1.0, 0.55, 0.2, 0.9)
	for i in mower_points.size():
		_draw_point_marker(mower_points[i], mower_color, "车 %d" % (i + 1))
	for i in spawn_points.size():
		_draw_point_marker(spawn_points[i], spawn_color, "刷 %d" % (i + 1))


func _draw_point_marker(world_pos: Vector2, color: Color, label: String) -> void:
	var p := to_local(world_pos)
	var s := 8.0
	var pts := PackedVector2Array([
		p + Vector2(-s, -s), p + Vector2(s, -s),
		p + Vector2(s, s), p + Vector2(-s, s)])
	draw_polyline(pts + PackedVector2Array([pts[0]]), color, 1.5)
	draw_circle(p, 2.5, color)
	draw_string(ThemeDB.fallback_font, p + Vector2(10, -10), label,
		HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, color)


# ------------------------------------------------------------------
# 碰撞盒
# ------------------------------------------------------------------

func _draw_boxes() -> void:
	for e in ctx.registry.all():
		if e == null or not is_instance_valid(e):
			continue
		var hb: Area2D = e.get_node_or_null("HurtBox") as Area2D
		var kb: Area2D = e.get_node_or_null("HitBox") as Area2D
		if hb != null:
			_draw_box(hb, Color(1.0, 0.35, 0.35, 0.9))
		if kb != null:
			_draw_box(kb, Color(0.35, 0.55, 1.0, 0.9))


# ------------------------------------------------------------------
# 阳光系统
# ------------------------------------------------------------------

func _draw_sun_areas() -> void:
	_draw_sun_rain_band()
	if ctx.sun_field != null:
		for s in ctx.sun_field.debug_entries():
			_draw_one_sun(s)
	_draw_produce_outlets()


## 天降阳光的落点带：x 范围 × 出生高度到草坪底。
func _draw_sun_rain_band() -> void:
	var rain: SunRainModule = ctx.sun_rain
	if rain == null:
		return
	var xs: Vector2 = rain.spawn_x_range()
	if xs.y <= xs.x:
		return
	var bottom: float = ctx.grid.line_stand_y(ctx.grid.rows) + 30.0
	var band := Rect2(to_local(Vector2(xs.x, rain.spawn_y)),
		Vector2(xs.y - xs.x, bottom - rain.spawn_y))
	draw_rect(band, Color(1.0, 0.75, 0.2, 0.10), true)
	draw_rect(band, Color(1.0, 0.75, 0.2, 0.55), false, 1.5)
	# 价值归阳光自己（tuning_all.sun_value）；天降模块不持有价值字段。
	var sun_value: int = 0
	var tuning: TuningDefinition = GameData.get_tuning()
	if tuning != null:
		sun_value = tuning.sun_value
	draw_string(ThemeDB.fallback_font, band.position + Vector2(6, 16),
		"天降阳光 · 下颗 %.1fs · 价值 %d" % [rain.time_to_next(), sun_value],
		HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, Color(1.0, 0.85, 0.35, 0.95))


## 单颗阳光：收集半径 + 待收集进度环 + 价值与阶段（数据来自 SunField 快照）。
func _draw_one_sun(info: Dictionary) -> void:
	var center: Vector2 = to_local(info["position"])
	var radius: float = info["radius"]
	var phase: StringName = info["phase"]

	var color := Color(1.0, 0.9, 0.2, 0.85)          # 待收集
	if phase == &"flying":
		color = Color(0.4, 0.85, 1.0, 0.9)
	elif phase == &"fading":
		color = Color(1.0, 0.35, 0.3, 0.9)
	elif phase == &"falling" or phase == &"popping":
		color = Color(1.0, 0.65, 0.25, 0.85)

	draw_arc(center, radius, 0.0, TAU, 32, Color(color, 0.55), 1.5)
	draw_circle(center, 3.0, color)

	# 待收集进度：从 12 点方向顺时针画出"还能待多久"
	if phase == &"landed" or phase == &"fading":
		var left: float = float(info["remain"])
		draw_arc(center, radius + 5.0, -PI * 0.5, -PI * 0.5 + TAU * left, 32, color, 3.0)

	draw_string(ThemeDB.fallback_font, center + Vector2(-radius, -radius - 6.0),
		"%d · %s" % [int(info["value"]), phase],
		HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, color)


## 产出口：每株带 Produce 的植物画一个点 + 标注。
func _draw_produce_outlets() -> void:
	var color := Color(0.55, 1.0, 0.55, 0.75)
	for e in ctx.registry.of_kind(GameEnums.KIND_PLANT):
		if e == null or not is_instance_valid(e) or not e.has_component(&"produce"):
			continue
		var produce := e.get_component(&"produce") as ProduceComponent
		if produce == null:
			continue
		var p: Vector2 = to_local(produce.output_position())
		draw_circle(p, 4.0, color)
		draw_arc(p, 14.0, 0.0, TAU, 20, Color(color, 0.5), 1.0)
		draw_string(ThemeDB.fallback_font, p + Vector2(8, -8),
			"产出 %d" % produce.amount,
			HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, color)


# ------------------------------------------------------------------
# 形状
# ------------------------------------------------------------------

func _draw_box(area: Area2D, color: Color) -> void:
	var cs := area.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if cs == null or cs.shape == null:
		return
	var t := cs.global_transform
	var shape := cs.shape
	if shape is RectangleShape2D:
		var sz: Vector2 = (shape as RectangleShape2D).size
		var pts := PackedVector2Array([
			t * Vector2(-sz.x / 2, -sz.y / 2), t * Vector2(sz.x / 2, -sz.y / 2),
			t * Vector2(sz.x / 2, sz.y / 2), t * Vector2(-sz.x / 2, sz.y / 2)])
		draw_polyline(pts + PackedVector2Array([pts[0]]), color, 1.5)
	elif shape is CapsuleShape2D:
		var cap := shape as CapsuleShape2D
		var r: float = cap.radius
		var h: float = cap.height * 0.5 - r
		var c := t.origin
		draw_arc(c + t.y * h, r, 0, PI, 16, color, 1.5)
		draw_arc(c - t.y * h, r, PI, TAU, 16, color, 1.5)
		draw_line(c + t.x * r + t.y * h, c + t.x * r - t.y * h, color, 1.5)
		draw_line(c - t.x * r + t.y * h, c - t.x * r - t.y * h, color, 1.5)
	elif shape is SegmentShape2D:
		var seg := shape as SegmentShape2D
		draw_line(t * seg.a, t * seg.b, color, 2.0)
	elif shape is CircleShape2D:
		draw_circle(t.origin, (shape as CircleShape2D).radius, Color(color, 0.25))
		draw_arc(t.origin, (shape as CircleShape2D).radius, 0, TAU, 24, color, 1.5)
