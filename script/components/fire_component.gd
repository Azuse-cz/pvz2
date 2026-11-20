class_name FireComponent
extends EmitComponent

## 远程开火：**只提供"现在能不能开"和"从某个口开一炮"两件事**，不管什么时候开。
##
## 什么时候开由状态机决定（idle 里发现能打就切 attack）；
## 真正生成投射物由动画 method 轨道在"出膛"那一帧调 `launch(口位)`。
##
## 多发 / 多行的编排**完全在动画侧**：
##   - attack 动画的 method 轨道里，想发几颗就放几个关键帧
##     （0.1 / 0.3 / 0.5 任意间隔），每个关键帧调一次 `Fire.launch(口位)`；
##   - 轨道直接指向本组件（`path = "Fire"`），不经过宿主的统一事件分发；
##   - 口位下标决定从 emit_points[口位] 出，越界/省略 = 第一个口；
##   - 发射口 Marker2D 摆在哪一行，子弹就算哪一行（按出生位置反推）。
##
## 节奏（间隔 / 冷却 / 首次延迟 / 出口数组）全部来自 `EmitComponent`，
## 本组件只负责：目标判定 + 生成投射物。

@export_group("投射物")
## 投射物类型（对应 catalog 里 projectiles 的 id）。
## **伤害不在这里**：由子弹数据 ProjectileDefinition.damage 决定。
@export var projectile_id: StringName = &"pea"
## 射程（格），0 表示整行。
@export var range_cells: int = 0

## 叶绿素大招专用弹（由数据表 PlantDefinition.plantfood_projectile_id 注入）。
## 空 = 沿用 projectile_id。对应原版普通卷心菜 40 → 大招 cabbage_pf 300。
var plantfood_projectile_id: StringName = &""

@export_group("发射方式（怎么飞）")

## 这一发怎么飞。**属于攻击方，不属于子弹**（子弹数据里没有轨迹字段）。
## 数值由 `PlantDefinition` 灌进来（对照 pvz2逆向结论 09：抛物线参数在植物属性表上）。
@export var motion: ProjectileDefinition.Motion = ProjectileDefinition.Motion.STRAIGHT
## ARC 专用参数（**由数据表灌入**，0 = 未配置）。不要在组件或预制体里写默认值 ——
## 玩法数值只写 `plants_all.gd` 的 ROWS（AGENTS §5）。
@export var arc_range_cells: float = 0.0
@export var arc_height: float = 0.0
@export var arc_time: float = 0.0
@export var same_lane_only: bool = true
## ARC 专用：发射时锁定本行最靠前的僵尸作为追踪目标
## （飞行中终点每帧向它修正，见 ProjectileBase.track_target）。
## 关掉就固定向前 arc_range_cells 空抛。
@export var predict_landing: bool = false


func _init() -> void:
	component_id = &"fire"
	_point_prefix = &"FireMarker"
	# 入场后先等半个间隔再首发，避免同帧齐射（原 FireComponent 的默认值）
	first_delay_ratio = 0.5


## 射程内有没有可打的目标。由状态机在 idle 里问。
func has_target() -> bool:
	return host.ctx.has_target_in_row(host, range_cells)


## 冷却是否走完。**只回答节奏，不回答有没有目标** —— 两件事分开问，
## 调用方写 `can_fire() and has_target()`。
func can_fire() -> bool:
	return is_ready()


## 动画帧调用：从指定口发一颗。不动冷却（冷却在 state_enter 的 begin_cycle）。
func launch(marker_index: int = -1) -> void:
	emit_at(marker_index)


func _emit_one(at: Vector2) -> void:
	# 关键：**每次出手都把"这一发怎么飞"交给 ctx**，弹丸只带着伤害/贴图/碰撞形状。
	# 同一颗子弹被豌豆射手打就是直线、被卷心菜投手抛就是抛物线。
	# 抛投弹丸的**行号由攻击方写死**（发射者所在行），不能按高处的抛投口 y 去反推。
	# 直线多口武器仍走 -1，让 ctx 按 marker 高度算行。
	var line: int = host.line if motion == ProjectileDefinition.Motion.ARC else -1
	_spawn_one(at, line)
	# 普攻开火音效：对应参考 `Plant.soundRes.playShoot()/playLob()`。
	# 放在 _emit_one（只有普攻走这里），大招 60 连发不会逐颗刷屏。
	var plant := host as PlantBase
	if plant != null and plant.plant_data != null:
		AudioManager.play_cue(plant.plant_data.fire_sfx)


func _spawn_one(at: Vector2, line_override: int, shot_id: StringName = &"",
		speed_scale: float = 1.0) -> void:
	var line: int = line_override
	if line <= 0 and motion == ProjectileDefinition.Motion.ARC:
		line = host.line
	var id: StringName = shot_id if shot_id != &"" else projectile_id
	var spec: ProjectileLaunch = launch_spec(at)
	spec.speed_scale = speed_scale
	host.ctx.spawn_projectile(id, host, line, at, spec)


## 叶绿素直线大招：每次内联输出 `count` 颗（默认 1 颗），每颗独立随机：
##   - 只随纵向：±spread_px（原版 heightOffset = 15 - 30*rand，±15px ≈ ±0.22 格）；
##   - 速度 1±speed_jitter 随机（原版 8±1.5 px/帧 ≈ ±19%）。
## 出生 x 固定（原版就是从同一个发射口出），横向错位由速度差自然拉开。
## 行号仍锁定植物本行；弹体用大招专用 id（没有就沿用普通弹）。
func launch_plantfood(count: int, spread_px: float, speed_jitter: float,
		point_index: int = 0) -> void:
	if host == null or host.ctx == null or count <= 0:
		return
	var at: Vector2 = point_position(point_index)
	var shot_id := _plantfood_projectile_id()
	for i in count:
		var dy: float = randf_range(-spread_px, spread_px) if spread_px > 0.0 else 0.0
		var speed_scale: float = 1.0
		if speed_jitter > 0.0:
			speed_scale = 1.0 + randf_range(-speed_jitter, speed_jitter)
		_spawn_one(at + Vector2(0.0, dy), host.line, shot_id, speed_scale)


## 叶绿素跨行抛投：直接锁定一个目标（可以不是本行），弹道终点每帧追它。
## 对应 Gardendless `lobOneCabbageOnZombie(..., isFood=true)`：大招弹锁定目标。
func launch_plantfood_lob_at(target: ZombieBase, point_index: int = 0) -> void:
	if host == null or host.ctx == null or target == null or not is_instance_valid(target):
		return
	var at: Vector2 = point_position(point_index)
	var spec: ProjectileLaunch = ProjectileLaunch.lob(
		arc_range_cells, arc_height, arc_time, same_lane_only)
	spec.track_target = target
	spec.lock_target = true   # 大招弹只认分给它的那只（目标死亡后由命中查询自动解除）
	host.ctx.spawn_projectile(_plantfood_projectile_id(), host, target.line, at, spec)


## 大招空抛兜底：没有任何可打目标时，仍往前扔一颗（不追踪）。
func launch_plantfood_forward(point_index: int = 0) -> void:
	if host == null or host.ctx == null:
		return
	var at: Vector2 = point_position(point_index)
	var spec: ProjectileLaunch = ProjectileLaunch.lob(
		arc_range_cells, arc_height, arc_time, same_lane_only)
	host.ctx.spawn_projectile(_plantfood_projectile_id(), host, host.line, at, spec)


func _plantfood_projectile_id() -> StringName:
	return plantfood_projectile_id if plantfood_projectile_id != &"" else projectile_id


## 把组件上的攻击方式打包成运行时参数（发射时一次算定，飞行途中不改）。
## `at` 是这一发的出膛位置（仅作选目标时的起点参考）。
func launch_spec(at: Vector2 = Vector2.ZERO) -> ProjectileLaunch:
	var spec: ProjectileLaunch
	if motion == ProjectileDefinition.Motion.ARC:
		# 抛投 = 锁定目标追踪（参考 PVZ-Godot dream）：发射时锁本行最靠前的
		# 僵尸，飞行中终点每帧向它修正（带上限），落地命中交给引擎物理。
		# arc_range_cells 只在没目标时当空抛射程用。
		var target: CharacterBase = null
		if predict_landing:
			target = _find_lead_target(at)
		spec = ProjectileLaunch.lob(arc_range_cells, arc_height, arc_time, same_lane_only)
		spec.track_target = target
	else:
		spec = ProjectileLaunch.straight()
		spec.same_lane_only = same_lane_only
	return spec


## 本行最靠前、可被打的目标（投手锁定用）。没有返回 null。
func _find_lead_target(at: Vector2) -> ZombieBase:
	var ctx := host.ctx
	if ctx == null or ctx.grid == null:
		return null
	var start_x: float = at.x if at != Vector2.ZERO else host.global_position.x
	var target: ZombieBase = null
	for e in ctx.registry.on_line(host.line):
		var z := e as ZombieBase
		if z == null or not is_instance_valid(z) or not z.is_targetable():
			continue
		if z.global_position.x <= start_x:
			continue
		if target == null or z.global_position.x < target.global_position.x:
			target = z
	return target
