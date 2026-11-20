extends Node

## 防具标志位回归（headless，场景模式）：
##   godot --headless --path <项目> res://tests/armor_flag_test.tscn
##
## 守的是「抄 P01 的那套 ARMOR_METHOD_FLAGS」：
##   1. 位值与 PvZ_HE 逐位对齐（200 / 216 / 68 / 212 可直接对照 .tres）
##   2. 数据表里的 flags：路障非金属、铁桶金属
##   3. **槽位过滤**：抛射物（armor_slots 不含 SHIELD）越过手持盾，直射弹打盾
##   4. **材质只管能不能被吸**：metal_layers() / has_metal() 与伤害无关
##   5. 行为位：INVINCIBLE / PASSDAMAGE / ABSORBOVERFLOW / CANT_PENETRATE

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
	var z: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 2, 320.0)
	await get_tree().process_frame
	await _run(z)
	_finish()


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass.append(label)
	else:
		_fail.append(label)


## 造一层测试防具（不碰美术：parts 空，_refresh / _spawn_drop 都会安全跳过）。
func _layer(armor: ArmorComponent, flags: int, hp: float) -> ArmorComponent.Layer:
	var d: ArmorDefinition = ArmorDefinition.new()
	d.id = &"test"
	d.max_hp = hp
	d.flags = flags
	var l: ArmorComponent.Layer = ArmorComponent.Layer.new()
	l.data = d
	l.hp = hp
	armor.layers.append(l)
	return l


func _hit(slots: int, amount: float) -> HitInfo:
	var h: HitInfo = HitInfo.make(amount, GameEnums.DamageKind.NORMAL, null)
	h.armor_slots = slots
	return h


func _run(z: ZombieBase) -> void:
	# ---------- 1. 位值与 P01 对齐 ----------
	_check(GameEnums.ARMOR_FLAG_DEFAULT == 200,
		"默认标志 = 头戴+可损+可掉 = 200（P01 路障同值）")
	_check((GameEnums.ARMOR_FLAG_DEFAULT | GameEnums.ArmorFlag.METALLIC) == 216,
		"铁桶标志 = 216（P01 铁桶同值）")
	_check((GameEnums.ArmorFlag.SHIELD | GameEnums.ArmorFlag.DAMAGEABLE) == 68,
		"报纸标志 = 68（P01 报纸同值，非金属）")
	_check((GameEnums.ArmorFlag.SHIELD | GameEnums.ArmorFlag.METALLIC
		| GameEnums.ArmorFlag.DAMAGEABLE | GameEnums.ArmorFlag.DROPABLE) == 212,
		"铁门标志 = 212（P01 铁门同值）")
	_check(GameEnums.ARMOR_SLOT_MASK == 14, "三槽掩码 = BODY|SHIELD|HELM = 14")
	_check(GameEnums.ARMOR_SLOT_LOB == 10 and (GameEnums.ARMOR_SLOT_LOB
		& GameEnums.ArmorFlag.SHIELD) == 0,
		"投手可打槽 = 头盔+本体 = 10，**不含手持盾**")

	# ---------- 2. 数据表 ----------
	var cone: ArmorDefinition = GameData.get_armor(&"cone")
	_check(cone != null and cone.flags == 200 and not cone.is_metal(),
		"数据表：路障 200 且非金属（磁力菇吸不走）")
	var bucket: ArmorDefinition = GameData.get_armor(&"bucket")
	_check(bucket != null and bucket.flags == 216 and bucket.is_metal(),
		"数据表：铁桶 216 且是金属（磁力菇吸得走）")
	_check(bucket != null and bucket.slot_mask() == GameEnums.ArmorFlag.HELM,
		"数据表：铁桶的槽位是 HELM")

	# ---------- 3. 子弹数据：投手越盾写在哪 ----------
	var pea: ProjectileDefinition = GameData.get_projectile(&"pea")
	_check(pea != null and pea.armor_slots == GameEnums.ARMOR_SLOT_MASK,
		"豌豆 = 三槽全开（会先打手持盾）")
	var cab: ProjectileDefinition = GameData.get_projectile(&"cabbage")
	_check(cab != null and cab.armor_slots == GameEnums.ARMOR_SLOT_LOB,
		"卷心菜投手 = HELM|BODY（越过手持盾）")
	_check(cab != null and not cab.armor_slots & GameEnums.ArmorFlag.SHIELD,
		"卷心菜的 armor_slots 里没有 SHIELD 位")

	# ---------- 4. 槽位过滤（核心） ----------
	var armor: ArmorComponent = z.armor
	_check(armor != null, "普通僵尸带 ArmorComponent（统一僵尸场景）")
	if armor == null:
		return

	armor.layers.clear()
	armor.overflow_damage = false
	var shield: ArmorComponent.Layer = _layer(armor,
		GameEnums.ArmorFlag.SHIELD | GameEnums.ArmorFlag.DAMAGEABLE, 260.0)

	var straight: ArmorComponent.Result = armor.absorb(_hit(GameEnums.ARMOR_SLOT_MASK, 100.0), 100.0)
	_check(is_equal_approx(straight.to_body, 0.0),
		"直射弹：伤害被手持盾吃光，不落到本体")
	_check(is_equal_approx(shield.hp, 160.0),
		"直射弹：盾掉 100（260 → 160）")

	var lob: ArmorComponent.Result = armor.absorb(
		_hit(GameEnums.ARMOR_SLOT_LOB, 100.0), 100.0)
	_check(is_equal_approx(lob.to_body, 100.0),
		"投手弹：**整层跳过手持盾**，100 全额落到本体")
	_check(is_equal_approx(shield.hp, 160.0),
		"投手弹：盾血一点没掉（仍 160）—— 这就是“打不到铁门”")

	# 端到端：走 DamageSystem，确认本体真的掉血
	var before: float = z.health.hp
	var report: DamageReport = DamageSystem.resolve(z, _hit(GameEnums.ARMOR_SLOT_LOB, 100.0))
	_check(report.dealt > 0.0 and is_equal_approx(z.health.hp, before - report.dealt),
		"端到端：投手命中经 DamageSystem 扣到本体（%.0f → %.0f）" % [before, z.health.hp])

	# ---------- 5. 材质：只服务“能不能被吸” ----------
	armor.layers.clear()
	_layer(armor, GameEnums.ArmorFlag.HELM | GameEnums.ArmorFlag.DAMAGEABLE, 370.0)
	var metal: ArmorComponent.Layer = _layer(armor,
		GameEnums.ArmorFlag.HELM | GameEnums.ArmorFlag.METALLIC, 1100.0)
	_check(armor.has_metal(), "has_metal()：一层金属即返回 true")
	_check(armor.metal_layers().size() == 1 and armor.metal_layers()[0] == metal,
		"metal_layers()：只挑出金属那一层（塑料层不算）")

	# 金属不影响伤害：同样一发打在最外层塑料上
	var plastic_hit: ArmorComponent.Result = armor.absorb(
		_hit(GameEnums.ARMOR_SLOT_MASK, 50.0), 50.0)
	_check(is_equal_approx(plastic_hit.to_body, 0.0),
		"材质不参与伤害：最外层是塑料照样先吃伤害")

	# ---------- 6. 行为位 ----------
	armor.layers.clear()
	_layer(armor, GameEnums.ArmorFlag.HELM | GameEnums.ArmorFlag.INVINCIBLE, 100.0)
	_check(is_equal_approx(armor.absorb(_hit(GameEnums.ARMOR_SLOT_MASK, 999.0), 999.0).to_body, 0.0),
		"INVINCIBLE：整层吞掉伤害，连溢出都没有")

	armor.layers.clear()
	var pass_layer: ArmorComponent.Layer = _layer(armor,
		GameEnums.ArmorFlag.SHIELD | GameEnums.ArmorFlag.PASSDAMAGE, 500.0)
	var pass_res: ArmorComponent.Result = armor.absorb(
		_hit(GameEnums.ARMOR_SLOT_MASK, 80.0), 80.0)
	_check(is_equal_approx(pass_res.bypass, 80.0) and is_equal_approx(pass_layer.hp, 420.0),
		"PASSDAMAGE：同一发同时打本层（500→420）和本体（bypass=80）")

	armor.layers.clear()
	_layer(armor, GameEnums.ArmorFlag.HELM | GameEnums.ArmorFlag.ABSORBOVERFLOW, 10.0)
	armor.overflow_damage = true
	_check(is_equal_approx(armor.absorb(_hit(GameEnums.ARMOR_SLOT_MASK, 100.0), 100.0).to_body, 0.0),
		"ABSORBOVERFLOW：即使开了 overflow_damage 也吞掉溢出")
	armor.overflow_damage = false

	armor.layers.clear()
	_layer(armor, GameEnums.ArmorFlag.HELM | GameEnums.ArmorFlag.CANT_PENETRATE, 300.0)
	_check(armor.blocks_penetration(), "CANT_PENETRATE：blocks_penetration() = true")

	# 没配槽位的层：谁都打不到（配置错误要能被测出来，而不是静默吃伤害）
	armor.layers.clear()
	_layer(armor, GameEnums.ArmorFlag.METALLIC, 300.0)
	_check(is_equal_approx(armor.absorb(_hit(GameEnums.ARMOR_SLOT_MASK, 60.0), 60.0).to_body, 60.0),
		"没配槽位的层不会被命中（伤害原样落到本体）")

	armor.layers.clear()


func _finish() -> void:
	set_process(false)
	print("=== 防具标志位回归 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	get_tree().quit(0 if _fail.is_empty() else 1)
