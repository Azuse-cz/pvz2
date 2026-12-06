extends RefCounted

## 关卡模块数据表（模块 = 整局常驻的可复用玩法系统，不绑定世界 / 地图）。
##
## **一张表就是全部数据**：一行一个模块，`id` 写在行里（唯一）。
## 关卡通过 JSON 的 `modules` 数组按 id 启用：
##
##   "modules": [
##     {"id": "sun_rain"},
##     {"id": "seed_bank", "params": {"max_pick": 3}}
##   ]
##
## 新增模块：
##   1. 写模块脚本（`extends LevelModule`），放 `script/modules/`；
##   2. 在 ROWS 加一行：`id` / `name` / `module_script` / `params`；
##   3. 关卡 JSON 里启用它。
##
## 参数默认值只写在这里；模块脚本里只允许 0 / 空兜底。

const SUN_RAIN := preload("res://script/modules/sun_rain_module.gd")
const SEED_BANK := preload("res://script/modules/seed_bank_module.gd")
const LAWN_MOWERS := preload("res://script/modules/lawn_mowers_module.gd")
const FLAG_ZOMBIE := preload("res://script/modules/flag_zombie_module.gd")

const ROWS := [
	{
		"id": &"sun_rain",
		"name": "天降阳光",
		# 手感值仍在 tuning_all.gd（跨关卡共用）；null = "不在此处覆盖"。
		# 关卡想单独调，就在自己的 modules 条目里写同名字段。
		"module_script": SUN_RAIN,
		"params": {
			"interval": null,
			"margin": null,
			"fall_speed": null,
			"spawn_y": null,
		},
	},
	{
		"id": &"seed_bank",
		"name": "种子库",
		"module_script": SEED_BANK,
		"params": {
			"max_pick": 3,
			"pool": [],
			"blacklist": [],
		},
	},
	{
		"id": &"lawn_mowers",
		"name": "小推车",
		"module_script": LAWN_MOWERS,
		"params": {},
	},
	{
		"id": &"flag_zombie",
		"name": "旗帜波僵尸",
		# 关卡可换成自己的世界旗帜僵尸（如 zombie_egypt_flag）。
		"module_script": FLAG_ZOMBIE,
		"params": {
			# 不设世界默认值：关卡必须自己选本世界的旗帜僵尸，避免埃及关刷出摩登旗帜。
			"zombie_id": &"",
			"double_chance": 0.5,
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
static func create_entries() -> Array[LevelModuleDefinition]:
	var out: Array[LevelModuleDefinition] = []
	for row: Dictionary in ROWS:
		var m: LevelModuleDefinition = LevelModuleDefinition.new()
		m.check_row_keys("modules", row)
		m.id = row["id"]
		m.display_name = row["name"]
		m.module_script = row["module_script"]
		m.params = (row["params"] as Dictionary).duplicate(true)
		out.append(m)
	return out
