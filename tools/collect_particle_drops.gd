extends SceneTree
## 转换/后处理时收集 `particles` 动画里的可见 Sprite2D，写成隐藏的
## `Point/anim/ParticleDrops/head|arm`。运行时只读这份收集结果，不再临时解析动画。
##
## 用法：
##   godot --path <project> --script res://tools/collect_particle_drops.gd -- \
##       res://scenes/character/zombie/xxx.tscn \
##       res://scenes/character/zombie/xxx_collected.tscn

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		printerr("usage: -- <input.tscn> <output.tscn>")
		quit(2)
		return
	var scene := (load(args[0]) as PackedScene).instantiate()
	root.add_child(scene)
	var player := scene.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var particles := player.get_animation("particles") if player != null else null
	if particles == null:
		printerr("no particles animation")
		quit(2)
		return
	var anim_root := scene.find_child("anim", true, false) as Node2D
	if anim_root == null:
		printerr("no Point/anim")
		quit(2)
		return

	var previous_animation: StringName = player.current_animation
	var previous_position: float = 0.0
	if previous_animation != &"":
		previous_position = player.current_animation_position
	var was_playing := player.is_playing()
	player.play("particles")
	player.seek(0.0, true)
	player.pause()

	var groups: Dictionary = {"head": [], "arm": []}
	for node: Node in scene.find_children("*", "Sprite2D", true, false):
		var sprite := node as Sprite2D
		if sprite == null or not sprite.visible or sprite.texture == null:
			continue
		var kind := _kind(sprite, scene)
		if kind != "":
			groups[kind].append(sprite)

	var existing := anim_root.get_node_or_null("ParticleDrops")
	if existing != null:
		anim_root.remove_child(existing)
		existing.queue_free()
	var container := Node2D.new()
	container.name = "ParticleDrops"
	container.visible = false
	anim_root.add_child(container)
	container.owner = scene
	for key: String in groups:
		var members: Array = groups[key]
		if members.is_empty():
			continue
		var anchor: Sprite2D = members[0]
		var anchor_global := anchor.global_transform
		var group := Node2D.new()
		group.name = key
		group.position = anim_root.to_local(anchor.global_position)
		container.add_child(group)
		group.owner = scene
		for sprite: Sprite2D in members:
			var clone := Sprite2D.new()
			clone.name = String(sprite.name)
			clone.texture = sprite.texture
			clone.centered = sprite.centered
			clone.offset = sprite.offset
			clone.flip_h = sprite.flip_h
			clone.flip_v = sprite.flip_v
			clone.modulate = sprite.modulate
			clone.z_index = sprite.z_index
			clone.transform = anchor_global.affine_inverse() * sprite.global_transform
			group.add_child(clone)
			clone.owner = scene
		print("GROUP ", key, " parts=", members.size())

	if previous_animation != &"":
		player.play(previous_animation)
		player.seek(previous_position, true)
		if not was_playing:
			player.pause()
	else:
		player.stop()

	var packed := PackedScene.new()
	var pack_error := packed.pack(scene)
	if pack_error == OK:
		pack_error = ResourceSaver.save(packed, args[1])
	print("SAVE ", args[1], " err=", pack_error)
	quit(0)


func _kind(sprite: Sprite2D, root: Node) -> String:
	var node_name := String(sprite.name).to_lower()
	var ancestors: Array[String] = []
	var current := sprite.get_parent()
	while current != null and current != root:
		ancestors.append(String(current.name).to_lower())
		current = current.get_parent()
	for ancestor: String in ancestors:
		if ancestor.contains("gate_armor") or ancestor.contains("particle"):
			return ""
	if node_name.contains("armor"):
		return ""
	var is_head := false
	var is_arm := false
	for ancestor: String in ancestors:
		if ancestor.contains("part_head"):
			is_head = true
		if ancestor.contains("part_arm"):
			is_arm = true
	if node_name.contains("head") or node_name.contains("skull") or node_name.contains("jaw") \
			or node_name.contains("pupil") or node_name.contains("glasses") or node_name.contains("hair"):
		is_head = true
	if node_name.contains("arm") or node_name.contains("hand") or node_name.contains("finger") \
			or node_name.contains("thumb"):
		is_arm = true
	if is_head:
		return "head"
	if is_arm:
		return "arm"
	return ""
