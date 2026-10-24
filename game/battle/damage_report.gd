class_name DamageReport
extends RefCounted

## 一次伤害结算的结果。
##
## 参考项目靠“函数返回值 = 溢出伤害”这一条隐式约定传递结算结果，
## 调用方很难知道“到底破了没破甲、死没死、还剩多少”。
## 这里用一个显式结果对象，字段自解释，也方便 UI / 日志 / 成就系统消费。

## 请求的伤害。
var requested: float = 0.0
## 实际造成的伤害（扣血数值）。
var dealt: float = 0.0
## 被减伤/护甲吸收的部分。
var absorbed: float = 0.0
## 是否致死。
var killed: bool = false
## 是否被完全挡下（无敌、免疫）。
var blocked: bool = false


func _to_string() -> String:
	return "DamageReport(req=%.1f dealt=%.1f absorbed=%.1f killed=%s blocked=%s)" % [
		requested, dealt, absorbed, killed, blocked
	]
