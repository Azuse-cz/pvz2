extends RefCounted

## 子弹数据表。
##
## **只描述子弹自己**：打多少、飞多快、打中是什么效果、用哪个场景。
##   damage    伤害数值
##   speed     飞行速度（像素/秒）
##   kind      伤害类型 / 效果（普通 / 火 / 冰 / 爆炸）
##   scene     子弹场景（贴图 + 碰撞体都在场景里，数据不碰表现）
##
## **"怎么飞"不在这里**：直线还是抛物线由发射方决定（`ProjectileLaunch`，
## 见 script/battle/projectile_launch.gd）。同一颗豌豆既可直线打、也可抛出去。
##
## **攻击方式也不在这里**：谁发射、一次几发、从哪个口出、锁不锁定目标，
## 全部由 `FireComponent` + 动画 method 轨道决定。
##
## 新增子弹：在 ROWS 里加一行 + 在 `scenes/bullet/` 建同名场景。
##
## **音效自装配**：命中 / 破碎音效直接写在本行，不用去音频注册表另开一条：
##   "hit_sfx": preload("res://assets/audios/game/pea_hit.ogg"),
##   "break_sfx": preload("res://assets/audios/game/cabbage_break.ogg"),
## 不写 = 静音。可加 `hit_sfx_cooldown` / `hit_sfx_volume_db`（break 同理）。

const SCENE_PEA := preload("res://scenes/bullet/pea.tscn")
## 卷心菜子弹尚未有美术：暂时复用豌豆贴图（场景里只有 texture 一行不同）
const SCENE_CABBAGE := preload("res://scenes/bullet/cabbage.tscn")
## 冰卷心菜子弹尚未有美术：暂时复用寒冰豌豆场景（ICE 伤害自带减速）
const SCENE_ICE_CABBAGE := preload("res://scenes/bullet/ice_cabbage.tscn")

const ROWS := [
	{
		"id": &"pea",
		"name": "豌豆",
		"damage": 20.0,
		"speed_cells": 3.35,        # ≈ 549px/s @164px 格
		"kind": GameEnums.DamageKind.NORMAL,
		"scene": SCENE_PEA,
	},
	{
		"id": &"cabbage",
		"name": "卷心菜（暂用豌豆贴图）",
		"damage": 40.0,
		"speed_cells": 2.0,            # ARC 不吃速度，这条只留着给直线发射时用
		"kind": GameEnums.DamageKind.NORMAL,
		"armor_slots": GameEnums.ARMOR_SLOT_LOB,   # 投手：越过手持盾，直接打头盔 / 本体
		"spin_speed": 800.0,           # 飞行中翻滚（1.1s 弧线约转一圈）；自旋是子弹的表现属性
		"scene": SCENE_CABBAGE,
	},
	{
		# 大招专用巨型卷心菜（Gardendless ProjectileProps: cabbage_pf Damage 300 / Size 28）。
		# 普攻 40，大招 7.5 倍；美术沿用现有卷心菜场景（原版是 CabbageMega 巨菜）。
		"id": &"cabbage_pf",
		"name": "巨型卷心菜（大招）",
		"damage": 300.0,
		"speed_cells": 2.0,
		"kind": GameEnums.DamageKind.NORMAL,
		"armor_slots": GameEnums.ARMOR_SLOT_LOB,
		"spin_speed": 800.0,
		"visual_scale": 1.7,        # 视觉容器 + CircleShape 半径同步 ×1.7（原版 16.2→28）
		"scene": SCENE_CABBAGE,
	},
	{
		"id": &"ice_cabbage",
		"name": "冰卷心菜（暂用寒冰豌豆贴图）",
		"damage": 40.0,               # 与卷心菜同档；kind=ICE 附带减速
		"speed_cells": 2.0,
		"kind": GameEnums.DamageKind.ICE,
		"armor_slots": GameEnums.ARMOR_SLOT_LOB,
		"spin_speed": 800.0,           # 与普通卷心菜同款翻滚
		"chill_time": 10.0,            # 命中减速 10s（PvZ_HE 的 IceSpeedDown 同思路）
		"chill_move_mult": 0.5,
		"scene": SCENE_ICE_CABBAGE,
	},
	{
		"id": &"ice_cabbage_pf",
		"name": "巨型冰卷心菜（大招）",
		"damage": 300.0,
		"speed_cells": 2.0,
		"kind": GameEnums.DamageKind.ICE,
		"armor_slots": GameEnums.ARMOR_SLOT_LOB,
		"spin_speed": 800.0,
		"visual_scale": 1.7,
		"chill_time": 10.0,
		"chill_move_mult": 0.5,
		"scene": SCENE_ICE_CABBAGE,
	},
	{
		"id": &"frost_pea",
		"name": "寒冰豌豆",
		"damage": 12.0,
		"speed_cells": 2.44,        # ≈ 400px/s
		"kind": GameEnums.DamageKind.ICE,
		"chill_time": 10.0,
		"chill_move_mult": 0.5,
		"scene": SCENE_CABBAGE,
	},
]


## 查表：按 id 取一行（没有返回空字典）。运行时请走 GameData。
static func get_row(id: StringName) -> Dictionary:
	for row: Dictionary in ROWS:
		if row["id"] == id:
			return row
	return {}


## 数据包契约：把表转成类型化数组（字段名在这里与 Definition 对齐）。
static func create_entries() -> Array[ProjectileDefinition]:
	var out: Array[ProjectileDefinition] = []
	for row: Dictionary in ROWS:
		var d: ProjectileDefinition = ProjectileDefinition.new()
		d.id = row["id"]
		d.display_name = row["name"]
		# **必填**：缺字段直接报错（不静默退回 Definition 默认值）
		d.damage = row["damage"]
		d.speed_cells = row["speed_cells"]
		d.kind = row["kind"]
		d.chill_time = row.get("chill_time", 0.0)
		d.chill_move_mult = row.get("chill_move_mult", 0.5)
		d.spin_speed = row.get("spin_speed", 0.0)
		d.armor_slots = row.get("armor_slots", d.armor_slots)
		d.visual_scale = row.get("visual_scale", d.visual_scale)
		d.hit_sfx = AudioDefinition.make(StringName("%s:hit" % String(row["id"])),
			row.get("hit_sfx", null), row.get("hit_sfx_volume_db", 0.0),
			row.get("hit_sfx_cooldown", -1.0))
		d.break_sfx = AudioDefinition.make(StringName("%s:break" % String(row["id"])),
			row.get("break_sfx", null), row.get("break_sfx_volume_db", 0.0),
			row.get("break_sfx_cooldown", -1.0))
		d.scene = row["scene"]
		out.append(d)
	return out
