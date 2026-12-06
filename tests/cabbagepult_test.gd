extends Node

## 卷心菜投手回归（headless，场景模式）：
##   godot --headless --path <项目> res://tests/cabbagepult_test.tscn
##
## 核心断言：**"怎么飞"由攻击方式决定，不由子弹决定** ——
## 同一颗 cabbage 子弹，用 straight() 发射就是直线、用投手的 launch_spec() 发射就是抛物线。

var _battle: Node = null
var _ctx: BattleContext = null
var _pass: Array[String] = []
var _fail: Array[String] = []


func _ready() -> void:
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	var picks: Array[StringName] = [&"peashooter", &"sunflower", &"sunflower_twin"]
	_battle.start_battle(picks)
	await get_tree().process_frame
	_ctx = _battle.ctx
	await _run()
	_finish()


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass.append(label)
	else:
		_fail.append(label)


func _run() -> void:
	# --- 1. 数据：攻击方式写在植物身上，不写在子弹身上 ---
	var pd: PlantDefinition = GameData.get_plant(&"cabbagepult")
	_check(pd != null and pd.prefab != null, "卷心菜投手有数据表条目 + 预制体")
	_check(pd != null and pd.motion == ProjectileDefinition.Motion.ARC,
		"卷心菜的发射方式是抛物线（ARC）")
	_check(pd != null and is_equal_approx(pd.arc_range_cells, 6.0)
		and is_equal_approx(pd.arc_height, 160.0) and is_equal_approx(pd.arc_time, 1.1),
		"射程/抛高/飞行时长都在植物数据里（6 格 / 160px / 1.1s）")
	_check(pd != null and pd.projectile_id == &"cabbage", "发射的子弹 id = cabbage")
	_check(GameData.get_card(&"cabbagepult") != null, "选卡界面里有卷心菜卡")

	var bullet_def: ProjectileDefinition = GameData.get_projectile(&"cabbage")
	_check(bullet_def != null and bullet_def.scene != null, "cabbage 子弹有数据 + 场景")
	_check(bullet_def != null and bullet_def.spin_speed > 0.0,
		"cabbage 子弹自带自旋（spin_speed=%.0f°/s，表现归子弹数据）" % (bullet_def.spin_speed if bullet_def != null else 0.0))
	_check(bullet_def != null and not bullet_def.has_meta(&"motion"),
		"子弹定义里没有轨迹字段（怎么飞不归子弹）")
	if bullet_def != null and bullet_def.scene != null:
		var probe := bullet_def.scene.instantiate()
		var tex: Texture2D = (probe.get_node("Art/Sprite") as Sprite2D).texture
		_check(tex != null and tex.resource_path.ends_with("cabbage.png"),
			"cabbage 子弹贴图已是真美术（%s）" % (tex.resource_path if tex != null else "NULL"))
		probe.free()

	# --- 2. 实例化：数值从数据表灌进 Fire 组件 ---
	# 用空格子：level_1 的预置植物占了 2,3 / 3,2 / 3,4 / 4,3
	var plant := _ctx.spawn_plant(&"cabbagepult", Vector2i(1, 1), false)
	_check(plant != null, "卷心菜投手能生成（1 列 1 行）")
	if plant == null:
		return
	var fire := plant.fire as FireComponent
	_check(fire != null and fire.motion == ProjectileDefinition.Motion.ARC,
		"Fire 组件拿到的是抛投方式（数值只在数据表）")
	_check(fire != null and fire.predict_landing, "投手发射时会锁定目标（predict_landing）")
	var spec := fire.launch_spec()
	_check(spec.motion == ProjectileDefinition.Motion.ARC
		and is_equal_approx(spec.arc_range_cells, 6.0)
		and is_equal_approx(spec.arc_height, 160.0)
		and is_equal_approx(spec.arc_time, 1.1)
		and spec.same_lane_only,
		"攻击方式打包成 ProjectileLaunch（空抛参数一次算定）")
	_check(spec.track_target == null, "发射时没有目标 → 空抛（track_target 为空）")

	# 有目标时锁定它：飞行中终点每帧向目标修正（带上限），落地命中交给引擎物理
	var lane_zombie: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 1,
		_ctx.grid.cell_center(Vector2i(4, 1)).x)
	var locked := fire.launch_spec(plant.global_position + Vector2(60, -110))
	_check(locked.track_target == lane_zombie,
		"有僵尸时锁定目标（track_target = 本行最靠前的僵尸）")

	# --- 3. 同一颗子弹，两种飞法（用户要的核心语义）---
	var straight := _ctx.spawn_projectile(&"cabbage", plant, -1,
		plant.global_position + Vector2(60, -110), ProjectileLaunch.straight())
	_check(straight != null and straight.motion == ProjectileDefinition.Motion.STRAIGHT,
		"直线发射 → 这颗 cabbage 走直线")
	var lob := _ctx.spawn_projectile(&"cabbage", plant, -1,
		plant.global_position + Vector2(60, -110), spec)
	_check(lob != null and lob.motion == ProjectileDefinition.Motion.ARC,
		"投手发射 → 同一颗 cabbage 走抛物线")
	_check(lob != null and is_equal_approx(lob.damage, bullet_def.damage),
		"伤害来自子弹数据，不随飞法变（%.0f）" % (bullet_def.damage if bullet_def != null else -1.0))
	_check(straight != null and lob != null and straight.data == lob.data,
		"两次发射用的是同一个 ProjectileDefinition（没有'投掷专用子弹'）")

	# --- 4. 抛物线：飞行中不判定命中，只在落地那一刻结算 ---
	if lob != null:
		var y0 := lob.global_position.y
		lob.tick(0.3)
		_check(lob.global_position.y < y0, "飞行中高度抬起来了（参数曲线）")
		_check(lob.alive, "空中不会因 x 撞上僵尸而被回收（空中免伤）")
		lob.tick(2.0)
		_check(not lob.alive, "飞满时长后落地并请求回收（alive=false）")

	# --- 5. 出手由动画事件帧触发（PvZ_HE 的 AnimeEvent("fire") 同机制）---
	# 2026-12-06：植物删掉 AnimationPlayer，改成**烘焙进 data.json 的方法事件**
	# （帧号 + 节点路径 + 方法名），由 `VisualComponent._sa_tick` 按帧触发 ——
	# 与僵尸砸击 / 投掷同一条链路，不再依赖 AP 的 TYPE_METHOD 轨道。
	var has_fire_track := false
	var info := plant.visual._type_info()
	var events: Array = ((info.get("methods", {}) as Dictionary).get("attack", [])) as Array
	for ev in events:
		var row: Array = ev as Array
		if row.size() >= 3 and String(row[1]) == "Fire" and String(row[2]) == "launch":
			has_fire_track = true
	_check(plant.visual._sa and has_fire_track,
		"attack 的烘焙方法事件在出膛帧调 Fire.launch（独立 GPU，无 AP）")

	# --- 5.5 寒冰卷心菜投手：同一条链路，ICE 子弹 ---
	var ipd: PlantDefinition = GameData.get_plant(&"ice_cabbagepult")
	_check(ipd != null and ipd.prefab != null, "寒冰卷心菜投手有数据表条目 + 预制体")
	_check(ipd != null and ipd.motion == ProjectileDefinition.Motion.ARC
		and ipd.projectile_id == &"ice_cabbage", "寒冰投手也是抛投，子弹 = ice_cabbage")
	var ibullet: ProjectileDefinition = GameData.get_projectile(&"ice_cabbage")
	_check(ibullet != null and ibullet.kind == GameEnums.DamageKind.ICE
		and ibullet.scene != null, "ice_cabbage 子弹是 ICE 类型 + 有场景")
	_check(ibullet != null and ibullet.spin_speed > 0.0,
		"ice_cabbage 子弹同样自带自旋（spin_speed=%.0f°/s）" % (ibullet.spin_speed if ibullet != null else 0.0))
	_check(GameData.get_card(&"ice_cabbagepult") != null, "选卡界面里有寒冰卷心菜卡")
	var iplant := _ctx.spawn_plant(&"ice_cabbagepult", Vector2i(2, 5), false)
	_check(iplant != null, "寒冰卷心菜投手能生成（2 列 5 行）")
	if iplant != null:
		var ifire := iplant.fire as FireComponent
		_check(ifire != null and ifire.motion == ProjectileDefinition.Motion.ARC,
			"寒冰投手的 Fire 组件拿到抛投方式")
		var ispec := ifire.launch_spec()
		_check(ispec.motion == ProjectileDefinition.Motion.ARC
			and is_equal_approx(ispec.arc_time, 1.1), "寒冰投手抛投参数齐（1.1s）")

	# --- 5.8 ICE 命中 → 减速 + 变蓝（PvZ_HE 的 Frozen → IceSpeedDown 同思路）---
	_check(GameData.get_projectile(&"frost_pea").chill_time > 0.0
		and GameData.get_projectile(&"ice_cabbage").chill_time > 0.0,
		"冰系子弹数据里带减速时长（chill_time）")
	_check(is_zero_approx(GameData.get_projectile(&"pea").chill_time),
		"普通豌豆不带减速")
	# 直接把寒冰豌豆生在僵尸脸前：下一物理帧必命中，不依赖走位
	# （命中改为纯物理 overlap 后，白闪恢复会比命中晚一两帧盖回原色，
	#   多等一帧让冰蓝 tint 落定再查）
	var chill_z: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 1,
		_ctx.grid.cell_center(Vector2i(3, 1)).x)
	await get_tree().physics_frame
	_ctx.spawn_projectile(&"frost_pea", plant, 1,
		chill_z.global_position + Vector2(-40, 0), ProjectileLaunch.straight())
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	var chilled: bool = is_instance_valid(chill_z) and chill_z.is_chilled()
	_check(chilled, "寒冰豌豆命中后僵尸进入 chill 状态")
	if chilled:
		_check(chill_z.motion_rate() < 1.0,
			"冰冻减速生效（motion_rate %.2f）" % chill_z.motion_rate())
		_check(chill_z.visual.sprite.modulate.b > chill_z.visual.sprite.modulate.r,
			"单位变蓝（modulate 冰蓝）")
		_check(chill_z.visual.batch_driver == null,
			"冰冻僵尸不进批（进批会按满速推进并把冰蓝洗回原色）")
		# 连续几帧都必须保持冰蓝：以前 batch_ready 不查 buff，僵尸隔帧被重新准入，
		# 批推进只写 v.tint → 冰蓝闪一帧就恢复原色，看起来像减速没生效。
		var blue_kept := true
		for i in 4:
			await get_tree().physics_frame
			var ref: GpuUnitAnim.UnitRef = chill_z.visual.gpu_ref as GpuUnitAnim.UnitRef
			if not chill_z.is_chilled() or chill_z.visual.batch_driver != null \
					or ref == null or ref.tint.b <= ref.tint.r:
				blue_kept = false
		_check(blue_kept, "连续帧保持冰蓝 / 不回批（减速全程可见）")

	# --- 6. 真战斗：抛投必须能落到本行僵尸身上并扣血 ---
	# 之前抛投口 y 太高，spawn_projectile 按 y 反推成 line=0，
	# same_lane_only 把第 1 行的僵尸全过滤掉 → 一直在抛、永远 0 伤害。
	# 第 1 行只有这株投手 + 这只僵尸（预置植物都在 2~4 行），
	# 所以这只僵尸掉血只可能来自抛投，不会被豌豆/啃食污染统计。
	# 统计**第 1 行所有僵尸的血量总和**（预置植物都在 2~4 行，第 1 行没有豌豆射手，
	# 掉血只可能来自抛投）；投手瞄的是"最靠前的僵尸"，对具体是哪只不敏感。
	var hp0 := _row1_zombie_hp_total()
	for i in 900:
		await get_tree().physics_frame
	var hp1 := _row1_zombie_hp_total()
	_check(hp1 < hp0, "真战斗里抛投扣掉本行僵尸的血（行内血量和 %.0f → %.0f）" % [hp0, hp1])


	# --- 7. 子弹出草坪后继续飞（时间制回收），测试弹道不用等僵尸进场 ---
	# 上一段的窗口里投手可能被啃死，失效就补一株当发射方
	# （注意用 is_targetable 判活：queue_free 的节点 is_instance_valid 仍为 true，
	#   下一帧才真正释放，靠它会漏判 → 场上没投手、子弹全部"发射不出去"）
	if plant == null or not is_instance_valid(plant) or not plant.is_targetable():
		plant = _ctx.spawn_plant(&"peashooter", Vector2i(1, 1), false)
	var fly := _ctx.spawn_projectile(&"pea", plant, 5,
		_ctx.grid.cell_center(Vector2i(2, 5)) + Vector2(0, -90), ProjectileLaunch.straight())
	var crossed := false
	for i in 300:
		await get_tree().physics_frame
		if not is_instance_valid(fly):
			break
		if fly.global_position.x > _ctx.grid.lawn_right():
			crossed = true
	var fly_alive: bool = is_instance_valid(fly) and not fly.is_removed
	_check(crossed and fly_alive,
		"豌豆飞出草坪右缘后仍在飞（时间制 max_flight_time=%.0fs）" % (fly.data.max_flight_time if fly_alive else 0.0))

	# --- 8. 投手全屏射程：草坪外 / 掉头临界的僵尸都能打死 ---
	# 以前三连坑：fire_range_cells=6 + 预测 clamp 到 6 格 + has_target 被 lawn_right 截断
	# → 6 格外的僵尸（含草坪外还没进场的）永远打不到，"一直死不了 / 发射不出去"。
	# 清掉前面段落留在第 1 行的僵尸：否则它会走到投手脸上把投手啃死，
	# 后面的验证就成了"没人开火"的假失败
	for e in _ctx.registry.on_line(1):
		var old_z := e as ZombieBase
		if old_z != null and is_instance_valid(old_z) and not old_z.is_removed:
			_ctx.request_remove(old_z)
	if plant == null or not is_instance_valid(plant) or not plant.is_targetable():
		plant = _ctx.spawn_plant(&"cabbagepult", Vector2i(1, 1), false)
	# 8a. 草坪外（出生点 x≈1107）的僵尸也在射程内
	var far_z: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 1,
		_ctx.zombie_spawn_point(1).x)
	_check(far_z != null, "草坪外僵尸已生成")
	# 8b. 低血（hp 70/270，仍在 0.1 掉头阈值之上）的僵尸继续打能掉血
	var crit_z: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 1,
		_ctx.grid.cell_center(Vector2i(5, 1)).x)
	if crit_z != null:
		_ctx.deal_damage(crit_z, HitInfo.make(200.0, GameEnums.DamageKind.NORMAL, null))
		_check(crit_z.health.hp <= 70.0, "低血僵尸（hp %.0f / 270）" % crit_z.health.hp)
	# 断言"血量下降或死亡"（40/发 × 3s/发，15s 窗口未必能打死 270 血，打到就证明链路通）
	var far_hp0: float = far_z.health.hp
	var crit_hp0: float = crit_z.health.hp
	var far_hit := false
	var crit_hit := false
	for i in 900:
		await get_tree().physics_frame
		if i % 90 == 0:
			var row1 := ""
			for e in _ctx.registry.on_line(1):
				var zz := e as ZombieBase
				if zz != null and is_instance_valid(zz):
					row1 += " z(x=%.0f hp=%.0f)" % [zz.global_position.x, zz.health.hp]
			print("[F] f=%d t=%.1f shots=%d row1:%s" % [i, _ctx.clock.time,
				_ctx.stats.shots_fired, row1])
		if not far_hit and (not is_instance_valid(far_z) or far_z.is_removed
				or far_z.health.hp < far_hp0):
			far_hit = true
		if not crit_hit and (not is_instance_valid(crit_z) or crit_z.is_removed
				or crit_z.health.hp < crit_hp0):
			crit_hit = true
		if far_hit and crit_hit:
			break
	_check(far_hit, "草坪外的僵尸被打到（投手全屏射程，%.0f → %.0f）" % [
		far_hp0, far_z.health.hp if is_instance_valid(far_z) else 0.0])
	_check(crit_hit, "低血僵尸继续打能掉血（%.0f → %.0f）" % [
		crit_hp0, crit_z.health.hp if is_instance_valid(crit_z) else 0.0])


## 第 1 行所有存活僵尸的血量总和（已死/已移除的按 0 算）。
func _row1_zombie_hp_total() -> float:
	var total := 0.0
	for e in _ctx.registry.on_line(1):
		var z := e as ZombieBase
		if z != null and is_instance_valid(z) and not z.is_removed:
			total += z.health.hp
	return total


func _finish() -> void:
	print("=== 卷心菜投手测试 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	get_tree().quit(0 if _fail.is_empty() else 1)
