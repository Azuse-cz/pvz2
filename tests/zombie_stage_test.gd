extends Node

## 僵尸身体阶段 / 防具阶段回归（headless，场景模式）：
##   godot --headless --path <项目> res://tests/zombie_stage_test.tscn
##
## 覆盖：
##   1. 初始：外臂容器可见、断臂骨头容器不可见
##   2. 血量跌破 0.66 → 隐藏 part_arm_outer、显示 part_arm_outer_break（骨头露出来）
##   3. 等待若干帧（动画一直在跑）后仍然生效 —— 这是旧版本失败的地方：
##      直接改精灵 visible 会被动画的 :visible 轨道每帧写回来，隐藏**容器**才不会被覆盖
##   4. 血量跌破 0.1 → 隐藏 part_head（掉头）
##   5. 掉落物：用**整套**掉落图（hand.png / head.png），不是从角色身上摘的碎片；且只在本行
##   6. 最后一击越疼，崩得越远（冲量随伤害单调递增）
##   7. 防具：路障三档 gate 容器按护甲血量切换、打碎出栈
##   8. 小推车：本行顶层，压过植物/僵尸，且连可见部件都不越到下一行

var _battle: Node = null
var _ctx: BattleContext = null
var _fail: Array[String] = []
var _pass: Array[String] = []

## 动画跑多少帧之后再复查（约 0.2 秒 @60fps）
const SETTLE_FRAMES := 12


func _ready() -> void:
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	_ctx = _battle.ctx
	# 时钟默认停在选卡阶段（暂停），掉落物的飞行要跑起来才有意义
	var picks: Array[StringName] = [&"peashooter", &"sunflower", &"sunflower_twin"]
	_battle.start_battle(picks)
	await get_tree().process_frame
	await _run()
	_finish()


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass.append(label)
	else:
		_fail.append(label)


## 在实体美术树里按名字找节点（容器和精灵都能找）。
func _find(root: Node, target: StringName) -> Node2D:
	for c in root.get_children():
		if c is Node2D and c.name == target:
			return c as Node2D
		var found := _find(c, target)
		if found != null:
			return found
	return null


## 美术子树（`Point/anim`）。按名字递归找，别写死 "anim"：
## 新结构把美术变换收进了 `Point` 层（缩放/对齐都在那儿，根节点留在原点）。
func _art(z: Node) -> Node:
	var found := _find(z, &"anim")
	return found if found != null else z


## 角色美术里**可见部件**的 z 范围（有效 z：从实体根开始逐级累加，和渲染器一致）。
## 判断"两只僵尸的部件会不会交错"就靠它：前面那只的 min 必须大于后面那只的 max。
func _part_z_range(root: Node) -> Vector2i:
	var lo: int = 1 << 30
	var hi: int = -(1 << 30)
	var stack: Array = [[root, 0]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var n: Node = item[0]
		var acc: int = item[1]
		if n is CanvasItem:
			var ci := n as CanvasItem
			acc = acc + ci.z_index if ci.z_as_relative else ci.z_index
			if n is Sprite2D and ci.is_visible_in_tree() and (n as Sprite2D).texture != null:
				lo = mini(lo, acc)
				hi = maxi(hi, acc)
		for c in n.get_children():
			stack.append([c, acc])
	if lo > hi:
		return Vector2i.ZERO
	return Vector2i(lo, hi)


## 场上最后生成的那片掉落物（没有就 null）。
func _newest_drop() -> DropPiece:
	var found: DropPiece = null
	for c in _ctx.entity_root.get_children():
		if c is DropPiece:
			found = c as DropPiece
	return found


## 只卡纵向：横向是放开到草坪外的（碎片可以落到人行道上）。
func _in_row(p: DropPiece) -> bool:
	var b := p.band
	if b.size.y <= 0.0:
		return false
	var y := p.global_position.y
	return y >= b.position.y - 0.5 and y <= b.position.y + b.size.y + 0.5


func _run() -> void:
	# 0. 出生点来自场景（ZombieSpawnPoint 下的 Marker），不是代码里写死的草坪右侧
	_check(_ctx.has_zombie_spawn_points(), "场景配了僵尸出生点（ZombieSpawnPoint）")
	if _ctx.has_zombie_spawn_points():
		var probe: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 3)
		_check(probe != null, "不指定 x 时也能出怪")
		if probe != null:
			var want := _ctx.zombie_spawn_point(3)
			_check(probe.global_position.distance_to(want) < 1.0,
				"第 3 行僵尸从出生点进场（(%.0f,%.0f) vs (%.0f,%.0f)）" % [
					probe.global_position.x, probe.global_position.y, want.x, want.y])
			_ctx.request_remove(probe)

	var body: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 0, 300.0)
	_check(body != null, "普通僵尸已生成")
	if body == null:
		return
	await get_tree().process_frame
	await get_tree().process_frame

	var art := _art(body)
	var arm: Node2D = _find(art, &"part_arm_outer")
	var bone_box: Node2D = _find(art, &"part_arm_outer_break")
	var bone: Node2D = _find(art, &"zombie_arm_outer_upper_bone")
	var head: Node2D = _find(art, &"part_head")
	_check(arm != null and bone_box != null and head != null, "容器节点齐全（外臂 / 断臂骨头 / 头）")
	if arm == null or bone_box == null or head == null:
		return

	# 1. 初始状态
	_check(arm.visible, "初始：外臂容器可见")
	_check(not bone_box.visible, "初始：断臂骨头容器隐藏")
	_check(not bone.is_visible_in_tree(), "初始：骨头没露出来")
	_check(head.visible, "初始：头可见")

	# 2. 断臂（跌破 0.66）
	_ctx.deal_damage(body, HitInfo.make(body.health.max_hp * 0.4, GameEnums.DamageKind.NORMAL, null))
	await get_tree().process_frame
	_check(not arm.visible, "断臂：外臂容器已隐藏")
	_check(bone_box.visible, "断臂：骨头容器已显示")
	_check(bone.is_visible_in_tree(), "断臂：骨头画出来了")

	# 3. 动画继续播多帧后复查（核心回归点）
	await _wait_frames(SETTLE_FRAMES)
	_check(not arm.visible, "动画跑 %d 帧后：外臂仍隐藏" % SETTLE_FRAMES)
	_check(bone.is_visible_in_tree(), "动画跑 %d 帧后：骨头仍可见" % SETTLE_FRAMES)

	# 4. 掉头（跌破 0.1）
	_ctx.deal_damage(body, HitInfo.make(body.health.max_hp * 0.52, GameEnums.DamageKind.NORMAL, null))
	await get_tree().process_frame
	_check(not head.visible, "掉头：头部容器已隐藏")
	_check(not _find(art, &"zombie_skull_82x69").is_visible_in_tree(), "掉头：头骨没画出来")
	var head_drop: DropPiece = _newest_drop()
	_check(head_drop != null and head_drop._sprites.size() >= 2,
		"掉头掉落是一整组头部部件（不是光秃秃的头骨）")
	await _wait_frames(SETTLE_FRAMES)
	_check(not head.visible, "动画跑 %d 帧后：头部仍隐藏" % SETTLE_FRAMES)

	await _test_overlap_order()
	await _test_mower_depth()
	await _test_drop(body)
	await _test_drop_power()
	await _test_group_drop_size()
	await _test_armor()
	await _test_off_lawn_speed()

	# 骨架先摆好，具体断言都在上面
	# 掉头后临界流血（crit_bleed_ratio）会自己把 body 流干，可能已被回收。
	if is_instance_valid(body) and not body.is_removed and body.health.hp > 0.0:
		_ctx.deal_damage(body, HitInfo.make(9999.0, GameEnums.DamageKind.NORMAL, null))


## 9. 重叠僵尸的绘制顺序：**绝对 x 分带（空间）+ 同带按到达顺序（时间）**。
##
## 旧实现按行内相对排名给 z，并要求相邻两只错开一整个部件跨度（48）——那是因为
## Sprite 部件树会互相穿插。GPU 单位是一个 MultiMesh 实例，两只同 z 也不可能穿插，
## 所以改成：z 只由自己的 x 分带决定，同带内谁在前由槽的实例顺序（先来在前）决定。
func _test_overlap_order() -> void:
	var step := BattleGrid.Z_ZOMBIE_STEP
	# 故意"先出后面的、再出前面的"：z 只认 x 分带，跟出场顺序无关
	var back: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 5, 300.0)
	var front: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 5, 250.0)   # x 更小 = 走得更前
	_check(back != null and front != null, "两只重叠僵尸都生成了")
	if back == null or front == null:
		return
	await get_tree().process_frame
	var cell := _ctx.grid.cell_at(front.global_position)
	_check(_ctx.grid.cell_at(back.global_position) == cell, "两只落在同一格")
	_check(front.z_index > back.z_index,
		"前面那只 z 更大（%d > %d）" % [front.z_index, back.z_index])
	_check(front.z_index - back.z_index >= step,
		"跨一个带宽至少差 %d（实际 %d）" % [step, front.z_index - back.z_index])

	# 完全重叠（同一 x）→ 同一分带 → z 相同；谁在前由槽内实例顺序（先来在前）决定
	var twin_a: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 4, 120.0)
	var twin_b: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 4, 120.0)
	_check(twin_a != null and twin_b != null and is_equal_approx(
		twin_a.global_position.x, twin_b.global_position.x), "同位置连续出怪")
	if twin_a != null and twin_b != null:
		await get_tree().process_frame
		_check(twin_a.z_index == twin_b.z_index,
			"完全重叠的两只同档（%d / %d）" % [twin_a.z_index, twin_b.z_index])
		var ra := twin_a.visual.gpu_ref as GpuUnitAnim.UnitRef
		var rb := twin_b.visual.gpu_ref as GpuUnitAnim.UnitRef
		_check(ra != null and rb != null and ra.idx > rb.idx,
			"同带内先来的在下标更高处 = 画在前面（%s > %s）" % [
				str(ra.idx) if ra != null else "?", str(rb.idx) if rb != null else "?"])
		await _wait_frames(4)
		_check(twin_a.z_index == twin_b.z_index, "完全重叠时档位稳定（不会每帧翻）")

	# 跨格：z 随 x 连续分带（不再是"按格位一次跳一档"），但仍留在本行分带区间内
	var solo: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 3, 200.0)
	_check(solo != null, "跨格测试僵尸生成了")
	if solo != null:
		await get_tree().process_frame
		var z_before := solo.z_index
		solo.global_position.x -= _ctx.grid.cell_size.x * 1.15
		await get_tree().process_frame
		_check(solo.z_index > z_before,
			"往前走（x 变小）z 单调变大（%d → %d）" % [z_before, solo.z_index])
		_check(solo.z_index >= _ctx.grid.z_zombie(solo.line, 0) \
			and solo.z_index <= _ctx.grid.z_zombie(solo.line, BattleGrid.Z_ZOMBIE_BANDS - 1),
			"跨格后仍在同一行的分带区间内（z=%d）" % solo.z_index)

	# 植物的层要整体压在僵尸之下（同一行僵尸永远盖住植物）
	var plant_z: int = _ctx.grid.z_plant(cell.y)
	_check(plant_z + BattleGrid.Z_PART_SPAN <= back.z_index,
		"本行植物层（%d）整段在僵尸（%d）之下" % [plant_z, back.z_index])


## 10. 小推车层次：本行顶层，压过植物/僵尸，但连部件都不越到下一行。
## 用 _part_z_range 取真实可见部件范围（动画的 :z_index 轨道也在跑），
## 而不是只看根节点的 z —— 部件跨度超出行窗口才是会穿帮的地方。
func _test_mower_depth() -> void:
	var mower: LawnMower = null
	for c in _ctx.entity_root.get_children():
		if c is LawnMower:
			mower = c as LawnMower
			break
	_check(mower != null, "战斗场景生成了小推车（每行一辆）")
	if mower == null:
		return
	# 皮肤挂在预制体预置的 `Mower` 容器下，且只挂一份：
	# battle 调 set_skin 时若与预挂同一个场景，应**接管**而不是再实例化一份（否则叠影）。
	var mower_root: Node2D = mower.get_node_or_null("Mower") as Node2D
	_check(mower_root != null, "小推车有 Mower 视觉容器（皮肤统一挂这里）")
	if mower_root != null:
		_check(mower_root.get_child_count() == 1,
			"Mower 下只挂一份皮肤（实际 %d 份，>1 = set_skin 重复实例化）"
			% mower_root.get_child_count())
	# 选卡/开场字幕期间小推车不可见（本行入场才显形），而 _part_z_range 只统计
	# **可见**部件 —— 这里测的是层次，先显形再量。
	mower.visible = true
	var line: int = mower.grid_pos.y
	var span: Vector2i = _part_z_range(mower)
	var base: int = _ctx.grid.z_row_base(line)
	_check(span.x >= _ctx.grid.z_row_top(line),
		"小推车连最低可见部件都在本行顶层（%d ≥ %d）" % [span.x, _ctx.grid.z_row_top(line)])
	_check(span.x > _ctx.grid.z_plant(line, 1) + BattleGrid.Z_PART_SPAN,
		"小推车压过本行植物层（%d > %d）" % [span.x, _ctx.grid.z_plant(line, 1) + BattleGrid.Z_PART_SPAN])
	# 僵尸最高档现在只到 base+96+29×8（档距 8），远低于 z_row_top
	var zombie_top: int = _ctx.grid.z_zombie(line, BattleGrid.Z_ZOMBIE_BANDS - 1)
	_check(span.x >= zombie_top,
		"小推车压过本行最高档僵尸（%d ≥ %d）" % [span.x, zombie_top])
	_check(span.y < base + BattleGrid.Z_ROW_WINDOW,
		"小推车不越到下一行（最高部件 %d < 下一行基址 %d）" % [span.y, base + BattleGrid.Z_ROW_WINDOW])


## 5. 掉落物：整套图 + 只在本行
func _test_drop(body: ZombieBase) -> void:
	var z: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 1, 300.0)
	if z == null:
		_check(false, "掉落测试僵尸生成失败")
		return
	await get_tree().process_frame
	_ctx.deal_damage(z, HitInfo.make(z.health.max_hp * 0.4, GameEnums.DamageKind.NORMAL, null))
	await get_tree().process_frame
	var p: DropPiece = _newest_drop()
	_check(p != null, "断臂产生了掉落物")
	if p == null:
		return
	_check(p._sprites.size() >= 2, "断臂掉落是一整组手臂部件（不是单片手掌）")
	_check(p.z_index >= _ctx.grid.z_row_top(z.line),
		"掉落物盖在本行最上层（z=%d ≥ %d）" % [p.z_index, _ctx.grid.z_row_top(z.line)])
	_check(p.band.size.y > 0.0, "掉落物带本行纵向范围")
	_check(_in_row(p), "掉落物出生在本行纵向范围内")
	var y0: float = p.global_position.y
	await _wait_frames(6)
	if is_instance_valid(p):
		_check(_in_row(p), "飞了 6 帧后仍在本行纵向范围内（y %.0f → %.0f）" % [
			y0, p.global_position.y])
	else:
		_check(false, "掉落物 6 帧内就被回收了（生命周期异常）")


## 6. 伤害越大崩得越远
func _test_drop_power() -> void:
	# 小伤害跨档：先削到 70%，再用 10 点跨过 0.66
	var small: DropPiece = await _break_arm_on(3, 60.0, 10.0)
	# 大伤害跨档：一击 130 点
	var big: DropPiece = await _break_arm_on(4, 130.0, 0.0)
	_check(small != null and big != null, "两片掉落物都生成了")
	if small == null or big == null:
		return
	_check(big.hit_damage > small.hit_damage,
		"初速按伤害算：大伤害这片的 hit_damage 更高（%.0f > %.0f）" % [big.hit_damage, small.hit_damage])
	_check(absf(big.initial_vx) > absf(small.initial_vx),
		"大伤害横向崩得更远（vx %.0f > %.0f px/s）" % [absf(big.initial_vx), absf(small.initial_vx)])


func _break_arm_on(line: int, first: float, second: float) -> DropPiece:
	var z: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", line, 300.0)
	if z == null:
		return null
	await get_tree().process_frame
	if first > 0.0:
		_ctx.deal_damage(z, HitInfo.make(first, GameEnums.DamageKind.NORMAL, null))
	if second > 0.0:
		_ctx.deal_damage(z, HitInfo.make(second, GameEnums.DamageKind.NORMAL, null))
	await get_tree().process_frame
	return _newest_drop()


## 6.5 整组掉落（头 / 手臂）**必须还原到身上那片的大小**。
##
## 掉落源是 `ParticleDrops/<head|arm>`（转换器烘好的专用掉落件），它没有跟着本体的
## 归一化缩放（部件精灵 0.78125），直接掉会比本体大 1.28 倍 —— 就是玩家反馈的
## "普通 / 读报 / 巨人的部件特别大"。`DamageStageComponent` 会按身体同名容器的
## 世界缩放做一次等比还原，这里用真实伤害链路守着这个不变量。
func _test_group_drop_size() -> void:
	# 读报僵尸：断臂（0.5）与掉头（0.0）两档都是整组掉落
	var paper: ZombieBase = _ctx.spawn_zombie(&"zombie_newspaper", 0, 300.0)
	if paper == null:
		_check(false, "组掉落样本（读报僵尸）生成失败")
		return
	await get_tree().process_frame
	await get_tree().process_frame
	var paper_art := _art(paper)
	for i in 2:
		var st: BodyStage = paper.data.body_stages[i]
		var r: Dictionary = await _hit_to_stage(paper, i + 1, paper_art, st.drop_group)
		var piece: DropPiece = r["piece"] as DropPiece
		_check(piece != null, "读报僵尸档 %d 产生了组掉落" % i)
		if piece != null:
			var ratio: float = r["ratio"]
			_check(absf(ratio - 1.0) <= 0.02,
				"读报僵尸档 %d 的 %s 掉落物还原到本体大小（×%.3f）" % [i, st.drop_group, ratio])
	if is_instance_valid(paper):
		_ctx.request_remove(paper)
	await get_tree().process_frame

	# 巨人：只有掉头一档（阈值 0.0 = 致死那一下）
	var giant: ZombieBase = _ctx.spawn_zombie(&"zombie_gargantuar", 5, 300.0)
	if giant == null:
		_check(false, "组掉落样本（巨人）生成失败")
		return
	await get_tree().process_frame
	await get_tree().process_frame
	var g: Dictionary = await _hit_to_stage(giant, 1, _art(giant), &"part_head")
	var giant_piece: DropPiece = g["piece"] as DropPiece
	_check(giant_piece != null, "巨人掉头产生了组掉落")
	if giant_piece != null:
		var ratio: float = g["ratio"]
		_check(absf(ratio - 1.0) <= 0.02, "巨人的头掉落物还原到本体大小（×%.3f）" % ratio)
	if is_instance_valid(giant):
		_ctx.request_remove(giant)
	await get_tree().process_frame


## 一小步一小步打到第 want 档（每帧最多一下：报纸碎掉后还有无敌帧，
## 同帧连打会被吃掉、直接打不出下一档）。
## 返回 {piece, ratio}：**进档那一帧**同时量本体容器与掉落物 ——
## 掉落物还没跑 _process（没转没飞），尸体也还没开始播 die（本体还没变形），两个尺寸可比。
func _hit_to_stage(z: ZombieBase, want: int, art: Node, group: StringName) -> Dictionary:
	var out: Dictionary = {"piece": null, "ratio": 0.0}
	for i in 400:
		if not is_instance_valid(z) or z.is_removed:
			return out
		if z.damage_stage.stage >= want:
			break
		_ctx.deal_damage(z, HitInfo.make(z.health.max_hp * 0.05, GameEnums.DamageKind.NORMAL, null))
		if z.damage_stage.stage >= want:
			var piece: DropPiece = _newest_drop()
			out["piece"] = piece
			out["ratio"] = _group_ratio(piece, art, group)
			return out
		await get_tree().process_frame
	return out


## 掉落物 / 本体同一容器的**世界缩放比**（1.00 = 还原正确）。
##
## 掉落源改成 ParticleDrops 后，宽度包围盒会随"粒子动画的姿势"变化（手张开、头骨散开），
## 不再稳定等于本体的包围盒；尺寸有没有被正确还原，看**部件在世界里的缩放**最直接。
func _group_ratio(piece: DropPiece, art: Node, group: StringName) -> float:
	if piece == null:
		return 0.0
	var container: Node2D = _find_part(art, group)
	if container == null:
		return 0.0
	var drop_scale: float = DropPiece.group_world_scale(piece)
	var body_scale: float = DropPiece.group_world_scale(container)
	if body_scale <= 0.0:
		return 0.0
	return drop_scale / body_scale


## 找身上那个部件容器。**跳过 `ParticleDrops`**：掉落走的是它，但"本体尺寸参照"
## 必须取身上那份（同名节点在副本里也有），跟生产代码 `DamageStageComponent._find_named`
## 保持同一口径。
func _find_part(root: Node, target: StringName) -> Node2D:
	for c in root.get_children():
		if c is Node2D and c.name == &"ParticleDrops":
			continue
		if c is Node2D and c.name == target:
			return c as Node2D
		var found := _find_part(c, target)
		if found != null:
			return found
	return null


## 7. 防具三档（路障 370 血）
func _test_armor() -> void:
	var cone: ZombieBase = _ctx.spawn_zombie(&"zombie_cone", 2, 300.0)
	_check(cone != null and cone.armor != null and cone.armor.layers.size() == 1, "路障僵尸带一层护甲")
	if cone == null or cone.armor == null:
		return
	await get_tree().process_frame
	await get_tree().process_frame
	var cart := _art(cone)
	var g_norm: Node2D = _find(cart, &"gate_head_armor_cone_norm")
	var g_d1: Node2D = _find(cart, &"gate_head_armor_cone_damage_01")
	var g_d2: Node2D = _find(cart, &"gate_head_armor_cone_damage_02")
	_check(g_norm != null and g_d1 != null and g_d2 != null, "路障三档 gate 容器齐全")
	if g_norm == null or g_d1 == null or g_d2 == null:
		return
	_check(g_norm.visible and not g_d1.visible and not g_d2.visible, "防具完好：只显示 norm 档")

	# 打到 46% → 中档
	_ctx.deal_damage(cone, HitInfo.make(200.0, GameEnums.DamageKind.NORMAL, null))
	await get_tree().process_frame
	_check(not g_norm.visible and g_d1.visible and not g_d2.visible, "护甲 46%：切到 damage_01 档")
	await _wait_frames(SETTLE_FRAMES)
	_check(g_d1.is_visible_in_tree(), "动画跑 %d 帧后：damage_01 仍可见" % SETTLE_FRAMES)

	# 打到 11% → 重档
	_ctx.deal_damage(cone, HitInfo.make(130.0, GameEnums.DamageKind.NORMAL, null))
	await get_tree().process_frame
	_check(not g_d1.visible and g_d2.visible, "护甲 11%：切到 damage_02 档")

	# 打碎 → 三档全隐藏、层次出栈
	_ctx.deal_damage(cone, HitInfo.make(50.0, GameEnums.DamageKind.NORMAL, null))
	_ctx.deal_damage(cone, HitInfo.make(1.0, GameEnums.DamageKind.NORMAL, null))
	await get_tree().process_frame
	_check(not g_norm.visible and not g_d1.visible and not g_d2.visible, "护甲打碎：三档全部隐藏")
	_check(cone.armor.layers.is_empty(), "护甲打碎：护甲层已出栈")


func _wait_frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## 8. 草坪外加速 + 子弹能飞出草坪
func _test_off_lawn_speed() -> void:
	if not _ctx.has_zombie_spawn_points():
		return
	var z: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 4)
	_check(z != null, "场外加速样本已生成")
	if z == null:
		return
	await _wait_physics(3)
	_check(z.global_position.x > _ctx.grid.lawn_right(), "样本出生在草坪外（x=%.0f > %.0f）" % [
		z.global_position.x, _ctx.grid.lawn_right()])
	_check(is_equal_approx(z.visual.speed_boost, 2.0), "草坪外移动倍率 ×2（实际 %.2f）" % z.visual.speed_boost)
	_check(_ctx.field_right() > _ctx.zombie_spawn_point(1).x,
		"子弹右界超过出生点（%.0f > %.0f）" % [_ctx.field_right(), _ctx.zombie_spawn_point(1).x])

	z.global_position = Vector2(_ctx.grid.lawn_right() - 200.0, z.global_position.y)
	await _wait_physics(3)
	# 减速下死亡：die 动画被拉长约 5 倍，旧的固定延迟（die 1.83 + fade 0.35 ≈ 2.18s）
	# 会提前把实体回收。现在改成 tween 播完事件驱动，2.5s 后应仍在场。
	var boost_before_death: float = z.visual.speed_boost
	# 对称验证：正常速率下 die 播完必须真的自动回收（确认 tween 回调接上了）
	var normal_z: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 5)
	_ctx.deal_damage(normal_z, HitInfo.make(9999.0, GameEnums.DamageKind.NORMAL, null))
	await _wait_physics(160)
	var normal_removed: bool = not is_instance_valid(normal_z) or normal_z.is_removed
	# 减速 0.2× 后 tween 约需 10.9s；旧固定延迟 2.18s 会提前回收
	z.apply_slow(0.2, 0.0)
	_ctx.deal_damage(z, HitInfo.make(9999.0, GameEnums.DamageKind.NORMAL, null))
	await _wait_physics(150)
	var still_dying: bool = is_instance_valid(z) and not z.is_removed
	_check(is_equal_approx(boost_before_death, 1.0) and still_dying and normal_removed,
		"走上草坪恢复原速（%.2f）；die 播完事件驱动：常速会回收、减速不提前回收" % boost_before_death)
	_ctx.request_remove(z)


func _wait_physics(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _finish() -> void:
	print("=== 僵尸阶段测试 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	print("[DETAIL] 掉落样本：", _drop_report())
	get_tree().quit(0 if _fail.is_empty() else 1)


func _drop_report() -> String:
	var parts: Array[String] = []
	for c in _ctx.entity_root.get_children():
		if c is DropPiece:
			var p := c as DropPiece
			parts.append("dmg=%.0f v0=%.0f pos=(%.0f,%.0f) row=(%.0f..%.0f)" % [
				p.hit_damage, p.initial_speed, p.global_position.x, p.global_position.y,
				p.band.position.y, p.band.position.y + p.band.size.y])
	return " | ".join(parts) if not parts.is_empty() else "（已回收）"
