extends Node

## 读报僵尸回归（headless）：
##   godot --headless --path <项目> res://tests/newspaper_test.tscn
##
## 覆盖：报纸防具 / 报纸完好动画 / 火焰点燃 / 碎纸狂暴（伤害与速度倍率）/
##       碎纸过渡与无报纸动画 / 断臂容器显隐。

var _pass: Array[String] = []
var _fail: Array[String] = []


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass.append(label)
	else:
		_fail.append(label)


func _ready() -> void:
	var gd: Node = get_node_or_null("/root/GameData")
	_check(gd != null and gd.has_zombie(&"zombie_newspaper"), "读报僵尸已登记")
	if gd == null:
		_finish()
		return

	var battle: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(battle)
	battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	var ctx: BattleContext = battle.ctx
	var picks: Array[StringName] = [&"sunflower"]
	battle.start_battle(picks)
	await get_tree().process_frame

	var z: NewspaperZombie = ctx.spawn_zombie(&"zombie_newspaper", 1) as NewspaperZombie
	_check(z != null, "读报僵尸可生成")
	if z == null:
		_finish()
		return
	await get_tree().process_frame

	_check(z.armor != null and is_equal_approx(z.armor.layer_hp(&"newspaper"), 800.0),
		"报纸防具血量 800（实际 %.0f）" % (z.armor.layer_hp(&"newspaper") if z.armor else -1.0))
	_check(z.visual != null and z.visual.current_animation() == &"walk_newspaper",
		"报纸完好时播 walk_newspaper（实际 %s）" % (z.visual.current_animation() if z.visual else "?"))
	var walk_node := z.chart.state_node(&"walk") if z.chart != null else null
	_check(walk_node != null and walk_node.anim == &"walk_newspaper",
		"StateNode.walk 也是 walk_newspaper（播完不会被切回无报纸 walk）")

	var fire_gate := z.get_node_or_null("Point/anim/newspaper_on_fire") as Node2D
	_check(fire_gate != null and not fire_gate.visible, "newspaper_on_fire 默认隐藏")

	# 二类防具：平射先打报纸，投掷跳过报纸打本体
	var body_before := z.health.hp
	var lob := HitInfo.make(10.0, GameEnums.DamageKind.NORMAL, null)
	lob.armor_slots = GameEnums.ARMOR_SLOT_LOB
	ctx.deal_damage(z, lob)
	_check(is_equal_approx(z.armor.layer_hp(&"newspaper"), 800.0)
		and is_equal_approx(z.health.hp, body_before - 10.0),
		"投掷跳过报纸：报纸 800 / 本体 -10（实际 %.0f / %.0f）"
		% [z.armor.layer_hp(&"newspaper"), z.health.hp])

	# 普通伤害（平射，默认三槽）不点燃，且先扣报纸
	ctx.deal_damage(z, HitInfo.make(10.0, GameEnums.DamageKind.NORMAL, null))
	await get_tree().process_frame
	_check(fire_gate != null and not fire_gate.visible, "普通伤害不点燃报纸")
	_check(is_equal_approx(z.armor.layer_hp(&"newspaper"), 790.0)
		and is_equal_approx(z.health.hp, body_before - 10.0),
		"平射先打报纸：报纸 790 / 本体不变（实际 %.0f / %.0f）"
		% [z.armor.layer_hp(&"newspaper"), z.health.hp])

	# 火焰伤害点燃，并且对报纸是 1.5 倍
	ctx.deal_damage(z, HitInfo.make(10.0, GameEnums.DamageKind.FIRE, null))
	await get_tree().process_frame
	_check(fire_gate != null and fire_gate.visible, "火焰伤害点燃 newspaper_on_fire")
	_check(z.armor != null and is_equal_approx(z.armor.layer_hp(&"newspaper"), 775.0),
		"火焰对报纸 1.5 倍（800-10-15=775，实际 %.1f）"
		% (z.armor.layer_hp(&"newspaper") if z.armor else -1.0))
	z.tick(maxf(z.fire_fx_time + 0.1, 0.2))
	_check(fire_gate != null and not fire_gate.visible, "点燃特效到时自动隐藏")

	# 打碎报纸（前面已打 25，这里补 775）
	var before_speed := z.move.speed if z.move != null else -1.0
	var before_dps := z.attack.dps if z.attack != null else -1.0
	ctx.deal_damage(z, HitInfo.make(775.0, GameEnums.DamageKind.NORMAL, null))
	z.tick(0.02)   # 让 _check_paper_broken 跑一帧
	_check(z.is_frenzied(), "报纸打碎后进入狂暴")
	_check(is_equal_approx(z._iframe_left, 0.25),
		"碎纸无敌帧 0.25s（实际 %.2f）" % z._iframe_left)
	_check(z.check_hit(HitInfo.make(100.0, GameEnums.DamageKind.NORMAL, null)) == false,
		"碎纸无敌帧：100 伤害被挡下")
	_check(z.check_hit(HitInfo.make(600.0, GameEnums.DamageKind.NORMAL, null)) == false,
		"碎纸无敌帧：累计 700 仍被挡下")
	_check(z.check_hit(HitInfo.make(500.0, GameEnums.DamageKind.NORMAL, null)) == true,
		"碎纸无敌帧：累计 1200 > 1000 → 无敌帧失效")
	_check(z.move != null and is_equal_approx(z.move.speed, before_speed * 4.0),
		"狂暴速度 ×4（%.2f → %.2f）" % [before_speed, z.move.speed if z.move else -1.0])
	_check(z.attack != null and is_equal_approx(z.attack.dps, before_dps * 4.0),
		"狂暴伤害 ×4（%.0f → %.0f）" % [before_dps, z.attack.dps if z.attack else -1.0])
	_check(z.chart != null and z.chart.current == &"paper_break",
		"碎纸瞬间进入 paper_break 过渡（实际 %s）" % (z.chart.current if z.chart else "?"))
	_check(z.visual != null and z.visual.current_animation() == &"newspaper_defeat",
		"过渡播 newspaper_defeat（实际 %s）" % (z.visual.current_animation() if z.visual else "?"))
	var ap := z.get_node_or_null("AnimationPlayer") as AnimationPlayer
	var pb := z.chart.state_node(&"paper_break") if z.chart != null else null
	_check(pb != null and pb.anim == &"newspaper_defeat" and ap != null
		and is_equal_approx(pb.auto_after, ap.get_animation(&"newspaper_defeat").length),
		"paper_break 兜底时长 = 动画长度（没有手写浮点）")
	_check(ap != null and ap.animation_finished.is_connected(Callable(z, &"_on_stage_anim_finished")),
		"碎纸过渡由 AnimationPlayer.animation_finished 驱动（播完即切）")

	z.tick(1.5)
	_check(z.chart != null and z.chart.current == &"walk", "过渡结束回到 walk")
	_check(z.visual != null and z.visual.current_animation() == &"walk",
		"狂暴后播无报纸 walk（实际 %s）" % (z.visual.current_animation() if z.visual else "?"))
	var walk_node_after := z.chart.state_node(&"walk") if z.chart != null else null
	_check(walk_node_after != null and walk_node_after.anim == &"walk",
		"狂暴后 StateNode.walk 切回 walk")

	# 本体掉到数据阈值以下 → 断臂容器切换（读当前表里的比例，别写死 66%）
	var zd_arm: ZombieDefinition = GameData.get_zombie(&"zombie_newspaper")
	var arm_ratio: float = 0.5
	if zd_arm != null and not zd_arm.body_stages.is_empty():
		arm_ratio = zd_arm.body_stages[0].threshold
	var to_arm_hp: float = z.health.max_hp * arm_ratio - 1.0
	ctx.deal_damage(z, HitInfo.make(maxf(1.0, z.health.hp - to_arm_hp), GameEnums.DamageKind.NORMAL, null))
	await get_tree().process_frame
	var arm := z.get_node_or_null("Point/anim/part_arm_outer") as Node2D
	var bone := z.get_node_or_null("Point/anim/part_arm_outer_break") as Node2D
	_check(arm != null and not arm.visible and bone != null and bone.visible,
		"断臂：隐藏外臂、显示骨头容器")

	battle.queue_free()
	await get_tree().process_frame
	_finish()


func _finish() -> void:
	print("=== 读报僵尸测试 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	get_tree().quit(0 if _fail.is_empty() else 1)
