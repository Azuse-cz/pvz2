class_name NewspaperZombie
extends ZombieBase

## 读报僵尸：报纸是一层 `SHIELD` 防具，打碎后进入狂暴。
##
## 动画（素材里的命名一眼可辨）：
##   - 报纸完好：`idle_newspaper` / `walk_newspaper` / `eat_newspaper`
##   - 报纸碎了：`walk` / `eat`（无报纸版本）
##   - 破碎瞬间：`newspaper_defeat`（纸飞出去的过渡）
##   - 火焰命中：`newspaper_on_fire` 容器（表现；对报纸的 1.5 倍伤害
##     在 `ArmorDefinition.fire_damage_mult`，不在脚本里写死）
##
## 碎纸后 `paper_break_iframe_time`（默认 0.25s）内有无敌帧：
## 帧内累计被挡下的伤害超过 `paper_break_iframe_cap`（默认 1000）→ 无敌帧提前失效，
## 后续伤害照常结算。计时和 `newspaper_defeat` 动画长度无关。
##
## 狂暴数值不写在这里：`ZombieDefinition.frenzy_attack_bonus /
## frenzy_speed_bonus` 来自 `zombies_all.gd`，这里只负责乘进 Attack / Move。

const PAPER_ARMOR_ID := &"newspaper"
const PAPER_BREAK_STATE := &"paper_break"
const FIRE_GATE := ^"Point/anim/newspaper_on_fire"

## 火焰点燃特效停留时间（秒）。纯表现参数，可在 Inspector 调。
@export var fire_fx_time: float = 0.8

var _frenzied: bool = false
var _had_paper: bool = false
var _fire_gate: Node2D = null
var _fire_left: float = 0.0
## 碎纸无敌帧剩余时间（秒）与累计被挡下的伤害。
var _iframe_left: float = 0.0
var _iframe_absorbed: float = 0.0


func _on_character_spawn() -> void:
	super._on_character_spawn()
	_fire_gate = get_node_or_null(FIRE_GATE) as Node2D
	if _fire_gate != null:
		_fire_gate.visible = false
	# 报纸完好：状态机直接播 *_newspaper 动画。
	# **必须改 StateNode.anim**，只做播放映射不够：动画播完时 Visual 会拿
	# StateNode.anim 对比当前动画名，不一致就误判为"状态已切走"并切回 walk。
	_set_state_anim(&"walk", &"walk_newspaper")
	_set_state_anim(&"eat", &"eat_newspaper")
	# 报纸层由 ArmorComponent 在 _on_character_spawn 之前 setup 好。
	_had_paper = armor != null and armor.layer_hp(PAPER_ARMOR_ID) > 0.0


func _on_tick(delta: float) -> void:
	super._on_tick(delta)
	_tick_fire_fx(delta)
	if _iframe_left > 0.0:
		_iframe_left = maxf(0.0, _iframe_left - delta)
		if _iframe_left <= 0.0:
			_iframe_absorbed = 0.0
	# 放在计时之后：碎纸那一帧刚设的 0.25s 不会被当帧扣掉。
	_check_paper_broken()


## 命中生效后、护甲吸收前调用：只有火焰类型点燃报纸。
func on_hit(hit: HitInfo) -> void:
	if hit == null or _frenzied:
		return
	if hit.kind == GameEnums.DamageKind.FIRE:
		_show_fire_fx()


## 碎纸无敌帧：0.25s 内累计被挡下的伤害超过 cap（默认 1000）→ 无敌帧失效。
## 计时结束后不再拦截，即使 newspaper_defeat 动画还在播。
func check_hit(hit: HitInfo) -> bool:
	if _iframe_left <= 0.0:
		return super.check_hit(hit)
	var cap: float = 0.0
	if zombie_data != null:
		cap = zombie_data.paper_break_iframe_cap
	if hit != null and hit.amount > 0.0:
		_iframe_absorbed += hit.amount
	if _iframe_absorbed > cap:
		_iframe_left = 0.0
		_iframe_absorbed = 0.0
		return super.check_hit(hit)
	return false


func is_frenzied() -> bool:
	return _frenzied


func state_enter(state: StringName) -> void:
	super.state_enter(state)
	# 碎纸过渡期间站定，等 newspaper_defeat 播完再回 walk。
	if state == PAPER_BREAK_STATE and move != null:
		move.stop()


# ------------------------------------------------------------------
# 内部
# ------------------------------------------------------------------

func _check_paper_broken() -> void:
	if _frenzied or not _had_paper or armor == null:
		return
	if armor.layer_hp(PAPER_ARMOR_ID) <= 0.0:
		_begin_frenzy()


func _begin_frenzy() -> void:
	_frenzied = true
	_set_fire_fx(false)
	# 碎纸后所有状态都换回无报纸动画。
	_set_state_anim(&"walk", &"walk")
	_set_state_anim(&"eat", &"eat")

	var zd := zombie_data
	_iframe_left = zd.paper_break_iframe_time if zd != null else 0.25
	_iframe_absorbed = 0.0
	if zd != null:
		if move != null:
			# 速度 ×4 时同步缩放 walk_scale，否则第一轮动画还是旧推进倍率（看起来先慢一轮）。
			move.scale_speed(zd.frenzy_speed_bonus)
		if attack != null:
			attack.dps *= zd.frenzy_attack_bonus

	if chart != null and chart.has_state(PAPER_BREAK_STATE):
		chart.change(PAPER_BREAK_STATE, true)
	if ctx != null:
		ctx.log_event("读报僵尸的报纸碎了（狂暴）")


## 直接改 StateNode.anim：Visual 的重播 / 状态对账都读这个字段。
func _set_state_anim(state: StringName, anim: StringName) -> void:
	if chart == null:
		return
	var node := chart.state_node(state)
	if node != null:
		node.anim = anim


func _show_fire_fx() -> void:
	if _fire_gate == null:
		return
	_fire_gate.visible = true
	_fire_left = maxf(0.0, fire_fx_time)


func _set_fire_fx(value: bool) -> void:
	if _fire_gate != null:
		_fire_gate.visible = value
	if not value:
		_fire_left = 0.0


func _tick_fire_fx(delta: float) -> void:
	if _fire_left <= 0.0:
		return
	_fire_left -= delta
	if _fire_left <= 0.0:
		_set_fire_fx(false)
