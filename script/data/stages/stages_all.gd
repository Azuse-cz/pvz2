extends RefCounted

## 世界舞台数据表（地图 = 背景 + 草坪贴图 + 取景 + 网格）。
##
## **一张表就是全部数据**：一行一个舞台，`id` 写在行里（唯一）。
## 关卡通过 `LevelDefinition.map_id` 指向这里的 `id`（`level_1` → `modern`）。
##
## 加一个世界：
##   1. 贴图丢进 `assets/stage/<世界>/`；
##   2. 在 ROWS 里加一行（`background` / `tiles` 用 preload，写错在解析期就报）；
##   3. 量新贴图的棋盘像素矩形，换算成 `origin` / `cell_size`（方法见接手文档 §7.5）；
##   4. 关卡表的 `map_id` 指过来。
## **不需要**新建任何场景文件 —— 舞台结构固定写在 `battle.tscn` 的 `Stage` 节点里。
##
## 世界只负责“长什么样”；玩法事件（沙尘暴 / 墓碑雨…）不挂在这里，
## 而是写成独立事件、由关卡 `events` 调用（见 `script/data/events/events_all.gd`）。

const BG_MODERN := preload("res://assets/stage/modern/Modern.png")
const TILES_MODERN := preload("res://assets/stage/modern/Row 05.png")
## 小推车皮肤：换皮不换属性（纯视觉，玩法数值在小推车预制体里）。
const SKIN_MOWER_MODERN := preload("res://scenes/mower/mower_modern.tscn")
const SKIN_MOWER_EGYPT := preload("res://scenes/mower/mower_egypt.tscn")

## 小推车皮肤注册表：**键 → 美术场景**。
## 舞台行的 `mower_skin` 写键名，`create_entries` 查这张表解析成
## `StageDefinition.mower_scene`（运行时仍拿 PackedScene，业务层不用认识注册表）。
## 换皮 = 改舞台那一行的键；加一辆新车 = 这里加一行。
const MOWER_SKINS: Dictionary[StringName, PackedScene] = {
	&"modern": SKIN_MOWER_MODERN,
	&"egypt": SKIN_MOWER_EGYPT,
}

## 埃及：**背景和草坪在一张图里**（单图格式）—— tiles 留空即可，
## StageView 会整层隐藏 LawnTiles。网格参数是从原图量出来的估算值
## （草坪矩形 x 1036→2546、y 366→1390，9 列 5 行 → 格 ≈168×205），
## 用指令 `debug grid` / `debug spawn` 对着看，偏差就改这几个数字。

const ROWS := [
	{
		"id": &"modern",
		"name": "摩登世界 · 白天",
		# --- 外观 ---
		"background": BG_MODERN,
		"background_offset": Vector2.ZERO,
		"tiles": TILES_MODERN,
		"tiles_offset": Vector2(-170, 130),
		# --- 取景 ---
		"camera_position": Vector2(-296, 6),
		"camera_zoom": 0.5,
		# --- 草坪网格（从 Row 05.png 量出来的，改贴图必须重新量）---
		"columns": 9,
		"rows": 5,
		"cell_size": Vector2(164, 191.4),
		"origin": Vector2(-909.5, -358),
		"stand_ratio": 0.8,
		"defeat_offset_cells": 1.83,
		# --- 小推车（皮肤键 + 第一行待命位，其余行按行距递推）---
		"mower_skin": &"modern",
		"mower_pos": Vector2(-985, -188),
		# --- 生成点（第一行僵尸出生点，其余行按行距递推）---
		"zombie_spawn_pos": Vector2(1107, -206),
		# --- 音频：地图默认 BGM（关卡 JSON 的 music 可覆盖）---
		"music": &"modern_battle",
		# --- 原版舞台层预留（暂无运行时消费方）---
		"lawn_props": {
			"music": &"modern_battle",
			"is_at_night": false,
			"default_zombie_pool": [
				&"zombie_basic", &"zombie_cone", &"zombie_bucket", &"zombie_newspaper",
			],
			"gravestone_type": &"",
			"mower_skin": &"modern",
		},
		# 0 = 可种，-1 = 阻挡（原版 BoardGridMapProps.Values）
		"board_grid_maps": [
			[0, 0, 0, 0, 0, 0, 0, 0, 0],
			[0, 0, 0, 0, 0, 0, 0, 0, 0],
			[0, 0, 0, 0, 0, 0, 0, 0, 0],
			[0, 0, 0, 0, 0, 0, 0, 0, 0],
			[0, 0, 0, 0, 0, 0, 0, 0, 0],
		],
	},
	{
		"id": &"egypt",
		"name": "神秘埃及",
		# --- 外观：单图格式（草坪画在背景里，tiles 留空）---
		"background": preload("res://assets/stage/egypt/EgyptStage.png"),
		"background_offset": Vector2.ZERO,
		"tiles": null,
		"tiles_offset": Vector2.ZERO,
		# --- 取景 ---
		# 背景 Sprite2D 居中：世界原点 = 图中心。Modern.png 与 EgyptStage.png
		# 同为 3949x1536、草坪在原图里位置一致，所以网格/取景先沿用 modern，
		# 有偏差用 `debug grid` / `debug spawn` 对着原图像素微调下面几个数字。
		"camera_position": Vector2(-296, 6),
		"camera_zoom": 0.5,
		# --- 草坪网格 ---
		"columns": 9,
		"rows": 5,
		"cell_size": Vector2(164, 191.4),
		"origin": Vector2(-909.5, -358),
		"stand_ratio": 0.8,
		"defeat_offset_cells": 1.83,
		# --- 小推车（皮肤键 + 第一行待命位，其余行按行距递推）---
		"mower_skin": &"egypt",
		"mower_pos": Vector2(-985, -188),
		# --- 生成点（第一行僵尸出生点，其余行按行距递推）---
		"zombie_spawn_pos": Vector2(1107, -206),
		# --- 音频：地图默认 BGM（关卡 JSON 的 music 可覆盖）---
		"music": &"egypt_battle",
		# --- 原版舞台层预留（暂无运行时消费方）---
		"lawn_props": {
			"music": &"egypt_battle",
			"is_at_night": false,
			"default_zombie_pool": [
				&"zombie_basic", &"zombie_flag", &"zombie_cone", &"zombie_bucket",
			],
			"gravestone_type": &"tombstone",
			"mower_skin": &"egypt",
		},
		# 0 = 可种，-1 = 阻挡（原版 BoardGridMapProps.Values）
		"board_grid_maps": [
			[0, 0, 0, 0, 0, 0, 0, 0, 0],
			[0, 0, 0, 0, 0, 0, 0, 0, 0],
			[0, 0, 0, 0, 0, 0, 0, 0, 0],
			[0, 0, 0, 0, 0, 0, 0, 0, 0],
			[0, 0, 0, 0, 0, 0, 0, 0, 0],
		],
	},
]


## 查表：按 id 取一行（没有返回空字典）。运行时请走 GameData。
static func get_row(id: StringName) -> Dictionary:
	for row: Dictionary in ROWS:
		if row["id"] == id:
			return row
	return {}


## 数据包契约：把表转成类型化数组（字段名在这里与 Definition 对齐）。
static func create_entries() -> Array[StageDefinition]:
	var out: Array[StageDefinition] = []
	for row: Dictionary in ROWS:
		var st: StageDefinition = StageDefinition.new()
		st.check_row_keys("stages", row, PackedStringArray(["mower_skin"]))
		st.id = row["id"]
		st.display_name = row["name"]
		st.background = row.get("background")
		st.background_offset = row.get("background_offset", Vector2.ZERO)
		st.tiles = row.get("tiles")
		st.tiles_offset = row.get("tiles_offset", Vector2.ZERO)
		st.camera_position = row.get("camera_position", Vector2.ZERO)
		st.camera_zoom = row.get("camera_zoom", 1.0)
		st.columns = row.get("columns", 9)
		st.rows = row.get("rows", 5)
		st.cell_size = row.get("cell_size", Vector2(164, 191.4))
		st.origin = row.get("origin", Vector2.ZERO)
		st.stand_ratio = row.get("stand_ratio", 0.72)
		st.defeat_offset_cells = row.get("defeat_offset_cells", 3.2)
		st.mower_scene = MOWER_SKINS.get(row.get("mower_skin", &""), null)
		if st.mower_scene == null:
			var key: StringName = row.get("mower_skin", &"")
			if key == &"":
				push_warning("舞台 %s 没有 mower_skin，小推车沿用预制体里预挂的皮肤" % st.id)
			else:
				push_error("舞台 %s 的 mower_skin=%s 没在 MOWER_SKINS 里登记" % [st.id, key])
		st.mower_pos = row.get("mower_pos", Vector2.ZERO)
		st.zombie_spawn_pos = row.get("zombie_spawn_pos", Vector2.ZERO)
		st.music = row.get("music", st.music)
		# 原版舞台层预留：原样保存，暂无运行时消费方。
		st.lawn_props = (row.get("lawn_props", {}) as Dictionary).duplicate(true)
		st.board_grid_maps = (row.get("board_grid_maps", []) as Array).duplicate(true)
		out.append(st)
	return out
