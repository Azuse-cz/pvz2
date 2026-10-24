class_name HitInfo
extends RefCounted

## 一次命中的描述。只描述“打过来什么”，不含结算结果。

var amount: float = 0.0
var kind: int = GameEnums.DamageKind.NORMAL
## 是否无视护甲/减伤。
var pierce: bool = false
## 伤害来源实体，可能为空（环境伤害）。
var source: EntityBase = null
## 技能标签，用于“同类伤害免疫”“火焰点燃”这类附加规则。
var tag: StringName = &""


static func make(p_amount: float, p_kind: int = GameEnums.DamageKind.NORMAL, p_source: EntityBase = null) -> HitInfo:
	var h := HitInfo.new()
	h.amount = p_amount
	h.kind = p_kind
	h.source = p_source
	return h
