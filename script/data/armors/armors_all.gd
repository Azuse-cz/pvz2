extends RefCounted

## 防具数据表。
##
## **一张表就是全部数据**：一行一层防具，`id` 写在行里（唯一）。
##
## 防具不是独立实体，而是僵尸头上的一层"可拆血条"：僵尸的 armors 数组填这里的 id
## （索引 0 = 最外层），ArmorComponent 按 damage_stages + stage_parts 切阶段显示。
##
## `stage_parts` 写的是**美术场景里的节点名**，是运行时契约 —— 改名前先确认
## 美术树里还存在这些 gate 容器（找不到则该阶段不显示，属性照常生效）。

const ROWS := [
	{
		"id": &"cone",
		"name": "路障",
		"max_hp": 370.0,
		# 头戴 + 可损 + 可掉，**非金属**（塑料路障，磁力菇吸不走）
		"flags": GameEnums.ARMOR_FLAG_DEFAULT,
		"hit_sfx": &"hit_cone",
		"stage_parts": [
			&"gate_head_armor_cone_norm",
			&"gate_head_armor_cone_damage_01",
			&"gate_head_armor_cone_damage_02",
		],
	},
	{
		"id": &"bucket",
		"name": "铁桶",
		"max_hp": 1100.0,
		# 头戴 + **金属** + 可损 + 可掉 = 216（与 P01 铁桶同值）
		"flags": GameEnums.ARMOR_FLAG_DEFAULT | GameEnums.ArmorFlag.METALLIC,
		"hit_sfx": &"hit_bucket",
		"stage_parts": [
			&"gate_head_armor_bucket_norm",
			&"gate_head_armor_bucket_damage_01",
			&"gate_head_armor_bucket_damage_02",
		],
	},
	{
		"id": &"brick",
		"name": "砖头",
		"max_hp": 1100.0,
		# 砖/石不是金属（磁力菇吸不走），其余同路障
		"flags": GameEnums.ARMOR_FLAG_DEFAULT,
		"hit_sfx": &"hit_brick",
		"stage_parts": [
			&"gate_brick_armor_brick_undamaged",
			&"gate_brick_armor_brick_damaged1",
			&"gate_brick_armor_brick_damaged2",
		],
	},
	{
		"id": &"newspaper",
		"name": "报纸",
		# 手持盾层：直射弹会先打报纸；投手（LOB）越过它直接打本体。
		# 不打可掉：原版报纸是被打烂/烧掉，不是掉一整张纸。
		"max_hp": 800.0,
		"fire_damage_mult": 1.5,
		"flags": GameEnums.ArmorFlag.SHIELD | GameEnums.ArmorFlag.DAMAGEABLE,
		"hit_sfx": &"",
		"stage_parts": [
			&"gate_armor_newspaper_norm",
			&"gate_armor_newspaper_damage_01",
			&"gate_armor_newspaper_damage_02",
		],
	},
	{
		"id": &"wallnut_armor",
		"name": "坚果铁甲",
		# 坚果**开大**才戴上的铁甲（PlantDefinition.armor_on_food）：
		# 头戴 + 可损，**不打可掉**——铁甲是被啃碎的，不该像路障那样整只飞出去。
		"max_hp": 3000.0,
		"flags": GameEnums.ArmorFlag.HELM | GameEnums.ArmorFlag.DAMAGEABLE,
		"hit_sfx": &"",
		# 三档 = 完整头盔 / 中段破片 / 只剩下颌。这三个是**容器名**（精灵在容器里）。
		"stage_parts": [
			&"wallnut_armor_norm",
			&"wallnut_armor_damage_01",
			&"wallnut_armor_damage_02",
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
static func create_entries() -> Array[ArmorDefinition]:
	var out: Array[ArmorDefinition] = []
	for row: Dictionary in ROWS:
		var d: ArmorDefinition = ArmorDefinition.new()
		d.check_row_keys("armors", row)
		d.id = row["id"]
		d.display_name = row["name"]
		d.max_hp = row["max_hp"]
		d.fire_damage_mult = row.get("fire_damage_mult", 1.0)
		d.flags = row["flags"]
		d.hit_sfx = row["hit_sfx"]
		d.stage_parts.assign(row["stage_parts"])
		out.append(d)
	return out
