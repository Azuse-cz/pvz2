extends RefCounted

## 僵尸数据表。
##
## **一张表就是全部数据**：一行一个僵尸，`id` 写在行里（唯一）。
## 战斗数值（血量 / 速度 / 啃食）都在这里，预制体上不再写；
## 生成时由 `EntityFactory` 灌进组件。
##
## 所有僵尸共用一个场景，靠 `armors` 区分路障 / 铁桶；
## 防具本身的数值在 armors/armors_all.gd。

const PATH_ZOMBIE := "res://scenes/character/zombie/zombie_tutorial.tscn"
## 巨人：独立美术场景（`animations.json` 里是 walk/eat/smash_left/fire/cannon_fire/...）。
## **注意**：这个场景目前只有美术 + 状态机，还没有 VisualComponent / HurtBox / Attack，
## 所以它能被数据表登记、能被 `dev.ps1 giant` 驱动状态机，但**还不能作为战斗僵尸出场**。
const PATH_FLAG := "res://scenes/character/zombie/zombie_tutorial_flag.tscn"
const PATH_GARGANTUAR := "res://scenes/character/zombie/tutorial_gargantuar.tscn"
## 读报僵尸：独立美术场景（报纸是 SHIELD 防具，碎后进入狂暴）。
const PATH_NEWSPAPER := "res://scenes/character/zombie/zombie_modern_newspaper.tscn"

## 掉落图：**整套**的断手（带袖子）和头（有眼睛下巴），照搬参考工程
## `Art/Zombies/zombie_tutorial/drop/`。不要拿角色身上的单个部件当掉落物 ——
## 那只手没有袖子、那个头没有眼睛下巴，看着就是碎片。
const DROP_HAND := preload("res://assets/art/zombie/modern/zombie_tutorial/drop/hand.png")
const DROP_HEAD := preload("res://assets/art/zombie/modern/zombie_tutorial/drop/head.png")

const ROWS := [
	{
		"id": &"zombie_basic",
		"name": "普通僵尸",
		"max_hp": 270.0,
		"move_speed_cells": 0.279,         # 0.204 × Point 原生缩放 1.37：让 1× 动画的视觉步幅 = 实际位移
		"attack_dps": 100.0,
		"attack_reach_cells": 0.48,        # ≈ 79px
		"eat_sfx": &"zombie_eat",
		"die_sfx": &"zombie_die",
		"armors": [],
	},
	{
		"id": &"zombie_flag",
		"name": "旗帜僵尸",
		"prefab_path": PATH_FLAG,
		"max_hp": 270.0,
		"move_speed_cells": 0.279,
		"attack_dps": 100.0,
		"attack_reach_cells": 0.48,
		"eat_sfx": &"zombie_eat",
		"die_sfx": &"zombie_die",
		"armors": [],
		"body_stages": &"flag",
	},
	{
		"id": &"zombie_cone",
		"name": "路障僵尸",
		"max_hp": 270.0,
		"move_speed_cells": 0.279,         # 0.204 × Point 原生缩放 1.37：让 1× 动画的视觉步幅 = 实际位移
		"attack_dps": 100.0,
		"attack_reach_cells": 0.48,        # ≈ 79px
		"eat_sfx": &"zombie_eat",
		"die_sfx": &"zombie_die",
		"armors": [&"cone"],
	},
	{
		"id": &"zombie_bucket",
		"name": "铁桶僵尸",
		"max_hp": 270.0,
		"move_speed_cells": 0.279,         # 0.204 × Point 原生缩放 1.37：让 1× 动画的视觉步幅 = 实际位移
		"attack_dps": 100.0,
		"attack_reach_cells": 0.48,        # ≈ 79px
		"eat_sfx": &"zombie_eat",
		"die_sfx": &"zombie_die",
		"armors": [&"bucket"],
	},
	{
		"id": &"zombie_newspaper",
		"name": "读报僵尸",
		"prefab_path": PATH_NEWSPAPER,
		# 参考 Gardendless：Toughness 460 / NewspaperHealth 800 / WalkSPS 0.22 / EatDPS 100。
		"max_hp": 460.0,
		"move_speed_cells": 0.22,
		"attack_dps": 100.0,
		"attack_reach_cells": 0.48,
		"eat_sfx": &"zombie_eat",
		"die_sfx": &"zombie_die",
		# 报纸碎了之后：伤害 ×4、速度 ×4（原版 EnragedDamageScale / EnragedSpeedScale）。
		"frenzy_attack_bonus": 4.0,
		"frenzy_speed_bonus": 4.0,
		"paper_break_iframe_cap": 1000.0,
		"paper_break_iframe_time": 0.25,
		"armors": [&"newspaper"],
		# 这版美术没有 part_head 容器（头部件直接挂在 anim 下），只做断臂阶段。
		"body_stages": &"arm_only",
	},
	{
		"id": &"zombie_gargantuar",
		"name": "巨人僵尸",
		"prefab_path": PATH_GARGANTUAR,
		# --- 以下数值是 PvZ 常规量级，**待定**（等准确值再改）---
		"max_hp": 3600.0,
		# 播放速率 1 的自然步速：walk 动画 ground_swatch 每循环前进 60px / 2.333s
		# ≈ 25.7px/s ÷ 164px 格宽 ≈ 0.157 格/秒。
		"move_speed_cells": 0.157,
		"attack_dps": 0.0,                 # 巨人不用啃咬：伤害走砸击（eat + smash_left），尚未实现
		"attack_reach_cells": 1.0,         # 砸击范围：一格
		# 砸击伤害（一次）。数值待定；给的是 PvZ 常规量级（对僵尸 1800 那一档）。
		"smash_damage": 1800.0,
		# 扔什么：没有小鬼美术，先填普通僵尸（见 ZombieDefinition.throw_zombie_id）
		"throw_zombie_id": &"zombie_basic",
		# 参考原版：固定扔到第 3 列（不是按距离算）。
		"throw_target_column": 3,
		# 血量降到 50% 时自动投掷一次小鬼（原版血线）；太靠近房子（列 <5）不扔。
		"throw_bloodline": 0.5,
		"throw_min_column": 5,
		# 抛物线：0.5 秒落地、抬高一格（参考原版 ThrownImpProjectile）。
		"throw_flight_time": 0.5,
		"throw_arc_height_cells": 1.0,
		"armors": [],
		# 原版巨人不会因为掉头/断臂流血流死；临界阶段只换表现（见 _body_stages_gargantuar）。
		"bleeds": false,
		"body_stages": &"gargantuar",
	},
]


## 查表：按 id 取一行（没有返回空字典）。运行时请走 GameData。
static func get_row(id: StringName) -> Dictionary:
	for row: Dictionary in ROWS:
		if row["id"] == id:
			return row
	return {}


## 身体阶段：血量跌破阈值 → 断臂 / 掉头（**容器**显隐 + 掉一片）。
##
## 这里填的是容器名（`part_arm_outer`），不是精灵名：
## 转换器的动画逐帧写精灵的 `visible`，隐藏精灵会被动画覆盖；
## 容器不在轨道里，隐藏容器 = 整组部件都不画。流程见 docs/部件阶段与容器显隐.md。
##
## 阈值从高到低：0.66 断臂、0.1 掉头（断臂对齐参考的 2/3；掉头只留最后 10%）。
static func _body_stages() -> Array[BodyStage]:
	var out: Array[BodyStage] = []

	# 断臂：整条外臂（上臂/下臂/手）全隐藏，换成只露骨头的备用容器。
	var arm: BodyStage = BodyStage.new()
	arm.threshold = 0.66
	arm.hide_parts.assign([
		&"part_arm_outer",
	])
	arm.show_parts.assign([
		&"part_arm_outer_break",
	])
	arm.drop_texture = DROP_HAND
	arm.drop_part = &"zombie_hand_outer_01"
	# 整组掉落：运行时优先掉 ParticleDrops/arm 的专用件（自动归一化尺寸）；
	# 这里填身上容器名只作粒子件缺失时的备用。
	arm.drop_group = &"part_arm_outer"
	out.append(arm)

	# 掉头：头容器（头骨/下巴/眼珠，以及挂在头里的防具 gate）整体隐藏。
	var head: BodyStage = BodyStage.new()
	head.threshold = 0.1
	head.hide_parts.assign([
		&"part_head",
	])
	head.drop_texture = DROP_HEAD
	head.drop_part = &"zombie_skull_82x69"
	head.drop_group = &"part_head"
	out.append(head)

	return out


## 只做断臂（这一版读报僵尸的美术没有 part_head 容器）。
static func _body_stages_arm_only() -> Array[BodyStage]:
	var out: Array[BodyStage] = []
	var arm: BodyStage = BodyStage.new()
	arm.threshold = 0.5
	arm.hide_parts.assign([
		&"part_arm_outer",
	])
	arm.show_parts.assign([
		&"part_arm_outer_break",
	])
	# `drop_group` 是粒子件缺失时的备用（身上容器）。
	# 实际掉落优先 `ParticleDrops/arm`：整套外臂件，按本体缩放归一化后整组飞出。
	# `drop_texture` 只在两者都找不到时兜底（一只带袖子的手）。
	arm.drop_texture = DROP_HAND
	arm.drop_part = &"zombie_hand_outer_01"
	arm.drop_group = &"part_arm_outer"
	out.append(arm)

	# GDX 参考：头在死亡时掉，不是 0.1 血。
	var head: BodyStage = BodyStage.new()
	head.threshold = 0.0
	head.hide_parts.assign([
		&"part_head",
	])
	head.drop_part = &"zombie_skull_82x69"
	head.drop_group = &"part_head"
	out.append(head)
	return out


## 巨人僵尸：GDX 的 dropArm() 是空的，巨人不掉手；只在死亡时掉头。
## 旗帜僵尸：外臂容器同样是 `part_arm_outer` / `part_arm_outer_break`，
## 0.5 断臂时切到骨头备用件；旗帜美术跟着外臂一起隐藏。
static func _body_stages_flag() -> Array[BodyStage]:
	var out: Array[BodyStage] = []
	var arm: BodyStage = BodyStage.new()
	arm.threshold = 0.5
	arm.hide_parts.assign([
		&"part_arm_outer",
	])
	arm.show_parts.assign([
		&"part_arm_outer_break",
	])
	arm.drop_part = &"zombie_hand_outer_01"
	arm.drop_group = &"part_arm_outer"
	out.append(arm)
	var head: BodyStage = BodyStage.new()
	head.threshold = 0.0
	head.drop_part = &"zombie_skull"
	head.drop_group = &"part_head"
	out.append(head)
	return out


static func _body_stages_gargantuar() -> Array[BodyStage]:
	var out: Array[BodyStage] = []
	var head: BodyStage = BodyStage.new()
	head.threshold = 0.0
	head.hide_parts.assign([
		&"part_head",
	])
	head.drop_part = &"Zombie_gargantuar_jaw"
	# 掉头：运行时优先 `ParticleDrops/head`（9 个部件一起，按本体缩放归一化）。
	head.drop_group = &"part_head"
	out.append(head)
	return out


## 数据包契约：把表转成类型化数组（字段名在这里与 Definition 对齐）。
static func create_entries() -> Array[ZombieDefinition]:
	var out: Array[ZombieDefinition] = []
	for row: Dictionary in ROWS:
		var d: ZombieDefinition = ZombieDefinition.new()
		d.check_row_keys("zombies", row)
		d.id = row["id"]
		d.display_name = row["name"]
		d.faction = GameEnums.Faction.ZOMBIE
		d.prefab_path = row.get("prefab_path", PATH_ZOMBIE)
		d.art_pending = row.get("art_pending", d.art_pending)
		# **必填**：直接下标取，缺字段就报错 —— 不要用 row.get 静默退回 Definition 的默认值，
		# 那等于把"数值"藏在两个地方（表 + 默认值）。
		d.max_hp = row["max_hp"]
		d.move_speed_cells = row["move_speed_cells"]
		d.attack_dps = row["attack_dps"]
		d.attack_reach_cells = row["attack_reach_cells"]
		d.eat_sfx = row.get("eat_sfx", d.eat_sfx)
		d.die_sfx = row.get("die_sfx", d.die_sfx)
		d.visual_scale = row.get("visual_scale", d.visual_scale)
		d.frenzy_attack_bonus = row.get("frenzy_attack_bonus", 1.0)
		d.frenzy_speed_bonus = row.get("frenzy_speed_bonus", 1.0)
		d.paper_break_iframe_cap = row.get("paper_break_iframe_cap", 1000.0)
		d.paper_break_iframe_time = row.get("paper_break_iframe_time", 0.25)
		d.bleeds = row.get("bleeds", true)
		d.armors.assign(row["armors"])
		d.throw_zombie_id = row.get("throw_zombie_id", d.throw_zombie_id)
		d.throw_target_column = row.get("throw_target_column", 0)
		d.throw_bloodline = row.get("throw_bloodline", 0.0)
		d.throw_min_column = row.get("throw_min_column", 0)
		d.throw_flight_time = row.get("throw_flight_time", 0.5)
		d.throw_arc_height_cells = row.get("throw_arc_height_cells", 1.0)
		d.smash_damage = row.get("smash_damage", d.smash_damage)
		var stage_set: StringName = row.get("body_stages", &"default")
		match stage_set:
			&"arm_only":
				d.body_stages = _body_stages_arm_only()
			&"gargantuar":
				d.body_stages = _body_stages_gargantuar()
			&"flag":
				d.body_stages = _body_stages_flag()
			_:
				d.body_stages = _body_stages()
		out.append(d)
	return out
