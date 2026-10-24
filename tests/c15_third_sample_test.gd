extends SceneTree

## 第三样本（tutorial_gargantuar）结构验证：证明同一套生成入口与架构不依赖样本特判。
## 只做场景层验证（轨道解析 / 逐帧显隐 / 清单一致），不做 gameplay 接入。
## 注意：可见性断言用 Sprite2D.visible（属性），不用 is_visible_in_tree()——
## 后者依赖一次可见性通知，在 _initialize 里尚未刷新。

var checks: Array = []
var frame := 0
var inst: Node
var ap: AnimationPlayer
var data: Variant
const SCENE := "res://assets/art/tutorial_gargantuar/tutorial_gargantuar.tscn"
const MANIFEST := "res://assets/art/tutorial_gargantuar/metadata/parts_identity.json"


func _initialize() -> void:
	inst = (load(SCENE) as PackedScene).instantiate()
	root.add_child(inst)
	data = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))


func _process(_delta: float) -> bool:
	frame += 1
	if frame < 3:
		return false
	_run()
	var failed := 0
	for c in checks:
		if not c[1]: failed += 1
	print("THIRD SAMPLE: %s (%d checks, %d failed)" % ["PASS" if failed == 0 else "FAIL", checks.size(), failed])
	quit(0)
	return true


func _run() -> void:
	var sprites: Array = inst.find_children("*", "Sprite2D", true, false)
	_check("场景可加载", inst != null)
	_check("Sprite2D 100 个", sprites.size() == 100)
	_check("清单 parts 100 个", data["parts"].size() == 100)
	_check("清单无 gate 包装（该样本未收录 part_mapping）", data.get("groups", []).size() == 0)

	ap = inst.get_node("AnimationPlayer")
	var base: Node = ap.get_node(ap.root_node) if ap != null else null
	if base == null:
		base = inst
	var anims := ap.get_animation_list()
	_check("动画段 9 段", anims.size() == 9)

	var unresolved := 0
	var visible_tracks := 0
	for an in anims:
		var anim: Animation = ap.get_animation(an)
		for i in anim.get_track_count():
			var p: NodePath = anim.track_get_path(i)
			if p.is_empty():
				continue
			if base.get_node_or_null(p) == null:
				unresolved += 1
			if str(p).ends_with(":animation_visible"):
				visible_tracks += 1
	_check("所有轨道可解析", unresolved == 0)
	_check("animation_visible 轨道 900 条（9 段 × 100）", visible_tracks == 900)

	# 逐帧显隐真的在起作用：不同动画、不同时间点的可见集合应不同
	var sigs: Array = []
	for an in anims:
		ap.play(an)
		ap.seek(0.3, true)
		ap.pause()
		var shown: Array = []
		for s in sprites:
			if s.visible:
				shown.append(String(s.name))
		sigs.append(",".join(shown))
	var all_nonempty := true
	for s in sigs:
		if s == "":
			all_nonempty = false
	_check("每段至少有一个可见元件", all_nonempty)
	var uniq := {}
	for s in sigs:
		uniq[s] = true
	_check("至少 3 种不同的可见组合", uniq.size() >= 3)

	# 清单哈希与文件一致（Parts 运行时会做同样校验）
	var f := FileAccess.open(SCENE, FileAccess.READ)
	var bytes := f.get_buffer(f.get_length())
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	var h := ctx.finish().hex_encode()
	_check("清单 scene_sha256 与场景一致", h == String(data["scene_sha256"]))


func _check(name: String, ok: bool) -> void:
	checks.append([name, ok])
	print(("OK   " if ok else "FAIL ") + name)
