class_name ArmorDefinition
extends GameDefinition

## 一层防具的定义（路障 / 铁桶 / 砖头……）。
##
## 一个僵尸通过 ZombieDefinition.armors 叠多层，因此这里只描述
## “一层长什么样”，不描述“谁戴了什么”。
##
## 所有字段都可以缺省：缺什么就不生效（不显示 / 不发声 / 不吸伤），
## 属性仍按血量计算 —— 目的是让缺美术的防具也能先跑起来。

@export_group("数值")

## 护甲血量。伤害先扣这里，扣完这一层才轮到下一层 / 本体。
@export var max_hp: float = 200.0

## 火焰伤害对这一层的倍率。1.0 = 正常；报纸用 1.5（原版火焰烧纸更快）。
@export var fire_damage_mult: float = 1.0

@export_group("规则")

## 防具标志位（照抄 P01 `ARMOR_METHOD_FLAGS`，见 `GameEnums.ArmorFlag`）。
## **必须且只能带一个槽位位**（BODY / SHIELD / HELM），否则这一层永远不会被命中。
## 常用组合：
##   200 = HELM+DAMAGEABLE+DROPABLE            路障（塑料，非金属）
##   216 = HELM+METALLIC+DAMAGEABLE+DROPABLE    铁桶 / 头盔
##   68  = SHIELD+DAMAGEABLE                    报纸（非金属；fire_damage_mult 1.5）
##   212 = SHIELD+METALLIC+DAMAGEABLE+DROPABLE  铁门 / 梯子
## 材质（METALLIC）与"能否被打"无关：它只服务磁力菇一类"吸金属"能力。
@export var flags: int = GameEnums.ARMOR_FLAG_DEFAULT

@export_group("损伤阶段")

## 阶段阈值，从高到低。1.0 = 完好。
## 例：[1.0, 0.66, 0.33] → 100~66% / 66~33% / 33~0% 三档。
@export var damage_stages: Array[float] = [1.0, 0.66, 0.33]

## 每阶段显示的**场景节点名**，与 damage_stages 一一对应。
## 找不到节点 = 该阶段不显示，但属性照常生效。
@export var stage_parts: Array[StringName] = []

@export_group("表现")

## 被击中音效名。留空 = 不播。
@export var hit_sfx: StringName = &""


## 是否带某个标志位。
func has_flag(flag: int) -> bool:
	return (flags & flag) != 0


## 这一层的槽位位（BODY / SHIELD / HELM 之一；没配就是 0，等于谁也打不到）。
func slot_mask() -> int:
	return flags & GameEnums.ARMOR_SLOT_MASK


## 金属材质 —— 磁力菇一类能力的唯一判据。**不参与伤害判定**。
func is_metal() -> bool:
	return has_flag(GameEnums.ArmorFlag.METALLIC)
