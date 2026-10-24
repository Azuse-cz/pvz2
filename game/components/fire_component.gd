class_name FireComponent
extends ComponentBase

## 远程开火：**只提供"能不能开"和"开一炮"两个动作**，不管什么时候开。
##
## 什么时候开由状态机决定（idle 里发现能打就切 attack），
## 真正生成投射物由动画事件触发（attack 动作播到出膛那一帧）。
## 这样"视觉上吐出来的那一刻"和"逻辑上多了一颗豌豆"是同一时刻 ——
## 参考项目的 27 个角色脚本就是这么做的（AnimeEvent 里 match "fire"）。
##
## 参数在预制体里调（选中 Fire 节点改 interval / damage / projectile_id）。

## 开火间隔（逻辑秒）。
@export var interval: float = 1.4
## 单发伤害（写进投射物）。
@export var damage: float = 20.0
## 投射物类型（对应 data/projectiles 下的 id）。
@export var projectile_id: StringName = &"pea"
## 射程（格），0 表示整行。
@export var range_cells: int = 0
## 入场后首次开火的额外延迟比例（0.5 = 等半个间隔），避免同帧齐射。
@export var first_delay_ratio: float = 0.5

var cooldown: float = 0.0


func _init() -> void:
	component_id = &"fire"


func _on_bind() -> void:
	cooldown = interval * first_delay_ratio


func tick(delta: float) -> void:
	if cooldown > 0.0:
		cooldown -= delta


func can_fire() -> bool:
	return cooldown <= 0.0


## 射程内有没有可打的目标。
func has_target() -> bool:
	return host.ctx.has_target_in_row(host, range_cells)


## 发一颗。由动画事件调用（不是定时器）。返回投射物，方便调用方做表现。
func launch() -> ProjectileBase:
	cooldown = interval
	return host.ctx.spawn_projectile(projectile_id, host, damage)
