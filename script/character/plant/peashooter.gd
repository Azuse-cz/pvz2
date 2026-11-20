extends Node2D
@onready var gate_skin_custom_thingsandstuff: Node2D = $anim/gate_skin_custom_thingsandstuff
var time :float = 1.0
func _ready() -> void:
	gate_skin_custom_thingsandstuff.visible = false
func _process(delta: float) -> void:
	time -= delta
	if time <= 0.0:
		gate_skin_custom_thingsandstuff.visible = true
