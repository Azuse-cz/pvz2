extends SceneTree

## 第五阶段：butter / ink 的完整状态验证（不只查方法返回值）
## - 新生成僵尸默认不显示 butter/ink
## - walk 启用后显示；切 eat/idle 无需逐动画应用
## - die 抑制；回到 walk 恢复
## - 解除后不残留
## - 两个实例互不影响
## - ink 有独立行为，可与 butter 共存

var ctx: BattleContext
var a: ZombieBase
var b: ZombieBase
var pa: ComponentBase
var pb: ComponentBase
var frame := 0
var checks: Array = []


func _initialize() -> void:
	var er := Node2D.new(); root.add_child(er)
	ctx = BattleContext.new(); root.add_child(ctx)
	ctx.setup(er, null, 9, 5, Vector2(96, 104), Vector2(150, 110))
	ctx.wallet.sun = 500
	a = ctx.spawn_zombie(&"zombie_basic", 3, 900.0)
	b = ctx.spawn_zombie(&"zombie_basic", 4, 900.0)
	pa = a.get_component(&"parts")
	pb = b.get_component(&"parts")


func _process(_delta: float) -> bool:
	frame += 1
	if frame < 3:
		return false
	_run()
	var failed := 0
	for c in checks:
		if not c[1]: failed += 1
	print("BUTTER/INK: %s (%d checks, %d failed)" % ["PASS" if failed == 0 else "FAIL", checks.size(), failed])
	quit(0)
	return true


func _sprite(id: String) -> Sprite2D:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/art/zombie_tutorial/metadata/parts_identity.json"))
	for p in data["parts"]:
		if str(p["part_id"]) == id:
			return a.get_node("Art/" + str(p["target_path"]))
	return null


func _sprite_of(z: ZombieBase, id: String) -> Sprite2D:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/art/zombie_tutorial/metadata/parts_identity.json"))
	for p in data["parts"]:
		if str(p["part_id"]) == id:
			return z.get_node("Art/" + str(p["target_path"]))
	return null


func _shown(n: CanvasItem) -> bool:
	return n != null and n.is_visible_in_tree() and n.self_modulate.a > 0.001


func _play(anim: String, t: float) -> void:
	for z in [a, b]:
		var ap: AnimationPlayer = z.get_node("Art/AnimationPlayer")
		ap.play(anim)
		ap.seek(t, true)
		ap.pause()


func _run() -> void:
	var butter: StringName = pa.call("part_id_for_label", "butter")
	var ink: StringName = pa.call("part_id_for_label", "ink")
	var sb: Sprite2D = _sprite_of(a, str(butter))
	var si: Sprite2D = _sprite_of(a, str(ink))
	_check("butter/ink 部件存在", sb != null and si != null)

	# 1) 默认不显示
	_check("默认 butter 隐藏（effective）", not bool(pa.call("part_effective_visible", butter)))
	_check("默认 ink 隐藏（effective）", not bool(pa.call("part_effective_visible", ink)))
	_play("walk", 0.5)
	_check("默认 walk 里 butter 不画出来", not _shown(sb))
	_check("默认 walk 里 ink 不画出来", not _shown(si))

	# 2) 开启黄油 → walk 显示，且切 eat/idle 不需要逐动画应用
	a.set_buttered(true)
	_play("walk", 0.5)
	_check("buttered 后 walk 显示", _shown(sb))
	_play("eat", 0.5)
	_check("切到 eat 仍显示", _shown(sb))
	_play("idle", 0.5)
	_check("切到 idle 仍显示", _shown(sb))

	# 3) die 抑制，回到 walk 恢复
	a.chart.change(&"die", true)
	_play("die", 0.5)
	_check("die 里 butter 不显示", not _shown(sb))
	a.chart.change(&"walk", true)
	a.set_buttered(true)
	_play("walk", 0.5)
	_check("回到 walk 恢复显示", _shown(sb))

	# 4) ink 独立：开 ink 不应影响 butter，且可共存
	a.set_inked(true)
	_play("walk", 0.5)
	_check("ink 开启后显示", _shown(si))
	_check("ink 开启不影响 butter 的显示", _shown(sb))
	a.set_buttered(false)
	_play("walk", 0.5)
	_check("关 butter 后仅 butter 消失", not _shown(sb) and _shown(si))

	# 5) 解除不残留
	a.set_inked(false)
	_play("walk", 0.5)
	_check("解除 ink 后不残留", not _shown(si))
	_check("解除后 effective 也为 false", not bool(pa.call("part_effective_visible", ink)))

	# 6) 两个实例互不影响
	a.set_buttered(true)
	var bb: Sprite2D = _sprite_of(b, str(butter))
	_play("walk", 0.5)
	_check("A 开黄油只影响 A", _shown(sb) and not _shown(bb))
	_check("B 自身状态仍 false", not bool(pb.call("part_effective_visible", butter)))
	b.set_buttered(true)
	_play("walk", 0.5)
	_check("B 独立开启后显示", _shown(bb))
	a.set_buttered(false)
	_play("walk", 0.5)
	_check("关 A 不影响 B", not _shown(sb) and _shown(bb))


func _check(name: String, ok: bool) -> void:
	checks.append([name, ok])
	print(("OK   " if ok else "FAIL ") + name)
