class_name AttackComponent
extends ComponentBase

## 近战/啃食能力。
##
## 参考项目的 AttackComponent 里塞了 186 行：索敌、蒜头判断、梯子判断、
## 碾压判定、目标替换（打植物时换成格子里的实际目标）全在一起，
## 并且直接对具体子类做分支（if parent is TowerDefenseZombie ...），
## 新增一种角色就要改这个公共组件。
##
## 这里拆干净：
##   - 索敌交给 ctx（它拥有棋盘和注册表）；
##   - 组件只提供 scan() / strike() 两个**能力**；
##   - 什么时候打，由角色的状态机决定（WALK 不打，EAT 才打）。
## 组件不再自己偷偷 tick 出伤害 —— 行为可见，顺序可控。

## 攻击距离（像素）。同一行内按 x 距离判定。
@export var reach: float = 46.0
## 每秒伤害。在预制体里调。
@export var dps: float = 40.0
## 当前目标。由 scan() 刷新。
var target: CharacterBase = null

var _swing_accum: float = 0.0


func _init() -> void:
	component_id = &"attack"


## 扫描目标并缓存。返回是否找到目标。
func scan() -> bool:
	target = host.ctx.find_blocking_target(host, reach)
	return has_target()


func has_target() -> bool:
	return target != null and is_instance_valid(target) and target.is_targetable()


## 造成 delta 时间对应的伤害。
func strike(delta: float) -> DamageReport:
	if not has_target() or dps <= 0.0:
		return null
	var hit := HitInfo.make(dps * delta, GameEnums.DamageKind.NORMAL, host)
	return host.ctx.deal_damage(target, hit)


## 立即造成一次完整伤害（用于“咬一口”这种离散攻击）。
func strike_once(amount: float) -> DamageReport:
	if not has_target():
		return null
	return host.ctx.deal_damage(target, HitInfo.make(amount, GameEnums.DamageKind.NORMAL, host))
