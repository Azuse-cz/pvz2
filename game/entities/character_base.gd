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
var data: CharacterData = null

var faction: int = GameEnums.Faction.PLANT

# 常用组件的强类型缓存。组件本身仍以 component_id 为唯一键。
var health: HealthComponent = null
var buffs: BuffComponent = null
var visual: VisualComponent = null

## 状态机节点（预制体里的 StateChart）。
var chart: StateChart = null

## 死亡表现时长，到点后由 ctx 回收。
var death_delay: float = 0.35

var _dying: bool = false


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
	visual.set_label(data.display_name)

	chart = _find_chart()
	assert(chart != null, "预制体 %s 缺少 StateChart 节点" % name)

	# 先让子类绑定可选组件（fire / move / attack），再启动状态机，
	# 保证状态机第一次 enter 时组件已经就绪。
	_on_character_spawn()
	chart.start()


func _on_tick(delta: float) -> void:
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
# 动画事件
# ------------------------------------------------------------------

## 动画播到事件帧时由视觉/动画组件回调。
##
## 参考项目的做法：AdobeAnimate 导出的动画剪辑里带关键帧事件，
## 角色脚本的 AnimeEvent(command, argument) 收到 "fire" 才真正生成投射物 ——
## 这样"嘴张开的那一帧"才吐豌豆，视觉和逻辑是同一个时间点。
##
## 这里保持同样的接口：占位视觉用一段极短的 Tween 模拟事件帧，
## 接入真动画后换成 animation_frame_changed / animeEvent，调用方一行都不用改。
func on_animation_event(_command: StringName, _arg: Variant = null) -> void:
	pass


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
	var t := visual.play_death()
	ctx.schedule_remove(self, maxf(t, death_delay))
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
