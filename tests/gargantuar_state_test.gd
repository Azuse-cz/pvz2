extends Node

## 巨人僵尸（tutorial_gargantuar）回归：
##   godot --headless --path <项目> res://tests/gargantuar_state_test.tscn
##
## 两件事一起守：
##   1. **它能被真正生成**（走 `ctx.spawn_zombie` 的完整工厂链路，不再是纯美术节点）
##   2. 状态机：eat + smash_left 拼成一次砸击、fire + cannon_fire 拼成一次投掷；
##      两段由 `auto_after`（**烘焙数据长度**，独立 GPU 没有 AnimationPlayer）驱动
##
## 巨人不会临界流血；0.5 血量一次隐藏整条外臂 + 头，手臂按组掉落（ParticleDrops）。
##
## 状态机用纯逻辑喂 delta，不依赖真实时间。

var _battle: Node = null
var _ctx: BattleContext = null
var _z: ZombieBase = null
var _chart: StateChart = null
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
	# 清掉 level_1 铺满的预置植物：巨人出生点靠右，不能被 attack.scan 立刻拉进 eat。
	for e in _ctx.registry.all().duplicate():
		if e is PlantBase and is_instance_valid(e):
			_ctx._destroy(e)
	_ctx.board.clear()
	await get_tree().process_frame
	# 放到最后一行、靠右
	_z = _ctx.spawn_zombie(&"zombie_gargantuar", _ctx.grid.rows, 600.0)
	# 手动推进几 tick：独立 GPU 接管发生在第一次 tick（需要 ctx），之后才没有 AnimationPlayer。
	_ctx.set_physics_process(false)
	for i in 4:
		_ctx._physics_process(1.0 / 60.0)
	_run()
	_finish()


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass.append(label)
	else:
		_fail.append(label)


func _run() -> void:
	# ---------- 0. 能被生成（这是本轮要修的核心） ----------
	_check(_z != null, "巨人僵尸能被 spawn 出来（工厂链路走通，不是纯美术节点）")
	if _z == null:
		return
	_check(_z.health != null and _z.visual != null,
		"生成后 Health / Visual 组件都在（不再是 assert 失败的空壳）")
	_check(_z.armor != null, "生成后 Armor 组件在（空防具列表也应有组件）")

	_chart = _z.chart
	_check(_chart != null, "场景里有 StateChart")
	if _chart == null:
		return
	# 独立 GPU：与普通僵尸同一条路径（删 AnimationPlayer，组件用烘焙数据推进）
	_check(_z.get_node_or_null("AnimationPlayer") == null,
		"预制体没有 AnimationPlayer（不再双跑 AP + GPU）")
	_check(_z.visual != null and _z.visual._sa, "视觉组件已切到独立 GPU 推进（_sa=true）")
	_check(_z.visual != null and _z.visual._art_ap == null, "主播放器引用为空（AP 已删）")

	# ---------- 1. 初始：走路 ----------
	_check(_chart.current == &"walk", "初始状态是 walk（实际 %s）" % _chart.current)
	_check(_z.current_state_anim() == &"walk", "walk 状态对应的动画是 walk")

	# ---------- 2. 状态齐全 ----------
	for s: StringName in [&"walk", &"idle", &"eat", &"smash_left", &"fire", &"cannon_fire", &"die"]:
		_check(_chart.has_state(s), "状态机里有 %s" % s)

	# ---------- 3. auto_after 由**烘焙动画长度**校准（独立 GPU 没有 AP） ----------
	for s: StringName in [&"eat", &"smash_left", &"fire", &"cannon_fire"]:
		var node: StateNode = _chart.state_node(s)
		var length: float = _z.visual.baked_length(node.anim)
		_check(length > 0.0 and is_equal_approx(node.auto_after, length),
			"%s 的 auto_after = 烘焙长度 %.4f（实际 %.4f）" % [s, length, node.auto_after])

	# ---------- 4. 完整砸击：eat → smash_left → walk ----------
	_z.smash_once()
	_check(_chart.current == &"eat", "砸击第一段：进入 eat（抬手）")
	_check(_z.current_state_anim() == &"eat", "eat 状态播 eat 动画")

	_chart.update(1.27)
	_check(_chart.current == &"smash_left", "eat 播完自动接 smash_left（砸下去）")
	_check(_z.current_state_anim() == &"smash_left", "smash_left 状态播 smash_left 动画")
	_check(_chart.previous == &"eat", "smash_left 的上一个状态是 eat（两段串联，不是并列）")

	_chart.update(1.77)
	_check(_chart.current == &"walk", "smash_left 播完回 walk")

	# ---------- 5. 完整投掷：fire → cannon_fire → walk ----------
	_z.fire_once()
	_check(_chart.current == &"fire", "投掷第一段：进入 fire（抬手）")
	_chart.update(0.97)
	_check(_chart.current == &"cannon_fire", "fire 播完自动接 cannon_fire（投掷后半）")
	_check(_chart.previous == &"fire", "cannon_fire 的上一个状态是 fire（两段串联，不是并列）")
	_chart.update(0.57)
	_check(_chart.current == &"walk", "cannon_fire 播完回 walk")

	# ---------- 6. 待机 ----------
	_z.idle()
	_check(_chart.current == &"idle", "可以进 idle（站立待机，含义同普通僵尸的 idle）")
	_check(_chart.state_node(&"idle").loop, "idle 是循环状态（站桩一直播）")
	_chart.change(&"walk", true)

	# ---------- 7. 死亡不自动流转 ----------
	_chart.change(&"die", true)
	_chart.update(5.0)
	_check(_chart.current == &"die", "die 没有 auto_to，不会自己回 walk（停末帧）")

	# ---------- 8. 数据表里写了扔什么 ----------
	var zd: ZombieDefinition = GameData.get_zombie(&"zombie_gargantuar")
	_check(zd != null and zd.throw_zombie_id == &"zombie_basic",
		"巨人扔什么写在数据表里（throw_zombie_id = zombie_basic）")

	# ---------- 8.5 身体阶段：死亡掉头，不断臂、不流血（GDX 的 dropArm 为空） ----------
	_check(zd != null and not zd.bleeds, "巨人数据标了 bleeds=false（不会流血流死）")
	_check(zd != null and zd.body_stages.size() == 1
		and is_equal_approx(zd.body_stages[0].threshold, 0.0),
		"巨人只有一个身体阶段（阈值 0 = 死亡才触发）")
	if zd != null and not zd.body_stages.is_empty():
		var st: BodyStage = zd.body_stages[0]
		_check(st.hide_parts.has(&"part_head") and not st.hide_parts.has(&"part_arm_outer"),
			"只隐藏头（巨人不掉臂）")
		_check(st.drop_texture == null and st.drop_group == &"part_head"
			and st.drop_part == &"Zombie_gargantuar_jaw",
			"死亡时整颗头按组掉落（ParticleDrops/part_head）")
	# 精灵树已删（独立 GPU）：容器不再存在，用**数据组**验证等价语义。
	_check(_z.visual != null and _z.visual.has_part_group(&"part_arm_outer"),
		"数据里有 part_arm_outer 组（掉落/隐藏走图集，不依赖场景精灵）")
	_check(_z.visual != null and _z.visual.has_part_group(&"imp"),
		"数据里有 imp 组（扔出后用变体隐藏骑手）")

	# ---------- 9. 动画 method 轨道的接口在**组件**上 ----------
	# 方法名一旦被改，动画里的 Call Method 轨道会静默失效 —— 用断言钉住。
	var atk := _z.get_component(&"attack") as AttackComponent
	var thr := _z.get_component(&"throw") as ThrowComponent
	_check(atk != null and atk.has_method(&"smash_cell"),
		"砸击接口在 Attack 组件上（smash_cell，轨道 path=Attack）")
	_check(thr != null and thr.has_method(&"emit_at"),
		"投掷接口在 Throw 组件上（emit_at，继承自 Emit，轨道 path=Throw）")
	_check(atk != null and is_equal_approx(atk.smash_damage, 1800.0),
		"砸击伤害从数据表灌进 Attack（smash_damage=1800）")
	_check(thr != null and thr.zombie_id == &"zombie_basic",
		"扔什么从数据表灌进 Throw（throw_zombie_id=zombie_basic）")
	_check(_chart.state_node(&"eat").auto_after > 0.0
		and _chart.state_node(&"eat").auto_to == &"smash_left"
		and _chart.state_node(&"smash_left").auto_to == &"walk",
		"两段动作由 auto_after（烘焙长度）驱动，播完即切（不依赖 AnimationPlayer 信号）")
	_check(thr != null and thr.thrown.is_connected(Callable(_z, &"_on_imp_thrown")),
		"投掷组件的 thrown 信号接到巨人（扔出后收起背上的小鬼）")

	# ---------- 10. 播放速率 1 / 半血投掷 ----------
	_check(_z.visual != null and is_equal_approx(_z.visual.time_scale, 1.0),
		"巨人动画播放速率固定为 1（没有生成时的随机抖动）")
	var natural_px: float = 0.157 * _ctx.grid.cell_size.x
	_check(_z.move != null and is_equal_approx(_z.move.speed, natural_px),
		"巨人移速 = 播放速率 1 的自然步速（%.2f px/s）" % natural_px)
	_check(zd != null and is_equal_approx(zd.throw_bloodline, 0.5),
		"巨人投掷血线写在数据表（throw_bloodline = 0.5）")

	var z2: ZombieBase = _ctx.spawn_zombie(&"zombie_gargantuar", _ctx.grid.rows, 600.0)
	if z2 != null and z2.health != null:
		z2.health.hp = z2.health.max_hp * 0.5
		z2.state_update(&"walk", 0.0)
	_check(z2 != null and z2.chart != null and z2.chart.current == &"fire",
		"血量降到 50% 自动进入 fire（投掷）")

	# 身体阶段在 50% 血量不触发（阈值 0 = 死亡）；这里只守"不流血"。
	# 掉落的锚点在精灵树上，独立 GPU 已把精灵删掉（与普通僵尸同一缺口，需重新烘焙 groups）。
	if z2 != null and z2.health != null:
		_ctx.deal_damage(z2, HitInfo.make(z2.health.max_hp * 0.1, GameEnums.DamageKind.NORMAL, null))
		var hp_after_hit: float = z2.health.hp
		z2.state_update(&"walk", 1.0)
		_check(is_equal_approx(z2.health.hp, hp_after_hit),
			"巨人不流血：state_update 不再扣血（hp %.0f）" % z2.health.hp)

	# 独立 GPU：砸击/投掷事件来自**烘焙数据**（data.json 的 methods），不再有 Animation 资源
	var methods: Dictionary = {}
	if _z.visual != null and _z.visual._gpu_layer != null and not _z.visual.gpu_data.is_empty():
		methods = _z.visual._gpu_layer.type_info(_z.visual.gpu_data).get("methods", {}) as Dictionary
	var has_smash_track := false
	for ev in (methods.get("smash_left", []) as Array):
		if String(ev[1]) == "Attack" and String(ev[2]) == "smash_cell":
			has_smash_track = true
	_check(has_smash_track, "smash_left 的烘焙数据里有 Attack.smash_cell() 事件")
	var zbase: int = _ctx.grid.z_zombie(_z.line, 0)
	var ztop: int = _ctx.grid.z_zombie(_z.line, BattleGrid.Z_ZOMBIE_BANDS - 1)
	_check(_z.z_index >= zbase and _z.z_index <= ztop,
		"巨人按行内 x 分带取 z（%d ∈ [%d, %d]，不再额外抬高 48）" % [_z.z_index, zbase, ztop])

	# 实际砸击链路：面前一格有植物时，smash_cell 能击杀它。
	var row_last: int = _ctx.grid.rows
	var plant: PlantBase = _ctx.spawn_plant(&"peashooter", Vector2i(8, row_last), false)
	var z3: ZombieBase = null
	if plant != null:
		z3 = _ctx.spawn_zombie(&"zombie_gargantuar", row_last,
			plant.global_position.x + 150.0)
	if z3 != null and z3.attack != null:
		z3.attack.scan()
		z3.attack.smash_cell()
	_check(plant != null and plant.health != null and plant.health.dead,
		"砸击实际能击杀面前一格的植物")

	# 投掷运载器：先飞，落地才生成僵尸（参考 ThrownImpProjectile）
	if z2 != null:
		var thr2 := z2.get_component(&"throw") as ThrowComponent
		var before: int = _ctx.registry.count_kind(GameEnums.KIND_ZOMBIE)
		if thr2 != null:
			thr2.emit_at()
		_check(z2.visual != null and bool(z2.visual._group_override.get(&"imp", true)) == false,
			"小鬼扔出后切到 imp=0 的数据变体（精灵树已删）")
		var flight: ThrownZombie = null
		for c in _ctx.entity_root.get_children():
			if c is ThrownZombie:
				flight = c as ThrownZombie
		_check(flight != null, "投掷先创建抛物线运载器（不是瞬间落怪）")
		if flight != null:
			flight._process(flight.duration + 0.1)
		_check(_ctx.registry.count_kind(GameEnums.KIND_ZOMBIE) == before + 1,
			"运载器落地后才生成僵尸（%d → %d）"
			% [before, _ctx.registry.count_kind(GameEnums.KIND_ZOMBIE)])

	# ---------- 10. 巨人之间共用一个槽：状态不进槽 key，先后 = 到达顺序 ----------
	# 之前的实现把"状态"塞进槽 key（每个状态一个 mesh），于是巨人之间的前后变成槽的创建
	# 顺序、切状态还会换槽跳一下。现在 mesh 是"所有状态合并的一条带帧区间序列"，
	# 所以不同状态的巨人也落在同一个 MultiMesh 里，实例顺序就是到达顺序（与普通僵尸一致）。
	var row_g: int = _ctx.grid.rows
	var gx: float = _ctx.grid.lawn_left() + _ctx.grid.cell_size.x * 5.0
	var ga: ZombieBase = _ctx.spawn_zombie(&"zombie_gargantuar", row_g, gx)
	var gb: ZombieBase = _ctx.spawn_zombie(&"zombie_gargantuar", row_g, gx + 4.0)
	if ga != null and gb != null:
		ga.chart.change(&"eat", true)
		gb.chart.change(&"smash_left", true)
		var ua := ga.visual.gpu_ref as GpuUnitAnim.UnitRef
		var ub := gb.visual.gpu_ref as GpuUnitAnim.UnitRef
		_check(ua != null and ub != null and ua.mm != null and ua.mm == ub.mm,
			"不同状态（eat / smash_left）的两只巨人共用一个 MultiMesh")
		_check(ua != null and ub != null and ua.mm == ub.mm and ua.idx > ub.idx,
			"先到的巨人在槽内下标更高（后绘制 → 盖住后到的）：%d > %d" % [
				ua.idx if ua != null else -1, ub.idx if ub != null else -1])


func _finish() -> void:
	set_process(false)
	print("=== 巨人僵尸回归 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	get_tree().quit(0 if _fail.is_empty() else 1)
