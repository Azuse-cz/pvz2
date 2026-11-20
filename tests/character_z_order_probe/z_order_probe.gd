extends Node2D

## C27 第五阶段：最小验证场景（正式项目）。
##
## 运行：
##   D:\godot\本体\Godot_v4.7-stable_win64_console.exe --path "D:\godot\工程\pvz2同人" \
##       res://tests/character_z_order_probe/z_order_probe.tscn
##
## 验证 C27 五的 A/B/C/D 四组，全部基于正式架构（ctx.spawn_* / refresh_zombie_depth），
## 不改任何正式代码；染色只是观测手段（self_modulate，动画只写 modulate，互不干扰）。

const ART_PREFABS: Array[String] = [
	"res://scenes/character/plant/peashooter.tscn",
	"res://scenes/character/plant/sunflower_twin.tscn",
	"res://scenes/character/plant/cabbagepult.tscn",
	"res://scenes/character/zombie/zombie_tutorial.tscn",
]
const ANIMS: Array[StringName] = [&"walk", &"eat", &"idle", &"die", &"particles"]

const YELLOW := Color(1.0, 0.9, 0.1)
const RED := Color(1.0, 0.15, 0.15)
const BLUE := Color(0.15, 0.35, 1.0)
const GREEN := Color(0.1, 1.0, 0.1)
const HIGH_Z_PARTS: Array[StringName] = [
	&"zombie_arm_outer_upper", &"zombie_arm_outer_lower", &"zombie_hand_outer_01",
	&"zombie_hand_outer_02", &"zombie_hand_outer_03",
]

var ctx: BattleContext = null


func _ready() -> void:
	_arm_watchdog()
	print("==== C27 探针：结构采样 ====")
	await _audit_art_z_ranges()
	print("==== C27 探针：战斗验证 ====")
	await _battle_checks()
	print("[DONE] 探针结束")
	get_tree().quit(0)


func _arm_watchdog() -> void:
	await get_tree().create_timer(70.0).timeout
	push_warning("[WATCHDOG] 超时强制退出")
	get_tree().quit(2)


# ------------------------------------------------------------------
# 一、四个角色场景 × 五段动画：可见有效 Z 采样
# ------------------------------------------------------------------

func _audit_art_z_ranges() -> void:
	for path in ART_PREFABS:
		var inst: Node = (load(path) as PackedScene).instantiate()
		inst.set_meta("is_preview", true)   # 裸实例没有 data，避免组件误报
		add_child(inst)
		var ap := inst.get_node_or_null("AnimationPlayer") as AnimationPlayer
		if ap == null:
			print("[采样] %s 没有 AnimationPlayer" % path.get_file())
			inst.queue_free()
			continue
		var glo: int = 1 << 30
		var ghi: int = -(1 << 30)
		for anim_name in ANIMS:
			if not ap.has_animation(anim_name):
				continue
			ap.play(anim_name)
			ap.pause()
			var t := 0.0
			var length: float = ap.get_animation(anim_name).length
			while t <= length + 0.001:
				ap.seek(t, true)
				await get_tree().process_frame
				var r := _visible_z_range(inst)
				if int(r["count"]) > 0:
					glo = mini(glo, int(r["lo"]))
					ghi = maxi(ghi, int(r["hi"]))
				t += 0.08
			ap.stop()
		print("[采样] %-26s 可见有效 Z %d..%d（跨度 %d，预算 %d 覆盖=%s）" % [
			path.get_file(), glo, ghi, ghi - glo, BattleGrid.Z_PART_SPAN,
			(ghi - glo) < BattleGrid.Z_PART_SPAN])
		inst.queue_free()
		await get_tree().process_frame


# ------------------------------------------------------------------
# 二、战斗验证（A 两僵尸 / B 植物与僵尸 / C 动画切换 / D 固定层）
# ------------------------------------------------------------------

func _battle_checks() -> void:
	var battle: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(battle)
	battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	ctx = battle.ctx
	var picks: Array[StringName] = [&"peashooter", &"sunflower", &"sunflower_twin"]
	battle.start_battle(picks)
	await get_tree().process_frame

	# —— 布阵：行 2 = 豌豆 + 两只僵尸（一前以后）；行 3 = 双子（宽植物/双带）；行 4 = 卷心菜 + 一只僵尸
	var pea: PlantBase = ctx.spawn_plant(&"peashooter", Vector2i(2, 2), false)
	var twin: PlantBase = ctx.spawn_plant(&"sunflower_twin", Vector2i(4, 3), false)
	var cab: PlantBase = ctx.spawn_plant(&"cabbagepult", Vector2i(2, 4), false)
	# 直接摆到啃食位附近：保证「僵尸压在植物上」的画面稳定出现
	var z_front: ZombieBase = ctx.spawn_zombie(&"zombie_basic", 2, -640.0)
	var z_back: ZombieBase = ctx.spawn_zombie(&"zombie_basic", 2, -560.0)
	var z_row4: ZombieBase = ctx.spawn_zombie(&"zombie_cone", 4, -430.0)
	if pea == null or twin == null or cab == null or z_back == null or z_front == null or z_row4 == null:
		print("[FAIL] 布阵失败")
		get_tree().quit(1)
		return
	for i in 60:   # 用物理帧等逻辑时钟（process 帧率不等于 60 逻辑帧）
		await get_tree().physics_frame
	for z: ZombieBase in [z_back, z_front, z_row4]:
		if is_instance_valid(z) and z.move != null:
			z.move.stop()

	print("[B] 植物 z（理论 z_plant）vs 实际：豌豆 %d/%d 双子 %d/%d 卷心菜 %d/%d" % [
		ctx.grid.z_plant(2, 2), pea.z_index,
		ctx.grid.z_plant(3, 4), twin.z_index,
		ctx.grid.z_plant(4, 2), cab.z_index])
	var front: ZombieBase = z_back if z_back.global_position.x < z_front.global_position.x else z_front
	var back: ZombieBase = z_front if front == z_back else z_back
	print("[A] 僵尸实际 z：靠前(x=%.0f)=%d > 靠后(x=%.0f)=%d → %s" % [
		front.global_position.x, front.z_index,
		back.global_position.x, back.z_index, str(front.z_index > back.z_index)])
	print("[B] 相邻列双带：z_plant(y,3)-z_plant(y,2)=%d（应为 %d）" % [
		ctx.grid.z_plant(2, 3) - ctx.grid.z_plant(2, 2), BattleGrid.Z_RANK_STEP])
	print("[B] 异行：行 2 植物 %d < 行 3 植物 %d < 行 4 僵尸 %d（下行盖上行 = %s）" % [
		pea.z_index, twin.z_index, z_row4.z_index,
		pea.z_index < twin.z_index and twin.z_index < z_row4.z_index])

	# 区间分离：同行内相邻角色的「根 z + 部件跨度」不得越过下一段
	# （front / back 已在上面按实际 x 算好）
	var span: int = BattleGrid.Z_PART_SPAN - 1
	var ok_pair: bool = back.z_index + span < front.z_index
	var ok_plant: bool = pea.z_index + span < back.z_index
	print("[A] 相邻两段间隔 ≥ 部件跨度：%s（僵尸间 %s / 植物→僵尸 %s）" % [
		str(ok_pair and ok_plant), str(ok_pair), str(ok_plant)])

	# —— 染色 + 截图（同行植物 vs 两只僵尸）——
	_tint(pea, YELLOW, false)
	_tint(twin, YELLOW, false)
	_tint(cab, YELLOW, false)
	_tint(z_back, BLUE, false)
	_tint(z_front, RED, true)
	for i in 3:
		await get_tree().process_frame
	_center_camera([pea, z_front])
	var img := await _shot("B_plant_vs_zombies")
	print("[渲染] 行2 豌豆(黄)+双僵尸(红/蓝)：黄 %d 蓝 %d 红 %d 绿 %d" % [
		int(img["yellow"]), int(img["blue"]), int(img["red"]), int(img["green"])])

	# —— C：动画切换不丢整体偏移（含会写局部 z 的 die / particles）——
	var z_before: int = z_front.z_index
	var ap := z_front.get_node("AnimationPlayer") as AnimationPlayer
	var lost := false
	for anim_name in ANIMS:
		ap.play(anim_name)
		for i in 4:
			await get_tree().process_frame
		if z_front.z_index != z_before:
			lost = true
			print("  ✗ 切到 %s 后根 z 从 %d 变成 %d" % [anim_name, z_before, z_front.z_index])
	print("[C] 僵尸切 %s 段动画后根整体 Z 保持 %d：%s" % [
		", ".join(PackedStringArray(ANIMS)), z_before, str(not lost)])
	var plant_ap := twin.get_node("AnimationPlayer") as AnimationPlayer
	var pz_before: int = twin.z_index
	plant_ap.play(&"special")
	for i in 6:
		await get_tree().process_frame
	print("[C] 双子播 special 后根 z 保持 %d：%s" % [pz_before, str(twin.z_index == pz_before)])

	# —— D：投射物 / 掉落物的固定层 ——
	# 子弹有飞行寿命，轮询等它出现在场上
	var proj_z := -1
	for i in 120:
		for e in ctx.registry.of_kind(GameEnums.KIND_PROJECTILE):
			proj_z = (e as Node2D).z_index
			break
		if proj_z >= 0:
			break
		await get_tree().physics_frame
	ctx.deal_damage(z_back, HitInfo.make(z_back.health.max_hp * 0.45,
		GameEnums.DamageKind.NORMAL, null))
	await get_tree().process_frame
	var drop: DropPiece = null
	for c in ctx.entity_root.get_children():
		if c is DropPiece:
			drop = c as DropPiece
	print("[D] 投射物 z=%d（固定 %d，> 全角色上限 %d = %s）；掉落碎片 z=%s（≥ 本行顶 %d = %s）" % [
		proj_z, BattleGrid.Z_PROJECTILE_FIXED,
		ctx.grid.z_row_top(2) - 1, proj_z > ctx.grid.z_row_top(2) - 1,
		str(drop.z_index) if drop != null else "无（这一击没掉件）",
		ctx.grid.z_row_top(z_back.line),
		str(drop != null and drop.z_index >= ctx.grid.z_row_top(z_back.line))])

	# 交叉移动：让两只僵尸互换 x，观察前后关系翻转
	var x0: float = z_front.global_position.x
	var x1: float = z_back.global_position.x
	z_front.global_position.x = x1
	z_back.global_position.x = x0
	for i in 3:
		await get_tree().physics_frame   # 等 refresh_zombie_depth 按新 x 重排
	var front2: ZombieBase = z_back if z_back.global_position.x < z_front.global_position.x else z_front
	var back2: ZombieBase = z_front if front2 == z_back else z_back
	print("[A] 互换 x 后排名跟随位置（靠前 %d > 靠后 %d = %s）" % [
		front2.z_index, back2.z_index, str(front2.z_index > back2.z_index)])
	await _shot("A_cross_after_swap")


# ------------------------------------------------------------------
# 工具
# ------------------------------------------------------------------

func _tint(root: Node, color: Color, mark_high_z: bool) -> void:
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Sprite2D:
			var s := n as Sprite2D
			s.self_modulate = GREEN if (mark_high_z and HIGH_Z_PARTS.has(s.name)) else color
		for c in n.get_children():
			stack.append(c)


func _visible_z_range(root: Node) -> Dictionary:
	var lo: int = 1 << 30
	var hi: int = -(1 << 30)
	var count := 0
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Sprite2D:
			var s := n as Sprite2D
			if s.texture != null and s.is_visible_in_tree():
				var z := _effective_z(s)
				lo = mini(lo, z)
				hi = maxi(hi, z)
				count += 1
		for c in n.get_children():
			stack.append(c)
	return {"lo": lo, "hi": hi, "count": count}


func _effective_z(n: CanvasItem) -> int:
	var chain: Array[CanvasItem] = []
	var cur: Node = n
	while cur is CanvasItem:
		chain.append(cur as CanvasItem)
		cur = cur.get_parent()
	var total := 0
	for i in range(chain.size() - 1, -1, -1):
		var ci := chain[i]
		if not ci.z_as_relative:
			total = ci.z_index
		else:
			total += ci.z_index
	return total


func _center_camera(nodes: Array) -> void:
	var cam := get_viewport().get_camera_2d()
	if cam == null or nodes.is_empty():
		return
	var first := true
	var box := Rect2()
	for item in nodes:
		var n := item as Node2D
		if n == null or not is_instance_valid(n):
			continue
		var stack: Array = [n]
		while not stack.is_empty():
			var m: Node = stack.pop_back()
			if m is Sprite2D:
				var s := m as Sprite2D
				if s.texture != null and s.is_visible_in_tree():
					var r := s.get_rect()
					var xf := s.get_global_transform()
					for c in [r.position, r.end]:
						var p: Vector2 = xf * c
						if first:
							box = Rect2(p, Vector2.ZERO)
							first = false
						else:
							box = box.expand(p)
			for c in m.get_children():
				stack.append(c)
	cam.position = box.get_center()
	cam.zoom = Vector2(1.25, 1.25)


func _shot(label: String) -> Dictionary:
	for i in 3:
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	img.save_png("res://tests/character_z_order_probe/%s.png" % label)
	var yellow := 0
	var red := 0
	var blue := 0
	var green := 0
	for y in range(0, img.get_height(), 3):
		for x in range(0, img.get_width(), 3):
			var c := img.get_pixel(x, y)
			if c.a < 0.5:
				continue
			if c.r > 0.6 and c.g > 0.55 and c.b < 0.45:
				yellow += 1
			elif c.g > c.r * 1.4 and c.g > c.b * 1.4 and c.g > 0.25:
				green += 1
			elif c.b > c.r * 1.4 and c.b > c.g * 1.4 and c.b > 0.25:
				blue += 1
			elif c.r > c.b * 1.4 and c.r > c.g * 1.4 and c.r > 0.25:
				red += 1
	return {"yellow": yellow, "red": red, "blue": blue, "green": green}
