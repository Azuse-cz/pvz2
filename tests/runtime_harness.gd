extends Node2D

## C17 运行时验收入口：在真实游戏进程里（工程内 headless / 导出 EXE）驱动
## Parts + AnimationPlayer，检查薄型显隐适配器的行为。
##
## 独立于正式玩法：只在被当作主场景启动时运行，不注册 autoload、不改 Battle 逻辑。
## 传 `--shots` 时（需要渲染后端）把关键状态截图到 user:// 下。

var checks: Array = []
var ctx: BattleContext
var pea: PlantBase
var zombie: ZombieBase
var shots := false
var shot_dir := ""


func _ready() -> void:
	shots = "--shots" in OS.get_cmdline_args() or "--shots" in OS.get_cmdline_user_args()
	if shots:
		shot_dir = "user://c17_shots"
		DirAccess.make_dir_recursive_absolute(shot_dir)
	await _run_all()
	var failed := 0
	for c in checks:
		if not c[1]:
			failed += 1
			print("FAIL  ", c[0])
	print("EXPORTED RUNTIME: %s (%d checks, %d failed)" % [
		"PASS" if failed == 0 else "FAIL", checks.size(), failed])
	get_tree().quit(0 if failed == 0 else 1)


func _check(name: String, ok: bool) -> void:
	checks.append([name, ok])
	print(("OK    " if ok else "FAIL  ") + name)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run_all() -> void:
	var er := Node2D.new()
	add_child(er)
	ctx = BattleContext.new()
	add_child(ctx)
	ctx.setup(er, null, 9, 5, Vector2(96, 104), Vector2(150, 110))
	ctx.wallet.sun = 500

	pea = ctx.spawn_plant(&"peashooter", Vector2i(1, 3))
	zombie = ctx.spawn_zombie(&"zombie_basic", 3, 900.0)
	await _frames(4)

	var parts: ComponentBase = pea.get_component(&"parts")
	var zparts: ComponentBase = zombie.get_component(&"parts")
	_check("Pea Parts 绑定 52 个部件", int(parts.call("part_count")) == 52)
	_check("Zombie Parts 绑定 53 个部件", int(zparts.call("part_count")) == 53)

	# 1) 加载后：每个 Sprite2D 的 visible 都等于两状态之积
	var bad := 0
	var total := 0
	for scene_root in [pea, zombie]:
		for n in scene_root.find_children("*", "Sprite2D", true, false):
			total += 1
			var av: bool = n.get("animation_visible")
			var pe: bool = n.get("part_enabled")
			if n.visible != (av and pe):
				bad += 1
	_check("加载后 visible == animation_visible AND part_enabled（%d 个元件）" % total, bad == 0)

	# 2) 动画播放中禁用部件：保持隐藏，且 animation_visible 仍在变
	var eye := _find_part(pea, "res://assets/art/peashooter/metadata/parts_identity.json", "peashooter_eye")
	var ap: AnimationPlayer = pea.get_node("Art/AnimationPlayer")
	ap.play("attack")
	ap.seek(0.5, true)
	await _frames(2)
	var sprite: Sprite2D = eye["node"]
	parts.call("set_part_visible", eye["pid"], false)
	var ever_visible := false
	var anim_changed := false
	for t in [0.2, 0.5, 0.8, 1.0]:
		ap.play("attack")
		ap.seek(t, true)
		await _frames(1)
		if sprite.visible:
			ever_visible = true
		if sprite.animation_visible:
			anim_changed = true
	_check("禁用后跨帧始终不可见", not ever_visible)
	_check("禁用期间 animation_visible 仍由动画驱动", anim_changed)
	await _shot("pea_disabled")

	# 3) 重新启用：按当前帧恢复
	parts.call("set_part_visible", eye["pid"], true)
	await _frames(1)
	_check("重新启用后按当前帧恢复", sprite.visible == sprite.animation_visible)
	await _shot("pea_reenabled")

	# 4) 分组 Gate 仍能控制整组
	var gid := &"gate_skin_custom_01"
	parts.call("set_group_visible", gid, true)
	var member := _first_member(pea, "res://assets/art/peashooter/metadata/parts_identity.json", gid)
	parts.call("set_group_visible", gid, false)
	await _frames(1)
	_check("组 gate 关闭后整组不可见", member != null and not member.is_visible_in_tree())
	parts.call("set_group_visible", gid, true)
	await _frames(1)
	_check("组 gate 打开后恢复", member != null and member.is_visible_in_tree())

	# 5) butter：开启后 walk/eat/idle 都显示，die 抑制，回来恢复
	var butter_id: StringName = zparts.call("part_id_for_label", "butter")
	var ink_id: StringName = zparts.call("part_id_for_label", "ink")
	var zsp: AnimationPlayer = zombie.get_node("Art/AnimationPlayer")
	var butter := _sprite_by_id(zombie, "res://assets/art/zombie_tutorial/metadata/parts_identity.json", str(butter_id))
	var ink := _sprite_by_id(zombie, "res://assets/art/zombie_tutorial/metadata/parts_identity.json", str(ink_id))
	_check("butter/ink 部件存在", butter != null and ink != null)
	_check("butter 默认不显示", not butter.is_visible_in_tree())

	zombie.set_buttered(true)
	for anim in ["walk", "eat", "idle"]:
		zsp.play(anim)
		zsp.seek(0.5, true)
		await _frames(1)
		_check("butter 在 %s 显示" % anim, butter.is_visible_in_tree())
	await _shot("zombie_butter_walk")

	zsp.play("die")
	zsp.seek(0.5, true)
	await _frames(2)
	_check("butter 在 die 被抑制", not butter.is_visible_in_tree())
	await _shot("zombie_die")

	# 6) ink 独立
	zombie.set_inked(true)
	zsp.play("walk")
	zsp.seek(0.5, true)
	await _frames(1)
	_check("ink 开启后显示", ink.is_visible_in_tree())
	_check("ink 与 butter 可共存", butter.is_visible_in_tree() and ink.is_visible_in_tree())
	zombie.set_inked(false)
	await _frames(1)
	_check("ink 关闭后不残留", not ink.is_visible_in_tree())
	zombie.set_buttered(false)
	await _frames(1)
	_check("butter 关闭后不残留", not butter.is_visible_in_tree())


func _shot(name: String) -> void:
	if not shots:
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img != null:
		img.save_png("%s/%s.png" % [shot_dir, name])
		print("SHOT  %s/%s.png" % [shot_dir, name])


func _find_part(host: Node, manifest: String, label: String) -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest))
	for p in data["parts"]:
		if str(p["label"]) == label:
			return {"pid": str(p["part_id"]), "node": host.get_node("Art/" + str(p["target_path"]))}
	return {}


func _sprite_by_id(host: Node, manifest: String, pid: String) -> Sprite2D:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest))
	for p in data["parts"]:
		if str(p["part_id"]) == pid:
			return host.get_node("Art/" + str(p["target_path"]))
	return null


func _first_member(host: Node, manifest: String, gid: String) -> CanvasItem:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest))
	var members: Array = []
	for g in data["groups"]:
		if str(g["group_id"]) == gid:
			members = g["members"]
	for p in data["parts"]:
		if str(p["part_id"]) in members:
			return host.get_node("Art/" + str(p["target_path"]))
	return null
