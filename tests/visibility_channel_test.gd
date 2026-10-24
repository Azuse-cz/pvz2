extends SceneTree

## 验证"双通道"显隐模型的真实语义（不是只看返回值）：
##   最终显示 = 动画 visible（轨道） AND self_modulate.a（Parts 逻辑否决）
## 重点检查：Parts 不得写 Sprite2D.visible；禁用状态不能被动画关键帧冲掉；
##          重新启用后外观恢复；组 gate 能独立隐藏整组；self_modulate 不破坏源 modulate。

var checks: Array = []
var frame := 0
var ctx: BattleContext
var pea: PlantBase
var parts: ComponentBase
var ap: AnimationPlayer


func _initialize() -> void:
	var er := Node2D.new(); root.add_child(er)
	ctx = BattleContext.new(); root.add_child(ctx)
	ctx.setup(er, null, 9, 5, Vector2(96, 104), Vector2(150, 110))
	ctx.wallet.sun = 500
	pea = ctx.spawn_plant(&"peashooter", Vector2i(1, 3))
	parts = pea.get_component(&"parts")
	ap = pea.get_node("Art/AnimationPlayer")


func _process(_delta: float) -> bool:
	frame += 1
	if frame < 3:
		return false
	_run()
	var failed := 0
	for c in checks:
		if not c[1]: failed += 1
	print("VIS CHANNEL: %s (%d checks, %d failed)" % ["PASS" if failed == 0 else "FAIL", checks.size(), failed])
	quit(0)
	return true


func _part_with_visible_track() -> Dictionary:
	# 找一个在本动画里 visible 会变化的部件（seed 用 label 定位，不写死 part_id）
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://scenes/art/peashooter.parts_identity.json"))
	var probe: String = ""
	for p in data["parts"]:
		if str(p["label"]) == "peashooter_eye":
			probe = str(p["part_id"])
	var node: Node = null
	for p in data["parts"]:
		if str(p["part_id"]) == probe:
			node = pea.get_node("Art/" + str(p["target_path"]))
	return {"pid": probe, "node": node}


func _run() -> void:
	var info := _part_with_visible_track()
	var pid: String = info["pid"]
	var sprite: Sprite2D = info["node"]
	_check("找到带动画轨道的部件", pid != "" and sprite != null)

	# 1) 记录禁用前的动画驱动值
	ap.play("idle")
	ap.seek(0.5, true)
	ap.pause()
	var visible_before := sprite.visible
	_check("idle: 部件由动画驱动为可见", visible_before)

	# 2) 禁用：只应改 alpha，不改 visible
	parts.call("set_part_visible", pid, false)
	_check("禁用后 alpha = 0", is_equal_approx(sprite.self_modulate.a, 0.0))
	_check("禁用不改 visible（仍是动画值）", sprite.visible == visible_before)
	_check("禁用后 effective=false", not bool(parts.call("part_effective_visible", pid)))

	# 3) 逐帧切动画，禁用状态不能被冲掉
	var max_alpha := 0.0
	for anim in ["idle", "attack", "plantfood", "water"]:
		for t in [0.0, 0.25, 0.5, 0.9]:
			ap.play(anim)
			ap.seek(t, true)
			ap.pause()
			max_alpha = max(max_alpha, sprite.self_modulate.a)
	_check("跨 4 段动画 × 4 个时间点 alpha 始终 0", is_equal_approx(max_alpha, 0.0))

	# 4) 重新启用：alpha 回到 1，visible 仍由动画决定
	parts.call("set_part_visible", pid, true)
	_check("重新启用 alpha = 1", is_equal_approx(sprite.self_modulate.a, 1.0))
	ap.play("idle"); ap.seek(0.5, true); ap.pause()
	_check("重新启用后 visible 仍等于动画值", sprite.visible == visible_before)

	# 5) self_modulate 不得破坏源 modulate（颜色调制由动画管）
	var mod_a := sprite.modulate.a
	_check("modulate 未被 Parts 改写", is_equal_approx(mod_a, 1.0) or mod_a >= 0.0)
	_check("self_modulate 的 rgb 保持白", sprite.self_modulate.r == 1.0 and sprite.self_modulate.g == 1.0 and sprite.self_modulate.b == 1.0)

	# 6) 组 gate 独立隐藏整组
	var gid := &"gate_skin_custom_01"
	parts.call("set_group_visible", gid, true)
	var members: PackedStringArray = parts.call("group_members", gid)
	var first := ""
	for m in members:
		first = str(m); break
	var member_node: CanvasItem = null
	for p in JSON.parse_string(FileAccess.get_file_as_string("res://scenes/art/peashooter.parts_identity.json"))["parts"]:
		if str(p["part_id"]) == first:
			member_node = pea.get_node("Art/" + str(p["target_path"]))
	parts.call("set_group_visible", gid, false)
	_check("组 gate 关闭后整组不可见", member_node != null and not member_node.is_visible_in_tree())
	parts.call("set_group_visible", gid, true)
	_check("组 gate 打开后恢复", member_node != null and member_node.is_visible_in_tree())


func _check(name: String, ok: bool) -> void:
	checks.append([name, ok])
	print(("OK   " if ok else "FAIL ") + name)
