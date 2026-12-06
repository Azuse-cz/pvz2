extends Node

## 临时探针：打开埃及第一关的关卡弹窗并截图，检查 z 层次。

const OUT := "C:/Users/123456789/pz2_verify"


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	for lid: StringName in [&"level_1", &"level_2", &"level_egypt_1", &"level_egypt_2"]:
		GameProgress.cleared[lid] = true
	var ui: Control = (load("res://scenes/ui/world_select/world_select.tscn") as PackedScene).instantiate()
	add_child(ui)
	ui.size = Vector2(1280.0, 720.0)
	for i in 8:
		await get_tree().process_frame
	ui.call("_select_world", 1)
	for i in 45:
		await get_tree().process_frame
	ui.call("_on_node_pressed", &"level_egypt_1")
	for i in 30:
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	print("SHOT popup err=", img.save_png(OUT + "/world_select_popup.png"))
	get_tree().quit(0)
