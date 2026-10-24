extends SceneTree

var checks: Array = []


func _initialize() -> void:
	await _audit("peashooter", "res://assets/art/peashooter/peashooter.tscn")
	await _audit("zombie_tutorial", "res://assets/art/zombie_tutorial/zombie_tutorial.tscn")
	var failed := 0
	for c in checks:
		if not c[1]: failed += 1
	print("DIRECT ARCH: %s (%d checks, %d failed)" % ["PASS" if failed == 0 else "FAIL", checks.size(), failed])
	quit(0)


func _audit(label: String, path: String) -> void:
	var scene: Node = (load(path) as PackedScene).instantiate()
	root.add_child(scene)
	await process_frame
	var art: Node = scene.get_node("Art")
	var ap: AnimationPlayer = art.get_node("AnimationPlayer")
	var parts: Node = scene.get_node("Parts")
	var gate_nodes := 0
	var visible_tracks := 0
	var missing := 0
	for n in art.find_children("gate_part_*", "Node2D", true, false):
		gate_nodes += 1
	for anim_name in ap.get_animation_list():
		var anim: Animation = ap.get_animation(anim_name)
		for i in anim.get_track_count():
			var p := str(anim.track_get_path(i))
			if p.ends_with(":animation_visible"):
				visible_tracks += 1
			var target := art.get_node_or_null(NodePath(p.split(":")[0]))
			if target == null:
				missing += 1
	_check(label + " no part gates", gate_nodes == 0)
	var expect_vis := 208 if label == "peashooter" else 265
	_check(label + " visible tracks restored", visible_tracks == expect_vis)
	_check(label + " tracks resolve", missing == 0)
	_check(label + " parts count", int(parts.call("part_count")) == (52 if label == "peashooter" else 53))
	var pid := ""
	for p in JSON.parse_string(FileAccess.get_file_as_string("res://assets/art/%s/metadata/parts_identity.json" % label))["parts"]:
		if p.get("target_path"):
			pid = str(p["part_id"]); break
	var target: Node = art.get_node_or_null(NodePath(str(JSON.parse_string(FileAccess.get_file_as_string("res://assets/art/%s/metadata/parts_identity.json" % label))["parts"][0]["target_path"])))
	_check(label + " direct target exists", target != null)
	_check(label + " hide direct target", bool(parts.call("set_part_visible", pid, false)) and not bool(parts.call("part_effective_visible", pid)))
	_check(label + " restore direct target", bool(parts.call("set_part_visible", pid, true)))
	scene.queue_free()
	await process_frame


func _check(name: String, ok: bool) -> void:
	checks.append([name, ok])
	print(("OK   " if ok else "FAIL ") + name)

