class_name GameEnums
extends RefCounted

## 全局枚举与常量集合。
##
## 参考项目把这些散在 TowerDefenseEnum / GeneralEnum 里，还混入了大量
## “看起来像枚举、其实是数值配置”的东西（如 ARMOR_METHOD_FLAGS）。
## 这里只放**真正影响分支逻辑**的枚举；数值参数一律进 Resource 数据。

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

## 阵营敌对判断，唯一入口。
static func is_hostile(a: int, b: int) -> bool:
	if a == Faction.NEUTRAL or b == Faction.NEUTRAL:
		return false
	return a != b
