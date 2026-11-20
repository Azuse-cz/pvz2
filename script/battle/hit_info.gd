class_name HitInfo
extends RefCounted

## 一次命中的描述。只描述“打过来什么”，不含结算结果。

var amount: float = 0.0
var kind: int = GameEnums.DamageKind.NORMAL
## 是否无视护甲/减伤（小推车碾压这类）。**整条护甲链全跳过**。
var pierce: bool = false
## 本次命中能落到哪些防具槽（`GameEnums.ArmorFlag` 的 BODY / SHIELD / HELM 位）。
##
## 默认三槽全开 = 按 `armors` 顺序从最外层吃起。
## 抛射物（投手）把 SHIELD 位去掉 —— **越过手持盾**（铁门 / 报纸 / 梯子），
## 直接从头盔 / 本体开始吃。这才是"投手打不到铁门"的唯一判据，
## 与防具的材质（METALLIC）无关：材质只回答"能不能被磁力菇吸"。
##
## 与 `pierce` 的分工：`pierce` = 连头盔一起无视；`armor_slots` 只筛"从哪一层开始吃"。
var armor_slots: int = GameEnums.ARMOR_SLOT_MASK
## 伤害来源实体，可能为空（环境伤害）。
var source: EntityBase = null
## 技能标签，用于"同类伤害免疫""火焰点燃"这类附加规则。
var tag: StringName = &""


## 这一发能不能落到某个槽位。`slot` 传单个位（如 `ArmorFlag.SHIELD`）。
func can_hit_slot(slot: int) -> bool:
	return (armor_slots & slot) != 0


static func make(p_amount: float, p_kind: int = GameEnums.DamageKind.NORMAL, p_source: EntityBase = null) -> HitInfo:
	var h := HitInfo.new()
	h.amount = p_amount
	h.kind = p_kind
	h.source = p_source
	return h
