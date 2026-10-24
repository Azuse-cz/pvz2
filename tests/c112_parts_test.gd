extends SceneTree

var ctx: BattleContext
var zombie: ZombieBase
var parts: ComponentBase
var ap: AnimationPlayer
var checks: Array = []
var frame := 0
var manifest: Dictionary


func _initialize() -> void:
	var er := Node2D.new(); root.add_child(er)
	ctx = BattleContext.new(); root.add_child(ctx)
	ctx.setup(er, null, 9, 5, Vector2(96, 104), Vector2(150, 110))
	ctx.wallet.sun = 500
	zombie = ctx.spawn_zombie(&"zombie_basic", 3, 700.0)
	parts = zombie.get_component(&"parts")
	ap = zombie.get_node("Art/AnimationPlayer")
	manifest = JSON.parse_string(FileAccess.get_file_as_string("res://assets/art/zombie_tutorial/metadata/parts_identity.json"))


func _process(_delta: float) -> bool:
	frame += 1
	if frame < 3:
		return false
	_test()
	var failed := 0
	for c in checks:
		if not c[1]: failed += 1
	print("C11.2 ZOMBIE: %s (%d checks, %d failed)" % ["PASS" if failed == 0 else "FAIL", checks.size(), failed])
	quit(0)
	return true


func _test() -> void:
	_check("53 parts", int(parts.call("part_count")) == 53)
	_check("Visual finds Art/AP", zombie.visual.get("_art_ap") == ap)
	_check("default: no armor parts visible", _visible_members("head_armor") == 0 and _visible_members("brick_armor") == 0)

	var body := ""
	for p in manifest["parts"]:
		if str(p.get("label", "")).find("__particles") < 0 and p.get("parent_gate") == null:
			body = str(p["part_id"]); break
	_check("body part exists", body != "")
	_check("hide body part", bool(parts.call("set_part_visible", body, false)))
	_check("body part hidden", not bool(parts.call("part_effective_visible", body)))
	parts.call("set_part_visible", body, true)

	# 防具互斥与阶段
	parts.call("set_armor", &"bucket", &"norm")
	_check("bucket norm visible", _visible_members("head_armor") == 1 and _group_on("gate_head_armor_bucket_norm"))
	parts.call("set_armor", &"bucket", &"damage_01")
	_check("bucket d01 only", _visible_members("head_armor") == 1 and _group_on("gate_head_armor_bucket_damage_01"))
	parts.call("set_armor", &"cone", &"norm")
	_check("cone replaces bucket", _visible_members("head_armor") == 1 and _group_on("gate_head_armor_cone_norm"))
	parts.call("clear_armor")
	_check("clear armor hides all", _visible_members("head_armor") == 0)

	parts.call("set_brick_stage", &"undamaged")
	_check("brick undamaged 7", _visible_members("brick_armor") == 7)
	parts.call("set_brick_stage", &"damaged1")
	_check("brick damaged1 7", _visible_members("brick_armor") == 7)
	parts.call("set_brick_stage", &"damaged2")
	_check("brick damaged2 4", _visible_members("brick_armor") == 4)
	parts.call("clear_brick_stage")
	_check("clear brick hides all", _visible_members("brick_armor") == 0)

	# 防具切换不覆盖 individual
	var bucket_id := str(manifest["groups"][0]["members"][0])
	parts.call("set_part_visible", bucket_id, false)
	parts.call("set_armor", &"bucket", &"norm")
	parts.call("set_armor", &"bucket", &"damage_02")
	_check("armor switch keeps individual off", not bool(parts.call("part_effective_visible", bucket_id)))
	parts.call("set_armor", &"bucket", &"norm")
	parts.call("set_part_visible", bucket_id, true)
	_check("armor group re-enables part", bool(parts.call("part_effective_visible", bucket_id)))
	parts.call("clear_armor")

	# 纹理组
	var tex7 := "res://assets/art/zombie_tutorial/textures/zombie_tutorial_7x7_2.png"
	_check("7x7_2 group = 6", (parts.call("parts_for_texture", tex7) as PackedStringArray).size() == 6)
	var tex := ""
	var ids: PackedStringArray = PackedStringArray()
	var visible_ids: Array = []
	for candidate in manifest["texture_index"].keys():
		var cand_ids: PackedStringArray = parts.call("parts_for_texture", str(candidate))
		var cand_vis: Array = []
		for pid in cand_ids:
			if bool(parts.call("part_effective_visible", pid)): cand_vis.append(pid)
		if cand_vis.size() >= 2:
			tex = str(candidate); ids = cand_ids; visible_ids = cand_vis; break
	_check("found visible texture group", visible_ids.size() >= 2)
	if visible_ids.size() >= 2:
		parts.call("set_texture_group_visible", tex, false)
		var hidden := 0
		for pid in ids:
			if not bool(parts.call("part_effective_visible", pid)): hidden += 1
		_check("texture group hides all members", hidden == ids.size())
		parts.call("set_part_visible", visible_ids[1], false)
		parts.call("set_texture_group_visible", tex, true)
		_check("reopen keeps individual off", bool(parts.call("part_effective_visible", visible_ids[0]))
			and not bool(parts.call("part_effective_visible", visible_ids[1])))
		parts.call("set_part_visible", visible_ids[1], true)	# 动画期间保持
	parts.call("set_part_visible", body, false)
	for anim in ["walk", "eat", "die"]:
		ap.play(anim)
		ap.seek(0.5, true)
		ap.pause()
		_check("%s: hidden state holds" % anim, not bool(parts.call("part_effective_visible", body)))
	parts.call("set_part_visible", body, true)

	# R4 粒子：3/3/1
	for stage in ["undamaged", "damaged1", "damaged2"]:
		parts.call("set_brick_stage", StringName(stage))
		ap.play("particles")
		ap.seek(0.0, true)
		ap.pause()
		var count := 0
		for p in manifest["parts"]:
			if str(p.get("label", "")).find("__particles") >= 0 and bool(parts.call("part_effective_visible", str(p["part_id"]))):
				count += 1
				_check("particle texture exists " + str(p["node"]), FileAccess.file_exists(str(p["textures"][0])))
		var expect := 3 if stage != "damaged2" else 1
		_check("particles %s = %d" % [stage, expect], count == expect)
	parts.call("clear_brick_stage")

	_check("unknown part false", not bool(parts.call("set_part_visible", &"p_nope", false)))
	_check("unknown group false", not bool(parts.call("set_group_visible", &"g_nope", true)))


func _group_on(gid: String) -> bool:
	return bool(parts.call("group_visible", gid))


func _visible_members(slot: String) -> int:
	var n := 0
	for g in manifest["groups"]:
		if String(g.get("slot", "")) != slot: continue
		for pid in g.get("members", []):
			if bool(parts.call("part_effective_visible", str(pid))): n += 1
	return n


func _check(name: String, ok: bool) -> void:
	checks.append([name, ok])
	print(("OK   " if ok else "FAIL ") + name)




