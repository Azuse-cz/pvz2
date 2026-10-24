extends SceneTree

## 第四样本（bloomerang / 回旋镖射手）结构验证。
## 只做美术层：身份、轨道、显隐、资源关联。不涉及 gameplay。

var checks: Array = []
var frame := 0
const SCENE := "res://assets/art/bloomerang/bloomerang.tscn"
const MANIFEST := "res://assets/art/bloomerang/metadata/parts_identity.json"


func _process(_delta: float) -> bool:
	frame += 1
	if frame < 2:
		return false
	_run()
	var failed := 0
	for c in checks:
		if not c[1]: failed += 1
	print("FOURTH SAMPLE: %s (%d checks, %d failed)" % ["PASS" if failed == 0 else "FAIL", checks.size(), failed])
	quit(0 if failed == 0 else 1)
	return true


func _run() -> void:
	var scn: PackedScene = load(SCENE)
	_check("场景可加载", scn != null)
	if scn == null:
		return
	var inst: Node = scn.instantiate()
	root.add_child(inst)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	var sprites: Array = inst.find_children("*", "Sprite2D", true, false)
	_check("Sprite2D 29 个（实得 %d）" % sprites.size(), sprites.size() == 29)
	_check("清单 parts 29 个（实得 %d）" % data["parts"].size(), data["parts"].size() == 29)

	# 身份
	var ids := {}
	var targets := {}
	var bad_target := 0
	var no_adapter := 0
	for p in data["parts"]:
		ids[str(p["part_id"])] = true
		targets[str(p["target_path"])] = true
		# 裸美术场景没有 Art 包装；兼容两种结构
		var n: Node = inst.get_node_or_null("Art/" + str(p["target_path"]))
		if n == null:
			n = inst.get_node_or_null(str(p["target_path"]))
		if n == null:
			bad_target += 1
		elif n.get("part_enabled") == null:
			no_adapter += 1
	_check("part_id 唯一", ids.size() == data["parts"].size())
	_check("target_path 唯一且可解析", targets.size() == data["parts"].size() and bad_target == 0)
	_check("每个元件都带适配器", no_adapter == 0)

	# 动画
	var ap: AnimationPlayer = inst.get_node("AnimationPlayer")
	var base: Node = ap.get_node(ap.root_node)
	var anims := ap.get_animation_list()
	_check("动画段 8 段（实得 %d）" % anims.size(), anims.size() == 8)

	var unresolved := 0
	var vis_tracks := 0
	var legacy_visible := 0
	var gate_parts := 0
	for an in anims:
		var anim: Animation = ap.get_animation(an)
		for i in anim.get_track_count():
			var path: NodePath = anim.track_get_path(i)
			if path.is_empty():
				continue
			if base.get_node_or_null(path) == null:
				unresolved += 1
			var s := str(path)
			if s.ends_with(":animation_visible"):
				vis_tracks += 1
			elif s.ends_with(":visible"):
				legacy_visible += 1
	_check("所有轨道可解析", unresolved == 0)
	_check("animation_visible 轨道 232 条（实得 %d）" % vis_tracks, vis_tracks == 232)
	_check("没有遗留 :visible 轨道", legacy_visible == 0)
	for n in inst.find_children("*", "Node", true, false):
		if String(n.name).begins_with("gate_part_"):
			gate_parts += 1
	_check("没有 gate_part_* 单部件包装", gate_parts == 0)

	# 逐动画可见组合应互不相同（显隐真的在起作用）
	var sigs := {}
	var empty := 0
	for an in anims:
		ap.play(an)
		ap.seek(ap.get_animation(an).length * 0.4, true)
		ap.pause()
		var shown: Array = []
		for s in sprites:
			if s.visible:
				shown.append(String(s.name))
		if shown.is_empty():
			empty += 1
		sigs[",".join(shown)] = true
	_check("每段动画都有可见元件", empty == 0)
	_check("不同动画的可见元件组合不同（%d 种）" % sigs.size(), sigs.size() >= 3)

	# 清单哈希
	var h := _sha256(SCENE)
	_check("清单 scene_sha256 与场景一致", h == String(data["scene_sha256"]))

	inst.queue_free()


func _sha256(res_path: String) -> String:
	var f := FileAccess.open(res_path, FileAccess.READ)
	if f == null:
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(f.get_buffer(f.get_length()))
	return ctx.finish().hex_encode()


func _check(name: String, ok: bool) -> void:
	checks.append([name, ok])
	print(("OK    " if ok else "FAIL  ") + name)
