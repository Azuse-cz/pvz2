class_name SandstormEvent
extends LevelEvent

## 沙尘暴事件：全屏沙色遮罩 + 横向风沙粒子，期间把僵尸从右侧“吹”进草坪。
##
## **不绑定埃及 / 背景** —— 任何关卡在 events 里调用 `sandstorm` 就生效；
## 默认参数在 `script/data/events/events_all.gd`，关卡条目可逐项覆盖。
##
## 结构（`scenes/events/sandstorm.tscn`）：
##   Tint  ColorRect      全屏沙色，alpha 由本脚本按 elapsed 淡入 / 淡出
##   Dust  CPUParticles2D 细沙：数量多、速度快
##   Gust  CPUParticles2D 风团：数量少、尺寸大、速度慢
##
## 事件根节点固定在原点；粒子 / 遮罩在运行时按 `ctx.grid` 与当前相机摆位，
## 所以换地图（格子大小 / 取景不同）不需要改事件场景。

@onready var tint: ColorRect = $Tint
@onready var dust: CPUParticles2D = $Dust
@onready var gust: CPUParticles2D = $Gust

var _fade_in: float = 0.0
var _fade_out: float = 0.0
var _overlay_alpha: float = 0.0
var _zombie_id: StringName = &""
var _zombie_left: int = 0
var _spawn_interval: float = 0.0
var _next_spawn: float = 0.0
var _column_min: int = 1
var _column_max: int = 1


func _on_start() -> void:
	_fade_in = maxf(0.0, param_float(&"fade_in"))
	_fade_out = maxf(0.0, param_float(&"fade_out"))
	_overlay_alpha = clampf(param_float(&"overlay_alpha"), 0.0, 1.0)
	_zombie_id = param_stringname(&"zombie_id")
	_zombie_left = maxi(0, param_int(&"zombie_count"))
	_spawn_interval = maxf(0.01, param_float(&"spawn_interval"))
	_next_spawn = _fade_in

	if ctx != null and ctx.grid != null:
		_column_min = clampi(param_int(&"spawn_column_min", 1), 1, ctx.grid.columns)
		_column_max = clampi(param_int(&"spawn_column_max", ctx.grid.columns),
			1, ctx.grid.columns)
		if _column_min > _column_max:
			var swap: int = _column_min
			_column_min = _column_max
			_column_max = swap

	_layout()
	_set_overlay_alpha(0.0)
	dust.emitting = true
	gust.emitting = true
	if ctx != null:
		ctx.log_event("沙尘暴来袭")


func _on_tick(_dt: float) -> void:
	_update_overlay()
	_spawn_zombies()


func _on_finish() -> void:
	dust.emitting = false
	gust.emitting = false
	_set_overlay_alpha(0.0)
	if ctx != null:
		ctx.log_event("沙尘暴散去")


# ------------------------------------------------------------------
# 表现
# ------------------------------------------------------------------

## 粒子层按草坪大小铺开；遮罩按当前相机可见范围铺满（世界坐标，不挡 HUD）。
func _layout() -> void:
	if ctx == null or ctx.grid == null:
		return
	var grid: BattleGrid = ctx.grid
	var lawn_size := Vector2(grid.columns, grid.rows) * grid.cell_size
	var center: Vector2 = grid.origin + lawn_size * 0.5
	dust.position = center
	gust.position = center

	# 多铺半格余量，风沙从草坪边缘外吹进来。
	var half: Vector2 = lawn_size * 0.5 + grid.cell_size * 0.5
	dust.emission_rect_extents = half
	gust.emission_rect_extents = half

	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return
	var view: Vector2 = get_viewport_rect().size / cam.zoom
	tint.size = view
	tint.position = cam.get_screen_center_position() - view * 0.5


func _update_overlay() -> void:
	var alpha: float = _overlay_alpha
	if _fade_in > 0.0 and elapsed < _fade_in:
		alpha *= elapsed / _fade_in
	elif duration > 0.0 and _fade_out > 0.0 and elapsed > duration - _fade_out:
		alpha *= clampf((duration - elapsed) / _fade_out, 0.0, 1.0)
	_set_overlay_alpha(alpha)


func _set_overlay_alpha(alpha: float) -> void:
	var color: Color = tint.color
	color.a = alpha
	tint.color = color


# ------------------------------------------------------------------
# 玩法：风沙送僵尸
# ------------------------------------------------------------------

func _spawn_zombies() -> void:
	if _zombie_left <= 0 or _zombie_id == &"" or ctx == null or ctx.grid == null:
		return
	var stop_at: float = duration if duration > 0.0 else INF
	while _zombie_left > 0 and elapsed >= _next_spawn and elapsed < stop_at:
		_spawn_one()
		_zombie_left -= 1
		_next_spawn += _spawn_interval


func _spawn_one() -> void:
	var line: int = ctx.rng.randi_range(1, ctx.grid.rows)
	var column: int = ctx.rng.randi_range(_column_min, _column_max)
	var x: float = ctx.grid.cell_center(Vector2i(column, line)).x
	ctx.spawn_zombie(_zombie_id, line, x)
