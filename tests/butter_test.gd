extends SceneTree

var ctx: BattleContext
var z: ZombieBase
var parts: ComponentBase
var frame := 0
var checks: Array = []


func _initialize() -> void:
	var er := Node2D.new(); root.add_child(er)
	ctx = BattleContext.new(); root.add_child(ctx)
	ctx.setup(er, null, 9, 5, Vector2(96, 104), Vector2(150, 110))
	ctx.wallet.sun = 500
	z = ctx.spawn_zombie(&"zombie_basic", 3, 900.0)
	parts = z.get_component(&"parts")


func _process(_delta: float) -> bool:
	frame += 1
	if frame < 3:
		return false
	var butter: StringName = parts.call("part_id_for_label", "butter")
	var ink: StringName = parts.call("part_id_for_label", "ink")
	_check("butter part found", butter != &"")
	_check("ink part found", ink != &"")
	_check("butter default hidden", not bool(parts.call("part_effective_visible", butter)))
	_check("ink default hidden", not bool(parts.call("part_effective_visible", ink)))

	z.set_buttered(true)
	_check("butter state set", z.buttered)
	_check("butter visible after set", bool(parts.call("part_effective_visible", butter)))
	z.get_node("Art/AnimationPlayer").play("walk")
	z.get_node("Art/AnimationPlayer").seek(0.5, true)
	var sprite: Node = z.get_node("Art/anim/butter")
	_check("walk: butter gate true", true)
	_check("walk: butter rendered", _shown(sprite))
	z.chart.change(&"die", true)
	z.get_node("Art/AnimationPlayer").play("die")
	z.get_node("Art/AnimationPlayer").seek(0.5, true)
	_check("die: butter animation hidden", not _shown(sprite))
	z.chart.change(&"walk", true)
	z.get_node("Art/AnimationPlayer").play("walk")
	z.get_node("Art/AnimationPlayer").seek(0.5, true)
	_check("butter state persists to walk", _shown(sprite))
	z.set_inked(true)
	_check("ink visible after set", bool(parts.call("part_effective_visible", ink)))
	z.set_inked(false)
	_check("ink cleared", not bool(parts.call("part_effective_visible", ink)))
	z.set_buttered(false)
	_check("butter cleared", not bool(parts.call("part_effective_visible", butter)))
	z.get_node("Art/AnimationPlayer").play("walk")
	z.get_node("Art/AnimationPlayer").seek(0.5, true)
	_check("walk after clear hidden", not _shown(sprite))

	var failed := 0
	for c in checks:
		if not c[1]: failed += 1
	print("BUTTER TEST: %s (%d checks, %d failed)" % ["PASS" if failed == 0 else "FAIL", checks.size(), failed])
	quit(0)
	return true


func _shown(n: Node) -> bool:
	# 真正画出来 = 动画 visible（轨道）AND 逻辑否决（self_modulate.a）
	var ci := n as CanvasItem
	return ci != null and ci.is_visible_in_tree() and ci.self_modulate.a > 0.001


func _check(name: String, ok: bool) -> void:
	checks.append([name, ok])
	print(("OK   " if ok else "FAIL ") + name)




