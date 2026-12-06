class_name CharacterBase
extends EntityBase

## 角色基类：植物 / 僵尸 / 载具的共同父类。
##
## 层次（对应参考项目的 TowerDefenseGroundItemBase -> TowerDefenseCharacter）：
##   EntityBase        纯容器：组件表 + tick 编排 + 生命周期
##     CharacterBase   有血、有阵营、有状态机、可被伤害的角色
##       PlantBase     站桩 + 可开火 / 可产出
##       ZombieBase    行走 + 可啃食
##
## 组件和状态机都来自预制体（场景树里的子节点），这里只做"取引用 + 编排"。
## 打开 game/entities/plants/peashooter.tscn 能看到：
##   Health / Visual / Buff / Fire / StateChart(Idle, Attack, Die)
##
## 与参考项目的关键差异：这里**没有 Hurt 系列入口**。
## 受击不通过 target.Hurt(num) 传进去（那样每个子类都要重写五套 Hurt），
## 而是由 ctx.deal_damage(target, hit) 从外部结算 —— 目标只提供
## check_hit() / modify_damage() 两个虚方法参与判定。

## 角色元信息（id / 名字 / 阵营 / 专属预制体），不含数值。
var data: CharacterDefinition = null

var faction: int = GameEnums.Faction.PLANT

# 常用组件的强类型缓存。组件本身仍以 component_id 为唯一键。
var health: HealthComponent = null
var buffs: BuffComponent = null
var visual: VisualComponent = null
var armor: ArmorComponent = null
## 受击盒（场景里的 HurtBox 子节点）。没有就让命中判定退回数学路径。
var hurt_box: HurtBox = null
## 命中盒（场景里的 HitBox 子节点）。形状由具体能力组件配置（开火/啃食）。
var hit_box: HitBox = null
## 实体存活时长（秒，逻辑时间）。用于判断物理盒 overlap 是否已经初始化。
var age: float = 0.0

## 是否参与敌对单位的**近战/砸击索敌**。
##
## 与 `is_targetable()` 分工：那个还管"能不能被投射物打中、能不能被铲"；
## 这个只回答"僵尸会不会为它停下来打"。
## 土豆地雷长出（armed）后设为 false —— 对齐 Gardendless `PotatoMine.grow()` 里的
## `smasherDetectable = false` / `eaterDetectable = false`：巨人会直接踩过去，
## 由地雷自己检测到僵尸身体后引爆，而不是站在雷上反复砸一个砸不动的目标
## （那样巨人会卡死，雷也永远不会炸）。
var melee_selectable: bool = true

## 状态机节点（预制体里的 StateChart）。
var chart: StateChart = null

## 死亡表现已改为「die 动画播完事件驱动」，不再有固定死亡时长（见 begin_death）。
var _dying: bool = false
## 最后一次生效的命中（由 DamageSystem 写入），供死亡 / 掉落表现读取。
## 只描述"最后一击是什么"，不参与伤害结算；切换目标时由下一次命中覆盖。
var last_hit: HitInfo = null

# ------------------------------------------------------------------
# 近战伤害聚合（`BattleContext.queue_melee_damage`）
# ------------------------------------------------------------------
#
# 1000 只僵尸贴在 45 株植物上时，每 tick 会产生 1000 次 `deal_damage`，
# 每次都要建 `HitInfo` + `DamageReport`、走一遍护甲链。而它们打的是**同一个目标**、
# 同一种伤害类型（NORMAL），总和与"逐次结算"完全等价（无溢出时逐次结算本身
# 就是线性的）。所以同一 tick 内按目标累加，tick 末统一结算一次。
#
# 聚合只在**近战啃咬**这条路径上开启（`AttackComponent.strike`）；
# 投射物 / 灰烬 / 碾压仍然一次一结算，`last_hit` 的语义不受影响。
var _melee_pending: float = 0.0
var _melee_queued: bool = false
## 本 tick 第一个打过来的近战来源（结算时作为 `HitInfo.source`）。
var _melee_source: CharacterBase = null


# ------------------------------------------------------------------
# 生命周期
# ------------------------------------------------------------------

func _on_spawn() -> void:
	assert(data != null, "CharacterBase 必须先赋值 data 再 spawn()（由 EntityFactory 负责）")
	faction = data.faction

	# --- 必备组件：从预制体里取，缺了就报出来（比运行时空指针好定位得多）---
	health = get_component(&"health") as HealthComponent
	assert(health != null, "预制体 %s 缺少 HealthComponent" % name)

	buffs = get_component(&"buff") as BuffComponent
	visual = get_component(&"visual") as VisualComponent
	assert(visual != null, "预制体 %s 缺少 VisualComponent" % name)
	# 注意：这里不再往头顶画名字 —— 占位色块那套脚手架已移除。

	armor = get_component(&"armor") as ArmorComponent
	if armor != null:
		armor.setup()

	# 碰撞盒：HurtBox 按身体尺寸初始化；HitBox 交给能力组件配形状。
	hurt_box = get_node_or_null("HurtBox") as HurtBox
	if hurt_box != null:
		hurt_box.setup_for(self, faction)
	hit_box = get_node_or_null("HitBox") as HitBox
	if hit_box != null:
		hit_box.setup_for(self, GameEnums.enemy_hurt_layer_of(faction))

	chart = _find_chart()
	assert(chart != null, "预制体 %s 缺少 StateChart 节点" % name)

	# 先让子类绑定可选组件（fire / move / attack），再启动状态机，
	# 保证状态机第一次 enter 时组件已经就绪。
	_on_character_spawn()
	chart.start()


func _on_tick(delta: float) -> void:
	age += delta
	if chart != null:
		chart.update(delta)


func _find_chart() -> StateChart:
	for c in get_children():
		if c is StateChart:
			return c as StateChart
	return null


## 子类在这里绑定可选组件（fire / produce / move / attack）。
func _on_character_spawn() -> void:
	pass


## 表观速率：叠上 BuffComponent 的位移倍率（减速 / 冰冻 / 加速）。
## 动画和位移都从这里取，所以给僵尸减速就是"动作变慢 + 走慢"，不会滑步。
## 见 pvz2逆向结论/文档/07_僵尸移动与根运动.md：原版加速的入口就是推进速率。
func motion_rate() -> float:
	if buffs == null:
		return 1.0
	return maxf(0.0, buffs.move_multiplier())


## 逻辑节奏：基础抖动 rate × buff 的逻辑倍率。
func action_rate() -> float:
	var out := rate
	if buffs != null:
		out *= buffs.logic_multiplier()
	return maxf(0.0, out)


# ------------------------------------------------------------------
# 状态机回调（StateChart 会调用这三个方法）
# ------------------------------------------------------------------

func state_enter(_state: StringName) -> void:
	pass


func state_update(_state: StringName, _delta: float) -> void:
	pass


func state_exit(_state: StringName) -> void:
	pass


# ------------------------------------------------------------------
# 状态动画（由 StateChart 在状态切换时调用，StateNode.anim 非空才触发）
# ------------------------------------------------------------------

## 切到该状态对应的动画。
func on_state_anim(anim: StringName) -> void:
	if visual != null:
		visual.play_action(anim)


## 当前状态对应的动画名（StateNode.anim；未填返回空）。
func current_state_anim() -> StringName:
	if chart == null:
		return &""
	var node := chart.state_node(chart.current)
	return node.anim if node != null else &""


## 当前状态动画播完后是否循环重播（StateNode.loop；die 之类设 false 停在末帧）。
func should_replay_current_anim() -> bool:
	if chart == null:
		return false
	var node := chart.state_node(chart.current)
	return node != null and node.loop


# ------------------------------------------------------------------
# 动画事件（契约：直接调组件，不再有统一分发器）
# ------------------------------------------------------------------
#
# 参考项目 PvZ_HE 的做法是"动画关键帧里带事件"：`AnimeEvent("fire")` 收到命令
# 才真正生成投射物 —— 视觉和逻辑是同一个时间点。本项目保留这个能力，但**不设
# 转发层**：Godot 的 AnimationPlayer 原生 method 轨道可以直接指向场景里的任意
# 节点，于是轨道直接调能力组件自己：
#
#   path = NodePath("Fire")     method = "launch"   args = [-1]
#   path = NodePath("Produce")  method = "emit"     args = [1]
#
# 好处：组件方法就是事件契约，加一个新事件不用改角色基类；
# 代价：节点名（Fire / Produce）成为运行时契约，改名会让轨道静默失效。


# ------------------------------------------------------------------
# 伤害接口（由 DamageSystem 调用，子类按需重写）
# ------------------------------------------------------------------

## 这次命中是否生效（免疫/无敌/无敌帧）。
func check_hit(_hit: HitInfo) -> bool:
	return not health.dead


## 伤害修正（护甲、抗性、buff）。
func modify_damage(_hit: HitInfo, amount: float) -> float:
	if buffs != null:
		return amount * buffs.incoming_multiplier()
	return amount


## 命中生效后、护甲吸收前调用一次（即使伤害被护甲全吃掉也会调用）。
## 子类用它做"被某种伤害类型打中"的表现，例如读报僵尸被火焰点燃。
func on_hit(_hit: HitInfo) -> void:
	pass


# ------------------------------------------------------------------
# 增益入口（减速 / 冰冻 / 加速）
# ------------------------------------------------------------------
#
# 这几个方法只是 `BuffComponent` 的转发，存在的意义是**调用方不需要知道 buff 组件**：
# 伤害系统 / 子弹 / 关卡事件里写 `target.apply_slow(0.5, 3.0)` 就行。
#
# 加进来之后会同时影响四件事，因为它们都读同一个倍率（见 EntityBase 的"速率收口"）：
#   动画播放速率 → 僵尸位移（根运动）→ 啃咬 DPS → 开火/产出冷却
# 所以给僵尸减速**不用改 MoveComponent**，也不会滑步（动作慢，位移自然慢）。

## 减速：factor 是乘上去的倍率（0.5 = 半速，0 = 定住）。duration <= 0 = 永久。
func apply_slow(factor: float = 0.5, duration: float = 0.0, id: StringName = &"slow") -> void:
	if buffs == null:
		push_warning("单位 %s 没有 BuffComponent，减速无效" % name)
		return
	buffs.apply_slow(factor, duration, id)


## 冰冻减速：命中后挂 `chill` buff（速度变慢 + 表现变蓝）。
## 参数来自子弹数据（ProjectileDefinition.chill_time / chill_move_mult）。
func apply_chill(duration: float = 10.0, move_mult: float = 0.5) -> void:
	if buffs == null:
		push_warning("单位 %s 没有 BuffComponent，冰冻减速无效" % name)
		return
	buffs.apply_chill(duration, move_mult)


## 是否正被冰冻减速（视觉层用它决定变不变蓝）。
func is_chilled() -> bool:
	return buffs != null and buffs.has(&"chill")


## 定住一段时间（黄油 / 冰冻的地面档）。
func apply_freeze(duration: float = 1.0) -> void:
	if buffs == null:
		push_warning("单位 %s 没有 BuffComponent，冻结无效" % name)
		return
	buffs.apply_freeze(duration)


## 是否正被减速（调试 / 表现层判断用）。
func is_slowed() -> bool:
	return buffs != null and buffs.move_multiplier() < 0.999


## 本体真正掉血之后由 DamageSystem 调用（护甲吸收掉的不算）。
## 子类用它做"血量相关表现"，比如僵尸的断臂 / 掉头。
func on_damaged(_amount: float) -> void:
	pass


## 是否还能被索敌/命中。死亡到回收之间有一段"正在播死亡表现"的窗口，
## 这期间必须立刻退出索敌，否则会出现"打尸体"的诡异行为。
func is_targetable() -> bool:
	return alive and not is_removed and not _dying and health != null and not health.dead


# ------------------------------------------------------------------
# 死亡
# ------------------------------------------------------------------

## 由 ctx 在结算出 killed 之后调用，业务代码不要直接调。
func begin_death() -> void:
	if _dying:
		return
	_dying = true
	alive = false
	# 先切到死亡态：state_enter 会立刻执行，这样"死亡瞬间要关掉的能力"有明确落点。
	if chart != null and chart.has_state(&"die"):
		chart.change(&"die", true)
	disable_all_components()
	# 等 die 动画 + 淡出真正播完才回收（事件驱动、不限时间）：
	# 僵尸被减速时动画会拉长，旧的固定延迟会提前把它收走。
	if visual != null:
		visual.play_death(func() -> void: ctx.request_remove(self))
	else:
		ctx.request_remove(self)
	_on_death()


func _on_death() -> void:
	pass


# ------------------------------------------------------------------
# 几何（供索敌/命中使用）
# ------------------------------------------------------------------

func body_size() -> Vector2:
	if visual != null:
		return visual.body_size
	return Vector2(64, 76)


func body_width() -> float:
	return body_size().x


func body_height() -> float:
	return body_size().y


## 身体中心的 y（body 的锚点在脚底，中心要往上半个身位）。
func body_center_y() -> float:
	return global_position.y - body_height() * 0.5


## 头部命中点（抛投弹的瞄准点）。
## 优先读预制体根下摆的 HeadPoint 节点（场景侧校准，摆哪算哪）；
## 没摆就按身型比例推算到身体上部（脸部区域）。
var _head_point_node: Node2D = null

func head_point() -> Vector2:
	if _head_point_node == null or not is_instance_valid(_head_point_node):
		_head_point_node = get_node_or_null("HeadPoint") as Node2D
	if _head_point_node != null:
		return _head_point_node.global_position
	return Vector2(global_position.x, body_center_y() - body_height() * 0.35)
