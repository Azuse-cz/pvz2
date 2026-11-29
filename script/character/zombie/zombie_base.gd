class_name ZombieBase
extends CharacterBase

## 僵尸：行走 + 啃食。
##
## 状态（预制体里的 StateChart 子节点）：walk / eat / die
##   walk --scan 到阻挡--> eat
##   eat  --目标消失--> walk
## 组件不自己发伤害，也不自己判断"该不该走"，全部在这三个回调里。

var move: MoveComponent = null
var attack: AttackComponent = null
## 身体阶段（断臂 / 掉头）。预制体没挂就是 null，不影响其它行为。
var damage_stage: DamageStageComponent = null
var buttered := false
var inked := false

## T22 实验路由标记：`true` = 集中调度（`ZombieSystem`）可以用
## "visual → buff → move → `_on_tick`" 的缓存引用直调来替代通用组件分发。
##
## 由 `BattleContext` 在实体登记时判定（执行记录只含 visual/buff/move）。
## `false` 的单位在集中调度里仍走完整的 `EntityBase.tick()`，行为零改动。
## 关闭实验（`ZombieSystem.mode = MODE_COMPONENT`）时本字段完全不参与运行。
var em_fast: bool = true

## walk 状态索敌的节流间隔（逻辑帧，60Hz 下 3 = 50ms）。
## **手感回退开关**：改回 1 即恢复"每帧 scan"的旧行为，不需要动其它任何代码。
## 代价：啃食/索敌最多晚 (ATTACK_SCAN_EVERY-1) 帧才被发起。
const ATTACK_SCAN_EVERY: int = 3
var _scan_wait: int = 0

## ---------------- 叶绿素携带者（僵尸侧） ----------------
## 参考 Gardendless 的 plantFood.ts：携带者本身仍按普通僵尸行动，
## 表现上整体染绿 + 身上一直挂绿色电弧；死亡时把掉落请求交给
## `ctx.spawn_plant_food_drop()`，掉落物规则集中在 PlantFoodField。
## 浅一档的绿色：只把绿通道轻微提亮，红/蓝少压一点，避免整只僵尸发黑。
const CARRIER_TINT := Color(0.85, 1.12, 0.85)

## 是否携带叶绿素（由 EntityFactory 在出生时按调参表概率决定）。
var plantfood_carrier := false
var _carrier_aura: Node2D = null


var zombie_data: ZombieDefinition:
	get:
		return data as ZombieDefinition


## 选卡阶段的预览姿态（"即将来袭"展示用）：**不注册、不 tick**，
## 只绑定美术并播待机动画，站定不动。用完由 battle 侧 queue_free。
func pose_for_preview() -> void:
	set_physics_process(false)
	set_process(false)
	# 预览不经过 spawn：`visual` 这个成员还没被 _on_spawn 赋值，直接问组件。
	var v := get_component(&"visual") as VisualComponent
	if v != null:
		visual = v
		v.bind_for_preview()


func _on_spawn() -> void:
	kind_tag = GameEnums.KIND_ZOMBIE
	super._on_spawn()


func _on_character_spawn() -> void:
	move = get_component(&"move") as MoveComponent
	attack = get_component(&"attack") as AttackComponent
	damage_stage = get_component(&"damage_stage") as DamageStageComponent
	# 初始容器状态：正常外臂显示、断臂骨头隐藏（不依赖场景默认值 / 动画首帧）。
	if damage_stage != null:
		damage_stage.reset_parts()
	# 默认关闭两个效果 overlay；动画仍保留原始 visible/texture 轨道。
	_set_effect_visible("butter", false)
	_set_effect_visible("ink", false)
	# 多段动画的统一规则（读报碎纸过渡 / 巨人砸击与投掷）：时长跟原动画、播完按 auto_to 接下一段。
	_calibrate_auto_after()
	var ap := get_node_or_null("AnimationPlayer") as AnimationPlayer
	if ap != null and not ap.animation_finished.is_connected(_on_stage_anim_finished):
		ap.animation_finished.connect(_on_stage_anim_finished)


## 把每个"有 auto_to 的状态"的停留时长校准成它**原动画的长度**。
## 不在场景里手填：动画长度只有一份真相（AnimationLibrary），手抄进 auto_after
## 就是第二份，美术重导后会悄悄漂移 —— 表现是"动作播到一半被切回 walk"。
func _calibrate_auto_after() -> void:
	if chart == null:
		return
	var ap := get_node_or_null("AnimationPlayer") as AnimationPlayer
	if ap == null:
		return
	for child in chart.get_children():
		var node := child as StateNode
		if node == null or node.auto_to == &"" or node.anim == &"":
			continue
		if ap.has_animation(node.anim):
			node.auto_after = ap.get_animation(node.anim).length


## 一段动作的动画自然播完 → 立刻按 StateNode.auto_to 接下一段。
## 只在"当前段就是这段动画"时推进；动作被其它状态打断时不误切。
func _on_stage_anim_finished(anim_name: StringName) -> void:
	if chart == null:
		return
	var node := chart.state_node(chart.current)
	if node == null or node.anim != anim_name or node.auto_to == &"":
		return
	chart.change(node.auto_to)


## 本体掉血后检查身体阶段（断臂 / 掉头）。由 DamageSystem 调用。
## `amount` 是这一击真正打进本体的伤害 —— 身体阶段用它决定掉落物崩多远。
func on_damaged(amount: float) -> void:
	super.on_damaged(amount)
	if damage_stage != null:
		damage_stage.on_damaged(amount)


func set_buttered(value: bool) -> void:
	buttered = value
	_set_effect_visible("butter", value)


func set_inked(value: bool) -> void:
	inked = value
	_set_effect_visible("ink", value)


func _set_effect_visible(label: String, value: bool) -> void:
	# C21 原生 visible 迁移：效果件由 part_mapping.json 的 effect 槽位 gate 包裹
	# （gate_effect_butter / gate_effect_ink；native 模式序列化默认 visible=false）。
	# 逻辑只改 gate.visible；动画轨道只写 Sprite2D 自身 visible，两者作用在不同
	# 节点上互不覆盖——与皮肤/防具 gate 同一架构，不再经过 PartsComponent。
	#
	# 预制体删掉 Point 后没有 gate 节点：改走视觉层的数据组（同名 group），
	# GPU 变体 mesh 会按它换档，效果件依然能显隐。
	var gate_name := StringName("gate_effect_" + label)
	var gate: Node = find_child(gate_name, true, false)
	if gate == null:
		if visual != null and visual.set_part_visible(gate_name, value):
			return
		push_warning("ZombieBase: effect gate not found: " + label)
		return
	gate.visible = value


# ------------------------------------------------------------------
# 叶绿素携带者表现
# ------------------------------------------------------------------

## 设置为叶绿素携带者。由 EntityFactory 在出生时按调参表概率调用。
## 染色走 VisualComponent.tint（与冰冻蓝同一条 modulate 通路），
## 电弧用现成的 plant_food_universal + PlantFoodArc 规则（animation / animation2 轮换）。
func set_plantfood_carrier(value: bool) -> void:
	if plantfood_carrier == value:
		return
	plantfood_carrier = value
	if visual != null:
		visual.tint = CARRIER_TINT if value else Color.WHITE
	if value:
		_spawn_carrier_aura()
	elif _carrier_aura != null and is_instance_valid(_carrier_aura):
		_carrier_aura.queue_free()
		_carrier_aura = null


func is_plantfood_carrier() -> bool:
	return plantfood_carrier


func _spawn_carrier_aura() -> void:
	if _carrier_aura != null and is_instance_valid(_carrier_aura):
		return
	# 组合方式与叶绿素掉落物一致：plant_food_universal + PlantFoodArc；
	# 额外包一层把动画里的 ±4095 大 z 收进角色局部预算（见脚本注释）。
	var aura := PlantFoodCarrierAura.new()
	aura.position = Vector2(0.0, -body_height() * 0.65)
	add_child(aura)
	_carrier_aura = aura


# ------------------------------------------------------------------
# 状态逻辑
# ------------------------------------------------------------------

## 临界（掉头）状态：血量跌破掉头阈值后的弥留阶段。
## 规则：啃咬不再造成伤害（state_update 的 eat 分支）；本体持续掉血直到死亡。
func is_critical() -> bool:
	return damage_stage != null and damage_stage.is_final_stage()


func state_enter(state: StringName) -> void:
	match state:
		&"walk":
			if move != null:
				move.start()
			if buttered:
				_set_effect_visible("butter", true)
			if inked:
				_set_effect_visible("ink", true)
		&"eat":
			if move != null:
				move.stop()
			visual.play_action(&"eat")
			# 啃食音效（参考 Zombie.playEat 的咀嚼音）；缺资源时静默跳过。
			if zombie_data != null:
				AudioManager.play(zombie_data.eat_sfx)
			if buttered:
				_set_effect_visible("butter", true)
			if inked:
				_set_effect_visible("ink", true)
		&"die":
			if move != null:
				move.stop()
			_set_effect_visible("butter", false)
			_set_effect_visible("ink", false)
			if zombie_data != null:
				AudioManager.play(zombie_data.die_sfx)


func state_update(state: StringName, delta: float) -> void:
	# 临界僵尸持续掉血直到真的死亡（所有状态下都结算，die 态里自动跳过）。
	_tick_critical_bleed(delta)
	match state:
		&"walk":
			# 索敌节流：炮灰数量上来后每帧对每只做物理重叠查询太贵；
			# ATTACK_SCAN_EVERY = 1 即旧行为（每帧扫描）。
			var found := false
			if attack != null:
				_scan_wait += 1
				if _scan_wait >= ATTACK_SCAN_EVERY:
					_scan_wait = 0
					found = attack.scan()
			if found:
				chart.change(&"eat")
			elif move != null and not move.moving:
				# 啃完（或一开始）就把位移重新打开
				move.start()
		&"eat":
			if attack == null or not attack.has_target():
				chart.change(&"walk")
			else:
				# 临界（掉头）僵尸只剩弥留之力：啃咬动画照播，但不再造成伤害
				if not is_critical():
					attack.strike(delta)


func state_exit(state: StringName) -> void:
	if state == &"walk" and move != null:
		move.stop()


func _on_death() -> void:
	ctx.stats.zombies_killed += 1
	# 灰烬爆炸炸死：防具没被逐层打碎，也要按当前阶段掉下来。
	if armor != null and last_hit != null \
			and (last_hit.kind == GameEnums.DamageKind.EXPLOSIVE or last_hit.tag == &"ash"):
		armor.drop_layers_on_death(maxf(last_hit.amount, 1.0))
	# 携带者死亡掉落一个叶绿素（掉落物本体已完工，位置从尸体处开始随机游走）。
	if plantfood_carrier and ctx != null:
		ctx.spawn_plant_food_drop(global_position + Vector2(0.0, -body_height() * 0.35))


## 临界（掉头）僵尸的持续掉血：血量跌破掉头阈值后一路流干直到真的死亡。
## 速率来自调参表（crit_bleed_ratio：每秒流掉最大血量的比例，跨僵尸共用）。
## **不走 DamageSystem/deal_damage**：这是状态结算不是一次攻击 ——
## 不触发闪光/掉落物/统计，直接扣本体血；流干后走正常 begin_death。
func _tick_critical_bleed(delta: float) -> void:
	if zombie_data != null and not zombie_data.bleeds:
		return
	if not is_critical() or health == null or health.dead:
		return
	var t := GameData.get_tuning()
	var ratio: float = t.crit_bleed_ratio if t != null else 0.25
	health.take(health.max_hp * ratio * delta)
	if health.dead:
		begin_death()
