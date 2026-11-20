class_name ThrownZombie
extends Node2D

## 被巨人扔出去的"小鬼运载器"：只负责**抛物线飞行**，落地后才生成真正的僵尸。
##
## 参考原版 `ZombieGargantuar.ThrownImpProjectile`：
##   - 飞行途中不是实体、不参与碰撞、不可被攻击；
##   - 落地（到达目标 y）才 `addEntity(new ZombieImp(...))`。
##
## 这里用 `_process` 读战斗时钟（暂停/倍速），和 PlantFoodWander 同一套做法；
## 落点由 `ThrowComponent` 按数据表的距离算好，运载器不碰玩法数值。

var ctx: BattleContext = null
var zombie_id: StringName = &""
var line: int = 1
var start: Vector2 = Vector2.ZERO
var end: Vector2 = Vector2.ZERO
var duration: float = 0.5
var arc_height: float = 0.0

var _elapsed: float = 0.0
var _landed: bool = false


func setup(p_ctx: BattleContext, p_zombie_id: StringName, p_line: int,
		p_start: Vector2, p_end: Vector2, p_duration: float, p_arc_height: float) -> void:
	ctx = p_ctx
	zombie_id = p_zombie_id
	line = p_line
	start = p_start
	end = p_end
	duration = maxf(0.01, p_duration)
	arc_height = maxf(0.0, p_arc_height)
	global_position = start


func _process(delta: float) -> void:
	if _landed or ctx == null or ctx.clock == null:
		return
	if ctx.clock.paused:
		return
	_elapsed += delta * maxf(0.1, ctx.clock.speed)
	var k: float = clampf(_elapsed / duration, 0.0, 1.0)
	# 抛物线：水平匀速插值，垂直额外抬高 4·h·k(1-k)（k=0.5 时最高）。
	global_position = start.lerp(end, k) + Vector2(0.0, -arc_height * 4.0 * k * (1.0 - k))
	if k >= 1.0:
		_landed = true
		if ctx.result == GameEnums.MatchResult.ONGOING:
			ctx.spawn_zombie(zombie_id, line, end.x)
		queue_free()
