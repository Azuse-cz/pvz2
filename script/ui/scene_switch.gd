class_name SceneSwitch
extends RefCounted

## 带菊花的场景切换。
##
## 目的只有一个：盖住 `change_scene_to_file` 那一瞬间的黑屏，给玩家 PvZ2 那个熟悉的转场。
## **这里不做资源加载** —— 启动预热在 `Boot`，战斗资源已在启动时预热过；
## 若将来某关有大资源要等，应该在 `play_in()` 之后、切场景之前 await 它。
##
## 用法：
##   await SceneSwitch.change(get_tree(), "res://scenes/battle.tscn")

const OVERLAY_SCENE := "res://scenes/ui/scene_loading.tscn"


static func change(tree: SceneTree, scene_path: String) -> void:
	if tree == null or scene_path.is_empty():
		return
	var packed := load(OVERLAY_SCENE) as PackedScene
	if packed == null:
		# 过场场景缺失也要能进游戏：退回直接切换。
		tree.change_scene_to_file(scene_path)
		return
	var overlay: CanvasLayer = packed.instantiate() as CanvasLayer
	tree.root.add_child(overlay)
	await overlay.call("play_in")
	tree.change_scene_to_file(scene_path)
	# change_scene 是延迟执行的：等新场景真正进场（至少两帧）再收菊花。
	await tree.process_frame
	await tree.process_frame
	await overlay.call("play_out")
	overlay.queue_free()
