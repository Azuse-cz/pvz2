extends SceneTree
## 正式 prefab 装配：把转换器产出的“美术场景”套上模板的 gameplay 组件。
## 只复制模板里缺的组件节点；不复制模板的 Point/anim 美术。
##
## 用法：
##   godot --path <project> --script res://tools/assemble_prefab.gd -- \
##       res://path/visual.tscn res://path/template.tscn res://path/out.tscn

const COMPONENT_NODES := [
	"Health", "Visual", "Buff", "Armor", "Move", "Attack",
	"DamageStage", "StateChart", "HurtBox", "HitBox", "HeadPoint",
]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 3:
		printerr("usage: -- <visual.tscn> <template.tscn> <out.tscn>")
		quit(2)
		return
	var visual := (load(args[0]) as PackedScene).instantiate()
	var template := (load(args[1]) as PackedScene).instantiate()
	root.add_child(visual)
	visual.set_script(template.get_script())
	for node_name: String in COMPONENT_NODES:
		if visual.get_node_or_null(node_name) != null:
			continue
		var source := template.get_node_or_null(node_name)
		if source == null:
			continue
		var copy := source.duplicate(true) as Node
		visual.add_child(copy)
		_set_owner(copy, visual)
		print("COPY ", node_name)
	template.queue_free()
	var packed := PackedScene.new()
	var err := packed.pack(visual)
	if err == OK:
		err = ResourceSaver.save(packed, args[2])
	print("SAVE ", args[2], " err=", err)
	quit(0)


func _set_owner(node: Node, scene_root: Node) -> void:
	node.owner = scene_root
	for child: Node in node.get_children():
		_set_owner(child, scene_root)
