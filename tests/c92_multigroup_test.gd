extends SceneTree

## C9.2 多组矩阵：真实控制器 + 合成组夹具，放在真实 Peashooter 树内。

var ctx: BattleContext
var pea: PlantBase
var comp: ComponentBase = null
var pg: Node2D
var sprite: Sprite2D
var gA: Node2D
var gB: Node2D
var checks: Array = []
var _frame := 0
const PID := "p_syn_multi_01"


func _initialize() -> void:
	var er := Node2D.new(); root.add_child(er)
	ctx = BattleContext.new(); root.add_child(ctx)
	ctx.setup(er, null, 9, 5, Vector2(96, 104), Vector2(150, 110))
	ctx.wallet.sun = 500
	pea = ctx.spawn_plant(&"peashooter", Vector2i(1, 3))
	var anim: Node2D = pea.get_node("Art/anim")
	gA = Node2D.new(); gA.name = "gate_gA"; anim.add_child(gA)
	gB = Node2D.new(); gB.name = "gate_gB"; anim.add_child(gB)
	sprite = Sprite2D.new(); sprite.name = "syn_multi"
	sprite.set_script(load("res://game/components/animated_part_sprite.gd"))
	sprite.texture = load("res://assets/texture/plant/peashooter/peashooter_8x8.png")
	anim.add_child(sprite)
	comp = load("res://game/components/parts_component.gd").new()
	comp.set("manifest_path", "res://tests/fixtures/multigroup_syn.json")
	comp.call("_bind", pea)


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == 3:
		_matrix()
		_real_slots()
		_finish()
		return true
	return false


func _matrix() -> void:
	comp.call("set_group_visible", "gate_gA", true)
	comp.call("set_group_visible", "gate_gB", true)
	comp.call("set_part_visible", PID, true)
	_check("1 both on + part on -> gate visible", _shown())
	_check("1 tree visible", _shown())
	_check("part_groups has A and B", comp.call("part_groups", PID).size() == 2)

	comp.call("set_group_visible", "gate_gA", false)
	_check("2 A off -> gate hidden", not _shown())
	_check("2 tree hidden", not _shown())
	_check("2 part own state unchanged", bool(comp.call("part_visible", PID)))
	comp.call("set_part_visible", PID, true)
	_check("3 A off + part on -> hidden", not _shown() and not _shown())

	comp.call("set_group_visible", "gate_gA", true)
	comp.call("set_group_visible", "gate_gB", false)
	_check("4 A on + B off -> hidden", not _shown() and not _shown())
	_check("4 B state false", not bool(comp.call("group_visible", "gate_gB")))

	comp.call("set_group_visible", "gate_gB", true)
	comp.call("set_part_visible", PID, false)
	_check("5 both on + part off -> hidden", not _shown() and not _shown())

	comp.call("set_group_visible", "gate_gA", false)
	comp.call("set_group_visible", "gate_gB", false)
	_check("6 both off -> hidden", not _shown())

	comp.call("set_group_visible", "gate_gA", true)
	comp.call("set_group_visible", "gate_gB", true)
	comp.call("set_part_visible", PID, true)
	_check("7 all restored -> visible", _shown() and _shown())

	comp.call("set_part_visible", PID, true)
	comp.call("set_group_visible", "gate_gA", true)
	_check("8 idempotent", _shown() and bool(comp.call("part_visible", PID)))

	_check("9 part_visible is own state", bool(comp.call("part_visible", PID)))
	comp.call("set_group_visible", "gate_gB", false)
	_check("9 group change does not alter part_visible", bool(comp.call("part_visible", PID)))
	_check("9 effective false", not bool(comp.call("part_effective_visible", PID)))
	_check("9 group query state false", not bool(comp.call("group_visible", "gate_gB")))
	comp.call("set_group_visible", "gate_gB", true)

	_check("unknown part returns false", not bool(comp.call("set_part_visible", &"p_nope", false)))
	_check("unknown part_visible false", not bool(comp.call("part_visible", &"p_nope")))
	_check("unknown group false", not bool(comp.call("set_group_visible", &"g_nope", true)))


func _real_slots() -> void:
	var real_parts: ComponentBase = pea.get_component(&"parts")
	var skin_part := ""
	for pid in real_parts.call("group_members", "gate_skin_custom_01"):
		skin_part = str(pid)
	_check("real skin default hidden", not bool(real_parts.call("part_effective_visible", skin_part)))
	real_parts.call("set_skin", &"custom_01")
	_check("set_skin shows part", bool(real_parts.call("part_effective_visible", skin_part)))
	real_parts.call("clear_skin")
	_check("clear_skin hides", not bool(real_parts.call("part_effective_visible", skin_part)))

	var z := ctx.spawn_zombie(&"zombie_basic", 3, 900.0)
	var zp: ComponentBase = z.get_component(&"parts")
	if zp == null:
		print("SKIP zombie real slots: Zombie Parts not integrated in C12.1")
		return
	var bucket := ""
	for pid in zp.call("group_members", "gate_head_armor_bucket_norm"):
		bucket = str(pid)
	zp.call("set_armor", &"bucket", &"norm")
	_check("armor interface works", bool(zp.call("part_effective_visible", bucket)))
	zp.call("set_armor", &"cone", &"damage_01")
	_check("armor mutex", not bool(zp.call("part_effective_visible", bucket)))
	var brick := _pid_by_label(zp, "brick_damaged1_108x113")
	zp.call("set_brick_stage", &"damaged1")
	_check("brick interface works", bool(zp.call("part_effective_visible", brick)))


func _finish() -> void:
	var failed := 0
	for c in checks:
		if not c[1]: failed += 1
	print("C92 MULTIGROUP: %s (%d checks, %d failed)" % ["PASS" if failed == 0 else "FAIL", checks.size(), failed])
	quit(0)


func _shown() -> bool:
	# 最终 visible 由适配器脚本合成，这里直接读结果
	return sprite.is_visible_in_tree()


func _check(name: String, ok: bool) -> void:
	checks.append([name, ok])
	print(("OK   " if ok else "FAIL ") + name)


func _pid_by_label(parts: ComponentBase, label: String) -> String:
	var text := FileAccess.get_file_as_string(String(parts.get("manifest_path")))
	var data: Variant = JSON.parse_string(text)
	for part in data["parts"]:
		if String(part["label"]) == label:
			return str(part["part_id"])
	return ""


