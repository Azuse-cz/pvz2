class_name PlantBase
extends CharacterBase

## 植物：站桩单位。
##
## 能力（开火 / 产出）由**预制体**决定挂没挂对应组件：
##   peashooter.tscn   -> Health + Visual + Buff + Fire + StateChart(idle, attack, die)
##   sunflower.tscn    -> Health + Visual + Buff + Produce + StateChart(idle, die)
##
## 全部状态逻辑就是下面三个 match，能一屏读完：
##   idle   --能开火--> attack
##   attack --事件帧 "fire" -> 真正吐出投射物--> 自动回 idle（StateNode.auto_after）
##   die

## 可选能力组件（预制体里没有就是 null）。
var fire: FireComponent = null
var produce: ProduceComponent = null


var plant_data: PlantData:
	get:
		return data as PlantData


func _on_spawn() -> void:
	kind_tag = GameEnums.KIND_PLANT
	super._on_spawn()


func _on_character_spawn() -> void:
	fire = get_component(&"fire") as FireComponent
	produce = get_component(&"produce") as ProduceComponent

	# 抢格。抢占失败说明这一格已经有植物，直接交给 ctx 丢弃。
	if not ctx.board.place_plant(grid_pos, self):
		push_warning("格位 %s 已被占用，植物 %s 未落位" % [grid_pos, plant_data.id])
		ctx.request_remove(self)


# ------------------------------------------------------------------
# 状态逻辑
# ------------------------------------------------------------------

func state_enter(state: StringName) -> void:
	match state:
		&"idle":
			pass
		&"attack":
			# 进入攻击态：先播动作，动作到事件帧时才真正发射（见 on_animation_event）。
			visual.play_action(&"attack")
		&"die":
			if fire != null:
				fire.enabled = false
			if produce != null:
				produce.enabled = false


func state_update(state: StringName, _delta: float) -> void:
	match state:
		&"idle":
			if fire != null and fire.can_fire() and fire.has_target():
				chart.change(&"attack")


func state_exit(_state: StringName) -> void:
	pass


## 动画事件：占位的 VisualComponent 用 Tween 模拟"动作播到出膛那一帧"。
## 接真动画后换成 sprite.animeEvent，这里一行都不用改。
func on_animation_event(command: StringName, _arg: Variant = null) -> void:
	if command == &"fire" and fire != null:
		fire.launch()


func _on_death() -> void:
	ctx.board.remove_plant(grid_pos)
