extends Control

## 主菜单。只做两件事：进关卡、退出。
## 按钮回调走 tscn 里的 [connection]（Godot 原生 UI 信号，是这里唯一允许的信号来源）。

func _on_start_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/battle.tscn")


func _on_quit_pressed() -> void:
	get_tree().quit()
