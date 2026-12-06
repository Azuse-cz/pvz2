extends RefCounted

## 植物实体数据表。
##
## **一张表就是全部数据**：一行一个植物，`id` 写在行里（唯一）。
## 下面的 `create_entries()` 只负责把表转成 `PlantDefinition` 数组 —— 是类型适配器，
## 加字段时才需要动它。
##
## **数值都在这里，本表是唯一权威**：血量 `max_hp`、射速 `fire_interval`、产出节奏、
## 大招配方（`plantfood_*`）。伤害**不在**本表 —— 它是子弹的属性，在 `projectiles_all.gd`。
## 预制体组件上的同名字段只是镜像，供 Inspector 里对照；运行时一律以本表为准
## （只有根节点勾了 `debug_use_editor_values` 才反过来，见 `entity_base.gd`）。
## **花费 / 冷却是卡片属性**（见 cards/cards_all.gd）。
##
## `plantfood_count / plantfood_time` 是叶绿素大招的配方，按植物各配一份
## （对齐 PvZ2 官方 `PlantProps.PlantfoodPeaCount / PlantfoodTime` 的数据分层）：
## `plantfood_count` = 总单位数（豌豆 60 颗 / 向日葵 3 颗），
## `plantfood_per_shot` = 每次内联输出几个（默认 1；豌豆就是 2 秒内一颗一颗撒完 60 颗），
## `plantfood_spread_cells` = 直线射手的纵向随机半幅 / 产出的阳光散布；
## `plantfood_speed_jitter` = 直线射手的每颗速度随机比例（对齐原版 8±1.5 px/帧）。
##
## **音效只填键名**：`fire_sfx` / `food_sfx` / `punch_sfx` / `punch_sfx_heavy`
## 都填 `sfx_all.gd` 里的语义 id，例如菜问：
##   "punch_sfx": &"bonkchoy_punch",
##   "punch_sfx_heavy": &"bonkchoy_punch_heavy",
## 空 = 静音。资源、音量、冷却、变体全部在中央注册表维护。

const PATH_PEASHOOTER := "res://scenes/character/plant/peashooter.tscn"
const PATH_SUNFLOWER := "res://scenes/character/plant/sunflower.tscn"
const PATH_SUNFLOWER_TWIN := "res://scenes/character/plant/sunflower_twin.tscn"
const PATH_CABBAGEPULT := "res://scenes/character/plant/cabbagepult.tscn"
const PATH_ICE_CABBAGEPULT := "res://scenes/character/plant/ice_cabbagepult.tscn"
const PATH_WALLNUT := "res://scenes/character/plant/wallnut.tscn"
const PATH_BONKCHOY := "res://scenes/character/plant/bonkchoy.tscn"
const PATH_POTATOMINE := "res://scenes/character/plant/potatomine.tscn"

const ROWS := [
	{
		"id": &"sunflower",
		"name": "向日葵",
		"prefab_path": PATH_SUNFLOWER,
		# **压测值（用户 2026-12-04 指定）**：1000 单位压力测试时植物要"耐啃"，
		# 否则几百只僵尸贴上来几百毫秒就啃光，稳态负载维持不住。
		# 正式数值恢复 300.0 即可，其它字段不受影响。
		"max_hp": 999999.0,
		# **压测值（用户 2026-12-04 指定）**：压测期间不产阳光。
		# 阳光掉落物会同时增加实体数、触发收集/飞行/音效，是帧率的不稳定噪点。
		# 正式数值恢复 23.5 / 1.5 / 5.0 / 5.0 即可。
		"produce_interval": 999999.0,    # Gardendless SunflowerProps.ProduceInterval
		"produce_interval_extra": 0.0,   # ProduceIntervalAdditional
		"produce_start_delay": 999999.0,      # ProduceCountdownStart
		"produce_start_delay_extra": 0.0, # ProduceCountdownStartAdditional
		"produce_amount": 50,
		"plantfood_count": 6,        # 原版 Food 循环 3 次，每次 Produce 一颗 50（共 150）
		"plantfood_time": 1.5,       # 激活→off：on 0.5 + Food 3 循环 1.5；再加 off 0.5 ≈ 2.5 秒
		"plantfood_spread_cells": 0.60,
	},
	{
		"id": &"sunflower_twin",
		"name": "双子向日葵",
		"prefab_path": PATH_SUNFLOWER_TWIN,
		"max_hp": 300.0,
		"produce_interval": 23.5,    # Gardendless twinsunflower：SunValue 100 一轮；本项目两个出口各 50
		"produce_interval_extra": 1.5,
		"produce_start_delay": 5.0,
		"produce_start_delay_extra": 5.0,
		"produce_amount": 50,
		"plantfood_count": 10,       # 双子 10 颗 50 = 500 阳光（PvZ2 阳光基准 50）
		"plantfood_time": 2.0,       # 与单头一样：on 0.5 + Food 循环；off 0.667，总约 2.7 秒
		"plantfood_spread_cells": 0.60,
	},
	{
		"id": &"peashooter",
		"name": "豌豆射手",
		"prefab_path": PATH_PEASHOOTER,
		"max_hp": 300.0,
		"fire_interval": 1.35,
		"fire_interval_extra": 0.15,      # Gardendless ShootIntervalAdditional
		"fire_range_cells": 0,
		"projectile_id": &"pea",
		"plantfood_projectile_id": &"pea",   # 显式声明：大招沿用普通豌豆
		"plantfood_count": 60,       # PvZ2 官方 PeashooterProps.PlantfoodPeaCount
		"plantfood_time": 2.0,
		# Gardendless：2 秒内一颗一颗撒完 60 颗，每颗纵向 ±15px、速度 8±1.5 px/帧
		"plantfood_per_shot": 1,
		"plantfood_spread_cells": 0.092,   # ±15px ÷ 164px 格宽 = 0.092 格（旧值 0.22 是按 68px 格算的）
		"plantfood_speed_jitter": 0.19,
	},
	{
		"id": &"wallnut",
		"name": "坚果",
		"prefab_path": PATH_WALLNUT,
		"max_hp": 300000.0,
		# ---- 4 个损伤点（百分比，从高到低）----
		# 0 档完好（idle/idle2 随机轮流）→ 1 档 damage → 2 档 damage2 → 3 档 damage3
		"damage_stages": [1.0, 0.75, 0.5, 0.25],
		"damage_anims": [&"damage", &"damage2", &"damage3"],
		"idle_anims": [&"idle", &"idle2"],
		# ---- 开大才戴上的铁甲：3000 血、3 档破损（数值在 armors/armors_all.gd）----
		"armors": [&"wallnut_armor"],
		"armor_on_food": true,
		# 不写 plantfood_time：坚果没有输出，演出时长由 Wallnut 按
		# plantfood_on + plantfood(2/3) + plantfood_off 的实际片段长度算出来。
	},
	{
		"id": &"potatomine",
		"name": "土豆地雷",
		"prefab_path": PATH_POTATOMINE,
		"max_hp": 300.0,       # Gardendless PlantProps.Toughness
		# ---- 一次性接触爆炸（数值对齐 0.13.0 的 PotatoMineProps）----
		"arm_time": 14.0,      # ChargeTime：土里 14 秒才出土
		"blast_damage": 1800.0, # Damage：本格矩形内每个僵尸
		# 判定范围不在这里：读预制体 HitBox/CollisionShape2D 的矩形。
		"idle_anims": [&"idle", &"idle2"],  # 出土后随机轮流，不连着同一个
		# ---- 大招：立即武装 + 丢出 2 个分身球（PlantfoodChildrenCount）----
		"plantfood_count": 2,
		"plantfood_time": 2.0,
	},
	{
		"id": &"cabbagepult",
		"name": "卷心菜投手",
		"prefab_path": PATH_CABBAGEPULT,
		"max_hp": 300.0,
		"fire_interval": 2.7,           # Gardendless CabbagePultProps.ThrowInterval
		"fire_interval_extra": 0.15,    # ThrowIntervalAdditional
		"fire_range_cells": 0,          # 0 = 整行（原版投手全屏射程）
		"projectile_id": &"cabbage",
		# 攻击方式 = 抛投：参数在植物身上，发射时锁定目标写进弹丸（追踪式抛投）
		"motion": ProjectileDefinition.Motion.ARC,
		"arc_range_cells": 6.0,
		"arc_height": 160.0,
		"arc_time": 1.1,
		"same_lane_only": true,
		"predict_landing": true,
		# Gardendless CabbagePult.foodLob：遍历全局 ZombiePool，每只僵尸一颗；
		# 发数由目标数决定（不再用固定 12 发轮转），且每颗是 300 伤害的 cabbage_pf。
		"plantfood_count": 0,
		"plantfood_time": 2.0,
		"plantfood_all_targets": true,
		"plantfood_projectile_id": &"cabbage_pf",
	},
	{
		"id": &"bonkchoy",
		"name": "菜问",
		"prefab_path": PATH_BONKCHOY,
		"max_hp": 300.0,
		# ---- 近战（数值对齐 PvZ2 Gardendless 的 PlantProps）----
		# 判定范围**不在这里**：读预制体里 HitBox 的矩形（4 格宽 × 1 行）。
		"punch_interval": 0.3,          # AttackInterval
		"punch_damage": 15.0,           # Damage（直拳）
		"punch_damage_heavy": 60.0,     # DamageHeavy（上勾拳，残血才用）
		"punch_knockback_cells": 0.25,  # 上勾拳击退（原版 Vec2(12,20) 的量级）
		# ---- 开大：25 拳 × 60，打到上下三行（PlantfoodHitCount / DamagePlantfood）----
		"plantfood_count": 25,
		"plantfood_time": 4.0,
		"plantfood_damage": 60.0,
		"plantfood_rows": 1,
		# 待机三段随机轮流
		"idle_anims": [&"idle", &"idle2", &"idle3"],
		# 出拳音效只填注册表键名；资源与音量/冷却在 sfx_all.gd 统一登记。
		"punch_sfx": &"bonkchoy_punch",
		"punch_sfx_heavy": &"bonkchoy_punch_heavy",
	},
	{
		"id": &"ice_cabbagepult",
		"name": "寒冰卷心菜投手",
		"prefab_path": PATH_ICE_CABBAGEPULT,
		"max_hp": 300.0,
		"fire_interval": 2.7,           # Gardendless 无此条目；按投手族 ThrowInterval 对齐
		"fire_interval_extra": 0.15,
		"fire_range_cells": 0,
		"projectile_id": &"ice_cabbage",
		"motion": ProjectileDefinition.Motion.ARC,
		"arc_range_cells": 6.0,
		"arc_height": 160.0,
		"arc_time": 1.1,
		"same_lane_only": true,
		"predict_landing": true,
		"plantfood_count": 0,
		"plantfood_time": 2.0,
		"plantfood_all_targets": true,
		"plantfood_projectile_id": &"ice_cabbage_pf",
	},
	{
		"id": &"snow_pea",
		"name": "寒冰射手",
		"prefab_path": "",          # 等美术接入
		"art_pending": true,        # 已知待美术：工厂跳过、校验不再报警告
		"max_hp": 300.0,
		"fire_interval": 1.5,
		"fire_interval_extra": 0.15,      # Gardendless snowpea ShootIntervalAdditional
		"projectile_id": &"frost_pea",
		"plantfood_count": 60,
		"plantfood_time": 2.0,
		"plantfood_per_shot": 1,
		"plantfood_spread_cells": 0.092,   # ±15px ÷ 164px 格宽 = 0.092 格（旧值 0.22 是按 68px 格算的）
		"plantfood_speed_jitter": 0.19,
	},
]


## 查表：按 id 取一行（没有返回空字典）。运行时请走 GameData。
static func get_row(id: StringName) -> Dictionary:
	for row: Dictionary in ROWS:
		if row["id"] == id:
			return row
	return {}


## 数据包契约：把表转成类型化数组（字段名在这里与 Definition 对齐）。
## 表里省略的字段用 Definition 的默认值（`row.get(key, 默认值)`）。
static func create_entries() -> Array[PlantDefinition]:
	var out: Array[PlantDefinition] = []
	for row: Dictionary in ROWS:
		var d: PlantDefinition = PlantDefinition.new()
		d.check_row_keys("plants", row)
		d.id = row["id"]
		d.display_name = row["name"]
		d.faction = GameEnums.Faction.PLANT
		d.prefab_path = row["prefab_path"]
		d.art_pending = row.get("art_pending", d.art_pending)
		# **必填**：缺字段直接报错（不静默退回 Definition 默认值）
		d.max_hp = row["max_hp"]
		d.fire_interval = row.get("fire_interval", d.fire_interval)
		d.fire_interval_extra = row.get("fire_interval_extra", d.fire_interval_extra)
		d.fire_range_cells = row.get("fire_range_cells", d.fire_range_cells)
		d.projectile_id = row.get("projectile_id", d.projectile_id)
		d.motion = row.get("motion", d.motion)
		d.arc_range_cells = row.get("arc_range_cells", d.arc_range_cells)
		d.arc_height = row.get("arc_height", d.arc_height)
		d.arc_time = row.get("arc_time", d.arc_time)
		d.same_lane_only = row.get("same_lane_only", d.same_lane_only)
		d.predict_landing = row.get("predict_landing", d.predict_landing)
		d.produce_interval = row.get("produce_interval", d.produce_interval)
		d.produce_interval_extra = row.get("produce_interval_extra", d.produce_interval_extra)
		d.produce_start_delay = row.get("produce_start_delay", d.produce_start_delay)
		d.produce_start_delay_extra = row.get("produce_start_delay_extra", d.produce_start_delay_extra)
		d.produce_amount = row.get("produce_amount", d.produce_amount)
		d.plantfood_count = row.get("plantfood_count", d.plantfood_count)
		d.plantfood_time = row.get("plantfood_time", d.plantfood_time)
		d.plantfood_per_shot = row.get("plantfood_per_shot", d.plantfood_per_shot)
		d.plantfood_spread_cells = row.get("plantfood_spread_cells", d.plantfood_spread_cells)
		d.plantfood_speed_jitter = row.get("plantfood_speed_jitter", d.plantfood_speed_jitter)
		d.plantfood_all_targets = row.get("plantfood_all_targets", d.plantfood_all_targets)
		d.plantfood_projectile_id = row.get("plantfood_projectile_id", d.plantfood_projectile_id)
		# 音效字段一律是注册表键名（空 = 不播）；资源、音量、冷却归 sfx_all.gd。
		d.fire_sfx = StringName(row.get("fire_sfx", ""))
		d.food_sfx = StringName(row.get("food_sfx", ""))
		d.punch_sfx = StringName(row.get("punch_sfx", ""))
		d.punch_sfx_heavy = StringName(row.get("punch_sfx_heavy", ""))
		# 损伤阶段 / 待机轮播 / 装甲（坚果这类有"裂开"表现的植物用；其余保持默认）
		d.damage_stages.assign(row.get("damage_stages", d.damage_stages))
		d.damage_anims.assign(row.get("damage_anims", d.damage_anims))
		d.idle_anims.assign(row.get("idle_anims", d.idle_anims))
		d.armors.assign(row.get("armors", d.armors))
		d.armor_on_food = row.get("armor_on_food", d.armor_on_food)
		# 近战 / 近战大招（菜问这类）
		d.punch_interval = row.get("punch_interval", d.punch_interval)
		d.punch_damage = row.get("punch_damage", d.punch_damage)
		d.punch_damage_heavy = row.get("punch_damage_heavy", d.punch_damage_heavy)
		d.punch_knockback_cells = row.get("punch_knockback_cells", d.punch_knockback_cells)
		d.plantfood_damage = row.get("plantfood_damage", d.plantfood_damage)
		d.plantfood_rows = row.get("plantfood_rows", d.plantfood_rows)
		# 一次性接触爆炸（土豆地雷）
		d.arm_time = row.get("arm_time", d.arm_time)
		d.blast_damage = row.get("blast_damage", d.blast_damage)
		# 视觉大小：相对预制体原生大小的倍率（1 = 原样），可选
		d.visual_scale = row.get("visual_scale", d.visual_scale)
		out.append(d)
	return out
