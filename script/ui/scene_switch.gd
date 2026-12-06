class_name SceneSwitch
extends RefCounted

## 带菊花的场景切换。
##
## 两件事：盖住换场景那一瞬间的黑屏（PvZ2 那个熟悉的转场），
## 以及**在菊花转着的时候把目标场景读完**。
##
## 为什么必须后台读：`change_scene_to_file()` 内部是同步 `load()`，
## 实测 `battle.tscn` 要 344 ms（2026-12-04 debug），这一下会把转着的菊花直接冻住。
## 走 `load_threaded_request` + `load_threaded_get` 之后，读盘/解析在工作线程，
## `change_scene_to_packed()` 只剩实例化（同条件下实测 4 ms）。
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
	# 菊花已经在转，这段时间正好用来后台读场景。
	var target := await _load_async(tree, scene_path)
	if target != null:
		tree.change_scene_to_packed(target)
	else:
		# 后台加载失败（路径错 / 资源坏）：退回同步切换，别卡死在这里。
		tree.change_scene_to_file(scene_path)
	# change_scene 是延迟执行的：等新场景真正进场（至少两帧）再收菊花。
	await tree.process_frame
	await tree.process_frame
	await overlay.call("play_out")
	overlay.queue_free()


## 后台加载一个 `PackedScene`：读盘/解析在工作线程，主线程每帧只查一次状态。
## 失败返回 null（调用方退回同步路径）。
static func _load_async(tree: SceneTree, scene_path: String) -> PackedScene:
	var err := ResourceLoader.load_threaded_request(scene_path)
	if err != OK and err != ERR_ALREADY_IN_USE:
		return null
	while true:
		var st := ResourceLoader.load_threaded_get_status(scene_path)
		if st != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			if st != ResourceLoader.THREAD_LOAD_LOADED:
				return null
			break
		await tree.process_frame
	# 这一步只做最后的定型，实测 0 ms；重活都在后台线程做完了。
	return ResourceLoader.load_threaded_get(scene_path) as PackedScene
