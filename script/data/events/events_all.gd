extends RefCounted

## 关卡事件数据表（事件 = 独立场景 + 默认参数，不绑定任何世界 / 背景）。
##
## **一张表就是全部数据**：一行一个事件，`id` 写在行里（唯一）。
##
## 新增事件：
##   1. 写事件场景（根脚本 `extends LevelEvent`），放 `scenes/events/`；
##   2. 在 ROWS 加一行：`id` / `name` / `scene` / `params`；
##   3. 关卡表的 `events` 里用 `[事件 id, 秒, {覆盖参数}]` 调用。
##
## 参数由事件自己解释；这里的值是**默认值**，关卡条目可以逐项覆盖。
## 玩法数值只写在这里（与其它数据表同一规则），事件脚本里只留 0 / 空兜底。

const SCENE_SANDSTORM := preload("res://scenes/events/sandstorm.tscn")
const SCENE_FEED_PLANTFOOD := preload("res://scenes/events/plantfood_feed.tscn")

const ROWS := [
	{
		"id": &"sandstorm",
		"name": "沙尘暴",
		"scene": SCENE_SANDSTORM,
		"params": {
			# --- 节奏 ---
			"duration": 12.0,          # 持续秒数（0 = 不自动结束，做常驻效果）
			"fade_in": 1.2,            # 起风淡入
			"fade_out": 1.6,           # 结束前淡出
			"overlay_alpha": 0.42,     # 全屏沙色遮罩最大透明度
			# 限时事件要阻塞胜利，否则最后一只僵尸清掉就会提前结算。
			# 常驻演出类事件请写 false。
			"blocks_victory": true,
			# --- 风沙送进来的僵尸（0 = 纯演出）---
			"zombie_id": &"zombie_basic",
			"zombie_count": 3,
			"spawn_interval": 1.4,     # 两只之间的间隔
			"spawn_column_min": 7,     # 出现列（1 起）
			"spawn_column_max": 9,
		},
	},
	{
		"id": &"feed_plantfood",
		"name": "强制喂食叶绿素",
		"scene": SCENE_FEED_PLANTFOOD,
		"params": {
			# 0 = 不限。指定格子时同时填 column / row。
			"column": 0,
			"row": 0,
			# 空 = 任意植物；填 id 则只喂该种植物。
			"plant_id": &"",
			"max_feed": 1,
		},
	},
]


## 查表：按 id 取一行（没有返回空字典）。运行时请走 GameData。
static func get_row(id: StringName) -> Dictionary:
	for row: Dictionary in ROWS:
		if row["id"] == id:
			return row
	return {}


## 数据包契约：把表转成类型化数组（字段名在这里与 Definition 对齐）。
static func create_entries() -> Array[LevelEventDefinition]:
	var out: Array[LevelEventDefinition] = []
	for row: Dictionary in ROWS:
		var e: LevelEventDefinition = LevelEventDefinition.new()
		e.check_row_keys("events", row)
		e.id = row["id"]
		e.display_name = row["name"]
		e.scene = row.get("scene") as PackedScene
		var params: Dictionary = {}
		if row.has("params"):
			params = (row["params"] as Dictionary).duplicate(true)
		e.params = params
		out.append(e)
	return out
