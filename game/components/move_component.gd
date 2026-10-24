class_name MoveComponent
extends ComponentBase

## 直线移动（僵尸 / 载具 / 弹跳类都可用）。
##
## 参考项目的 GroundMoveComponent 是“按动画位移反推进位置”：
## 每帧比较 {@code groundNode.position} 的差值来推主角色的 global_position。
## 好处是自动和动画同步；坏处是：动画暂停/切剪辑时位移会跳变，
## 而且没有动画就没有移动，逻辑与美术强耦合。
##
## 这里改成“速度驱动”，速度是逻辑量（像素/逻辑秒），
## 动画只是表现；将来要做“被减速”“被击退”，直接改 speed 即可。

## 移动速度（像素/逻辑秒）。在预制体里调。
@export var speed: float = 26.0
## 方向：-1 向左，1 向右。
@export var direction: float = -1.0
## 是否在越过草坪左边界时通知 ctx（僵尸用）。
@export var report_home: bool = true

## 是否在移动。
var moving: bool = false

var _home_reported: bool = false


func _init() -> void:
	component_id = &"move"


func tick(delta: float) -> void:
	if not moving:
		return

	var eff := speed
	var buffs := host.get_component(&"buff") as BuffComponent
	if buffs != null:
		eff *= buffs.move_multiplier()

	host.global_position.x += direction * eff * delta

	# 同步格位（只动 x，行不变）。
	var cell := host.ctx.grid.cell_at(host.global_position)
	if cell.x != host.grid_pos.x:
		host.set_grid_pos(Vector2i(cell.x, host.grid_pos.y))

	if report_home and not _home_reported and host.global_position.x <= host.ctx.grid.lawn_left() + 8.0:
		_home_reported = true
		host.ctx.on_zombie_reached_home(host)


func start() -> void:
	moving = true
	_home_reported = false


func stop() -> void:
	moving = false
