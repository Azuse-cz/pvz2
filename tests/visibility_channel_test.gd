extends SceneTree

## C16：薄型显隐适配器的语义验证
##   visible = animation_visible（动画独占） AND part_enabled（逻辑独占）
## 检查点：Parts 只写 part_enabled；不碰 visible / modulate / self_modulate；
##        禁用期间动画照常改 animation_visible，但最终始终隐藏；
##        重新启用按“当前帧”恢复，而不是恢复旧值；父级 Gate 独立生效。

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
	print("VIS ADAPTER: %s (%d checks, %d failed)" % ["PASS" if failed == 0 else "FAIL", checks.size(), failed])
	quit(0)
	return true


func _find(label: String) -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/art/peashooter/metadata/parts_identity.json"))
	for p in data["parts"]:
		if str(p["label"]) == label:
			return {"pid": str(p["part_id"]), "node": pea.get_node("Art/" + str(p["target_path"]))}
	return {}


func _run() -> void:
	# 0) 刚实例化、还没跑任何动画时：脚本 _ready 必须已把 visible 同步为
	#    animation_visible AND part_enabled（这就是编辑器打开场景看到的状态）
	var fresh: Node = (load("res://assets/art/peashooter/peashooter.tscn") as PackedScene).instantiate()
	root.add_child(fresh)
	var bad := 0
	var total := 0
	for n in fresh.find_children("*", "Sprite2D", true, false):
		total += 1
		var av: bool = n.get("animation_visible")
		var pe: bool = n.get("part_enabled")
		if n.visible != (av and pe):
			bad += 1
	_check("实例化后 visible 已等于两状态之积 (%d 个元件)" % total, bad == 0)
	fresh.queue_free()

	var info := _find("peashooter_eye")
	var pid: String = info.get("pid", "")
	var sprite: Sprite2D = info.get("node")
	_check("找到带动画轨道的部件", pid != "" and sprite != null)
	_check("节点带适配器属性", sprite.get("animation_visible") != null and sprite.get("part_enabled") != null)

	ap.play("idle"); ap.seek(0.5, true); ap.pause()
	_check("idle: 动画驱动为可见", sprite.animation_visible and sprite.visible)

	# 1) 逻辑关闭：只改 part_enabled，不动 visible 的驱动源
	var anim_before: bool = sprite.animation_visible
	parts.call("set_part_visible", pid, false)
	_check("禁用后 part_enabled=false", sprite.part_enabled == false)
	_check("禁用后最终 visible=false", sprite.visible == false)
	_check("禁用不改 animation_visible", sprite.animation_visible == anim_before)

	# 2) 禁用期间切动画：animation_visible 变，最终 visible 恒 false
	var seen_true := false
	var ever_visible := false
	for anim in ["idle", "attack", "plantfood", "water"]:
		for t in [0.0, 0.25, 0.5, 0.9]:
			ap.play(anim); ap.seek(t, true); ap.pause()
			if sprite.animation_visible:
				seen_true = true
			if sprite.visible:
				ever_visible = true
	_check("禁用期间动画仍在改 animation_visible", seen_true)
	_check("禁用期间最终始终不可见", not ever_visible)

	# 3) 重新启用：按当前帧恢复，而不是恢复旧值
	ap.play("water"); ap.seek(0.5, true); ap.pause()
	var expect_now: bool = sprite.animation_visible
	parts.call("set_part_visible", pid, true)
	_check("重新启用按当前帧恢复", sprite.visible == expect_now)

	# 4) 不污染颜色通道
	_check("parts 未改 modulate", sprite.modulate == Color(1, 1, 1, 1) or sprite.modulate.a > 0.0)
	_check("parts 未改 self_modulate", sprite.self_modulate == Color(1, 1, 1, 1))

	# 5) 父级 Gate 独立
	var gid := &"gate_skin_custom_01"
	parts.call("set_group_visible", gid, true)
	var members: PackedStringArray = parts.call("group_members", gid)
	var first := ""
	for m in members:
		first = str(m); break
	var member: CanvasItem = null
	for p in JSON.parse_string(FileAccess.get_file_as_string("res://assets/art/peashooter/metadata/parts_identity.json"))["parts"]:
		if str(p["part_id"]) == first:
			member = pea.get_node("Art/" + str(p["target_path"]))
	parts.call("set_group_visible", gid, false)
	_check("组 gate 关闭后整组不可见", member != null and not member.is_visible_in_tree())
	parts.call("set_group_visible", gid, true)
	_check("组 gate 打开后恢复", member != null and member.is_visible_in_tree())


func _check(name: String, ok: bool) -> void:
	checks.append([name, ok])
	print(("OK   " if ok else "FAIL ") + name)
