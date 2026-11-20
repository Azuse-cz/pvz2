class_name Bonkchoy
extends PlantBase

## 菜问：0.3 秒一拳的近战植物（没有弹体、没有出口点）。
##
## 分工：
##   - 招式、判定、命中结算、击退全在 `PunchComponent`（形状读 HitBox）；
##   - 这里只管"什么时候能打"（状态机 idle → attack → idle）和"待机怎么播"
##     （idle 1-3 随机轮流，不连着同一个）。
##
## 大招：25 拳 × 60 伤害，每拳打**范围**（本行 + 上下各一行，横向沿用 HitBox）。
## 发数 / 间隔复用 `PlantBase` 的内联计数循环（`plantfood_count / plantfood_time`），
## 只是把"一次输出"换成"一次范围近战"。**只有 plantfood 正片出拳**：
## `plantfood_on` / `plantfood_off` 是纯演出，一拳都不打（见 `PlantBase` 顶部阶段说明）。

var punch: PunchComponent = null
## 上一轮播的是哪段（随机时避免连着同一个）。
var _last_idle: StringName = &""


func _on_character_spawn() -> void:
	super()
	punch = get_component(&"punch") as PunchComponent


## 状态机会把 `StateNode.anim` 交过来；idle 不是固定片段，交给本类挑。
func on_state_anim(anim: StringName) -> void:
	if anim == &"idle":
		_play_idle_clip()
		return
	super(anim)


func state_enter(state: StringName) -> void:
	# PlantBase 在 attack 里会先播 "attack"；下面 punch.start() 会立刻换成真正的招式，
	# 同一帧覆盖，不会闪。冷却在"这一轮开始"时重置，interval 才是真实的两拳间隔。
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
			if punch == null or not punch.is_busy():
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

## 播下一段待机（idle 1-3 随机，不连着同一个）。
##
## **不用循环动画**：idle 状态下靠"一段播完接下一段"来重复（`play_action_once` 的
## 回调），这样才轮换得起来 —— 引擎循环的片段永远不结束，也就永远换不到下一段。
## 三段 idle 都是非循环片段（`loop_mode` 缺省 = 0），所以回调一定会来。
func _play_idle_clip() -> void:
	if visual == null:
		return
	var clip: StringName = _pick_idle_clip()
	if clip == &"":
		return
	# 美术里 idle 是循环片段（loop_mode=1）—— 循环片段永远不结束，轮换会卡在它身上，
	# 所以先把这三段在内存里设成不循环，再靠"播完接下一段"来重复。
	visual.force_no_loop(clip)
	if not visual.play_action_once(clip, _on_idle_clip_finished):
		# 片段名对不上（换美术/改名）时退回普通播放，至少不要站着不动。
		visual.play_action(clip)


## 一段待机播完：还在待机就接着播下一段（随机换一个）。
func _on_idle_clip_finished() -> void:
	if _pf_active or chart == null or not chart.is_in(&"idle"):
		return
	_play_idle_clip()


## 大招结束：PlantBase 会 `play_action("idle")` 把待机停在一段上，
## 这里重新接回"播完接下一段"的轮换。
func _finish_plantfood(force: bool = false) -> void:
	super(force)
	if chart != null and chart.is_in(&"idle"):
		_play_idle_clip()


func _pick_idle_clip() -> StringName:
	var pd: PlantDefinition = plant_data
	if pd == null:
		return &"idle"
	var pool: Array[StringName] = pd.idle_anims
	if pool.is_empty():
		return &"idle"
	if pool.size() == 1:
		_last_idle = pool[0]
		return _last_idle
	var pick: StringName = pool[randi() % pool.size()]
	if pick == _last_idle:
		pick = pool[(pool.find(pick) + 1) % pool.size()]
	_last_idle = pick
	return pick
