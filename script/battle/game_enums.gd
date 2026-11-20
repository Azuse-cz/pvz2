class_name GameEnums
extends RefCounted

## 全局枚举与常量集合。
##
## 参考项目把这些散在 TowerDefenseEnum / GeneralEnum 里，还混入了大量
## “看起来像枚举、其实是数值配置”的东西。
## 这里只放**真正影响分支逻辑**的枚举；数值参数一律进 Resource 数据。
##
## 例外：`ArmorFlag` 是**行为标志位**（决定走哪条分支），不是数值，所以留在枚举里。
## 位值与 PvZ_HE 的 `TowerDefenseEnum.ARMOR_METHOD_FLAGS` 逐位对齐，便于与参考实现对照。

## 阵营。
enum Faction {
	PLANT = 0,
	ZOMBIE = 1,
	NEUTRAL = 2,
}

## 伤害类型。用于抗性、特效、音效分支。
enum DamageKind {
	NORMAL = 0,
	FIRE = 1,
	ICE = 2,
	EXPLOSIVE = 3,
}

## 防具标志位（照抄 P01 `ARMOR_METHOD_FLAGS`，位值一一对应）。
##
## **槽位**（三选一，决定这一层挂在哪、以及哪种攻击能从它开始吃伤害）：
##   BODY   身体层
##   SHIELD 手持盾层（铁门 / 报纸 / 梯子）—— 抛射物可以越过它
##   HELM   头戴盔层（路障 / 铁桶 / 头盔）
## **材质**（与槽位正交，可同时成立）：
##   METALLIC 金属 —— 磁力菇一类"吸金属"能力的唯一判据；**不影响能否被打**。
## **行为**：
##   INVINCIBLE      无敌：整层吞掉伤害，不往下传
##   DAMAGEABLE      有破损阶段（按血量换 stage_parts）；不带则永远停在 0 档
##   DROPABLE        破层时掉碎片；不带则直接消失
##   PASSDAMAGE      伤害同时打本层和本体（本层照扣，本体照吃）
##   ABSORBOVERFLOW  强制吞掉溢出（即使开了 overflow_damage 也不往下传）
##   CANT_PENETRATE  阻挡"穿透型"弹体继续飞
enum ArmorFlag {
	NOONE = 1 << 0,
	BODY = 1 << 1,
	SHIELD = 1 << 2,
	HELM = 1 << 3,
	METALLIC = 1 << 4,
	INVINCIBLE = 1 << 5,
	DAMAGEABLE = 1 << 6,
	DROPABLE = 1 << 7,
	PASSDAMAGE = 1 << 8,
	ABSORBOVERFLOW = 1 << 9,
	CANT_PENETRATE = 1 << 10,
}

## 三个槽位位的合集（= 14）。命中信息用这个掩码表达"这一发能打到哪些槽"。
const ARMOR_SLOT_MASK: int = ArmorFlag.BODY | ArmorFlag.SHIELD | ArmorFlag.HELM

## 抛射物（投手）能打到的槽：头盔 + 本体，**不含手持盾**（= 10）。
## 等价于 P01 里"投手弹 damageFlags 只带 HITBODY"：越过铁门 / 报纸 / 梯子，直接伤本体。
const ARMOR_SLOT_LOB: int = ArmorFlag.BODY | ArmorFlag.HELM

## 一层防具的默认标志：头戴 + 可损 + 可掉（P01 的默认组合，= 200）。
const ARMOR_FLAG_DEFAULT: int = ArmorFlag.HELM | ArmorFlag.DAMAGEABLE | ArmorFlag.DROPABLE


## 战斗结果。
enum MatchResult {
	ONGOING = 0,
	WIN = 1,
	LOSE = 2,
}

## 实体类别标签。集中声明，避免各处手写字符串。
const KIND_PLANT: StringName = &"plant"
const KIND_ZOMBIE: StringName = &"zombie"
const KIND_PROJECTILE: StringName = &"projectile"
const KIND_SUN: StringName = &"sun"
const KIND_ITEM: StringName = &"item"   ## 场景物件（小推车这类非战斗单位）

## 物理层（Area2D 的 collision_layer / collision_mask 位）。
## 命名规则：谁"被"打 → *_HURT（受击盒）；谁"去打" → *_HIT（命中盒）。
## 在 project.godot 的 Layer Names → 2D Physics 里按同样顺序命名，
## 编辑器里配 mask 时会显示成名字而不是数字。
const L_PLANT_HURT: int = 1 << 0      # 1    植物身体
const L_ZOMBIE_HURT: int = 1 << 1     # 2    僵尸身体
const L_PLANT_HIT: int = 1 << 2       # 4    植物攻击/索敌区
const L_ZOMBIE_HIT: int = 1 << 3      # 8    僵尸攻击/啃食区
const L_PROJECTILE_HIT: int = 1 << 4  # 16   投射物命中区


## 按阵营取"受击盒"所在层。
static func hurt_layer_of(faction: int) -> int:
	match faction:
		Faction.PLANT:
			return L_PLANT_HURT
		Faction.ZOMBIE:
			return L_ZOMBIE_HURT
	return 0


## 按阵营取"敌方受击层"（攻击方 mask 用这个）。
static func enemy_hurt_layer_of(faction: int) -> int:
	match faction:
		Faction.PLANT:
			return L_ZOMBIE_HURT
		Faction.ZOMBIE:
			return L_PLANT_HURT
	return 0


## 阵营敌对判断，唯一入口。
static func is_hostile(a: int, b: int) -> bool:
	if a == Faction.NEUTRAL or b == Faction.NEUTRAL:
		return false
	return a != b
