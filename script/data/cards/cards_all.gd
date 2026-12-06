extends RefCounted

## 卡片数据表（植物卡 = 选卡界面上的条目）。
##
## **一张表就是全部数据**：一行一张卡，`id` 写在行里（唯一）。
## 花费 / 冷却属于卡，不属于植物实体（植物表见 plants/plants_all.gd）。
##
## 两种冷却是分开的：
##   `starting_cooldown`  本局**开始**时的首次冷却（0 = 开局即可用）
##   `recharge`           每次种下去之后的冷却
##
## 卡背：`world_id` 留空 = 跟随关卡世界；填了就固定用这个卡背。
## 可用的世界 id 见 script/ui/card_art.gd 的 `BACKS`。
##
## 新增一张卡：在 ROWS 里加一行，`plant_id` 指向已有植物即可。
## 不需要建任何卡片场景（全项目只有 `scenes/ui/card_base.tscn` 一张卡场景）。

const ROWS := [
	{
		"id": &"peashooter",
		"plant_id": &"peashooter",
		"name": "豌豆射手",
		"sun_cost": 100,
		"starting_cooldown": 0.0,
		"recharge": 5.0,
		"world_id": &"modern",
	},
	{
		"id": &"sunflower",
		"plant_id": &"sunflower",
		"name": "向日葵",
		"sun_cost": 50,
		"starting_cooldown": 0.0,
		"recharge": 7.5,
		"world_id": &"modern",
	},
	{
		"id": &"sunflower_twin",
		"plant_id": &"sunflower_twin",
		"name": "双子向日葵",
		"sun_cost": 150,
		"starting_cooldown": 0.0,
		"recharge": 8.0,
		"world_id": &"modern",
	},
	{
		"id": &"cabbagepult",
		"plant_id": &"cabbagepult",
		"name": "卷心菜投手",
		"sun_cost": 100,
		"starting_cooldown": 0.0,
		"recharge": 7.5,
		"world_id": &"modern",
	},
	{
		"id": &"ice_cabbagepult",
		"plant_id": &"ice_cabbagepult",
		"name": "寒冰卷心菜投手",
		"sun_cost": 175,
		"starting_cooldown": 0.0,
		"recharge": 8.0,
		"world_id": &"modern",
	},
	{
		"id": &"snow_pea",
		"plant_id": &"snow_pea",
		"name": "寒冰射手",
		"sun_cost": 175,
		"starting_cooldown": 0.0,
		"recharge": 8.0,
		"world_id": &"modernday",
	},
	{
		"id": &"bonkchoy",
		"plant_id": &"bonkchoy",
		"name": "菜问",
		"sun_cost": 150,
		# Gardendless：Cooldown 5 / CooldownFrom 1 → 开局卡片带满一轮冷却（5 秒）
		"starting_cooldown": 5.0,
		"recharge": 5.0,
		"world_id": &"modern",
	},
	{
		"id": &"wallnut",
		"plant_id": &"wallnut",
		"name": "坚果",
		"sun_cost": 50,
		"starting_cooldown": 0.0,
		# 坚果是"慢卡"：原版 30 秒一次，这里按同人节奏给 20 秒（觉得慢/快改这一行）。
		"recharge": 30.0,
		"world_id": &"modern",
	},
	{
		"id": &"potatomine",
		"plant_id": &"potatomine",
		"name": "土豆地雷",
		"sun_cost": 25,          # Gardendless PlantProps.SunCost
		"starting_cooldown": 5.0, # CooldownFrom 0.75 ≈ 开局带 3/4 轮冷却
		"recharge": 20.0,        # Gardendless PlantProps.Cooldown
		"world_id": &"modern",
	},
]


## 查表：按 id 取一行（没有返回空字典）。运行时请走 GameData。
static func get_row(id: StringName) -> Dictionary:
	for row: Dictionary in ROWS:
		if row["id"] == id:
			return row
	return {}


## 数据包契约：把表转成类型化数组（字段名在这里与 Definition 对齐）。
static func create_entries() -> Array[CardDefinition]:
	var out: Array[CardDefinition] = []
	for row: Dictionary in ROWS:
		var c: CardDefinition = CardDefinition.new()
		c.check_row_keys("cards", row)
		c.id = row["id"]
		c.plant_id = row["plant_id"]
		c.display_name = row["name"]
		c.sun_cost = row["sun_cost"]
		c.recharge = row["recharge"]
		c.starting_cooldown = row.get("starting_cooldown", 0.0)
		c.world_id = row["world_id"]
		out.append(c)
	return out
