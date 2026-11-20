extends Node

## 巨人僵尸（tutorial_gargantuar）回归：
##   godot --headless --path <项目> res://tests/gargantuar_state_test.tscn
##
## 两件事一起守：
##   1. **它能被真正生成**（走 `ctx.spawn_zombie` 的完整工厂链路，不再是纯美术节点）
##   2. 状态机：eat + smash_left 拼成一次砸击、fire + cannon_fire 拼成一次投掷；
##      两段由 `AnimationPlayer.animation_finished` 驱动（播完即切，和 gdx 同思路）
##
## 巨人不会临界流血；0.5 血量一次隐藏整条外臂 + 头，手臂按组掉落（ParticleDrops）。
##
## 状态机用纯逻辑喂 delta，不依赖真实时间。

var _battle: Node = null
var _ctx: BattleContext = null
var _z: ZombieBase = null
var _chart: StateChart = null
var _anim: AnimationPlayer = null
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
	# 放到最后一行、靠右：那行没有预置植物，避免刚出生就被 attack.scan 拉进 eat。
	_z = _ctx.spawn_zombie(&"zombie_gargantuar", _ctx.grid.rows, 600.0)
	await get_tree().process_frame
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
	_anim = _z.get_node_or_null("AnimationPlayer") as AnimationPlayer
	_check(_chart != null, "场景里有 StateChart")
	_check(_anim != null, "场景里有 AnimationPlayer")
	if _chart == null or _anim == null:
		return

	# ---------- 1. 初始：走路 ----------
	_check(_chart.current == &"walk", "初始状态是 walk（实际 %s）" % _chart.current)
	_check(_z.current_state_anim() == &"walk", "walk 状态对应的动画是 walk")

	# ---------- 2. 状态齐全 ----------
	for s: StringName in [&"walk", &"idle", &"eat", &"smash_left", &"fire", &"cannon_fire", &"die"]:
		_check(_chart.has_state(s), "状态机里有 %s" % s)

	# ---------- 3. auto_after 由动画长度校准 ----------
	for s: StringName in [&"eat", &"smash_left", &"fire", &"cannon_fire"]:
		var node: StateNode = _chart.state_node(s)
		var length: float = _anim.get_animation(node.anim).length
		_check(is_equal_approx(node.auto_after, length),
			"%s 的 auto_after = 动画长度 %.4f（实际 %.4f）" % [s, length, node.auto_after])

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

	# ---------- 8.5 身体阶段：0.5 一次掉光，不掉碎片、不流血 ----------
	_check(zd != null and not zd.bleeds, "巨人数据标了 bleeds=false（不会流血流死）")
	_check(zd != null and zd.body_stages.size() == 1
		and is_equal_approx(zd.body_stages[0].threshold, 0.5),
		"巨人只有一个身体阶段，阈值 0.5")
	if zd != null and not zd.body_stages.is_empty():
		var st: BodyStage = zd.body_stages[0]
		_check(st.hide_parts.has(&"part_arm_outer") and st.hide_parts.has(&"part_head"),
			"0.5 阶段同时隐藏整条外臂（含电话杆）与头")
		_check(st.drop_texture == null and st.drop_group == &"part_arm_outer"
			and st.drop_part == &"Zombie_gargantuar_outerarm_hand",
			"0.5 阶段整条手臂按组掉落（ParticleDrops/part_arm_outer）")
	var arm_root: Node2D = _z.get_node_or_null("Point/anim/part_arm_outer") as Node2D
	var imp_root: Node2D = _z.get_node_or_null("Point/anim/imp") as Node2D
	_check(arm_root != null and arm_root.get_child_count() >= 10,
		"场景有 part_arm_outer 容器（装了整条手臂 + 电话杆）")
	_check(imp_root != null and imp_root.visible, "背上的 imp 容器初始可见")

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
	_check(_anim.animation_finished.is_connected(Callable(_z, &"_on_stage_anim_finished")),
		"两段动作由 AnimationPlayer.animation_finished 驱动（播完即切，不等浮点计时）")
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

	# 0.5 身体阶段：手臂 + 头一起隐藏、不掉碎片、不流血（原版巨人）
	if z2 != null and z2.health != null:
		var arm2: Node2D = z2.get_node_or_null("Point/anim/part_arm_outer") as Node2D
		var head2: Node2D = z2.get_node_or_null("Point/anim/part_head") as Node2D
		var drops_before: int = _count_drops()
		_ctx.deal_damage(z2, HitInfo.make(z2.health.max_hp * 0.1, GameEnums.DamageKind.NORMAL, null))
		var hp_after_hit: float = z2.health.hp
		_check(arm2 != null and not arm2.visible, "0.5 阶段：整条外臂（含电话杆）隐藏")
		_check(head2 != null and not head2.visible, "0.5 阶段：头同时隐藏")
		_check(_count_drops() == drops_before + 1, "0.5 阶段整条手臂整组掉落（1 片）")
		var arm_drop: DropPiece = _newest_drop()
		_check(arm_drop != null and arm_drop._sprites.size() == 5,
			"手臂掉落含 5 个部件（不是单只手）")
		z2.state_update(&"walk", 1.0)
		_check(is_equal_approx(z2.health.hp, hp_after_hit),
			"巨人不流血：state_update 不再扣血（hp %.0f）" % z2.health.hp)

	# 砸击伤害必须由 smash_left 的 method 轨道触发；只检查组件有方法不够。
	var smash_anim: Animation = _anim.get_animation(&"smash_left")
	var has_smash_track := false
	if smash_anim != null:
		for i in smash_anim.get_track_count():
			if smash_anim.track_get_type(i) == Animation.TYPE_METHOD \
					and String(smash_anim.track_get_path(i)) == "Attack":
				if smash_anim.track_get_key_count(i) > 0 \
						and smash_anim.method_track_get_name(i, 0) == &"smash_cell":
					has_smash_track = true
	_check(has_smash_track, "smash_left 动画里有 Attack.smash_cell() 轨道")
	_check(_z.z_index >= _ctx.grid.z_zombie(_z.line, 0) + BattleGrid.Z_PART_SPAN,
		"巨人整体抬高 z（电线杆不被普通僵尸手遮挡，z=%d）" % _z.z_index)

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
		var imp2: Node2D = z2.get_node_or_null("Point/anim/imp") as Node2D
		var before: int = _ctx.registry.count_kind(GameEnums.KIND_ZOMBIE)
		if thr2 != null:
			thr2.emit_at()
		_check(imp2 != null and not imp2.visible, "小鬼扔出后 imp 容器隐藏")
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


func _count_drops() -> int:
	var n := 0
	for c in _ctx.entity_root.get_children():
		if c is DropPiece:
			n += 1
	return n


func _newest_drop() -> DropPiece:
	var found: DropPiece = null
	for c in _ctx.entity_root.get_children():
		if c is DropPiece:
			found = c as DropPiece
	return found


func _finish() -> void:
	set_process(false)
	print("=== 巨人僵尸回归 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	get_tree().quit(0 if _fail.is_empty() else 1)
