class_name ThrowComponent
extends EmitComponent

## 投掷一个**活物**（僵尸），不是投射物。
##
## 与两个兄弟的关系：
##   `FireComponent`    → `_emit_one` 生成 ProjectileDefinition（子弹）
##   `ProduceComponent` → `_emit_one` 生成阳光
##   **本组件**          → `_emit_one` 生成 ZombieDefinition（被扔出去的小僵尸）
##
## 节奏 / 出口点 / 冷却全部继承 `EmitComponent`；本组件只回答"生成什么、落在哪"。
## **什么时候扔不归这里**：状态机切到 fire / cannon_fire，动画 method 轨道在脱手帧调
## `emit_at()`。巨人当前就是 `fire` 抬手 + `cannon_fire` 后半的串联。
##
## 扔谁、扔到哪都来自数据表（`ZombieDefinition.throw_zombie_id` /
## `throw_target_column`），由工厂在 spawn 前灌进来 —— 组件里不写第二份。

## 一次投出真正生成了运载器后发出（巨人用它收起背上的小鬼）。
signal thrown(at: Vector2)

## 被扔出去的僵尸 id（对应 zombies_all 的 id）。空 = 不会投掷。
@export var zombie_id: StringName = &""

## 落点列（1 起）。参考原版固定扔到第 3 列；0 = 未配置，用兜底值。
@export var target_column: int = 3

## 飞行时长（逻辑秒）与抛物线高度（格）。由数据表灌入。
## 参考原版 ThrownImpProjectile：0.5 秒落地，先飞再在落点生成僵尸。
@export var flight_time: float = 0.5
@export var arc_height_cells: float = 1.0


func _init() -> void:
	component_id = &"throw"


## 一次出手：生成一个抛物线运载器，落地后才在落点生成小僵尸。
## 参考原版 `ThrownImpProjectile`：飞行途中不是实体、不参与碰撞，落地才 addEntity。
func _emit_one(at: Vector2) -> void:
	if zombie_id == &"" or host == null or host.ctx == null:
		return
	if not GameData.has_zombie(zombie_id):
		push_warning("ThrowComponent: 数据表里的 throw_zombie_id=%s 不存在" % zombie_id)
		return

	var grid: BattleGrid = host.ctx.grid
	# 参考原版：落点是固定列（默认第 3 列），不是按距离算。
	var land_col: int = clampi(target_column if target_column > 0 else 3, 1, grid.columns)
	var land_x: float = grid.cell_center(Vector2i(land_col, host.line)).x

	var flight := ThrownZombie.new()
	flight.name = "Thrown_%s" % zombie_id
	host.ctx.entity_root.add_child(flight)
	flight.setup(host.ctx, zombie_id, host.line, at,
		Vector2(land_x, grid.line_stand_y(host.line)),
		maxf(0.05, flight_time), grid.cells_to_py(maxf(0.0, arc_height_cells)))
	thrown.emit(at)
