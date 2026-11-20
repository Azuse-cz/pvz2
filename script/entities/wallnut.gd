class_name Wallnut
extends PlantBase

## 坚果：纯肉盾，没有攻击 / 产出。
##
## 三件事（数据全在 `plants_all.gd` 的 wallnut 行，这里只做规则）：
##
##   1. **待机随机轮流**：0 档（完好）时在 `idle_anims`（idle / idle2）里交替播，
##      一次播完换另一个，不连着同一个 —— 看起来像"自己在换姿势"。
##   2. **4 个损伤点**：本体血量比例跌破 `damage_stages` 的门槛就换档，
##      1/2/3 档分别播 `damage_anims`（damage / damage2 / damage3）。
##      档位只进不退：伤害是单向的，回血（开大回满）后重新按比例算，会退回完好。
##   3. **开大装铁甲**：`armor_on_food = true` → 出生不穿甲，吃叶绿素时由
##      `ArmorComponent.grant()` 现场装 `wallnut_armor`（3000 血 / 3 档头盔），
##      之后和普通防具一样吃伤害、换档、碎掉；大招循环动画也按装甲档位选
##      plantfood / plantfood2 / plantfood3。
##
## 为什么动画要自己挑：状态机的 `StateNode.anim` 只能填一个固定名字，
## 而这里同一状态在不同损伤档下要播不同片段；`VisualComponent.play_action_loop`
## 负责循环重播，本类只负责"什么时候换成哪一段"。

## 当前损伤档（0 = 完好，1..N = `damage_anims` 的下标 + 1）。
var stage: int = 0
## 上一轮播的是哪段（0 档随机时避免连着同一个）。
var _last_idle: StringName = &""


func _on_character_spawn() -> void:
	super()
	_refresh_stage()


## 状态机会在切状态时把 `StateNode.anim` 交过来：idle 不是固定片段，交给本类挑。
func on_state_anim(anim: StringName) -> void:
	if anim == &"idle":
		_play_idle_clip()
		return
	super(anim)


func state_update(state: StringName, delta: float) -> void:
	super(state, delta)
	# 待机是"一段播完接下一段"（回调驱动），这里不需要计时；只做掉档后的即时换段。
	if _pf_active or state != &"idle":
		return


## 本体真正掉血之后（装甲吃掉的伤害不会走到这里）：重算档位，变了立刻换动画。
func on_damaged(amount: float) -> void:
	super(amount)
	if _refresh_stage() and chart != null and chart.is_in(&"idle"):
		_play_idle_clip()


# ------------------------------------------------------------------
# 大招：装铁甲
# ------------------------------------------------------------------

## 吃叶绿素 = 戴头盔（数据里 `armors` 的第一层）。重复喂不会叠第二套。
func _on_plantfood_started() -> void:
	if armor == null or plant_data == null or plant_data.armors.is_empty():
		return
	armor.grant(plant_data.armors[0])


## 不播 `plantfood_off`：那个片段会把头盔精灵写成不可见（0.27s 的"没装甲"再弹回来）。
## 装甲在大招结束后本来就留着，收尾直接回 idle，头盔从头到尾不断。
func _wants_plantfood_off() -> bool:
	return false


## 没有输出，演出时长就按**实际片段**算：只取一遍循环片段（plantfood/2/3）。
## `plantfood_on` 不算进来 —— on 在 `PlantBase` 里是独立的起手阶段，不进正片计时；
## off 不播（见 `_wants_plantfood_off`），所以玩家看到的总时长 = on 片段 + 本时长。
func _plantfood_duration() -> float:
	if visual == null:
		return 0.4
	return maxf(0.2, visual.action_length(_pf_loop_anim()))


## 大招循环动画跟着**装甲档**走（0 档完整头盔 / 1 档破片 / 2 档只剩颌）。
func _pf_loop_anim() -> StringName:
	match armor_stage_now():
		1:
			return &"plantfood2"
		2:
			return &"plantfood3"
	return &"plantfood"


## 大招结束：装甲留着（直到被打碎），动画回到当前损伤档的待机。
func _finish_plantfood(force: bool = false) -> void:
	super(force)
	if chart != null and chart.is_in(&"idle"):
		_refresh_stage()
		_play_idle_clip()


# ------------------------------------------------------------------
# 内部
# ------------------------------------------------------------------

## 按本体血量比例重算损伤档，返回是否变化。
func _refresh_stage() -> bool:
	var pd: PlantDefinition = plant_data
	if pd == null or health == null or pd.damage_stages.size() <= 1:
		return false
	var ratio: float = 1.0
	if health.max_hp > 0.0:
		ratio = clampf(health.hp / health.max_hp, 0.0, 1.0)
	# 阈值从高到低（1.0 / 0.75 / 0.5 / 0.25）：跌破哪一档的门槛就进哪一档，
	# 一记大伤害可以一次跨档。和 ArmorComponent._refresh 用的是同一套判定。
	var next: int = 0
	for i in pd.damage_stages.size():
		if ratio < pd.damage_stages[i]:
			next = i
		else:
			break
	next = mini(next, pd.damage_stages.size() - 1)
	if next == stage:
		return false
	stage = next
	return true


## 装甲当前档位（0/1/2；没装或已碎 = -1）。**现算不缓存**，装甲换档后立刻正确。
func armor_stage_now() -> int:
	return armor.stage_of(&"wallnut_armor") if armor != null else -1


## 播下一段待机（0 档在 idle / idle2 里随机，不连着同一个；1 档以后固定播损伤片段）。
##
## **不用循环动画**：靠"一段播完接下一段"重复（`play_action_once` 的回调）。
## 美术里 `idle2` 是循环片段（loop_mode=1），循环片段永远不发 `animation_finished`，
## 所以先把它在内存里设成不循环 —— 和菜问同一条规则，见
## `docs/部件阶段与容器显隐.md` §9。
func _play_idle_clip() -> void:
	if visual == null:
		return
	var clip: StringName = _pick_idle_clip()
	if clip == &"":
		return
	visual.force_no_loop(clip)
	if not visual.play_action_once(clip, _on_idle_clip_finished):
		# 片段名对不上时退回普通播放，至少不要站着不动。
		visual.play_action(clip)


## 一段待机播完：还在待机就接着播下一段（0 档会随机换一个）。
func _on_idle_clip_finished() -> void:
	if _pf_active or chart == null or not chart.is_in(&"idle"):
		return
	_play_idle_clip()


## 挑下一段待机动画：0 档在 idle_anims 里随机（**不连着同一个**），1 档以后固定。
## 选完就记到 `_last_idle`，所以连续调用天然是"交替"。
func _pick_idle_clip() -> StringName:
	var pd: PlantDefinition = plant_data
	if pd == null:
		return &"idle"
	if stage > 0:
		var idx: int = mini(stage - 1, pd.damage_anims.size() - 1)
		if idx >= 0 and idx < pd.damage_anims.size():
			_last_idle = pd.damage_anims[idx]
			return _last_idle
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
