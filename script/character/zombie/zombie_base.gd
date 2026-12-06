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

## walk 状态索敌的节流间隔（**秒**，不是逻辑帧）。
## 炮灰数量上来后每帧对每只做物理重叠查询太贵，所以隔一段时间才扫一次。
## **必须用秒而不是帧数**：逻辑步长是 30 Hz（`project.godot` 的
## `common/physics_ticks_per_second`，对齐参考实现），写成"每 3 帧"会随 tick 率
## 悄悄变成 100 ms；这里固定 50 ms，与 60 Hz 时代的观感一致，改 tick 率不用跟着改。
## **手感回退开关**：改成 0.0 即恢复"每帧 scan"的旧行为，不需要动其它任何代码。
const ATTACK_SCAN_INTERVAL: float = 0.05
var _scan_wait: float = 0.0

## 数据表里这个僵尸会不会"临界流血"（`ZombieDefinition.bleeds`）。
##
## **缓存成 bool 而不是每 tick 读 `zombie_data`**：`zombie_data` 是带 `as` 转换的
## 属性 getter（`return data as ZombieDefinition`），而 `_tick_critical_bleed`
## 每 tick 每单位都要问一次。数据在出生后不变，这里在 `_on_character_spawn` 定一次。
var _bleeds: bool = false

## ---------------- 行走批量接管（`ZombieVisualBatch`） ----------------
##
## 非 false 表示"本 tick 的位移 / 步态 / 索敌已经由批量驱动在同一个循环里做完"，
## 实体自己的 `tick()` 必须**整段跳过**（否则同一 tick 走两遍位移，速度翻倍）。
##
## 合同（与 `ZombieVisualBatch._fill/_drop` 一一对应）：
## - 只由批次在 `_advance()` 里置位，且**只在本 tick 内有效**：`tick()` 读到就消费掉，
##   下一秒没人置位就自动回到原路径；
## - 批次接管的前提包含"状态没换过"（`_state_rev`），所以状态机不会在接管期间换态；
## - 状态一换（walk → eat / die），批次当帧 `_drop`，下一 tick 走回原来那套。
var _swarm_owned: bool = false

## 状态切换计数。批次只在"这个值没变"时接管 —— 状态一换就立刻退出，
## 不需要在两个系统之间再同步一份状态名。
var _state_rev: int = 0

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


## 行走批量接管期间，本 tick 的所有工作（位移 / 步态 / 视觉 / 索敌）已经由
## `ZombieVisualBatch` 一次做完，这里只补 `age` 并消费标记。
##
## 为什么能整段跳过：接管前提由批次逐 tick 校验（状态没换、无 buff、在地面驱动、
## 未被击退、动画可批……），任何一条不成立它都会 `_drop` 并把字段原样交还
## （`_ground_prev` / 步幅标定 / `actual_speed_px`），下一 tick 就走回原路径。
func tick(delta: float) -> void:
	if _swarm_owned:
		_swarm_owned = false
		age += delta
		return
	super.tick(delta)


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
	# 缓存"会不会临界流血"：`_tick_critical_bleed` 每 tick 每单位都要问一次。
	_bleeds = zombie_data != null and zombie_data.bleeds


## 把每个"有 auto_to 的状态"的停留时长校准成它**原动画的长度**。
## 不在场景里手填：动画长度只有一份真相（AnimationLibrary），手抄进 auto_after
## 就是第二份，美术重导后会悄悄漂移 —— 表现是"动作播到一半被切回 walk"。
func _calibrate_auto_after() -> void:
	if chart == null:
		return
	var ap := get_node_or_null("AnimationPlayer") as AnimationPlayer
	for child in chart.get_children():
		var node := child as StateNode
		if node == null or node.auto_to == &"" or node.anim == &"":
			continue
		if ap != null and ap.has_animation(node.anim):
			node.auto_after = ap.get_animation(node.anim).length
		elif visual != null:
			# 独立 GPU（没有 AnimationPlayer）：长度以烘焙数据为唯一真相。
			# 漏了它 `auto_after` 就是 0 → 两段式动作（巨人 eat→smash_left / fire→cannon_fire）
			# 永远等不到转移，会卡在第一段。
			var baked: float = visual.baked_length(node.anim)
			if baked > 0.0:
				node.auto_after = baked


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
		# 掉头（最终阶段）之后每 tick 要结算"临界流血"，那不属于行走批的职责。
		# 这里只是状态机版本号 +1：批次下一次校验就把单位交还给原路径，
		# 之后由 `state_update → _tick_critical_bleed` 正常结算（不受伤害频率影响）。
		if damage_stage.is_final_stage():
			_state_rev += 1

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
	# 批次接管只认"状态没换过"：进新状态就当帧作废它的接管资格（见 `_swarm_owned`）。
	_state_rev += 1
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
			# ATTACK_SCAN_INTERVAL = 0.0 即旧行为（每帧扫描）。
			var found := false
			if attack != null:
				_scan_wait += delta
				if _scan_wait >= ATTACK_SCAN_INTERVAL:
					_scan_wait = 0.0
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
	_state_rev += 1
	if state == &"walk" and move != null:
		move.stop()


func _on_death() -> void:
	ctx.stats.zombies_killed += 1
	# 死亡时身上还留着的防具都要掉下来 / 隐藏：正常击杀会先打碎防具（hp=0 的层
	# 自动跳过），但穿透伤害和"掉头阈值先到"的死亡可以绕过它 —— 不处理的话
	# 无头僵尸会顶着路障/铁桶演完整段 die（用户报的"掉头没隐藏防具"）。
	if armor != null:
		var dmg: float = 1.0
		if last_hit != null:
			dmg = maxf(last_hit.amount, 1.0)
		armor.drop_layers_on_death(dmg)
	# 携带者死亡掉落一个叶绿素（掉落物本体已完工，位置从尸体处开始随机游走）。
	if plantfood_carrier and ctx != null:
		ctx.spawn_plant_food_drop(global_position + Vector2(0.0, -body_height() * 0.35))


## 临界（掉头）僵尸的持续掉血：血量跌破掉头阈值后一路流干直到真的死亡。
## 速率来自调参表（crit_bleed_ratio：每秒流掉最大血量的比例，跨僵尸共用）。
## **不走 DamageSystem/deal_damage**：这是状态结算不是一次攻击 ——
## 不触发闪光/掉落物/统计，直接扣本体血；流干后走正常 begin_death。
func _tick_critical_bleed(delta: float) -> void:
	if not _bleeds:
		return
	if not is_critical() or health == null or health.dead:
		return
	var t := GameData.get_tuning()
	var ratio: float = t.crit_bleed_ratio if t != null else 0.25
	health.take(health.max_hp * ratio * delta)
	if health.dead:
		begin_death()
