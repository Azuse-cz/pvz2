extends Node

## 旗帜波僵尸回归：每面旗 1 只、行随机；只有最后一波可能 2 只。

var _passed: int = 0
var _failed: int = 0


func _ready() -> void:
	var battle: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(battle)
	var no_picks: Array[StringName] = []
	battle.start_battle(no_picks)
	await get_tree().process_frame

	var lv: LevelDefinition = battle.level
	_check(lv.has_module(&"flag_zombie"), "level_1 启用 flag_zombie 模块")
	var mod := battle.level_modules.get_module(&"flag_zombie") as FlagZombieModule
	_check(mod != null and mod.zombie_id == &"zombie_flag",
		"模块按关卡参数装配 zombie_flag")
	var lv_flags: Array[int] = lv.flag_wave_numbers()
	_check(lv_flags == [3, 5], "level_1 旗帜波计算 = [3, 5]（每 3 波 + 最后一波）")
	_check(lv.is_flag_wave(3) and lv.is_flag_wave(5) and not lv.is_flag_wave(2),
		"大波判定 = 第 3 / 5 波（interval=3）")
	_check(lv.is_last_flag_wave(5) and not lv.is_last_flag_wave(4),
		"只有第 5 波算最后一个旗帜波")
	var lv2: LevelDefinition = GameData.get_level(&"level_2")
	_check(lv2 != null and lv2.flag_wave_numbers() == [4, 8, 9],
		"level_2 旗帜波计算 = [4, 8, 9]（每 4 波 + 最后一波）")

	var n0: int = _flag_count(battle.ctx)
	battle.level_modules.on_wave_started(2, false, false)
	_check(_flag_count(battle.ctx) == n0, "非旗帜波不刷旗帜僵尸")

	mod.double_chance = 0.0
	battle.level_modules.on_wave_started(3, true, false)
	_check(_flag_count(battle.ctx) == n0 + 1, "普通旗帜波固定 1 只")

	mod.double_chance = 1.0
	var n1: int = _flag_count(battle.ctx)
	battle.level_modules.on_wave_started(5, true, lv.is_last_flag_wave(5))
	_check(_flag_count(battle.ctx) == n1 + 2, "最后一个旗帜波按概率最多 2 只")

	var rows: Array[int] = _last_flag_rows(battle.ctx, 2)
	_check(rows.size() == 2 and rows[0] != rows[1],
		"最后两只看不同行（%s）" % str(rows))
	var rows_ok: bool = true
	for r: int in rows:
		if r < 1 or r > battle.ctx.grid.rows:
			rows_ok = false
	_check(rows_ok, "旗帜僵尸行号在 1~%d" % battle.ctx.grid.rows)

	# 旗帜僵尸的断臂容器：初始正常外臂显示 / 骨头隐藏，跌破 0.5 反过来。
	var flag: ZombieBase = battle.ctx.spawn_zombie(&"zombie_flag", 5, 300.0)
	await get_tree().process_frame
	var art: Node = flag.visual.sprite
	var arm := _find(art, &"part_arm_outer")
	var bone := _find(art, &"part_arm_outer_break")
	_check(arm != null and bone != null and arm.visible and not bone.visible,
		"旗帜僵尸初始：外臂显示 / 断臂骨头隐藏")
	battle.ctx.deal_damage(flag, HitInfo.make(flag.health.max_hp * 0.6,
		GameEnums.DamageKind.NORMAL, null))
	await get_tree().process_frame
	_check(not arm.visible and bone.visible, "旗帜僵尸断臂后：外臂隐藏 / 骨头显示")

	print("=== %d/%d ===" % [_passed, _passed + _failed])
	get_tree().quit(0 if _failed == 0 else 1)


func _flag_count(ctx: BattleContext) -> int:
	var n: int = 0
	for e in ctx.registry.all():
		var z := e as ZombieBase
		if z != null and z.data != null and z.data.id == &"zombie_flag":
			n += 1
	return n


func _last_flag_rows(ctx: BattleContext, take: int) -> Array[int]:
	var rows: Array[int] = []
	for e in ctx.registry.all():
		var z := e as ZombieBase
		if z != null and z.data != null and z.data.id == &"zombie_flag":
			rows.append(z.line)
	if rows.size() > take:
		rows = rows.slice(rows.size() - take)
	return rows


func _find(root: Node, target: StringName) -> Node2D:
	for c in root.get_children():
		if c is Node2D and c.name == target:
			return c as Node2D
		var found := _find(c, target)
		if found != null:
			return found
	return null


func _check(ok: bool, what: String) -> void:
	if ok:
		_passed += 1
		print("  OK   " + what)
	else:
		_failed += 1
		print("  FAIL " + what)
