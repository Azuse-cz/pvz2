extends Node

## 土豆地雷回归（headless，场景模式）：
##   godot --headless --path <项目> res://tests/potatomine_test.tscn
##
## 守的是「动画语义 → 状态机 → 玩法」这条链：
##   1. 数据表数值对齐 Gardendless（14s 武装 / 1800 伤害 / 2 个分身 / 25 阳光 20s 冷却）
##   2. 预制体结构：根节点脚本、必备组件、8 个状态节点、12 段动画、autoplay = idle
##   3. 流程：plant → plant_idle → recover → idle（武装），idle / idle2 随机轮流
##   4. 接触触发 attack → 本行范围吃 1800 → 一次性回收
##   5. 大招：plantfood_on / plantfood / plantfood_off 串接，并丢出 2 个分身球

const MINE_SCENE := "res://scenes/character/plant/potatomine.tscn"

var _battle: Node = null
var _ctx: BattleContext = null
var _pass: Array[String] = []
var _fail: Array[String] = []
## 第一次爆炸特效的实例 id：验证第二次爆炸复用了同一个实例（池化生效）。
var _first_fx_id: int = 0


func _ready() -> void:
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	var picks: Array[StringName] = [&"peashooter", &"sunflower", &"potatomine"]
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


func _wait_frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _wait_until(pred: Callable, max_frames: int) -> bool:
	for i in max_frames:
		if pred.call():
			return true
		await get_tree().physics_frame
	return pred.call()


func _clear_zombies() -> void:
	for e in _ctx.registry.of_kind(GameEnums.KIND_ZOMBIE):
		var z := e as ZombieBase
		if z != null and is_instance_valid(z):
			z.health.hp = 0.0
			z.begin_death()
	await _wait_frames(6)


func _run() -> void:
	await _check_data()
	await _check_prefab()
	await _check_flow_and_blast()
	await _check_plantfood()
	await _check_ash_damage()
	await _check_fx_pool_stale_ref()


# ------------------------------------------------------------------
# 1. 数据表（结构 + 表→定义一致，不写死会过期的魔数以外的东西）
# ------------------------------------------------------------------
func _check_data() -> void:
	var d: PlantDefinition = GameData.get_plant(&"potatomine")
	_check(d != null, "土豆地雷已登记在 plants_all.gd")
	if d == null:
		return
	_check(d.prefab != null, "有 prefab 场景引用")
	_check(d.arm_time == 14.0, "武装时间来自数据表（14）")
	_check(d.blast_damage == 1800.0, "爆炸伤害来自数据表（1800）")
	_check(d.idle_anims.size() == 2 and d.idle_anims.has(&"idle")
		and d.idle_anims.has(&"idle2"), "idle / idle2 待机池来自数据表")
	_check(d.plantfood_count == 2, "大招分身数来自数据表（2）")
	_check(d.max_hp == 300.0, "血量来自数据表（300）")
	var c: CardDefinition = GameData.get_card_for_plant(&"potatomine")
	_check(c != null and c.sun_cost == 25 and c.recharge == 20.0,
		"卡片：25 阳光 / 20 秒冷却")


# ------------------------------------------------------------------
# 2. 预制体结构（产物节点名 / 层级 / 动画名一个都不能改）
# ------------------------------------------------------------------
func _check_prefab() -> void:
	var scene: PackedScene = load(MINE_SCENE)
	_check(scene != null, "预制体能加载")
	if scene == null:
		return
	var inst: Node2D = scene.instantiate() as Node2D
	# StateChart 的状态索引在 _ready() 里建，先入树一帧才有 has_state / state_node。
	add_child(inst)
	await get_tree().process_frame
	_check(inst is Potatomine, "根节点挂 Potatomine 脚本（工厂要 cast 成 PlantBase）")
	for n: String in ["Health", "Visual", "Buff", "StateChart", "HurtBox", "HitBox", "Point/anim", "AnimationPlayer"]:
		_check(inst.get_node_or_null(NodePath(n)) != null, "结构节点 %s 存在" % n)
	var chart: StateChart = inst.get_node_or_null("StateChart") as StateChart
	_check(chart != null and chart.initial_state == &"plant", "StateChart 初始状态 = plant")
	if chart != null:
		for st: StringName in [&"plant", &"plant_idle", &"recover", &"idle",
				&"attack", &"ball", &"land", &"die"]:
			_check(chart.has_state(st), "状态 %s 已在场景里" % st)
		var plant_node: StateNode = chart.state_node(&"plant")
		var idle_node: StateNode = chart.state_node(&"idle")
		var attack_node: StateNode = chart.state_node(&"attack")
		var ball_node: StateNode = chart.state_node(&"ball")
		var land_node: StateNode = chart.state_node(&"land")
		_check(plant_node != null and plant_node.anim == &"plant", "plant = 种植动画")
		_check(idle_node != null and idle_node.anim == &"idle", "idle = 出土后待机")
		_check(attack_node != null and attack_node.anim == &"attack", "attack = 爆炸")
		_check(ball_node != null and ball_node.anim == &"plantfood3", "plantfood3 = 分身球")
		_check(land_node != null and land_node.anim == &"plantfood2", "plantfood2 = 球落地")
	var ap: AnimationPlayer = inst.get_node_or_null("AnimationPlayer") as AnimationPlayer
	_check(ap != null and ap.autoplay == &"idle", "autoplay = idle（选卡预览能循环）")
	if ap != null:
		var names: Array[StringName] = [&"plant", &"plant_idle", &"recover", &"idle",
			&"idle2", &"attack", &"plantfood_on", &"plantfood", &"plantfood_off",
			&"plantfood2", &"plantfood3", &"water"]
		var missing: Array[String] = []
		for a in names:
			if not ap.has_animation(a):
				missing.append(String(a))
		_check(missing.is_empty(), "12 段动画齐全（缺 %s）" % str(missing))
	inst.free()


# ------------------------------------------------------------------
# 3/4. 流程与爆炸
# ------------------------------------------------------------------
func _check_flow_and_blast() -> void:
	await _clear_zombies()
	var mine := _ctx.spawn_plant(&"potatomine", Vector2i(5, 3), false) as Potatomine
	_check(mine != null, "工厂能生成土豆地雷")
	if mine == null:
		return
	_check(mine.chart.current == &"plant", "出生状态 = plant（种植动画）")
	# 只缩短等待，不改判定与数值：14 秒武装在真实局里由数据表给出
	mine._arm_left = 0.05
	var reached_idle: bool = await _wait_until(
		func() -> bool: return is_instance_valid(mine) and mine.chart.current == &"idle", 600)
	_check(reached_idle, "plant → plant_idle → recover → idle 串通")
	if not reached_idle:
		return
	_check(mine.armed, "出土后已武装（不再被啃）")
	var first_clip: StringName = mine.visual.current_animation()
	await _wait_frames(90)
	var second_clip: StringName = mine.visual.current_animation()
	_check(first_clip != &"" and second_clip != &"", "idle 片段在播（%s → %s）" % [first_clip, second_clip])

	# 同行范围内放一只僵尸，触发爆炸
	var z: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 3, mine.global_position.x + 20.0)
	_check(z != null, "触发生成僵尸")
	if z == null:
		return
	var hp_before: float = z.health.hp
	var mine_pos: Vector2 = mine.global_position
	var fired: bool = await _wait_until(
		func() -> bool: return is_instance_valid(mine) and mine.chart.current == &"attack", 240)
	_check(fired, "接触后切到 attack（爆炸）")
	if fired:
		_check(not mine.check_hit(HitInfo.make(999.0, GameEnums.DamageKind.NORMAL, null)),
			"attack 演出期间无敌（不吃伤害）")
		_check(not mine.is_targetable(), "attack 演出期间退出索敌")
		_check(not mine.foodable, "attack 演出期间不能喂叶绿素打断")
		_check(not _ctx.shovel_plant(Vector2i(5, 3)), "attack 演出期间铲不掉")
		await _wait_frames(6)
		_check(not z.health.dead and z.health.hp > hp_before - 1800.0,
			"attack 播放期间不提前结算爆炸伤害（%0.0f）" % z.health.hp)
		var fx_found: bool = await _wait_until(
			func() -> bool: return _find_explosion_fx() != null, 240)
		_check(fx_found, "attack 播完在原地生成爆炸特效")
		_check(z.health.hp < hp_before or z.health.dead,
			"特效同帧结算 1800 伤害（%0.0f → %0.0f）" % [hp_before, z.health.hp])
		var fx: Node2D = _find_explosion_fx()
		if fx != null:
			_first_fx_id = fx.get_instance_id()
			var fx_ap: AnimationPlayer = fx.get_node_or_null("AnimationPlayer") as AnimationPlayer
			var clip: StringName = fx_ap.current_animation if fx_ap != null else &""
			_check([&"animation", &"animation2", &"animation3"].has(clip),
				"特效随机播放 3 段之一（%s）" % clip)
			_check(fx.global_position.distance_to(mine_pos) < 1.0, "特效生成在原地")
	# 这里不用 lambda：地雷会被 queue_free，捕获值失效会刷 GDScript 的 freed-capture 报错。
	var removed: bool = false
	for i in 300:
		if not is_instance_valid(mine) or mine.is_removed:
			removed = true
			break
		await get_tree().physics_frame
	_check(removed, "一次性植物爆炸后回收")


# ------------------------------------------------------------------
# 5. 大招：立即武装 + 2 个分身球
# ------------------------------------------------------------------
func _check_plantfood() -> void:
	await _clear_zombies()
	var mine := _ctx.spawn_plant(&"potatomine", Vector2i(4, 2), false) as Potatomine
	_check(mine != null, "大招样本已生成")
	if mine == null:
		return
	mine._arm_left = 0.05
	var reached_idle: bool = await _wait_until(
		func() -> bool: return is_instance_valid(mine) and mine.chart.current == &"idle", 600)
	if not reached_idle:
		_check(false, "大招样本已武装")
		return
	var before: int = _count_mines()
	var ok: bool = mine.activate_plantfood()
	_check(ok, "叶绿素大招可施加")
	_check(_count_mines() == before, "刚使用大招时不立刻生成分身")
	var food_started: bool = await _wait_until(
		func() -> bool: return mine.visual.current_animation() == &"plantfood", 240)
	_check(food_started, "plantfood 片段已开始播放")
	_check(mine.visual.get("_loop_action") == &"", "plantfood 只播一遍（不循环）")
	var grew: bool = await _wait_until(
		func() -> bool: return _count_mines() >= before + 2, 600)
	_check(grew, "大招丢出 2 个分身（当前土豆雷 %d 株）" % _count_mines())
	if grew:
		var children: Array[Potatomine] = []
		for e in _ctx.registry.of_kind(GameEnums.KIND_PLANT):
			var m := e as Potatomine
			if m != null and is_instance_valid(m) and m != mine:
				children.append(m)
		_check(children.size() >= 2, "分身是土豆地雷实体（%d 株）" % children.size())
		var all_ball_or_landed: bool = true
		for c in children:
			if not [&"ball", &"land", &"idle"].has(c.chart.current):
				all_ball_or_landed = false
		_check(all_ball_or_landed, "分身走 plantfood3 球 / plantfood2 落地 / idle 流程")
		var same_time: bool = children.size() >= 2 \
			and is_equal_approx(children[0].spawn_time, children[1].spawn_time)
		_check(same_time, "2 个分身同一时刻一次性抛出（不是分两次）")
		_check(Potatomine.BALL_ARC_HEIGHT > 200.0,
			"分身抛射弧顶已抬高（%0.0f）" % Potatomine.BALL_ARC_HEIGHT)
		var all_inside: bool = true
		for c in children:
			if not _ctx.grid.is_inside(c.grid_pos):
				all_inside = false
		_check(all_inside, "分身落点都在草坪界内（1-based 格位）")
	await _wait_frames(180)
	var landed: bool = true
	for e in _ctx.registry.of_kind(GameEnums.KIND_PLANT):
		var m := e as Potatomine
		if m != null and is_instance_valid(m) and m != mine and not m.armed:
			landed = false
	_check(landed, "分身落地后已武装（跳过 14 秒）")


## 灰烬伤害：Gardendless `armorProtection=false`，路障/铁桶不该吃掉这一发。
func _check_ash_damage() -> void:
	await _clear_zombies()
	# 大招分身落点是随机的，固定格可能已被占；动态找一个空格（1-based）。
	var cell := Vector2i(-1, -1)
	for y in range(1, _ctx.grid.rows + 1):
		for x in range(1, _ctx.grid.columns + 1):
			var c := Vector2i(x, y)
			if not _ctx.board.has_plant(c):
				cell = c
				break
		if cell.x > 0:
			break
	var mine := _ctx.spawn_plant(&"potatomine", cell, false) as Potatomine
	if mine == null:
		_check(false, "灰烬样本已生成")
		return
	mine._arm_left = 0.05
	var reached_idle: bool = await _wait_until(
		func() -> bool: return is_instance_valid(mine) and mine.chart.current == &"idle", 600)
	if not reached_idle:
		_check(false, "灰烬样本已武装")
		return
	var z: ZombieBase = _ctx.spawn_zombie(&"zombie_cone", cell.y, mine.global_position.x + 20.0)
	if z == null:
		_check(false, "路障僵尸已生成")
		return
	var armor_hp_before: float = 0.0
	if z.armor != null and not z.armor.layers.is_empty():
		armor_hp_before = z.armor.layers[0].hp
	var hp_before: float = z.health.hp
	var done: bool = await _wait_until(
		func() -> bool: return z.health.hp < hp_before or z.health.dead, 300)
	_check(done, "灰烬伤害无视路障直接扣本体（%0.0f → %0.0f）" % [hp_before, z.health.hp])
	if z.armor != null and not z.armor.layers.is_empty():
		_check(is_equal_approx(z.armor.layers[0].hp, armor_hp_before),
			"路障防具一点没被吃（灰烬穿透）")
	# 灰烬炸死：防具按当前阶段掉落、初速上限解除并享受 1.5 倍。
	var pieces: Array[DropPiece] = _find_drops()
	_check(not pieces.is_empty(), "灰烬炸死产生了掉落物（含防具）")
	var ash: DropPiece = null
	for p in pieces:
		if p.launch_mult > 1.0:
			ash = p
			break
	_check(ash != null and is_equal_approx(ash.launch_mult, 1.5),
		"灰烬掉落初速 1.5 倍（drop_ash_mult）")
	_check(ash != null and ash.vertical_mult > 1.0,
		"灰烬碎片往上炸飞（vertical_mult %.1f）" % (ash.vertical_mult if ash != null else 1.0))
	var ash_vx: float = absf(ash.initial_vx) if ash != null else 0.0
	# 2026-12-06：约束从"初速不封顶"改成"落点距离有上限"（WOC 等价项，
	# tuning.drop_dist_max_px）。灰烬仍要明显比普通击杀飞得远，但不再飞出屏幕。
	_check(ash_vx > 700.0,
		"灰烬大伤害初速仍然很大（实际 %0.0f；落点由 drop_dist_max_px 约束）" % ash_vx)
	if is_instance_valid(z) and z.armor != null and not z.armor.layers.is_empty():
		var layer := z.armor.layers[0]
		if not layer.parts.is_empty():
			var idx: int = clampi(layer.stage, 0, layer.parts.size() - 1)
			var node: Node2D = layer.parts[idx]
			_check(node == null or not node.visible, "炸死后当前阶段防具节点已摘下")
	var fx: Node2D = _find_explosion_fx()
	_check(fx != null and fx.get_instance_id() == _first_fx_id,
		"爆炸特效实例被池化复用（不再每次 instantiate 145 节点）")


## 回归：静态池跨场景存活，重开 / 切关后可能残留已释放对象。
## 老实现 pop 出来就 `as PotatomineExplosionFx` → "Trying to cast a freed object"。
func _check_fx_pool_stale_ref() -> void:
	var stale: Node2D = Potatomine.EXPLOSION_FX_PACKED.instantiate() as Node2D
	_ctx.entity_root.add_child(stale)
	stale.queue_free()
	await get_tree().process_frame
	PotatomineExplosionFx._pool.append(stale)
	PotatomineExplosionFx.play_at(_ctx.entity_root, Vector2(100.0, 100.0),
			Potatomine.EXPLOSION_FX_PACKED)
	var fx: Node2D = _find_explosion_fx()
	_check(fx != null and is_instance_valid(fx),
		"池里残留已释放引用时仍能正常生成爆炸特效")
	var bad: int = 0
	for item in PotatomineExplosionFx._pool:
		if not is_instance_valid(item):
			bad += 1
	_check(bad == 0, "静态池里没有失效引用（%d 个）" % bad)


func _find_drops() -> Array[DropPiece]:
	var out: Array[DropPiece] = []
	if _ctx == null or _ctx.entity_root == null:
		return out
	for c in _ctx.entity_root.get_children():
		if c is DropPiece and is_instance_valid(c):
			out.append(c as DropPiece)
	return out


func _find_explosion_fx() -> Node2D:
	if _ctx == null or _ctx.entity_root == null:
		return null
	for c in _ctx.entity_root.get_children():
		if c is Node2D and c.name.begins_with("PotatomineExplosion") and (c as Node2D).visible:
			return c as Node2D
	return null


func _count_mines() -> int:
	var n: int = 0
	for e in _ctx.registry.of_kind(GameEnums.KIND_PLANT):
		if e is Potatomine and is_instance_valid(e):
			n += 1
	return n


func _finish() -> void:
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	for f in _fail:
		print("FAIL ", f)
	for p in _pass:
		print("OK   ", p)
	get_tree().quit(0 if _fail.is_empty() else 1)
