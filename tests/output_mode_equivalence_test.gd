extends SceneTree

## 三种输出模式的动画语义等价性验证。
## 由 tools/verify_output_modes.py 生成 tests/_modes/cases.json 后调用。
## 比较的是"解码后"的数据（轨道路径、类型、关键帧时间与值），不比文件字节。

var checks: Array = []
var frame := 0
const CASES := "res://tests/_modes/cases.json"


func _process(_delta: float) -> bool:
	frame += 1
	if frame < 2:
		return false
	_run()
	var failed := 0
	for c in checks:
		if not c[1]: failed += 1
	print("OUTPUT MODES: %s (%d checks, %d failed)" % ["PASS" if failed == 0 else "FAIL", checks.size(), failed])
	quit(0 if failed == 0 else 1)
	return true


func _run() -> void:
	if not FileAccess.file_exists(CASES):
		_check("cases.json 存在", false)
		return
	var cases: Variant = JSON.parse_string(FileAccess.get_file_as_string(CASES))
	for c in cases:
		_compare_case(c)


func _compare_case(c: Dictionary) -> void:
	var tag: String = c["name"]
	var inline: Node = (load(c["inline_scene"]) as PackedScene).instantiate()
	var auto_scene: Node = (load(c["auto_scene"]) as PackedScene).instantiate()
	root.add_child(inline)
	root.add_child(auto_scene)

	var ap_inline: AnimationPlayer = _player_of(inline)
	var ap_auto: AnimationPlayer = _player_of(auto_scene)
	_check("%s: 两种场景都能取到 AnimationPlayer" % tag, ap_inline != null and ap_auto != null)
	if ap_inline == null or ap_auto == null:
		inline.queue_free(); auto_scene.queue_free()
		return

	var names_a := ap_inline.get_animation_list()
	var names_b := ap_auto.get_animation_list()
	_check("%s: 动画段集合一致（%d 段）" % [tag, names_a.size()], names_a == names_b)

	var diff := 0
	var total_keys := 0
	for name in names_a:
		var a: Animation = ap_inline.get_animation(name)
		var b: Animation = ap_auto.get_animation(name)
		if a == null or b == null:
			diff += 1
			continue
		if not is_equal_approx(a.length, b.length):
			diff += 1
		var ca := _canon(a)
		var cb := _canon(b)
		total_keys += ca["keys"]
		if ca["sig"] != cb["sig"]:
			diff += 1
	_check("%s: 内置 vs auto 解码后轨迹完全一致（%d 段 / %d 帧值）" % [tag, names_a.size(), total_keys],
		diff == 0)

	# anim_tres：单独加载每个 .tres，与内置动画逐段比对
	var tres_diff := 0
	var tres_count := 0
	for name in names_a:
		var p: String = "%s/%s.tres" % [c["tres_dir"], name]
		if not ResourceLoader.exists(p):
			tres_diff += 1
			continue
		var t: Animation = load(p)
		if t == null:
			tres_diff += 1
			continue
		tres_count += 1
		var ca := _canon(ap_inline.get_animation(name))
		var ct := _canon(t)
		if ca["sig"] != ct["sig"] or not is_equal_approx(t.length, ap_inline.get_animation(name).length):
			tres_diff += 1
	_check("%s: anim_tres 逐段与内置一致（%d 段）" % [tag, tres_count], tres_diff == 0)

	# anim_tres 挂回场景：把 .tres 注册进 auto 场景的播放器，按帧比较 animation_visible
	var attached_diff := 0
	var samples := 0
	for name in names_a:
		var t: Animation = load("%s/%s.tres" % [c["tres_dir"], name])
		if t == null:
			continue
		ap_auto.play(name)
		for time in [0.0, t.length * 0.5, t.length]:
			# auto 场景播外置库；inline 播内置，逐元件比对最终 animation_visible
			ap_inline.play(name); ap_inline.seek(time, true); ap_inline.pause()
			ap_auto.play(name); ap_auto.seek(time, true); ap_auto.pause()
			for n in inline.find_children("*", "Sprite2D", true, false):
				var other := auto_scene.get_node_or_null(inline.get_path_to(n))
				if other == null:
					continue
				samples += 1
				if bool(n.get("animation_visible")) != bool(other.get("animation_visible")):
					attached_diff += 1
	_check("%s: 播放到同一帧时 animation_visible 完全一致（%d 次）" % [tag, samples],
		attached_diff == 0 and samples > 0)

	inline.queue_free()
	auto_scene.queue_free()


func _player_of(scene: Node) -> AnimationPlayer:
	var list := scene.find_children("*", "AnimationPlayer", true, false)
	if list.is_empty():
		return null
	return list[0]


## 生成"解码签名"：动画长度 + 每条轨道的路径/类型/关键帧时间与值。
func _canon(anim: Animation) -> Dictionary:
	var parts: Array = []
	var keys := 0
	for i in anim.get_track_count():
		var path := str(anim.track_get_path(i))
		var ttype := anim.track_get_type(i)
		var n := anim.track_get_key_count(i)
		keys += n
		var ks: Array = []
		for k in n:
			ks.append("%.6f=%s" % [anim.track_get_key_time(i, k), _val_str(anim.track_get_key_value(i, k))])
		parts.append("%s|%d|%s" % [path, ttype, ",".join(ks)])
	return {"sig": "\n".join(parts), "keys": keys}


func _val_str(v: Variant) -> String:
	if v is Texture2D:
		return "tex:" + v.resource_path
	if v is Resource:
		return "res:" + str(v.resource_path)
	if v is bool:
		return "T" if v else "F"
	if v is float:
		return "%.6f" % v
	return str(v)


func _check(name: String, ok: bool) -> void:
	checks.append([name, ok])
	print(("OK    " if ok else "FAIL  ") + name)
