extends Node

## 人工复现探针：量"点关卡 → 进战斗"的主线程耗时。
##
## **必须模拟 `Boot` 预热**，否则所有"首次 load"都会被算进 `_ready`，结论是假的
## （实测差 250 ms 以上）。`PREWARM` 段是 `Boot` 预热逻辑的同步复制 ——
## Boot 改动后要同步这里，否则对照失真。
##
## 跑法：
##   Godot_v4.7-stable_win64_console.exe --path . --quit-after 400 \
##       res://tools/_tmp_enter_battle.tscn
## 判据：`[Probe] 切场景总耗时` 里 `play_in` 固定占 0.64 s，其余应为几十毫秒。

const PREWARM := true


func _ready() -> void:
	if PREWARM:
		var t0 := Time.get_ticks_usec()
		for def in GameData.get_all_plants():
			if not def.prefab_path.is_empty():
				def.bind_prefab(load(def.prefab_path) as PackedScene)
		for def in GameData.get_all_zombies():
			if not def.prefab_path.is_empty():
				def.bind_prefab(load(def.prefab_path) as PackedScene)
		for def in GameData.get_all_projectiles():
			if def.scene != null:
				load(def.scene.resource_path)
		for def in GameData.get_all_stages():
			if def.background != null:
				load(def.background.resource_path)
			if def.tiles != null:
				load(def.tiles.resource_path)
			if def.mower_scene != null:
				load(def.mower_scene.resource_path)
		GpuUnitAnim.warm_up()
		print("[Probe] 模拟预热 %d ms" % int((Time.get_ticks_usec() - t0) / 1000))
	GameProgress.selected_level = &"level_egypt_1"
	await get_tree().process_frame
	await get_tree().process_frame
	var t := Time.get_ticks_usec()
	get_tree().scene_changed.connect(func() -> void:
		print("[Probe] 切场景总耗时 %d ms（含 play_in 的 640 ms 演出）"
			% int((Time.get_ticks_usec() - t) / 1000)), CONNECT_ONE_SHOT)
	SceneSwitch.change(get_tree(), "res://scenes/battle.tscn")
