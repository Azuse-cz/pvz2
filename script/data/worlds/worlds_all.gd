extends RefCounted

## 世界数据表（世界 = 名称 + 舞台 + 关卡顺序 + 解锁前置）。
##
## **一张表就是全部数据**：一行一个世界，`id` 写在行里（唯一）。
## 关卡归属**只在这里写**（`level_ids` 的顺序 = 关卡顺序），
## `data/levels/<世界>/` 下的关卡 JSON 不写 world_id。
##
## 加一个世界：
##   1. `stages_all.gd` 里先有它的舞台（背景 / 网格 / 推车皮肤）；
##   2. 在 `data/levels/<世界>/` 下加关卡 JSON，并登记到 `packs.gd` 的 `LEVEL_FILES`；
##   3. 这里加一行，`level_ids` 按关卡顺序列出，`unlock_after` 指前置世界。

## 选关地图底图（没有图的世界留空，界面退回程序化纸质地图）。
const MAP_EGYPT := preload("res://assets/art/ui/map/worldmap_egypt.png")

const ROWS := [
	{
		"id": &"modern",
		"name": "摩登世界",
		"stage_id": &"modern",
		"level_ids": [&"level_1", &"level_2"],
		# 选关地图节点位置（世界地图布局，不属于关卡数据）
		"level_map_pos": {
			&"level_1": Vector2(0.20, 0.64),
			&"level_2": Vector2(0.68, 0.42),
		},
		"unlock_after": &"",
		"order": 1,
		# 原版世界层预留字段（暂无运行时消费方）
		"starting_levels": [&"level_1"],
		"plants": [
			&"peashooter", &"sunflower", &"sunflower_twin", &"cabbagepult",
			&"ice_cabbagepult", &"snow_pea", &"bonkchoy", &"wallnut", &"potatomine",
		],
		"epic_target": &"level_2",
		# 原版世界展示字段（选关界面用，暂无玩法消费方）
		"intro": "阳光明媚的前院，从零开始学习布阵。",
		"description": "摩登世界是旅程的起点：白天、前院、基础僵尸。先熟悉阳光、卡片与草坪，再向更远的世界进发。",
		"difficulty": 1,
		# 暂无底图，走纸质兜底（有现代世界全景图后在这里填 map_background）
		# "map_background": null,
		# 选关界面的色块（天空 / 地面 / 强调色），纯表现
		"theme_sky": Color(0.45, 0.73, 0.92),
		"theme_ground": Color(0.35, 0.58, 0.26),
		"theme_accent": Color(1.0, 0.82, 0.30),
	},
	{
		"id": &"egypt",
		"name": "神秘埃及",
		"stage_id": &"egypt",
		"level_ids": [&"level_egypt_1", &"level_egypt_2"],
		# 选关地图节点位置（世界地图布局，不属于关卡数据）
		"level_map_pos": {
			&"level_egypt_1": Vector2(0.24, 0.60),
			&"level_egypt_2": Vector2(0.66, 0.38),
		},
		"unlock_after": &"modern",     # 摩登世界最后一关通关后解锁
		"order": 2,
		# 原版世界层预留字段（暂无运行时消费方）
		"starting_levels": [&"level_egypt_1"],
		"plants": [&"cabbagepult", &"ice_cabbagepult"],
		"epic_target": &"level_egypt_2",
		# 原版世界展示字段（选关界面用，暂无玩法消费方）
		"intro": "黄沙下的古老墓园，木乃伊正沿沙丘逼近。",
		"description": "神秘埃及是第一个正式冒险世界：墓碑、沙尘暴与成群的木乃伊。投手能越过墓碑砸到后排，记得留好减速。",
		"difficulty": 2,
		"theme_sky": Color(0.93, 0.64, 0.35),
		"theme_ground": Color(0.76, 0.55, 0.29),
		"theme_accent": Color(0.28, 0.73, 0.72),
		"map_background": MAP_EGYPT,
	},
]


## 查表：按 id 取一行（没有返回空字典）。运行时请走 GameData。
static func get_row(id: StringName) -> Dictionary:
	for row: Dictionary in ROWS:
		if row["id"] == id:
			return row
	return {}


## 数据包契约：把表转成类型化数组（字段名在这里与 Definition 对齐）。
static func create_entries() -> Array[WorldDefinition]:
	var out: Array[WorldDefinition] = []
	for row: Dictionary in ROWS:
		var w: WorldDefinition = WorldDefinition.new()
		w.check_row_keys("worlds", row)
		w.id = row["id"]
		w.display_name = row["name"]
		w.stage_id = row["stage_id"]
		var ids: Array[StringName] = []
		for lid in row.get("level_ids", []):
			ids.append(StringName(lid))
		w.level_ids = ids
		# 关卡节点位置：键 = 关卡 id，值 = 归一化坐标
		var pos_map: Dictionary[StringName, Vector2] = {}
		var raw_positions: Dictionary = row.get("level_map_pos", {})
		for raw_key: Variant in raw_positions:
			var pos: Vector2 = raw_positions[raw_key]
			pos_map[StringName(str(raw_key))] = pos
		w.level_map_pos = pos_map
		w.unlock_after = row.get("unlock_after", &"")
		w.order = int(row.get("order", 0))
		# 原版世界层预留字段：原样保存，暂无运行时消费方。
		var starts: Array[StringName] = []
		for sid in row.get("starting_levels", []):
			starts.append(StringName(sid))
		w.starting_levels = starts
		var plants: Array[StringName] = []
		for pid in row.get("plants", []):
			plants.append(StringName(pid))
		w.plants = plants
		w.epic_target = StringName(row.get("epic_target", &""))
		w.intro = row.get("intro", "")
		w.description = row.get("description", "")
		w.difficulty = int(row.get("difficulty", 0))
		# 配色必填：缺了就在构建期报错，不让界面静默拿默认色顶替（否则新世界看起来像旧世界）。
		w.theme_sky = row["theme_sky"]
		w.theme_ground = row["theme_ground"]
		w.theme_accent = row["theme_accent"]
		w.map_background = row.get("map_background", null)
		out.append(w)
	out.sort_custom(func(a: WorldDefinition, b: WorldDefinition) -> bool:
		return a.order < b.order)
	return out
