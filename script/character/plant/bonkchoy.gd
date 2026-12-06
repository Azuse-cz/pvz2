class_name Bonkchoy
extends PlantBase

## 菜问：0.3 秒一拳的近战植物（没有弹体、没有出口点）。
##
## 分工：
##   - 招式、判定、命中结算、击退全在 `PunchComponent`（形状读 HitBox）；
##   - 这里只管"什么时候能打"（状态机 idle → attack 连打）和"待机播什么"
##     （idle 1-3 随机轮流，由 `VisualComponent.idle_playlist` 负责轮播）。
##
## 大招：25 拳 × 60 伤害，每拳打**范围**（本行 + 上下各一行，横向沿用 HitBox）。
## 发数 / 间隔复用 `PlantBase` 的内联计数循环（`plantfood_count / plantfood_time`），
## 只是把"一次输出"换成"一次范围近战"。**只有 plantfood 正片出拳**：
## `plantfood_on` / `plantfood_off` 是纯演出，一拳都不打（见 `PlantBase` 顶部阶段说明）。

var punch: PunchComponent = null


func _on_character_spawn() -> void:
	super()
	punch = get_component(&"punch") as PunchComponent
	_refresh_idle_playlist()


## 状态机会把 `StateNode.anim` 交过来。idle 不在这里特判：
## `VisualComponent._play_art_anim(idle)` 会路由到待机轮播列表（见 `_refresh_idle_playlist`）。
func on_state_anim(anim: StringName) -> void:
	super(anim)


func state_enter(state: StringName) -> void:
	super(state)
	if state == &"attack" and punch != null:
		punch.begin_cycle()
		if not punch.start() and chart != null and chart.is_in(&"attack"):
			chart.change(&"idle")


func state_update(state: StringName, delta: float) -> void:
	super(state, delta)
	# 开大期间由 PlantBase 的内联循环输出，普通出拳停手（对齐 PvZ2 fooding）。
	if _pf_active:
		return
	match state:
		&"idle":
			if punch != null and punch.can_punch() and punch.has_target():
				chart.change(&"attack")
		&"attack":
			if punch == null:
				chart.change(&"idle")
				return
			if punch.is_busy():
				return
			# **连击在这个状态里原地接下一拳**（2026-12-06）：
			# 原来"一拳打完 → 回 idle → 立刻又进 attack"会在两拳之间插 1 个 tick 的
			# idle 第 0 帧，肉眼看就是"打一下、闪一下、再打一下"。只要还有目标就直接续拳，
			# 没有目标才回 idle（这时才轮到待机轮播）。
			if punch.can_punch() and punch.has_target() and punch.start():
				return
			chart.change(&"idle")


# ------------------------------------------------------------------
# 大招：范围连打
# ------------------------------------------------------------------

## 开大前先丢掉手里还没落的那一拳。
##
## 普攻从起手到命中帧有一段延迟；这期间喂叶绿素，那一拳会在大招 `plantfood_on`
## 里落地 —— 用户报的就是"on / off 阶段还在掉血"。大招的伤害只允许出现在
## plantfood 正片里（由 `PlantBase._fire_plantfood_shot` → `punch_area` 产出）。
func _on_plantfood_started() -> void:
	if punch != null:
		punch.cancel()


## 一拳打范围内所有僵尸（PvZ2：25 拳 × 60 伤害，3 格宽 × 3 行）。
## 横向范围仍然由 HitBox 的矩形决定，纵向上下各 `plantfood_rows` 行。
## **阶段闸门**：覆写后基类的守卫不会自动生效，这里自己判断 ——
## on（起手）/ off（收招）两段不出拳，只有 plantfood 正片出拳。
func _fire_plantfood_shot() -> void:
	if _pf_phase != PfPhase.FOOD:
		return
	var pd: PlantDefinition = plant_data
	if pd == null or punch == null or _pf_shots_left <= 0:
		return
	punch.punch_area(pd.plantfood_damage, pd.plantfood_rows)
	_pf_shots_left -= 1
	_pf_shots_fired += 1


# ------------------------------------------------------------------
# 待机
# ------------------------------------------------------------------

## 待机轮播交给 `VisualComponent.idle_playlist`（2026-12-06）：
## 组件按"播完接下一段"重复，随机不连着同一个，且**不依赖调用时机** ——
## 原来在 `_on_character_spawn` 里手工 `force_no_loop + play_action_once`，
## 那一刻组件可能还没完成绑定，第一次调用会静默失效，待机就退化成数据里循环的那一段
## （表现：站着不动 / 偶尔闪一下，再也不轮播）。
func _refresh_idle_playlist() -> void:
	var pd: PlantDefinition = plant_data
	if visual == null:
		return
	visual.set_idle_playlist(pd.idle_anims if pd != null else ([] as Array))
