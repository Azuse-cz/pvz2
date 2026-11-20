class_name SunRainModule
extends LevelModule

## 天降阳光：关卡启用 `sun_rain` 模块后，整局按间隔从画面上方掉阳光。
##
## 本模块只决定「什么时候、在哪」生成，不碰阳光的实现：
## 阳光怎么演、活多久由 `SunField` / `SunDrop` 负责，价值由 `tuning_all.sun_value` 决定。
##
## 手感值默认来自 `tuning_all.gd`（interval / margin / fall_speed / spawn_y）；
## 关卡可以在 `modules` 条目里覆盖同名参数（modules_all 里声明过这些键）。
## tick 由 `LevelModuleRunner` 跟随战斗时钟驱动，模块自己不开计时器。

## 生成间隔（逻辑秒）→ `sun_rain_interval`。
var interval: float = 0.0
## 草坪左右内边距（落点 x 的随机范围）→ `sun_rain_margin`。
var margin: float = 0.0
## 下落速度（像素/逻辑秒）→ `sun_rain_fall_speed`。
var fall_speed: float = 0.0
## 出生高度（画面上方之外）→ `sun_rain_spawn_y`。
var spawn_y: float = 0.0

var _timer: float = 0.0


func _init() -> void:
	_apply_tuning()


## 数值默认只有一个来源：全局调参表。关卡覆盖在 `_on_setup` 里做。
func _apply_tuning() -> void:
	var t := GameData.get_tuning()
	if t == null:
		push_error("SunRainModule: 读不到全局调参表，天降阳光参数全部为 0")
		return
	interval = t.sun_rain_interval
	margin = t.sun_rain_margin
	fall_speed = t.sun_rain_fall_speed
	spawn_y = t.sun_rain_spawn_y


func _on_setup() -> void:
	# params 里这些键的默认值是 null = "沿用调参表"，只覆盖关卡真正写了的项。
	interval = param_float(&"interval", interval)
	margin = param_float(&"margin", margin)
	fall_speed = param_float(&"fall_speed", fall_speed)
	spawn_y = param_float(&"spawn_y", spawn_y)
	# 战斗侧（调试层 / 指令栏 / 测试）仍通过 ctx.sun_rain 访问本模块。
	ctx.sun_rain = self


func _on_tick(delta: float) -> void:
	if ctx == null or ctx.is_over():
		return
	_timer += delta
	if _timer < interval:
		return
	_timer -= interval
	_spawn()


func _on_reset() -> void:
	_timer = 0.0


## 距离下一颗还有多少秒（调试渲染用）。
func time_to_next() -> float:
	return maxf(interval - _timer, 0.0)


## 落点的 x 范围（调试渲染与生成共用，避免两套公式）。
func spawn_x_range() -> Vector2:
	if ctx == null:
		return Vector2.ZERO
	return Vector2(ctx.grid.lawn_left() + margin, ctx.grid.lawn_right() - margin)


func _spawn() -> void:
	var xs := spawn_x_range()
	var x: float = randf_range(xs.x, xs.y)
	# 落点：随机一行附近（行内站位线上下浮动一点）
	var line := randi_range(1, ctx.grid.rows)
	var land_y: float = ctx.grid.line_stand_y(line) + randf_range(-40.0, 30.0)
	var from := Vector2(x, spawn_y)
	# **不传价值**：天降只决定"掉什么、落在哪"，值由阳光自己定（tuning_all.sun_value）。
	ctx.spawn_sun(SunSpawn.falling(from, Vector2(x, land_y), 0, fall_speed))


## 立刻掉 count 颗阳光（调试指令 `spawn sun` 用）：不等 interval，直接生成。
func burst(count: int = 1) -> void:
	if ctx == null or ctx.is_over():
		return
	for i in maxi(count, 1):
		_spawn()
	_timer = 0.0
