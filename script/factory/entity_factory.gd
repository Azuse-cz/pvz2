class_name EntityFactory
extends RefCounted

## 实体工厂：**查表 -> 实例化预制体 -> 注入上下文**。
##
## 数据表不再由工厂扫目录建立 —— 唯一来源是 GameData（GameCatalog）。
## 工厂只做三件事：
##   1. 按 id 从 GameData 取 Definition；
##   2. 实例化 Definition.prefab；
##   3. 注入 data / ctx / 格位，挂进场景、登记到注册表。

var ctx: BattleContext = null

## 只为“缺美术/缺逻辑”这类可预期的待接入状态打印一次，避免每波刷屏。
var _warned: Dictionary[String, bool] = {}

## 节奏类数值的随机抖动范围：让同批植物 / 僵尸不完全同步。
## **只作用于"间隔"和"速度"**；血量、伤害、射程这类确定值不加抖动。
const JITTER_MIN := 0.95
const JITTER_MAX := 1.05


## 同一类待接入提示只打一次，避免每波 spawn 刷屏。
func _warn_once(key: String, msg: String) -> void:
	if _warned.has(key):
		return
	_warned[key] = true
	push_warning(msg)


func _jitter() -> float:
	return randf_range(JITTER_MIN, JITTER_MAX)


# ------------------------------------------------------------------
# 把数据表里的数值灌进组件
# ------------------------------------------------------------------
#
# **必须在 add_child 之前调用**：组件的 _on_bind 会用这些值做初始化
# （Health.hp = max_hp、Emit._cooldown = interval × 首延迟比例。
# 放到 add_child 之后就晚了一拍，血量和首次间隔都会用预制体的默认值。

## 植物：血量 / 开火 / 产出 + 速率抖动。
func _apply_plant_data(p: PlantBase, d: PlantDefinition) -> void:
	# 开发期调试覆盖：根节点上勾了 debug_use_editor_values 就整组跳过灌入，
	# 直接用预制体 Inspector 里的镜像值（含速率抖动也一并跳过）。
	# 默认 false —— 数据表仍是唯一权威，见 EntityBase 里的字段说明。
	if p.debug_use_editor_values:
		return
	var health := p.get_node_or_null("Health") as HealthComponent
	if health != null:
		health.max_hp = d.max_hp

	var fire := p.get_node_or_null("Fire") as FireComponent
	if fire != null:
		fire.interval = d.fire_interval
		fire.interval_extra = d.fire_interval_extra
		fire.range_cells = d.fire_range_cells
		fire.projectile_id = d.projectile_id
		fire.plantfood_projectile_id = d.plantfood_projectile_id
		fire.motion = d.motion
		fire.arc_range_cells = d.arc_range_cells
		fire.arc_height = d.arc_height
		fire.arc_time = d.arc_time
		fire.same_lane_only = d.same_lane_only
		fire.predict_landing = d.predict_landing

	# 近战（菜问）：伤害 / 间隔 / 击退都由数据表灌入；判定范围读预制体的 HitBox 形状。
	var punch := p.get_node_or_null("Punch") as PunchComponent
	if punch != null:
		punch.interval = d.punch_interval
		punch.damage = d.punch_damage
		punch.damage_heavy = d.punch_damage_heavy
		punch.knockback_cells = d.punch_knockback_cells

	var produce := p.get_node_or_null("Produce") as ProduceComponent
	if produce != null:
		produce.interval = d.produce_interval
		produce.interval_extra = d.produce_interval_extra
		produce.first_delay = d.produce_start_delay
		produce.first_delay_extra = d.produce_start_delay_extra
		produce.amount = d.produce_amount

	# 视觉大小：数据写的是"相对预制体原生大小的倍率"，由 VisualComponent 落到美术层上
	var pv := p.get_node_or_null("Visual") as VisualComponent
	if pv != null:
		pv.visual_scale = d.visual_scale

	# 每个角色一个随机速率，同时喂给两个旋钮：
	#   演出速率 → 动画（同批植物不会同步点头）
	#   逻辑速率 → 开火 / 产出冷却（不会齐射、不会同时吐阳光）
	# 两个旋钮仍然分开，只是初始值取同一个，让"这个单位整体快/慢一点"是自洽的。
	_apply_rate(p, _jitter())


## 僵尸：血量 / 移动 / 啃食 + 速率抖动。
func _apply_zombie_data(z: ZombieBase, d: ZombieDefinition) -> void:
	# 开发期调试覆盖：勾了开关就保留预制体里的镜像数值（含格→像素已换算好的值）。
	# 默认 false —— 数据表仍是唯一权威。
	if z.debug_use_editor_values:
		return
	var health := z.get_node_or_null("Health") as HealthComponent
	if health != null:
		health.max_hp = d.max_hp

	# 距离类数据在表里是"格"，这里**唯一**换算成像素：
	# 换地图 / 改 cell_size 时数据不用动，改这一处换算就够了。
	var cells_px: float = 0.0
	if ctx != null and ctx.grid != null:
		cells_px = ctx.grid.cells_to_px(1.0)
	else:
		push_error("EntityFactory: 没有 grid，无法把『格』换算成像素（僵尸速度/啃食距离会是 0）")

	var move := z.get_node_or_null("Move") as MoveComponent
	if move != null:
		move.speed = d.move_speed_cells * cells_px

	var atk := z.get_node_or_null("Attack") as AttackComponent
	if atk != null:
		atk.dps = d.attack_dps
		atk.reach = d.attack_reach_cells * cells_px
		atk.smash_damage = d.smash_damage

	# 投掷：扔谁 / 扔多远都来自数据表（没有 Throw 节点的僵尸就跳过）。
	var thr := z.get_node_or_null("Throw") as ThrowComponent
	if thr != null:
		thr.zombie_id = d.throw_zombie_id
		if d.throw_target_column > 0:
			thr.target_column = d.throw_target_column
		thr.flight_time = d.throw_flight_time
		thr.arc_height_cells = d.throw_arc_height_cells

	var zv := z.get_node_or_null("Visual") as VisualComponent
	if zv != null:
		zv.visual_scale = d.visual_scale

	# 僵尸位移是地面驱动（读动画逐帧位移），所以动画和位移必须同源 ——
	# 一起乘这个速率，同一波僵尸自然拉开、不并排，且绝不会滑步。
	_apply_rate(z, _jitter())


## 把一个随机速率同时写进两个旋钮（演出速率 + 逻辑速率）。
## 分开存是因为将来可能要单独调（比如"走快了但射速不变"的 buff），
## 但初始值保持同一个，避免"动画快一点、开火慢一点"这种不协调的组合。
func _apply_rate(e: EntityBase, rate_value: float) -> void:
	e.rate = rate_value
	var visual := e.get_node_or_null("Visual") as VisualComponent
	if visual != null:
		visual.time_scale = rate_value


# ------------------------------------------------------------------
# 创建
# ------------------------------------------------------------------

func create_plant(plant_id: StringName, cell: Vector2i) -> PlantBase:
	var data := GameData.get_plant(plant_id)
	if data == null:
		return null
	if data.prefab == null:
		_warn_once("plant_noprefab:" + String(plant_id),
			"植物 %s 还没有配 prefab（美术未接入，先空着）" % plant_id)
		return null
	if ctx.board.has_plant(cell):
		return null

	var p := data.prefab.instantiate() as PlantBase
	if p == null:
		_warn_once("plant_badroot:" + String(plant_id),
			"植物预制体根节点不是 PlantBase：%s（美术已就绪但逻辑未注入？）" % data.prefab.resource_path)
		return null

	p.name = "Plant_%s_%d_%d" % [plant_id, cell.x, cell.y]
	p.data = data
	# 数值来自数据表：必须在 add_child 之前灌进组件（组件的 _on_bind 会用它们初始化）
	_apply_plant_data(p, data)
	# add_child 触发 _ready -> 收集并 bind 预制体里的组件
	ctx.entity_root.add_child(p)
	p.spawn(ctx, cell)
	p.global_position = ctx.grid.cell_plant_point(cell)

	ctx.registry.add(p)
	# 预置植物生成时时钟可能暂停（选卡 / 准备阶段）：先推一帧视觉，
	# 否则 GPU 独立模式的植物在开打前是隐形的（CPU 美术已删）。
	p.prime_visual()
	ctx.stats.plants_planted += 1
	return p


## start_x = NAN 表示"用场景出生点"。**不要用负数当哨兵**：草坪世界 x 本来就是负的。
## 选卡阶段的"即将来袭"预览：实例化 + 灌数据，**不注册、不 spawn**（不 tick）。
## 必须走工厂而不是直接 instantiate —— 组件的 _on_bind 会校验数据，
## 绕过工厂就刷"Health.max_hp 没被数据表赋值"这类错误。
func create_zombie_preview(zombie_id: StringName) -> ZombieBase:
	var data := GameData.get_zombie(zombie_id)
	if data == null or data.prefab == null:
		return null
	var z := data.prefab.instantiate() as ZombieBase
	if z == null:
		return null
	z.data = data
	z.ctx = ctx
	# 预览虽然带着 ctx（供相机/网格读取），但它不进 tick。必须打上标记，
	# 否则 VisualComponent._try_standalone 会把它当正式实体、删掉 AnimationPlayer 和
	# Sprite2D，而 GPU 实例又没人 push —— 选卡界面就什么都看不见。
	z.set_meta(&"is_preview", true)
	_apply_zombie_data(z, data)   # 必须在 add_child 之前（组件 _on_bind 会读这些值）
	return z


func create_zombie(zombie_id: StringName, line: int, start_x: float = NAN) -> ZombieBase:
	var data := GameData.get_zombie(zombie_id)
	if data == null:
		return null
	if data.prefab == null:
		_warn_once("zombie_noprefab:" + String(zombie_id),
			"僵尸 %s 还没有配 prefab（美术未接入，先空着）" % zombie_id)
		return null

	var z := data.prefab.instantiate() as ZombieBase
	if z == null:
		_warn_once("zombie_badroot:" + String(zombie_id),
			"僵尸预制体根节点不是 ZombieBase：%s（美术已就绪但逻辑未注入？）" % data.prefab.resource_path)
		return null

	z.name = "Zombie_%s_%d" % [zombie_id, Engine.get_physics_frames()]
	z.data = data
	# 数值来自数据表：在 add_child 之前灌进组件（组件的 _on_bind 会用它们初始化）
	_apply_zombie_data(z, data)
	ctx.entity_root.add_child(z)
	z.spawn(ctx, Vector2i(ctx.grid.columns, line))

	# 出生位置优先级：调用方指定的 start_x > 场景里配的 ZombieSpawnPoint > 草坪右侧外 40px。
	# 出生点由场景决定（摆位是关卡/美术信息），工厂只负责用。
	if is_nan(start_x) and ctx.has_zombie_spawn_points():
		z.global_position = ctx.zombie_spawn_point(line)
	else:
		# y 用**该行的站立线**（行内 72%）。不要用 line_ground_y —— 那是行下边界，
		# 脚踩上去身体会跨进上一行。
		var t := GameData.get_tuning()
		var pad: float = t.spawn_padding_x if t != null else 0.0
		var x: float = ctx.grid.lawn_right() + pad if is_nan(start_x) else start_x
		z.global_position = Vector2(x, ctx.grid.line_stand_y(line))

	# 出生点可能正好压着另一只僵尸 —— 不再错开：重叠由绘制层次（ctx.refresh_zombie_depth）
	# 保证"前面那只整只盖住后面那只"，出生位置就按关卡/调用方给的来。
	#
	# 叶绿素携带者：出生时按全局概率判定（只影响表现，掉落等掉落物本体完成后再接）。
	var tune := GameData.get_tuning()
	if tune != null and ctx.rng.randf() < tune.plantfood_carrier_chance:
		z.set_plantfood_carrier(true)
	ctx.registry.add(z)
	ctx.stats.zombies_spawned += 1
	# 立刻排一次：不然新僵尸这一帧会以 z=0 出现在植物下面。
	ctx.refresh_zombie_depth()
	# 位置 / z 都定下来后预推一帧，暂停中的预览 / 首帧也不空白。
	z.prime_visual()
	return z
