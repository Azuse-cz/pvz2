extends SceneTree

## 显隐状态机验证（三样本）：
##   A. 边界采样：每个 animation_visible 关键帧的前后各 1ms 都必须取到正确状态
##   B. 跨段切换：A 播到中途切 B 的 t=0，状态必须是 B 自己的初始状态（无残留）
##   C. 倒序 seek：从末帧往回走，每个采样点都要正确
##   D. 循环/重播：播完回到 0，状态回到起点
##   E. 禁用期间：part_enabled=false 时 visible 恒 false，但 animation_visible 照常变化
##   F. 重新启用：visible 立刻等于当前帧的 animation_visible
##   G. 组 Gate 独立：父级隐藏时子节点 is_visible_in_tree 为 false
## 期望值一律由 Animation 的关键帧自行推算（"最后一个 time <= t 的键"），不依赖插值实现。

var checks: Array = []
var frame := 0
var ctx: BattleContext
var cases: Array = []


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
	print("VIS STATE: %s (%d checks, %d failed)" % ["PASS" if failed == 0 else "FAIL", checks.size(), failed])
	quit(0 if failed == 0 else 1)
	return true


func _run() -> void:
	var er := Node2D.new(); root.add_child(er)
	ctx = BattleContext.new(); root.add_child(ctx)
	ctx.setup(er, null, 9, 5, Vector2(96, 104), Vector2(150, 110))
	ctx.wallet.sun = 500
	var pea: PlantBase = ctx.spawn_plant(&"peashooter", Vector2i(1, 3))
	var zom: ZombieBase = ctx.spawn_zombie(&"zombie_basic", 3, 900.0)

	cases = [
		{"name": "peashooter", "host": pea, "ap": pea.get_node("Art/AnimationPlayer"),
		 "manifest": "res://assets/art/peashooter/metadata/parts_identity.json", "parts": pea.get_component(&"parts")},
		{"name": "zombie_tutorial", "host": zom, "ap": zom.get_node("Art/AnimationPlayer"),
		 "manifest": "res://assets/art/zombie_tutorial/metadata/parts_identity.json", "parts": zom.get_component(&"parts")},
	]

	for c in cases:
		_check_boundaries(c)
		_check_cross_animation(c)
		_check_reverse(c)
		_check_replay(c)
		_check_disabled_mask(c)
		_check_gate_independence(c)

	_check_gargantuar()


# ---------- A. 边界采样 ----------

func _check_boundaries(c: Dictionary) -> void:
	var ap: AnimationPlayer = c["ap"]
	var base: Node = ap.get_node(ap.root_node)
	var total := 0
	var bad := 0
	var bad_example := ""
	for an in ap.get_animation_list():
		var anim: Animation = ap.get_animation(an)
		for i in anim.get_track_count():
			var path: NodePath = anim.track_get_path(i)
			if not str(path).ends_with(":animation_visible"):
				continue
			var node: Node = base.get_node_or_null(path)
			if node == null:
				continue
			var keys := _keys_of(anim, i)
			if keys.is_empty():
				continue
			var times: Array = [0.0]
			for k in keys:
				var t: float = k[0]
				times.append(max(0.0, t - 0.001))
				times.append(t)
				times.append(t + 0.001)
			times.append(anim.length)
			for t in times:
				ap.play(an)
				ap.seek(t, true)
				ap.pause()
				var expect: bool = _value_at(keys, t)
				var got: bool = node.get("animation_visible")
				total += 1
				if expect != got:
					bad += 1
					if bad_example == "":
						bad_example = "%s @ %.3f 期望 %s 实得 %s (%s)" % [an, t, expect, got, path]
	_check("%s: 关键帧边界采样全部正确（%d 次）" % [c["name"], total], bad == 0)
	if bad > 0:
		print("      首个不符：", bad_example)


# ---------- B. 跨段切换 ----------

func _check_cross_animation(c: Dictionary) -> void:
	var ap: AnimationPlayer = c["ap"]
	var base: Node = ap.get_node(ap.root_node)
	var anims := ap.get_animation_list()
	var bad := 0
	var pairs := 0
	for a in anims:
		for b in anims:
			if a == b:
				continue
			# 先把 a 播到接近末尾，制造"上一段残留"
			var anim_a: Animation = ap.get_animation(a)
			ap.play(a); ap.seek(anim_a.length * 0.95, true); ap.pause()
			# 再切到 b 的 t=0
			ap.play(b); ap.seek(0.0, true); ap.pause()
			var anim_b: Animation = ap.get_animation(b)
			for i in anim_b.get_track_count():
				var path: NodePath = anim_b.track_get_path(i)
				if not str(path).ends_with(":animation_visible"):
					continue
				var node: Node = base.get_node_or_null(path)
				if node == null:
					continue
				var keys := _keys_of(anim_b, i)
				if keys.is_empty():
					continue
				pairs += 1
				if bool(node.get("animation_visible")) != _value_at(keys, 0.0):
					bad += 1
	_check("%s: 跨段切换后回到目标段的初始状态（%d 次切换）" % [c["name"], pairs], bad == 0)


# ---------- C. 倒序 seek ----------

func _check_reverse(c: Dictionary) -> void:
	var ap: AnimationPlayer = c["ap"]
	var base: Node = ap.get_node(ap.root_node)
	var bad := 0
	var samples := 0
	for an in ap.get_animation_list():
		var anim: Animation = ap.get_animation(an)
		var tracks: Array = []
		for i in anim.get_track_count():
			var path: NodePath = anim.track_get_path(i)
			if not str(path).ends_with(":animation_visible"):
				continue
			var node: Node = base.get_node_or_null(path)
			if node == null:
				continue
			var keys := _keys_of(anim, i)
			if not keys.is_empty():
				tracks.append({"node": node, "keys": keys})
		ap.play(an)
		var t := anim.length
		while t >= 0.0:
			ap.seek(t, true)
			ap.pause()
			for tr in tracks:
				samples += 1
				if bool(tr["node"].get("animation_visible")) != _value_at(tr["keys"], t):
					bad += 1
			t -= 0.1
	_check("%s: 倒序 seek 每个采样点都正确（%d 次）" % [c["name"], samples], bad == 0)


# ---------- D. 重播/循环 ----------

func _check_replay(c: Dictionary) -> void:
	var ap: AnimationPlayer = c["ap"]
	var base: Node = ap.get_node(ap.root_node)
	var bad := 0
	for an in ap.get_animation_list():
		var anim: Animation = ap.get_animation(an)
		ap.play(an); ap.seek(anim.length, true); ap.pause()
		# 回到开头
		ap.play(an); ap.seek(0.0, true); ap.pause()
		for i in anim.get_track_count():
			var path: NodePath = anim.track_get_path(i)
			if not str(path).ends_with(":animation_visible"):
				continue
			var node: Node = base.get_node_or_null(path)
			if node == null:
				continue
			var keys := _keys_of(anim, i)
			if keys.is_empty():
				continue
			if bool(node.get("animation_visible")) != _value_at(keys, 0.0):
				bad += 1
	_check("%s: 播完回到开头状态正确" % c["name"], bad == 0)


# ---------- E/F. 禁用期间与重新启用 ----------

func _check_disabled_mask(c: Dictionary) -> void:
	var ap: AnimationPlayer = c["ap"]
	var base: Node = ap.get_node(ap.root_node)
	var parts: ComponentBase = c["parts"]
	var target := _pick_changing_node(c)
	_check("%s: 找到显隐会变化的元件用于测试" % c["name"], not target.is_empty())
	if target.is_empty():
		return
	var node: Node = target["node"]
	var pid: String = target["pid"]

	parts.call("set_part_visible", pid, false)
	var visible_when_disabled := 0
	var anim_changed := false
	var any := false
	for an in ap.get_animation_list():
		var anim: Animation = ap.get_animation(an)
		for t in [0.0, anim.length * 0.5, anim.length]:
			ap.play(an); ap.seek(t, true); ap.pause()
			if bool(node.get("animation_visible")):
				anim_changed = true
			if bool(node.visible):
				visible_when_disabled += 1
			any = true
	_check("%s: 禁用期间 animation_visible 仍在变化" % c["name"], anim_changed)
	_check("%s: 禁用期间 visible 恒为 false（%d 次采样）" % [c["name"], visible_when_disabled],
		visible_when_disabled == 0 and any)

	parts.call("set_part_visible", pid, true)
	var mismatch := 0
	for an in ap.get_animation_list():
		var anim: Animation = ap.get_animation(an)
		for t in [0.0, anim.length * 0.3, anim.length]:
			ap.play(an); ap.seek(t, true); ap.pause()
			if bool(node.visible) != bool(node.get("animation_visible")):
				mismatch += 1
	_check("%s: 重新启用后 visible == 当前帧 animation_visible" % c["name"], mismatch == 0)


# ---------- G. 组 Gate ----------

func _check_gate_independence(c: Dictionary) -> void:
	var parts: ComponentBase = c["parts"]
	var host: Node = c["host"]
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(c["manifest"]))
	if data.get("groups", []).is_empty():
		return
	var gid := str(data["groups"][0]["group_id"])
	var members: PackedStringArray = parts.call("group_members", gid)
	if members.is_empty():
		return
	var pid := str(members[0])
	var node: Node = null
	for p in data["parts"]:
		if str(p["part_id"]) == pid:
			node = host.get_node("Art/" + str(p["target_path"]))
	parts.call("set_group_visible", gid, false)
	_check("%s: 组 %s 关闭后成员不可见" % [c["name"], gid], node != null and not node.is_visible_in_tree())
	parts.call("set_group_visible", gid, true)
	_check("%s: 组 %s 打开后恢复" % [c["name"], gid], node != null and node.is_visible_in_tree())


# ---------- 第三样本（场景级，无 Parts） ----------

func _check_gargantuar() -> void:
	var inst: Node = (load("res://assets/art/tutorial_gargantuar/tutorial_gargantuar.tscn") as PackedScene).instantiate()
	root.add_child(inst)
	var ap: AnimationPlayer = inst.get_node("AnimationPlayer")
	var base: Node = ap.get_node(ap.root_node)
	var names := ap.get_animation_list()
	_check("gargantuar: 9 段动画", names.size() == 9)
	var bad := 0
	var total := 0
	for an in ["walk", "smash_left", "die", "stun"]:
		var anim: Animation = ap.get_animation(an)
		for i in anim.get_track_count():
			var path: NodePath = anim.track_get_path(i)
			if not str(path).ends_with(":animation_visible"):
				continue
			var node: Node = base.get_node_or_null(path)
			if node == null:
				continue
			var keys := _keys_of(anim, i)
			if keys.is_empty():
				continue
			for t in [0.0, anim.length * 0.5, anim.length]:
				ap.play(an); ap.seek(t, true); ap.pause()
				total += 1
				if bool(node.get("animation_visible")) != _value_at(keys, t):
					bad += 1
	_check("gargantuar: 4 段代表动画边界采样正确（%d 次）" % total, bad == 0 and total > 0)
	inst.queue_free()


# ---------- 工具 ----------

func _keys_of(anim: Animation, track: int) -> Array:
	var out: Array = []
	for k in anim.track_get_key_count(track):
		out.append([anim.track_get_key_time(track, k), bool(anim.track_get_key_value(track, k))])
	return out


## 离散语义：取最后一个 time <= t 的键；t 早于首键则取首键。
func _value_at(keys: Array, t: float) -> bool:
	var val: bool = keys[0][1]
	for k in keys:
		if float(k[0]) <= t + 0.000001:
			val = bool(k[1])
		else:
			break
	return val


func _pick_changing_node(c: Dictionary) -> Dictionary:
	var ap: AnimationPlayer = c["ap"]
	var base: Node = ap.get_node(ap.root_node)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(c["manifest"]))
	var pid_of := {}
	for p in data["parts"]:
		pid_of[str(p["target_path"])] = str(p["part_id"])
	for an in ap.get_animation_list():
		var anim: Animation = ap.get_animation(an)
		for i in anim.get_track_count():
			var path: NodePath = anim.track_get_path(i)
			if not str(path).ends_with(":animation_visible"):
				continue
			var keys := _keys_of(anim, i)
			var has_true := false
			var has_false := false
			for k in keys:
				if bool(k[1]): has_true = true
				else: has_false = true
			if has_true and has_false:
				var node: Node = base.get_node_or_null(path)
				var rel := str(path).trim_suffix(":animation_visible")
				if node != null and pid_of.has(rel):
					return {"node": node, "pid": pid_of[rel]}
	return {}


func _check(name: String, ok: bool) -> void:
	checks.append([name, ok])
	print(("OK    " if ok else "FAIL  ") + name)
