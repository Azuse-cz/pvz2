extends SceneTree

func _initialize() -> void:
	for spec in [["peashooter", "res://assets/art/peashooter/peashooter.tscn"], ["zombie_tutorial", "res://assets/art/zombie_tutorial/zombie_tutorial.tscn"]]:
		var scene: Node = (load(spec[1]) as PackedScene).instantiate()
		root.add_child(scene)
		await process_frame
		var art: Node = scene.get_node("Art")
		var ap: AnimationPlayer = art.get_node("AnimationPlayer")
		var parts: Node = scene.get_node("Parts")
		var total := 0; var to_gate := 0; var missing := 0; var methods := 0
		for anim_name in ap.get_animation_list():
			var a: Animation = ap.get_animation(anim_name)
			for i in a.get_track_count():
				if a.track_get_type(i) == Animation.TYPE_METHOD:
					methods += 1
					continue
				total += 1
				var p := str(a.track_get_path(i)).split(":")[0]
				var n := ap.get_node(ap.root_node).get_node_or_null(NodePath(p))
				if n == null: missing += 1
				elif String(n.name).begins_with("gate"): to_gate += 1
		print(spec[0], " parts=", parts.call("part_count"), " art_scene_path='", art.scene_file_path, "' art_script=", art.get_script(), " tracks=", total, " methods=", methods, " gate_tracks=", to_gate, " missing=", missing, " children=", scene.get_children().map(func(n): return n.name))
		scene.queue_free()
		await process_frame
	quit(0)
