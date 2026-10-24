class_name DamageSystem
extends RefCounted

## 伤害结算：全项目唯一的伤害流程。
##
## 参考项目的问题（TowerDefenseCharacterInstance + TowerDefenseCharacter 里）：
##   Hurt / SmashHurt / ExplodeHurt / FlagHurt / ProjectileHurt 五套入口，
##   每套里面都要把「护盾 -> 头盔 -> 身体 -> 本体」的判定链重抄一遍，
##   合计 500+ 行高度重复代码；改一条规则要改五个地方，极易漏。
##
## 这里用**模板方法**把流程固定成一条链：
##   1. 询问目标“这次命中是否被免疫/挡下”   -> target.check_hit()
##   2. 询问目标“有多少减伤”（护甲/buff）    -> target.modify_damage()
##   3. 扣血                              -> health.take()
##   4. 组装结果                          -> DamageReport
## 不同敌人要差异，只需要重写第 1、2 步的虚方法，流程永远只有一份。

static func resolve(target: CharacterBase, hit: HitInfo) -> DamageReport:
	var report := DamageReport.new()
	report.requested = hit.amount

	if target == null or not is_instance_valid(target) or target.is_removed:
		report.blocked = true
		return report

	# 1. 免疫检查
	if not target.check_hit(hit):
		report.blocked = true
		return report

	# 2. 减伤
	var final_amount := hit.amount
	if not hit.pierce:
		final_amount = target.modify_damage(hit, hit.amount)
	report.absorbed = maxf(0.0, hit.amount - final_amount)

	if final_amount <= 0.0:
		report.blocked = true
		return report

	# 3. 扣血
	report.dealt = target.health.take(final_amount)
	report.killed = target.health.dead
	return report
