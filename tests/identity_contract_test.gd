extends SceneTree

## 稳定身份契约（三样本）：
##   1. part_id 唯一；2. target_path 可解析；3. id -> 节点是一对一；
##   4. 同一纹理可被多个元件独立引用；5. 跨动画段身份一致（每段都指向同一节点）；
##   6. label 重名时必须报歧义而不是静默挑一个；7. butter/ink 等按 label 仍能命中。

var checks: Array = []
var frame := 0
var ctx: BattleContext
var hosts: Array = []          # [{name, node, manifest, parts}]

const SPECS := [
	{"name": "peashooter", "scene": "res://assets/art/peashooter/peashooter.tscn",
	 "manifest": "res://assets/art/peashooter/metadata/parts_identity.json"},
	{"name": "zombie_tutorial", "scene": "res://assets/art/zombie_tutorial/zombie_tutorial.tscn",
	 "manifest": "res://assets/art/zombie_tutorial/metadata/parts_identity.json"},
]


func _initialize() -> void:
	pass


func _process(_delta: float) -> bool:
	frame += 1
	if frame < 3:
		return false
	_run()
	var failed := 0
	for c in checks:
		if not c[1]: failed += 1
	print("IDENTITY: %s (%d checks, %d failed)" % ["PASS" if failed == 0 else "FAIL", checks.size(), failed])
	quit(0 if failed == 0 else 1)
	return true


func _run() -> void:
	var er := Node2D.new(); root.add_child(er)
	ctx = BattleContext.new(); root.add_child(ctx)
	ctx.setup(er, null, 9, 5, Vector2(96, 104), Vector2(150, 110))
	ctx.wallet.sun = 500
	var pea: PlantBase = ctx.spawn_plant(&"peashooter", Vector2i(1, 3))
	var zom: ZombieBase = ctx.spawn_zombie(&"zombie_basic", 3, 900.0)
	hosts = [
		{"name": "peashooter", "node": pea, "manifest": SPECS[0]["manifest"], "parts": pea.get_component(&"parts")},
		{"name": "zombie_tutorial", "node": zom, "manifest": SPECS[1]["manifest"], "parts": zom.get_component(&"parts")},
	]
	for h in hosts:
		_check_identity(h)
	_check_label_contract()
	_check_butter_ink_labels()
	_check_gargantuar_manifest()


func _check_identity(h: Dictionary) -> void:
	var tag: String = h["name"]
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(h["manifest"]))
	var host: Node = h["node"]
	var parts: ComponentBase = h["parts"]

	# 1) id 唯一 & 与清单一致
	var ids: Array = []
	for p in data["parts"]:
		ids.append(str(p["part_id"]))
	var uniq := {}
	for i in ids:
		uniq[i] = true
	_check("%s: part_id 唯一（%d 个）" % [tag, ids.size()], uniq.size() == ids.size())
	_check("%s: Parts 绑定的部件数 == 清单" % tag, int(parts.call("part_count")) == ids.size())

	# 2) target_path 可解析 + 一对一
	var node_of := {}
	var bad := 0
	var multi := 0
	for p in data["parts"]:
		var n: Node = host.get_node_or_null("Art/" + str(p["target_path"]))
		if n == null:
			bad += 1
			continue
		var key := str(n.get_path())
		if node_of.has(key):
			multi += 1
		node_of[key] = str(p["part_id"])
	_check("%s: 所有 target_path 可解析" % tag, bad == 0)
	_check("%s: 不同 part_id 不共享同一节点" % tag, multi == 0)
	_check("%s: 节点数 == 部件数（%d）" % [tag, node_of.size()], node_of.size() == ids.size())

	# 3) 每个节点都挂了适配器（否则 Parts 会跳过）
	var missing_adapter := 0
	for p in data["parts"]:
		var n: Node = host.get_node("Art/" + str(p["target_path"]))
		if n.get("part_enabled") == null:
			missing_adapter += 1
	_check("%s: 每个元件都带 part_enabled" % tag, missing_adapter == 0)

	# 4) 同一纹理被多个元件独立引用（纹理不构成身份）
	var tex_count := {}
	for p in data["parts"]:
		for t in p["textures"]:
			tex_count[t] = int(tex_count.get(t, 0)) + 1
	var shared := 0
	for t in tex_count:
		if tex_count[t] > 1:
			shared += 1
	_check("%s: 存在共享纹理但不合并身份（共享纹理 %d 张）" % [tag, shared], shared > 0)

	# 5) 跨动画段：每个动画里所有元件的轨道路径都指向同一批节点
	var ap: AnimationPlayer = host.get_node("Art/AnimationPlayer")
	var base: Node = ap.get_node(ap.root_node)
	var per_anim_nodes: Array = []
	for an in ap.get_animation_list():
		var anim: Animation = ap.get_animation(an)
		var seen := {}
		for i in anim.get_track_count():
			var path: NodePath = anim.track_get_path(i)
			if path.is_empty():
				continue
			if not str(path).contains(":"):
				continue          # method 轨道（fire 事件）不是元件
			var node: Node = base.get_node_or_null(path)
			if node != null:
				seen[str(node.get_path())] = true
		per_anim_nodes.append(seen)
	var consistent := true
	for s in per_anim_nodes:
		if s.size() != node_of.size():
			consistent = false
		for k in s:
			if not node_of.has(k):
				consistent = false
	_check("%s: 每段动画都覆盖同一批元件（%d 段）" % [tag, per_anim_nodes.size()], consistent)


func _check_label_contract() -> void:
	# 取一个确定重名的 label（gatlingpea_helmet_screw 有 5 个）
	var pea: Node = hosts[0]["node"]
	var parts: ComponentBase = pea.get_component(&"parts")
	var dup: PackedStringArray = parts.call("part_ids_for_label", "gatlingpea_helmet_screw")
	_check("重名 label 能枚举出多个 part_id（%d 个）" % dup.size(), dup.size() == 5)
	var got: StringName = parts.call("part_id_for_label", "gatlingpea_helmet_screw")
	_check("重名 label 的单值查询返回空而不是静默挑一个", got == &"")
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(hosts[0]["manifest"]))
	var counts := {}
	for p in data["parts"]:
		counts[str(p["label"])] = int(counts.get(str(p["label"]), 0)) + 1
	var unique_label := ""
	for lb in counts:
		if counts[lb] == 1:
			unique_label = lb
			break
	var uniq_pid: StringName = parts.call("part_id_for_label", unique_label)
	_check("唯一 label '%s' 正常返回 part_id" % unique_label, uniq_pid != &"")
	var none: StringName = parts.call("part_id_for_label", "no_such_label")
	_check("不存在的 label 返回空", none == &"")


func _check_butter_ink_labels() -> void:
	var zom: Node = hosts[1]["node"]
	var parts: ComponentBase = zom.get_component(&"parts")
	var butter: StringName = parts.call("part_id_for_label", "butter")
	var ink: StringName = parts.call("part_id_for_label", "ink")
	_check("butter label 唯一命中", butter != &"")
	_check("ink label 唯一命中", ink != &"")
	_check("butter/ink 是不同部件", butter != ink)
	var bnode: Node = zom.get_node("Art/" + _target_of(SPECS[1]["manifest"], str(butter)))
	var inode: Node = zom.get_node("Art/" + _target_of(SPECS[1]["manifest"], str(ink)))
	_check("butter/ink 分别解析到不同节点", bnode != null and inode != null and bnode != inode)
	# 用 part_id 直接控制也可用（不依赖 label）
	_check("按 part_id 可隐藏 butter",
		bool(parts.call("set_part_visible", butter, false)) and not bool(parts.call("part_effective_visible", butter)))
	parts.call("set_part_visible", butter, true)


func _check_gargantuar_manifest() -> void:
	# 第三样本没接 gameplay，只校验清单本身的自洽性
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(
		"res://assets/art/tutorial_gargantuar/metadata/parts_identity.json"))
	var ids := {}
	var targets := {}
	var dup_target := 0
	var dup_label := {}
	for p in data["parts"]:
		ids[str(p["part_id"])] = true
		var t := str(p["target_path"])
		if targets.has(t):
			dup_target += 1
		targets[t] = true
		var lb := str(p["label"])
		dup_label[lb] = int(dup_label.get(lb, 0)) + 1
	_check("gargantuar: part_id 唯一（%d）" % data["parts"].size(), ids.size() == data["parts"].size())
	_check("gargantuar: target_path 唯一", dup_target == 0)
	var amb := 0
	for lb in dup_label:
		if dup_label[lb] > 1:
			amb += 1
	_check("gargantuar: 存在重名 label（%d 组，符合源数据）" % amb, amb > 0)


func _target_of(manifest: String, pid: String) -> String:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest))
	for p in data["parts"]:
		if str(p["part_id"]) == pid:
			return str(p["target_path"])
	return ""


func _check(name: String, ok: bool) -> void:
	checks.append([name, ok])
	print(("OK    " if ok else "FAIL  ") + name)
