extends Node

## GPU 预览虚影半透明回归（手持 + 格子吸附）。
##
## 背景：预览原来只设 `Node2D.modulate.a`，但切到 GPU 逐帧动画后这些单位由
## MultiMesh 画，shader 之前直接覆盖 COLOR —— 节点 alpha 完全丢失，虚影不透明。
## 现在 alpha 走 MultiMesh instance color；shader 只取 incoming COLOR.a，
## RGB 仍按原来的 texture × v_tint 算（乘整个 COLOR 会把普通单位压黑）。
##
## **为什么断言 UnitRef 而不是读 MultiMesh 缓冲**：headless 的 dummy 渲染器下
## `get_instance_color()` / `get_instance_custom_data()` 读回来全是默认值（与
## `gpu_pose_iv_test` 里 custom / transform 的实测一致），所以断言真正写进实例的
## 那份记录（use_colors / alpha），外加源 shader 的 alpha 取样语句。
##
## 运行：res://tests/gpu_preview_alpha_test.tscn

const PLANT_ID := &"sunflower"
## 手头植物不透明；格子吸附预览半透明。
const HAND_ALPHA := 1.0
const SNAP_ALPHA := 0.35

var _ok := 0
var _bad := 0


func _check(cond: bool, label: String) -> void:
	if cond:
		_ok += 1
		print("  PASS  %s" % label)
	else:
		_bad += 1
		print("  FAIL  %s" % label)


func _ready() -> void:
	print("== GPU 预览虚影 alpha（手持 / 吸附）==")
	var battle: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(battle)
	await get_tree().process_frame
	var ctx: BattleContext = battle.ctx
	battle.start_battle([PLANT_ID] as Array[StringName])
	await get_tree().process_frame
	battle.set_process(false)
	ctx.set_physics_process(false)

	# 清掉用户测试场里铺满的预置植物，确保有合法空格可吸附。
	for e in ctx.registry.all().duplicate():
		if e is PlantBase and is_instance_valid(e):
			ctx._destroy(e)
	ctx.board.clear()
	await get_tree().process_frame

	var pv: PlantPreview = battle.plant_preview
	_check(pv != null, "战斗有 PlantPreview")
	if pv == null:
		_finish()
		return
	battle.select_seed(PLANT_ID)
	await get_tree().process_frame
	var hand: PlantBase = pv.preview_node
	var snap: PlantBase = pv.snap_node
	_check(hand != null and snap != null and pv.current_id == PLANT_ID,
		"手持与吸附虚影都实例化成功")

	# ---- 1. 两条路径都拿到 alpha（节点 modulate 只管 CPU 兜底）----
	var hv: VisualComponent = null
	var sv: VisualComponent = null
	if hand != null:
		hv = hand.get_component(&"visual") as VisualComponent
	if snap != null:
		sv = snap.get_component(&"visual") as VisualComponent
	_check(hv != null and sv != null, "两个虚影都有 VisualComponent")
	if hv == null or sv == null:
		_finish()
		return
	_check(is_equal_approx(hand.modulate.a, HAND_ALPHA) \
		and is_equal_approx(snap.modulate.a, SNAP_ALPHA),
		"节点 modulate 仍保留原值（CPU 兜底路径）")
	_check(is_equal_approx(hv.preview_alpha, HAND_ALPHA) \
		and is_equal_approx(sv.preview_alpha, SNAP_ALPHA),
		"GPU 组件拿到两条不同的 alpha（%.2f / %.2f）" % [hv.preview_alpha, sv.preview_alpha])

	# ---- 2. GPU 实例真的启用了 instance color，且写进了各自 alpha ----
	# 吸附虚影初始是摘槽状态（不在合法空格），先把它挂上。
	pv.follow(Vector2.ZERO, Vector2i(2, 2), true)
	await get_tree().process_frame
	var hu := hv.gpu_ref as GpuUnitAnim.UnitRef
	var su := sv.gpu_ref as GpuUnitAnim.UnitRef
	_check(hu != null and hu.mm != null and su != null and su.mm != null,
		"两个虚影都挂进 GPU 槽位")
	if hu == null or su == null:
		_finish()
		return
	_check(hu.use_colors and su.use_colors, "预览槽位开启 MultiMesh instance color")
	_check(is_equal_approx(hu.alpha, HAND_ALPHA) and is_equal_approx(su.alpha, SNAP_ALPHA),
		"写进实例的 alpha = 1.0 / 0.35（实际 %.2f / %.2f）" % [hu.alpha, su.alpha])

	# ---- 3. 正常单位不付这份开销 ----
	var plant: PlantBase = ctx.spawn_plant(PLANT_ID, Vector2i(3, 3), false)
	var pu: GpuUnitAnim.UnitRef = null
	if plant != null:
		pu = (plant.visual as VisualComponent).gpu_ref as GpuUnitAnim.UnitRef
	_check(pu != null and not pu.use_colors,
		"普通植物槽位不开 instance color（热路径不变）")

	# ---- 4. 吸附虚影摘槽 / 重挂后 alpha 不丢 ----
	pv.follow(Vector2.ZERO, Vector2i(-1, -1), false)
	_check(not snap.visible and sv.gpu_ref == null, "离开合法格：吸附虚影摘掉 GPU 实例")
	pv.follow(Vector2.ZERO, Vector2i(2, 2), true)
	await get_tree().process_frame
	var su2 := sv.gpu_ref as GpuUnitAnim.UnitRef
	_check(snap.visible and su2 != null and su2.use_colors \
		and is_equal_approx(su2.alpha, SNAP_ALPHA),
		"回到合法格：重新挂槽后 alpha 仍是 0.35")

	# ---- 5. shader 只取 incoming COLOR.a，不能用它的 RGB 压暗普通单位 ----
	var shader_src := FileAccess.get_file_as_string("res://assets/shaders/gpu_unit_anim.gdshader")
	_check(shader_src.contains("float incoming_alpha = COLOR.a") \
		and shader_src.contains("COLOR.a *= incoming_alpha") \
		and not shader_src.contains("texture(TEXTURE, UV) * v_tint * COLOR"),
		"shader 只取 instance color 的 alpha，RGB 仍走原色")

	# ---- 6. 手持虚影靠近来源卡片：0.1 倍起步，离开快速恢复 1.0 倍 ----
	_check(is_equal_approx(PlantPreview.card_proximity_alpha(0.0), 0.1),
		"基本重叠卡片：alpha 倍率 = 0.1")
	_check(is_equal_approx(PlantPreview.card_proximity_alpha(99.0), 1.0),
		"远离卡片：alpha 倍率 = 1.0（常态）")
	_check(PlantPreview.card_proximity_alpha(0.3) > 0.1 \
		and PlantPreview.card_proximity_alpha(0.3) < 0.9,
		"0.3 卡高时倍率已大幅恢复（%.3f）" % PlantPreview.card_proximity_alpha(0.3))
	_check(PlantPreview.card_proximity_alpha(0.6) > PlantPreview.card_proximity_alpha(0.3) \
		and PlantPreview.card_proximity_alpha(1.2) > PlantPreview.card_proximity_alpha(0.6),
		"倍率随距离单调上升（快衰减）")
	# battle.gd 没有 class_name，用动态调用拿卡片世界矩形。
	var real_rect: Rect2 = battle.call("seed_card_world_rect", PLANT_ID) as Rect2
	_check(real_rect.size.x > 0.0 and real_rect.size.y > 0.0,
		"卡槽卡片能换算成世界矩形（%.0f×%.0f）" % [real_rect.size.x, real_rect.size.y])
	var card_rect := Rect2(Vector2(100.0, 100.0), Vector2(200.0, 150.0))
	pv.follow(Vector2(150.0, 150.0), Vector2i(2, 2), true, card_rect)
	var near_alpha := HAND_ALPHA * 0.1
	_check(is_equal_approx(hv.preview_alpha, near_alpha) \
		and is_equal_approx(hand.modulate.a, near_alpha) \
		and is_equal_approx(hu.alpha, near_alpha),
		"卡片内：节点 / 组件 / GPU 实例 alpha 都是 %.3f" % near_alpha)
	_check(is_equal_approx(sv.preview_alpha, SNAP_ALPHA) \
		and is_equal_approx(snap.modulate.a, SNAP_ALPHA),
		"吸附虚影不受靠近卡片影响（仍是 0.35）")
	pv.follow(Vector2(1000.0, 1000.0), Vector2i(2, 2), true, card_rect)
	_check(is_equal_approx(hv.preview_alpha, HAND_ALPHA) \
		and is_equal_approx(hand.modulate.a, HAND_ALPHA) \
		and is_equal_approx(hu.alpha, HAND_ALPHA),
		"离开卡片：手持 alpha 恢复 1.0（GPU 实例同步）")
	_finish()


func _finish() -> void:
	print("=== %d/%d ===" % [_ok, _ok + _bad])
	get_tree().quit(0 if _bad == 0 else 1)
