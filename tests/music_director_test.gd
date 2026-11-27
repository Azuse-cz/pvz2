extends Node

## 音乐分层骨架测试（headless）：
##   godot --headless --path <项目> res://tests/music_director_test.tscn
##
## 只验证「状态 → 曲目 id」的解析与优先链，不验证实际播放听感。
## 当前曲目目录只有 modern_battle / egypt_battle 两首（state=normal），
## CYS / 胜利 / 失败没有登记曲目，必须回退到当前战斗 BGM。

var _fail: Array[String] = []
var _pass: Array[String] = []


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass.append(label)
	else:
		_fail.append(label)


func _ready() -> void:
	var gd: Node = get_node_or_null("/root/GameData")
	_check(gd != null, "GameData Autoload 存在")
	if gd == null:
		_finish()
		return

	var modern: AudioDefinition = gd.get_audio(&"modern_battle")
	var egypt: AudioDefinition = gd.get_audio(&"egypt_battle")
	_check(modern != null and modern.world == &"modern" and modern.state == &"normal",
		"modern_battle 登记为 (modern, normal)")
	_check(egypt != null and egypt.world == &"egypt" and egypt.state == &"normal",
		"egypt_battle 登记为 (egypt, normal)")

	_check(MusicDirector.resolve(&"modern", &"normal") == &"modern_battle",
		"解析 (modern, normal) → modern_battle")
	_check(MusicDirector.resolve(&"egypt", &"normal") == &"egypt_battle",
		"解析 (egypt, normal) → egypt_battle")
	_check(MusicDirector.resolve(&"modern", MusicDirector.STATE_CYS) == &"",
		"未登记的 (modern, cys) 返回空")
	_check(MusicDirector.resolve_or(&"modern", MusicDirector.STATE_CYS, &"modern_battle")
		== &"modern_battle", "未登记状态回退到 fallback")

	# 优先链：关卡 JSON > 舞台表 > (地图, normal) > <map_id>_battle
	_check(MusicDirector.battle_music_id(&"egypt_battle", &"modern", &"modern_battle")
		== &"egypt_battle", "关卡 music 优先于舞台 music")
	_check(MusicDirector.battle_music_id(&"", &"modern", &"modern_battle")
		== &"modern_battle", "舞台 music 优先于分层解析")
	_check(MusicDirector.battle_music_id(&"", &"modern", &"") == &"modern_battle",
		"没有舞台 music 时走分层解析")
	_check(MusicDirector.battle_music_id(&"", &"no_such_world", &"")
		== &"no_such_world_battle", "未知地图回退到 <map_id>_battle")

	_check(MusicDirector.loop_length(&"modern_battle") == 0.0,
		"当前曲目 loop_length = 0（整段循环）")
	_check(MusicDirector.loop_length(&"no_such_music") == 0.0,
		"未登记曲目 loop_length 返回 0")

	_finish()


func _finish() -> void:
	print("=== 音乐分层测试 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	get_tree().quit(0 if _fail.is_empty() else 1)
