class_name ProjectileBase
extends EntityBase

## 投射物。
##
## 这里刻意**没有**用组件：一个会飞的点不需要状态机也不需要血条。
## 架构不是“万物皆组件”，而是“组件用于可组合的能力”；
## 简单的东西保持简单，才不会把框架本身变成负担。
##
## 它是唯一走对象池的实体（高频生成/销毁），用来演示 ObjectPool 的用法。

var data: ProjectileData = null
## 本发的实际伤害（由开火方覆盖，允许同一类型投射物打出不同伤害）。
var damage: float = 0.0
var direction: float = 1.0
var source_faction: int = 0

var _spent: bool = false
## 穿透弹命中后的短暂“不再判定”窗口，避免同一帧反复命中同一目标。
var _pierce_lock: float = 0.0


func _on_spawn() -> void:
	kind_tag = GameEnums.KIND_PROJECTILE
	queue_redraw()


## 由 ObjectPool 在取出时调用。
func on_pool_get() -> void:
	is_removed = false
	alive = true
	_spent = false
	_pierce_lock = 0.0
	visible = true
	modulate.a = 1.0


## 由 ObjectPool 在回收时调用。
func on_pool_release() -> void:
	_spent = true


func _on_tick(delta: float) -> void:
	if _spent or data == null:
		return

	global_position.x += direction * data.speed * delta

	if _pierce_lock > 0.0:
		_pierce_lock -= delta
		return

	var victim := ctx.projectile_hit_test(self)
	if victim != null:
		ctx.deal_damage(victim, HitInfo.make(damage, data.kind, null))
		if data.pierce:
			_pierce_lock = 0.12
		else:
			_spent = true
			ctx.request_remove(self)
		return

	# 飞出草坪就回收，避免无穷积累。
	if global_position.x > ctx.grid.lawn_right() + 60.0 or global_position.x < ctx.grid.lawn_left() - 60.0:
		_spent = true
		ctx.request_remove(self)


func _draw() -> void:
	if data == null:
		return
	draw_circle(Vector2.ZERO, data.radius, data.color)
	draw_circle(Vector2(-data.radius * 0.25, -data.radius * 0.25), data.radius * 0.35, Color(1, 1, 1, 0.55))
