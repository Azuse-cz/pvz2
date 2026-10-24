extends Node2D

## 一次性预览：跑 battle 真实渲染截图确认网格与草坪对齐，跑完即删。

func _ready() -> void:
	var b: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(1.0).timeout
	var err := get_viewport().get_texture().get_image().save_png("user://_stage_preview.png")
	print("shot err = ", err)
	get_tree().quit()