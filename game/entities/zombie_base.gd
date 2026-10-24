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
var buttered := false
var inked := false


var zombie_data: ZombieData:
	get:
		return data as ZombieData


func _on_spawn() -> void:
	kind_tag = GameEnums.KIND_ZOMBIE
	super._on_spawn()


func _on_character_spawn() -> void:
	move = get_component(&"move") as MoveComponent
	attack = get_component(&"attack") as AttackComponent
	# 默认关闭两个效果 overlay；动画仍保留原始 visible/texture 轨道。
	_set_effect_visible("butter", false)
	_set_effect_visible("ink", false)


func set_buttered(value: bool) -> void:
	buttered = value
	_set_effect_visible("butter", value)


func set_inked(value: bool) -> void:
	inked = value
	_set_effect_visible("ink", value)


func _set_effect_visible(label: String, value: bool) -> void:
	var parts = get_component(&"parts")
	if parts == null:
		return
	var pid: StringName = parts.call("part_id_for_label", label)
	if pid == &"":
		push_warning("ZombieBase: effect part not found: " + label)
		return
	parts.call("set_part_visible", pid, value)


# ------------------------------------------------------------------
# 状态逻辑
# ------------------------------------------------------------------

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
			if buttered:
				_set_effect_visible("butter", true)
			if inked:
				_set_effect_visible("ink", true)
		&"die":
			if move != null:
				move.stop()
			_set_effect_visible("butter", false)
			_set_effect_visible("ink", false)


func state_update(state: StringName, delta: float) -> void:
	match state:
		&"walk":
			if attack != null and attack.scan():
				chart.change(&"eat")
		&"eat":
			if attack == null or not attack.has_target():
				chart.change(&"walk")
			else:
				attack.strike(delta)


func state_exit(state: StringName) -> void:
	if state == &"walk" and move != null:
		move.stop()


func _on_death() -> void:
	ctx.stats.zombies_killed += 1
