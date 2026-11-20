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

	# 记录这一击，供死亡/掉落表现读取（灰烬炸死掉防具、上勾拳头飞更高）。
	target.last_hit = hit
	# 命中生效后先通知目标（护甲吸收前）：读报僵尸靠它识别火焰伤害。
	target.on_hit(hit)

	# 2. 减伤
	var final_amount := hit.amount
	if not hit.pierce:
		final_amount = target.modify_damage(hit, hit.amount)
	report.absorbed = maxf(0.0, hit.amount - final_amount)

	if final_amount <= 0.0:
		report.blocked = true
		return report

	# 3. 护甲吸收（先吃防具，剩下的才落到本体；穿透伤害 hit.pierce 无视整条护甲链）
	#    absorb 内部按 `armors` 顺序 + 槽位过滤决定吃哪一层：抛射物的 armor_slots
	#    不含 SHIELD，于是越过手持盾直接打头盔 / 本体（见 ArmorComponent 类注释）。
	var to_body := final_amount
	if target.armor != null and not hit.pierce:
		var res: ArmorComponent.Result = target.armor.absorb(hit, final_amount)
		# 被防具吃掉的 = 总伤害 - 继续往下的 - 穿透直伤本体的
		report.absorbed += maxf(0.0, final_amount - res.to_body - res.bypass)
		to_body = res.to_body + res.bypass

	if to_body <= 0.0:
		# 全被护甲吃了：没有扣到本体，但也不算 "blocked"。
		return report

	# 4. 扣血
	report.dealt = target.health.take(to_body)
	report.killed = target.health.dead
	# 5. 通知目标"本体掉血了"（身体阶段：断臂 / 掉头）。是显式调用，不是信号。
	if report.dealt > 0.0:
		target.on_damaged(report.dealt)
	return report
