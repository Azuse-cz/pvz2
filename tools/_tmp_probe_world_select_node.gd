extends Node

## 临时探针：打印世界选关界面的岛屿条目实际状态。

func _ready() -> void:
	for lid: StringName in [&"level_1", &"level_2", &"level_egypt_1", &"level_egypt_2"]:
		GameProgress.cleared[lid] = true
	var ui: Control = (load("res://scenes/ui/world_select/world_select.tscn") as PackedScene).instantiate()
	add_child(ui)
	ui.size = Vector2(1280.0, 720.0)
	for i in 6:
		await get_tree().process_frame
	ui.call("_select_world", 1)
	for i in 45:
		await get_tree().process_frame
	print("nodes=", (ui.get("_nodes") as Array).size(), " centers=", (ui.get("_node_centers") as Array).size())
	for item: Dictionary in ui.get("_island_items"):
		var main: Control = item["main"]
		print("lvl=", item["level_index"], " tex=", main.texture, " pos=", main.position,
			" size=", main.size, " vis=", main.visible, " a=%.2f" % main.modulate.a,
			" z=", main.z_index, " rot=", rad_to_deg(main.rotation))
	get_tree().quit(0)
