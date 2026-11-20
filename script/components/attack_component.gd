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

## 攻击距离（**像素**，运行时值）。
## 数据表写的是"格"（`attack_reach_cells`），工厂用 `grid.cells_to_px()` 换算后写进来。
## 0 = 未配置。
@export var reach: float = 0.0
## 每秒伤害。**由数据表灌入**（zombies_all 的 attack_dps）；0 = 未配置。
@export var dps: float = 0.0
## 砸击伤害（一次性）。**由数据表灌入**（zombies_all 的 smash_damage）；0 = 不会砸击。
## 与 `dps` 是两条独立的攻击方式：啃咬是持续的，砸击是一击离散。
@export var smash_damage: float = 0.0
## 当前目标。由 scan() 刷新。
var target: CharacterBase = null

var _swing_accum: float = 0.0


func _init() -> void:
	component_id = &"attack"


## 绑定时按 reach 重建面前的线段。
##
## 为什么必须重建：啃食判定走的是 HitBox 的物理盒（线段），而线段是**场景里手摆**的像素长度。
## 数据表改成"格"之后，如果线段还写着旧的 78px，就会出现
## "数据说 0.6 格、物理盒还是 0.48 格" 的两套值 —— 这正是文档里记过的抖动坑。
## 预制体里的线段只保留**高度**（y，胸/嘴的位置，属于美术），长度一律由数据决定。
##
## 必须 `new` 一份 shape：PackedScene 里的 sub_resource 是所有实例共享的，
## 直接改会连带动到同类单位（见"形状归使用者"那条约定）。
func _on_bind() -> void:
	apply_reach_shape()


## 按当前 reach 重建 HitBox 的线段（幂等；改了 reach 之后可以再调一次）。
func apply_reach_shape() -> void:
	if reach <= 0.0 or host == null:
		return
	var cs := host.get_node_or_null("HitBox/CollisionShape2D") as CollisionShape2D
	if cs == null:
		return
	var src := cs.shape as SegmentShape2D
	var y: float = (src.a.y + src.b.y) * 0.5 if src != null else 0.0
	# 朝向沿用预制体里原来的方向（僵尸朝左 → b.x < a.x），不硬编码
	var sign_x: float = 1.0 if src != null and src.b.x > src.a.x else -1.0
	var seg := SegmentShape2D.new()
	seg.a = Vector2(0.0, y)
	seg.b = Vector2(sign_x * reach, y)
	cs.shape = seg


## 扫描目标并缓存。返回是否找到目标。
func scan() -> bool:
	# 1) 物理盒：僵尸面前那条 HitBox（线段）重叠的植物 HurtBox
	target = null
	if host.hit_box != null and host.age > BattleContext.BOX_WARMUP:
		target = host.ctx.find_plant_in_hitbox(host.hit_box, host.faction)
	# 2) 数学兜底：盒子没配、刚生成（overlap 还没建立）、或目标根本没有 HurtBox 时，
	#    按行 + reach 距离判定。物理盒只是粗筛，不应成为"啃不到"的单点依赖。
	if target == null:
		target = host.ctx.find_blocking_target(host, reach)
	return has_target()


func has_target() -> bool:
	return target != null and is_instance_valid(target) and target.is_targetable()


## 造成 delta 时间对应的伤害。
## 啃咬是"跟着动作走"的持续伤害：动作被减速（冰冻）时，单位时间咬到的伤害同比降低 ——
## 所以这里乘 `motion_rate()`（和动画同一个倍率）。不乘会让"冻住的僵尸照样满速啃"。
func strike(delta: float) -> DamageReport:
	if not has_target() or dps <= 0.0:
		return null
	var rate: float = host.motion_rate() if host != null else 1.0
	if rate <= 0.0:
		return null
	var hit := HitInfo.make(dps * delta * rate, GameEnums.DamageKind.NORMAL, host)
	return host.ctx.deal_damage(target, hit)


## 立即造成一次完整伤害（用于“咬一口”这种离散攻击）。
func strike_once(amount: float) -> DamageReport:
	if not has_target():
		return null
	return host.ctx.deal_damage(target, HitInfo.make(amount, GameEnums.DamageKind.NORMAL, host))


## 砸击：对面前那一格的目标造成一次**离散**伤害（数值来自数据表 `smash_damage`）。
##
## **由动画 method 轨道调用** —— 巨人在 `smash_left`（砸下去那一帧）调它，
## 不要在 `eat`（抬手）里调，那一下打不到东西。
##
## 与 `strike(delta)` 的区别：那是啃咬的持续伤害（乘 motion_rate）；
## 砸击是一次结算，不随动画速率缩放。目标沿用 `scan()` 的结果，
## 没扫过就先扫一次（砸击不应该因为"这帧还没 scan"而空掉）。
func smash_cell() -> DamageReport:
	if smash_damage <= 0.0:
		return null
	if not has_target() and not scan():
		return null
	return strike_once(smash_damage)
