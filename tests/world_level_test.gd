extends Node

## 世界 / 关卡 MVP 回归（headless，场景模式）：
##   godot --headless --path <项目> res://tests/world_level_test.tscn
##
## 验证三件事：
##   1. **数据一致性**：世界表 → 舞台 / 关卡都真实存在，关卡归属唯一；
##   2. **解锁规则**：首关默认解锁、通关解锁下一关、前置世界最后一关通关解锁下个世界；
##   3. **进度存档**：标记 → 存盘 → 重新读取（往返）不丢；版本不符按新档处理。

var _pass: Array[String] = []
var _fail: Array[String] = []


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass.append(label)
	else:
		_fail.append(label)


func _ready() -> void:
	var gd: Node = get_node_or_null("/root/GameData")
	var gp: Node = get_node_or_null("/root/GameProgress")
	_check(gd != null and gp != null, "GameData / GameProgress Autoload 存在")
	if gd == null or gp == null:
		_finish()
		return
	if not gd.is_loaded():
		_check(gd.reload(), "GameCatalog 可加载")

	# 存一份原进度，测试结束还原（不污染玩家存档）
	var backup: Dictionary = gp.cleared.duplicate()

	_test_data(gd)
	_test_plantfood_sources()
	_test_unlock(gd, gp)
	_test_save_roundtrip(gp)

	gp.cleared = backup
	gp.save_progress()
	_finish()


# ------------------------------------------------------------------
# 1. 数据一致性
# ------------------------------------------------------------------

func _test_data(gd: Node) -> void:
	var worlds: Array = gd.get_all_worlds()
	_check(worlds.size() >= 2, "世界表至少 2 个世界（实际 %d）" % worlds.size())

	var seen_levels: Dictionary = {}
	var order_ok := true
	var prev_order := -1
	for w in worlds:
		if w.order < prev_order:
			order_ok = false
		prev_order = w.order
		_check(gd.get_stage(w.stage_id) != null,
			"世界 %s 的舞台 %s 存在" % [w.id, w.stage_id])
		_check(not w.level_ids.is_empty(), "世界 %s 至少 1 关" % w.id)
		for lid in w.level_ids:
			_check(gd.get_level(lid) != null, "世界 %s 的关卡 %s 存在" % [w.id, lid])
			_check(not seen_levels.has(lid), "关卡 %s 只归属一个世界" % lid)
			seen_levels[lid] = true
			var lv = gd.get_level(lid)
			if lv != null:
				_check(gd.get_stage(lv.map_id) != null,
					"关卡 %s 的地图 %s 存在" % [lid, lv.map_id])
				_check(not lv.waves.is_empty(), "关卡 %s 有波次" % lid)
		# 解锁前置必须是一个真实存在的世界（空 = 默认解锁）
		if w.unlock_after != &"":
			_check(gd.get_world(w.unlock_after) != null,
				"世界 %s 的前置世界 %s 存在" % [w.id, w.unlock_after])
		# 原版世界层预留字段：结构必须自洽（暂无运行时消费方）
		_check(not w.starting_levels.is_empty() and w.level_ids.has(w.starting_levels[0]),
			"世界 %s 的 STARTINGLEVELS 指向本世界关卡" % w.id)
		_check(w.epic_target != &"" and w.level_ids.has(w.epic_target),
			"世界 %s 的 EPIC_TARGET 指向本世界关卡" % w.id)
		_check(not w.intro.is_empty() and not w.description.is_empty(),
			"世界 %s 有展示简介与描述" % w.id)
		_check(w.difficulty > 0, "世界 %s 的展示难度为正" % w.id)
	_check(order_ok, "世界按 order 递增排列")

	# 原版舞台层预留字段：LawnProps 有必备键，BoardGridMaps 与网格同形。
	for st in gd.get_all_stages():
		_check(st.lawn_props.has("default_zombie_pool") and st.lawn_props.has("is_at_night")
			and st.lawn_props.has("gravestone_type"),
			"舞台 %s 有预留 LawnProps" % st.id)
		var grid_ok: bool = st.board_grid_maps.size() == st.rows
		if grid_ok:
			for raw_row: Variant in st.board_grid_maps:
				if not (raw_row is Array) or (raw_row as Array).size() != st.columns:
					grid_ok = false
					break
		_check(grid_ok, "舞台 %s 的预留 BoardGridMaps 是 %d×%d"
			% [st.id, st.rows, st.columns])

	# 反查：每个世界第一关都能反查回它的世界
	for w in worlds:
		if not w.level_ids.is_empty():
			_check(gd.world_of_level(w.level_ids[0]) == w.id,
				"world_of_level(%s) = %s（反查一致）" % [w.level_ids[0], w.id])


## 叶绿素来源只由关卡数据精确声明：initial_plants 第 4 项 / 波次条目的 plantfood。
func _test_plantfood_sources() -> void:
	var path := "user://_plantfood_source_test.json"
	var raw: Dictionary = {
		"id": "plantfood_source_test",
		"name": "叶绿素来源测试",
		"stage_module": "modern",
		"loot": "default",
		"first_reward_type": "none",
		"initial_plants": [["sunflower", 1, 1, true]],
		"waves": {
			"wave_count": 1,
			"flag_wave_interval": 0,
			"dynamic_zombies": [
				{"point_increment_per_wave": 10, "starting_points": 50, "starting_wave": 1,
					"zombie_pool": ["zombie_basic"]},
			],
			"wave_1": [
				{"at": 1.0, "zombies": [{"type": "zombie_basic", "row": 1, "plantfood": true}]},
				{"at": 2.0, "zombies": [{"type": "zombie_basic", "row": 2}]},
			],
		},
	}
	var file := FileAccess.open(path, FileAccess.WRITE)
	_check(file != null, "可写临时关卡 JSON")
	if file == null:
		return
	file.store_string(JSON.stringify(raw))
	file.close()

	var errors: Array[String] = []
	var levels := LevelLoader.load_files([path], errors)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_check(errors.is_empty() and levels.size() == 1, "带叶绿素来源的关卡可解析")
	if levels.is_empty():
		return
	var lv: LevelDefinition = levels[0]
	_check(lv.pre_plants.size() == 1 and lv.pre_plants[0].plantfood,
		"initial_plants 第 4 项 = 开局开大")
	_check(lv.waves.size() == 2 and lv.waves[0].carries_plantfood
		and not lv.waves[1].carries_plantfood,
		"波次条目的 plantfood 精确标记携带者")
	_check(lv.loot_key == &"default" and lv.first_reward_type == &"none",
		"预留 Loot / FirstRewardType 放行")
	_check(lv.dynamic_zombies.size() == 1
		and int(lv.dynamic_zombies[0]["starting_points"]) == 50,
		"预留 DynamicZombies 放行")


# ------------------------------------------------------------------
# 2. 解锁规则
# ------------------------------------------------------------------

func _test_unlock(gd: Node, gp: Node) -> void:
	gp.cleared.clear()
	var worlds: Array = gd.get_all_worlds()
	var first: WorldDefinition = worlds[0]
	var second: WorldDefinition = worlds[1]

	_check(gp.is_world_unlocked(first.id), "第一个世界默认解锁")
	_check(gp.is_level_unlocked(first.level_ids[0]), "世界第一关默认解锁")
	if first.level_ids.size() >= 2:
		_check(not gp.is_level_unlocked(first.level_ids[1]), "第二关初始锁定")

	# 通关第一关 → 下一关解锁
	gp.mark_cleared(first.level_ids[0])
	if first.level_ids.size() >= 2:
		_check(gp.is_level_unlocked(first.level_ids[1]), "通关第一关后第二关解锁")
	if first.level_ids.size() >= 3:
		_check(not gp.is_level_unlocked(first.level_ids[2]), "第三关仍锁定（只解锁下一关）")

	# 第二个世界：前置世界没通关完 → 锁定
	gp.cleared.clear()
	_check(not gp.is_world_unlocked(second.id), "第二个世界初始锁定")

	# 把前置世界除最后一关外全通关 → 仍锁定
	var prev_first: WorldDefinition = gd.get_world(second.unlock_after)
	for i in range(prev_first.level_ids.size() - 1):
		gp.cleared[prev_first.level_ids[i]] = true
	_check(not gp.is_world_unlocked(second.id), "前置世界未全通时下个世界仍锁定")

	# 通关前置世界最后一关 → 解锁
	gp.cleared[prev_first.level_ids[prev_first.level_ids.size() - 1]] = true
	_check(gp.is_world_unlocked(second.id), "前置世界全通后下个世界解锁")
	_check(gp.is_level_unlocked(second.level_ids[0]), "解锁世界的第一关可直接进")

	# 世界全通标记
	_check(not gp.is_world_cleared(second.id), "未通关的世界不算全通")
	for lid in second.level_ids:
		gp.cleared[lid] = true
	_check(gp.is_world_cleared(second.id), "全部通关后世界标记为全通")


# ------------------------------------------------------------------
# 3. 存档往返
# ------------------------------------------------------------------

func _test_save_roundtrip(gp: Node) -> void:
	gp.cleared.clear()
	gp.mark_cleared(&"level_1")           # mark_cleared 内部会存盘
	gp.cleared.clear()
	gp.load_progress()                     # 从磁盘重新读
	_check(gp.cleared.has(&"level_1"), "进度存盘后重新读取仍在（level_1）")

	# 版本不符：写一个旧版本存档 → 读取应忽略（按新档）而不是崩
	var bad := ConfigFile.new()
	bad.set_value("meta", "version", 0)
	bad.set_value("progress", "cleared", ["level_2"])
	var bad_path := "user://progress_test_bad.cfg"
	bad.save(bad_path)
	gp.load_progress(bad_path)
	_check(gp.cleared.is_empty(), "版本不符的存档被忽略（按新档处理，不崩）")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(bad_path))


func _finish() -> void:
	print("=== 世界 / 关卡 MVP 测试 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	get_tree().quit(0 if _fail.is_empty() else 1)
