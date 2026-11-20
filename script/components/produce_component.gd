class_name ProduceComponent
extends EmitComponent

## 定时产出（向日葵 / 双子向日葵 / 金币花共用）。
##
## 职责只有两个（节奏与出口循环在 `EmitComponent`）：
##   1. 到点了就请状态机进 produce 状态（**只负责"该演出了"**）；
##   2. 一次出手生成一颗阳光 —— `_emit_one()`。
##
## 这里不认识 SunDrop，也不碰钱包和 HUD；阳光怎么飞、怎么过期是阳光系统的事。
##
## **什么时候真正出阳光，由动画的 method 轨道决定**（和开火完全同构）：
##
##   path = NodePath("Produce")  method = &"emit"  args = []   → 遍历所有口
##   path = NodePath("Produce")  method = &"emit"  args = [1]  → 只出第 1 个口
##
## 于是"第几帧出、出哪个头"是动画数据，改手感＝改关键帧。
## 计时器→状态机只负责"这一轮要不要播 special"。
##
## **产出口是数组**（对齐参考项目 PvZ_HE 的 `marker: Array[Marker2D]`）：
##   一个口 = 一次产出。双子向日葵摆两个口就是"两个头各吐一颗"，
##   而不是"一颗更值钱的阳光"。`emit()` 不带参数时遍历所有口。

## 单次产出的阳光价值（大阳光 50 / 小阳光 25）。**每个口各产这么多**。
## **由数据表灌入**（plants_all 的 produce_amount）；0 = 未配置。
@export var amount: int = 0
## 弹出弧顶高度 / 落点散布 / 飞行时长：全局手感，来自 `tuning_all.gd`。
var pop_height: float = 0.0
var scatter: float = 0.0
var pop_duration: float = 0.0

var _warned_no_state: bool = false


func _init() -> void:
	component_id = &"produce"
	_point_prefix = &"ProduceMarker"
	# 首次产出等待**由数据表给**（plant_data.produce_start_delay，对齐原版
	# ProduceCountdownStart 5 + rand*5）；不再按 interval 比例硬等满一个周期。
	first_delay_ratio = 0.0
	var t := GameData.get_tuning()
	if t != null:
		pop_height = t.sun_pop_height
		scatter = t.sun_scatter
		pop_duration = t.sun_pop_duration


func tick(delta: float) -> void:
	super.tick(delta)
	if not is_ready():
		return
	# 有 produce 状态就交给状态机：进状态时 begin_cycle 重置冷却，
	# 然后播 special，动画的 method 轨道在发光帧调 emit(口位)。
	if host.chart != null and host.chart.has_state(&"produce"):
		host.chart.change(&"produce")
		return
	# 没有 produce 状态：本帧直接出手，并明确告警一次 —— 不要静默不产出。
	if not _warned_no_state:
		_warned_no_state = true
		push_warning("ProduceComponent: %s 的 StateChart 没有 produce 状态，改为立即产出" % host.name)
	begin_cycle()
	emit_at()


## 动画 method 轨道调用的入口（保持方法名不变，轨道不用改）。
## 不带参数 = 遍历所有口；带下标 = 只出那一个口。
func emit(point_index: int = -1) -> void:
	emit_at(point_index)


## 兼容旧调用（debug_overlay 用它画"产出口"）。等价于第 0 个口。
func output_position() -> Vector2:
	return point_position(0)


func _emit_one(from: Vector2) -> void:
	var land_x: float = from.x + randf_range(-scatter, scatter)
	# 别让阳光落到草坪外（尤其是贴左边界种的向日葵开大招时）：夹在草坪内，
	# 留 15% 格宽给阳光贴图，避免"看得见但点不到"。
	var margin: float = host.ctx.grid.cell_size.x * 0.15
	land_x = clampf(land_x, host.ctx.grid.lawn_left() + margin,
		host.ctx.grid.lawn_right() - margin)
	var ground_y: float = host.ctx.grid.ground_y_at(Vector2(land_x, host.global_position.y))
	host.ctx.spawn_sun(SunSpawn.popping(from, Vector2(land_x, ground_y), amount, pop_height, pop_duration))
	host.ctx.log_event("%s 产出 %d 阳光" % [host.data.display_name, amount])
