extends Node

func _ready() -> void:
	var battle: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(battle)
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://tests/character_z_order_probe/ui_bank_final.png")
	print("[shot] ok")
	get_tree().quit(0)
