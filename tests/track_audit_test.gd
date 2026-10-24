extends SceneTree

## 产物运行时校验：
## 1) 每条动画轨道的目标节点是否真实存在（路径可解析）
## 2) visible 轨道的瞬时值是否与节点自身 visible 一致（证明 AnimationPlayer 真的在驱动）
## 3) 每个动画中 Art/anim 下实际可见的 Sprite2D 数量

const SCENES := {
	"pea": ["res://assets/art/peashooter/peashooter.tscn", ["idle", "attack", "plantfood", "water"]],
	"zombie": ["res://assets/art/zombie_tutorial/zombie_tutorial.tscn", ["walk", "eat", "idle", "die", "particles"]],
}
const TIMES := [0.0, 0.5, 1.0, 1.5]

var _frame := 0


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame < 3:
		return false
	var total_tracks := 0
	var total_unresolved := 0
	var total_vis_checks := 0
	var total_vis_bad := 0
	for key in SCENES:
		var packed: PackedScene = load(SCENES[key][0])
		var inst: Node = packed.instantiate()
		root.add_child(inst)
		var ap: AnimationPlayer = inst.get_node("Art/AnimationPlayer")
		var track_base: Node = ap.get_node(ap.root_node)
		for an in SCENES[key][1]:
			var anim: Animation = ap.get_animation(an)
			var ntracks := anim.get_track_count()
			var unresolved := 0
			var bad_paths: Array = []
			for i in ntracks:
				total_tracks += 1
				var p: NodePath = anim.track_get_path(i)
				if p.is_empty():
					continue
				if track_base.get_node_or_null(p) == null:
					unresolved += 1
					if bad_paths.size() < 3:
						bad_paths.append(str(p))
			ap.play(an)
			var vis_bad := 0
			var vis_checks := 0
			for t in TIMES:
				ap.seek(t, true)
				ap.pause()
				for i in ntracks:
					var p: NodePath = anim.track_get_path(i)
					if not str(p).ends_with(":animation_visible"):
						continue
					var node: Node = track_base.get_node_or_null(p)
					if node == null:
						continue
					vis_checks += 1
					total_vis_checks += 1
					var expect: Variant = anim.value_track_interpolate(i, t)
					if bool(expect) != bool(node.get("animation_visible")):
						vis_bad += 1
						total_vis_bad += 1
			var names: Array = []
			_collect(inst.get_node("Art/anim"), names)
			total_unresolved += unresolved
			print("%s %-10s tracks=%4d unresolved=%d vis_checks=%3d vis_mismatch=%d visible_sprites=%d %s" % [
				key, an, ntracks, unresolved, vis_checks, vis_bad, names.size(),
				("BAD:" + ",".join(bad_paths)) if unresolved > 0 else ""])
		inst.queue_free()
	print("TOTAL tracks=%d unresolved=%d visible_checks=%d mismatch=%d" % [
		total_tracks, total_unresolved, total_vis_checks, total_vis_bad])
	print("TRACK AUDIT: %s" % ("PASS" if total_unresolved == 0 and total_vis_bad == 0 else "FAIL"))
	quit(0)
	return true


func _collect(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is Sprite2D and c.is_visible_in_tree():
			out.append(String(c.name))
		if c.get_child_count() > 0:
			_collect(c, out)
