extends SceneTree

var ctx: BattleContext
var pea: PlantBase
var parts: ComponentBase
var ap: AnimationPlayer
var checks: Array = []
var frame := 0


func _initialize() -> void:
	var er := Node2D.new(); root.add_child(er)
	ctx = BattleContext.new(); root.add_child(ctx)
	ctx.setup(er, null, 9, 5, Vector2(96, 104), Vector2(150, 110))
	ctx.wallet.sun = 500
	pea = ctx.spawn_plant(&"peashooter", Vector2i(1, 3))
	parts = pea.get_component(&"parts")
	ap = pea.get_node("Art/AnimationPlayer")
	parts.call("set_skin", &"")  # 默认全关
	for gid in _skin_groups():
		parts.call("set_group_visible", gid, false)


func _process(_delta: float) -> bool:
	frame += 1
	if frame < 3:
		return false
	_test()
	var failed := 0
	for c in checks:
		if not c[1]: failed += 1
	print("C11 PARTS: %s (%d checks, %d failed)" % ["PASS" if failed == 0 else "FAIL", checks.size(), failed])
	quit(0)
	return true


func _test() -> void:
	_check("52 parts", int(parts.call("part_count")) == 52)
	_check("Visual finds Art/AnimationPlayer", pea.visual.get("_art_ap") == ap)
	var default_skin_visible := false
	for gid in _skin_groups():
		for pid in parts.call("group_members", gid):
			if bool(parts.call("part_effective_visible", pid)):
				default_skin_visible = true
	_check("default: all skin parts hidden", not default_skin_visible)

	var screw := ""
	for pid in _texture_parts("res://assets/art/peashooter/textures/peashooter_8x8.png"):
		screw = str(pid); break
	_check("hide one part", bool(parts.call("set_part_visible", screw, false)))
	_check("own state false", not bool(parts.call("part_visible", screw)))
	_check("effective false", not bool(parts.call("part_effective_visible", screw)))
	_check("tree hidden", not _in_tree(screw))
	parts.call("set_part_visible", screw, true)
	_check("restore part", bool(parts.call("part_effective_visible", screw)))

	var ids: PackedStringArray = parts.call("parts_for_texture", "res://assets/art/peashooter/textures/peashooter_8x8.png")
	_check("8x8 group = 5", ids.size() == 5)
	parts.call("set_texture_group_visible", "res://assets/art/peashooter/textures/peashooter_8x8.png", false)
	var hidden := 0
	for pid in ids:
		if not bool(parts.call("part_effective_visible", pid)): hidden += 1
	_check("texture group hides 5", hidden == 5)
	parts.call("set_part_visible", ids[1], false)
	parts.call("set_texture_group_visible", "res://assets/art/peashooter/textures/peashooter_8x8.png", true)
	_check("reopen group keeps individual off",
		bool(parts.call("part_effective_visible", ids[0])) and not bool(parts.call("part_effective_visible", ids[1])))
	parts.call("set_part_visible", ids[1], true)
	_check("unknown part false", not bool(parts.call("set_part_visible", &"p_nope", false)))
	_check("unknown group false", not bool(parts.call("set_group_visible", &"g_nope", true)))

	# 动画期间 gate 保持
	parts.call("set_part_visible", screw, false)
	for anim in ["idle", "attack", "plantfood", "water"]:
		ap.play(anim)
		ap.seek(0.5, true)
		ap.pause()
		_check("%s: gate stays hidden" % anim, not bool(parts.call("part_effective_visible", screw)) and not _in_tree(screw))
	parts.call("set_part_visible", screw, true)


func _skin_groups() -> Array:
	var out: Array = []
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/art/peashooter/metadata/parts_identity.json"))
	for g in data["groups"]:
		if String(g["slot"]) == "skin": out.append(str(g["group_id"]))
	return out


func _texture_parts(tex: String) -> PackedStringArray:
	return parts.call("parts_for_texture", tex)


func _in_tree(pid: String) -> bool:
	# 实际"画出来"= 动画 visible（轨道）AND 逻辑否决（self_modulate.a）
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/art/peashooter/metadata/parts_identity.json"))
	for part in data["parts"]:
		if str(part["part_id"]) == pid:
			var n: CanvasItem = pea.get_node("Art/" + str(part["target_path"]))
			return n.is_visible_in_tree() and n.self_modulate.a > 0.001
	return false


func _check(name: String, ok: bool) -> void:
	checks.append([name, ok])
	print(("OK   " if ok else "FAIL ") + name)

