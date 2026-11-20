extends Node

## 冒烟测试（headless，场景模式）：
##   godot --headless --path <项目> res://tests/smoke_test.tscn
##
## 通过标准：13 项检查全 OK（6 项战斗链路 + 7 项速率收口/减速）。

var _battle: Node = null
var _f: int = 0
var _max_frames: int = 1400          # headless 帧率高，按逻辑时间兜底
var _manual_done: bool = false
var _fail: Array[String] = []
var _pass: Array[String] = []


func _ready() -> void:
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	# 战斗默认停在选卡阶段（时钟暂停）；测试跳过面板直接开打
	var picks: Array[StringName] = [&"peashooter", &"sunflower", &"sunflower_twin"]
	_battle.start_battle(picks)
	# 给豌豆一个同行目标：波次节奏拉开后，8 秒内不一定有僵尸走到豌豆那行
	_battle.ctx.spawn_zombie(&"zombie_basic", 2, 320.0)


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass.append(label)
	else:
		_fail.append(label)


func _process(_d: float) -> void:
	_f += 1
	var ctx = _battle.ctx
	if ctx == null or ctx.clock == null:
		return

	# --- 稳定后做手动验证（波次已出怪、植物已开火）---
	if not _manual_done and ctx.clock.time > 8.0:
		_manual_done = true

		# 1. 预置植物生成
		var plants: Array = ctx.registry.of_kind(GameEnums.KIND_PLANT)
		_check(plants.size() >= 2, "预置植物已生成（%d 株）" % plants.size())

		# 2. 波次出怪
		var zombies: Array = ctx.registry.of_kind(GameEnums.KIND_ZOMBIE)
		_check(zombies.size() > 0 or ctx.wave_index > 0, "波次已推进（僵尸 %d）" % zombies.size())

		# 3. 植物开火
		_check(ctx.stats.shots_fired > 0, "植物开火（%d 发）" % ctx.stats.shots_fired)

		# 4. 对象池：每种子弹一个池（kind = "proj:<id>"），场景来自 Definition.scene
		var pea_def: ProjectileDefinition = GameData.get_projectile(&"pea")
		_check(pea_def != null and pea_def.scene != null
			and ctx.pool.is_registered(StringName("proj:pea")), "投射物走对象池（proj:pea）")

		# 5. 护甲吸收：cone 数据 → 370 血，打 100 全被护甲吃
		var probe: Node = null
		if zombies.size() > 0:
			probe = zombies[0]
		if probe == null:
			probe = ctx.factory.create_zombie(&"zombie_basic", 3, -100.0)
		if probe != null:
			var hp_before: float = probe.health.hp
			var rep: DamageReport = ctx.deal_damage(probe,
				HitInfo.make(100.0, GameEnums.DamageKind.NORMAL, null))
			var armor: ArmorComponent = probe.armor
			var armor_ate: bool = armor != null and armor.layers.size() > 0 \
				and (armor.layers[0].hp < armor.layers[0].data.max_hp or probe.health.hp == hp_before)
			_check(armor_ate or probe.health.hp < hp_before, "护甲/本体伤害链路生效")

		# 6. 命中产生了伤害（走物理盒或数学兜底，至少有一次）
		_check(ctx.stats.damage_dealt > 0, "命中造成伤害（%.0f）" % ctx.stats.damage_dealt)

		# --- 7~9：速率收口（减速对"所有单位"生效，且动画与位移同源）---
		# 僵尸走的是地面驱动（根运动）：位移读动画逐帧位移，所以减速只能压动画速率。
		# 这里验证"压一个倍率，动画/位移/逻辑节奏三头一起降"，不是量位移（headless 时序不稳）。
		var zchk: ZombieBase = null
		for e in zombies:
			if e != null and is_instance_valid(e) and (e as ZombieBase).is_targetable():
				zchk = e as ZombieBase
				break
		_check(zchk != null, "取到一只活僵尸做减速测试")
		if zchk != null:
			var v_before := zchk.visual.art_speed_scale()
			zchk.apply_slow(0.5, 3.0)
			_check(is_equal_approx(zchk.motion_rate(), 0.5),
				"减速后 motion_rate = 0.5（实际 %.2f）" % zchk.motion_rate())
			_check(is_equal_approx(zchk.visual.art_speed_scale(), v_before * 0.5),
				"动画速率同步减半（%.2f → %.2f）—— 根运动位移跟着慢" %
				[v_before, zchk.visual.art_speed_scale()])
			_check(is_equal_approx(zchk.action_rate(), zchk.rate * 0.5),
				"逻辑节奏同步减半（%.2f）" % zchk.action_rate())
			zchk.buffs.remove(&"slow")
			_check(is_equal_approx(zchk.visual.art_speed_scale(), v_before),
				"移除减速后速率复原（%.2f）" % zchk.visual.art_speed_scale())
			zchk.apply_freeze(1.0)
			_check(is_zero_approx(zchk.motion_rate()) and is_zero_approx(zchk.visual.art_speed_scale()),
				"冻结档：表观速率归零（动画停 → 轨道不动 → 位移为 0）")
			zchk.buffs.remove(&"frozen")

		# 植物吃同一套收口：不需要为"植物减速"另写代码
		var pchk: PlantBase = null
		for e in plants:
			if e != null and is_instance_valid(e) and (e as PlantBase).is_targetable():
				pchk = e as PlantBase
				break
		if pchk != null:
			var pv := pchk.visual.art_speed_scale()
			pchk.apply_slow(0.5, 2.0)
			_check(is_equal_approx(pchk.visual.art_speed_scale(), pv * 0.5),
				"植物也走同一条减速通道（%.2f → %.2f）" % [pv, pchk.visual.art_speed_scale()])
			pchk.buffs.remove(&"slow")

		_finish()
		return

	# 超时兜底
	if _f > _max_frames * 4:
		_check(false, "超时：逻辑时间 %.1f 秒" % ctx.clock.time)
		_finish()


func _finish() -> void:
	set_process(false)
	print("=== 冒烟测试 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	get_tree().quit(0 if _fail.is_empty() else 1)
