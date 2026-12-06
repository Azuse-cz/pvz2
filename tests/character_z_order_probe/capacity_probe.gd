extends Node2D

## C28 探针：无尽模式 Z 排序容量压力测试。
##
## **历史模型（2026-12-05 起已与运行时代码脱钩）**：它模拟的是"相邻两只必须错开
## 48（部件跨度）"的旧规则；现行规则已改成绝对 x 分带 + 同带共档（GPU 单位是单实例，
## 不需要部件错开，见 `BattleGrid.z_zombie` / `BattleContext.refresh_zombie_depth`）。
## 保留它只为对照旧的档位需求，不要拿它的输出当当前容量依据。
##
## 运行：
##   D:\godot\本体\Godot_v4.7-stable_win64_console.exe --path "D:\godot\工程\pvz2同人" \
##       res://tests/character_z_order_probe/capacity_probe.tscn
##
## 三种档位分配策略对比（先纯计算矩阵，再实渲染验证）：
##   S0 现状     rank = 行内按 x 排名的序号，clamp 0..9
##   S1 贪心复用 与前一只间距 ≥ SAFE_GAP 时复用同一档（不相邻不占档）
##   S2 理想     同 S1 但不限档位（衡量「真实需要多少档」）
##
## 风险判定：同行、|dx| < SAFE_GAP（可能互相遮挡）且 z 相同 → 记一对冲突。

const SAFE_GAP := 220.0   ## 两只僵尸锚点间距小于此值才可能互相遮挡
                          ##（僵尸美术 bbox 宽 166 + 动画摆动余量；巨人类角色需单独评估）
const LAWN_X0 := -909.5
const LAWN_X1 := 566.5
const Z_STEP := 48          ## = BattleGrid.Z_RANK_STEP（C29：41 跨度 + 7 余量）
const Z_BASE_RANK0 := 96    ## 僵尸档位起点（植物双带占 0..95）
const Z_MAX_RANK := 29      ## = BattleGrid.Z_MAX_RANK（C29：30 档）
const PART_SPAN := 41       ## 实测角色最大可见局部跨度（僵尸五段动画）

var battle: Node = null     ## 当前探针挂的 battle 场景（换测试时释放旧的）


func _ready() -> void:
	_arm_watchdog()
	print("==== C28 矩阵：策略对比（纯计算） ====")
	_matrix()
	print("==== C28 实渲染：大量分散（200 只） ====")
	await _test_scattered()
	print("==== C28 实渲染：密集重叠 ====")
	await _test_dense()
	print("==== C28 实渲染：动态交叉 ====")
	await _test_cross()
	print("==== C28 实渲染：混合场景 ====")
	await _test_mixed()
	print("[DONE] 探针结束")
	get_tree().quit(0)


func _arm_watchdog() -> void:
	await get_tree().create_timer(240.0).timeout
	push_warning("[WATCHDOG] 超时强制退出")
	get_tree().quit(2)


# ------------------------------------------------------------------
# 一、策略矩阵（纯计算）
# ------------------------------------------------------------------

func _matrix() -> void:
	print("[矩阵] SAFE_GAP=%.0f  档宽=%d  行内可用档=植物2带+僵尸%d档" % [
		SAFE_GAP, Z_STEP, Z_MAX_RANK + 1])
	for n in [20, 30, 50, 100, 200]:
		for mode in ["spread", "dense", "mixed", "packs"]:
			var xs := _gen_positions(n, mode)
			var r := _evaluate(xs)
			print("  N=%-4d %-7s 需要档位 %2d | 冲突对 S0=%-4d S1=%-3d | S0越界=%s" % [
				n, mode, r["needed"], r["s0_risk"], r["s1_risk"], str(r["s0_overflow"])])


func _gen_positions(n: int, mode: String) -> Array[float]:
	var out: Array[float] = []
	var width := LAWN_X1 - LAWN_X0
	for i in n:
		var x: float
		match mode:
			"spread":
				x = LAWN_X0 + width * (float(i) + 0.5) / float(n)
			"dense":
				x = LAWN_X1 - 220.0 + float(i % 25) * 9.0 + randf() * 6.0
			"packs":
				# 无尽模式的真实分布：啃食群（群内紧贴）+ 群间大空隙
				var group: int = i / 5
				var idx: int = i % 5
				x = LAWN_X0 + 40.0 + float(group) * 400.0 + float(idx) * 40.0
			_:
				x = LAWN_X0 + width * (float(i) + 0.5) / float(n)
				if i % 2 == 0:
					x = LAWN_X1 - 200.0 + randf() * 180.0
		out.append(x)
	return out


## 对一份 x 列表（同一行）评估三种策略。
func _evaluate(xs: Array[float]) -> Dictionary:
	var sorted_xs: Array[float] = []
	sorted_xs.assign(xs)
	sorted_xs.sort()          # 升序 = 从最前到最后
	sorted_xs.reverse()       # 降序 = 从最后（x 大）到最前
	var n := sorted_xs.size()

	# S0：rank = clamp(序号, 0, 9)
	var s0: Array[int] = []
	for i in n:
		s0.append(clampi(i, 0, Z_MAX_RANK))
	# S1：贪心复用 —— 与前一只间距 ≥ SAFE_GAP 时，它和所有更靠后的都不可能
	# 与当前重叠，因此可以从最低档重新开始；链内才逐档递增。
	var s1: Array[int] = []
	var prev_rank := -1
	var prev_x := INF
	for i in n:
		var x: float = sorted_xs[i]
		var r := prev_rank + 1
		if prev_rank >= 0 and (prev_x - x) >= SAFE_GAP:
			r = 0
		s1.append(clampi(r, 0, Z_MAX_RANK))
		prev_rank = r
		prev_x = x
	# S2：理想（不 clamp）
	var needed := 0
	prev_rank = -1
	prev_x = INF
	for i in n:
		var x: float = sorted_xs[i]
		var r := prev_rank + 1
		if prev_rank >= 0 and (prev_x - x) >= SAFE_GAP:
			r = 0
		needed = maxi(needed, r)
		prev_rank = r
		prev_x = x

	return {
		"needed": needed + 1,
		"s0_risk": _risk_pairs(sorted_xs, s0),
		"s1_risk": _risk_pairs(sorted_xs, s1),
		"s0_overflow": (n > Z_MAX_RANK + 1),
	}


## 同行内「可能互相遮挡（|dx| < SAFE_GAP）却同档」的对数。
func _risk_pairs(sorted_xs: Array[float], ranks: Array[int]) -> int:
	var count := 0
	for i in ranks.size():
		for j in range(i + 1, ranks.size()):
			if sorted_xs[i] - sorted_xs[j] >= SAFE_GAP:
				break   # 已按降序排，后面的距离只会更大
			if ranks[i] == ranks[j]:
				count += 1
	return count


# ------------------------------------------------------------------
# 二、实渲染：大量分散
# ------------------------------------------------------------------

func _battle() -> BattleContext:
	if battle != null and is_instance_valid(battle):
		battle.queue_free()
		await get_tree().process_frame
	battle = load("res://scenes/battle.tscn").instantiate()
	add_child(battle)
	battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	var ctx: BattleContext = battle.ctx
	ctx.spawn_plant(&"peashooter", Vector2i(2, 2), false)
	var picks: Array[StringName] = [&"peashooter", &"sunflower", &"sunflower_twin"]
	battle.start_battle(picks)
	await get_tree().process_frame
	return ctx


## 统计场上真实的「同档且可能遮挡」对数与越界 z。
func _field_stats(ctx: BattleContext) -> Dictionary:
	var by_row: Dictionary = {}
	for e in ctx.registry.of_kind(GameEnums.KIND_ZOMBIE):
		var z := e as ZombieBase
		if z == null or not is_instance_valid(z):
			continue
		var arr: Array = by_row.get(z.line, [])
		if arr.is_empty():
			by_row[z.line] = arr
		arr.append(z)
	var risk := 0
	var overflow := 0
	var count := 0
	for key in by_row:
		var arr: Array = by_row[key]
		for i in arr.size():
			var zi: int = (arr[i] as ZombieBase).z_index
			count += 1
			if zi + PART_SPAN > BattleGrid.Z_PROJECTILE_FIXED:
				overflow += 1
			for j in range(i + 1, arr.size()):
				var zj: int = (arr[j] as ZombieBase).z_index
				var dx: float = absf((arr[i] as ZombieBase).global_position.x
					- (arr[j] as ZombieBase).global_position.x)
				if dx < SAFE_GAP and zi == zj:
					risk += 1
	return {"risk": risk, "overflow": overflow, "count": count}


func _test_scattered() -> void:
	var ctx := await _battle()
	var t0 := Time.get_ticks_usec()
	var batch_t0 := t0
	for line in range(1, 6):
		for i in 40:
			var z := ctx.spawn_zombie(&"zombie_basic", line,
				LAWN_X0 + 1476.0 * (float(i) + 0.5) / 40.0)
			if z != null and z.move != null:
				z.move.stop()
			var done: int = (line - 1) * 40 + i + 1
			if done % 50 == 0:
				var now := Time.get_ticks_usec()
				print("  spawn %3d 只：累计 %d ms（本批 50 只 %d ms）" % [
					done, int(now - t0) / 1000, int(now - batch_t0) / 1000])
				batch_t0 = now
	var spawn_ms: int = Time.get_ticks_usec() - t0
	# 逐物理帧计时：区分「首帧一次性成本（着色器/PSO 编译）」与「持续帧开销」
	var frame_ms: Array[int] = []
	for i in 10:
		var f0 := Time.get_ticks_usec()
		await get_tree().physics_frame
		frame_ms.append(int(Time.get_ticks_usec() - f0) / 1000)
	print("[A] 物理帧耗时 ms：%s" % str(frame_ms))
	var st := _field_stats(ctx)
	print("[A] 200 只分散：%s；spawn 耗时 %dms" % [str(st), spawn_ms])
	var cam := get_viewport().get_camera_2d()
	if cam != null:
		cam.zoom = Vector2(0.55, 0.55)
		cam.position = Vector2(-170, 100)
	await _shot("A_scattered_200")
	battle.queue_free()
	await get_tree().process_frame


## 密集：N 只挤在同一段 X 里，记录档位需求与退化表现。
## C29 核心验收 = 30 只连续重叠全部取得独立档位、冲突 0。
func _test_dense() -> void:
	var ctx := await _battle()
	for n in [12, 30]:
		var zs: Array[ZombieBase] = []
		for i in n:
			var z := ctx.spawn_zombie(&"zombie_basic", 2,
				LAWN_X1 - 200.0 + float(i) * 9.0)
			if z != null:
				zs.append(z)
		for i in 10:
			await get_tree().physics_frame
		var st := _field_stats(ctx)
		var zs_sorted: Array[float] = []
		for z in zs:
			zs_sorted.append(z.global_position.x)
		var need: int = _evaluate(zs_sorted)["needed"]
		print("[B] 同行密集 %2d 只：需要档位 %2d（可用 %d）→ 冲突对 %d、越界 %d" % [
			n, need, Z_MAX_RANK + 1, st["risk"], st["overflow"]])
		if n == 30:
			var cam := get_viewport().get_camera_2d()
			if cam != null:
				cam.zoom = Vector2(0.9, 0.9)
				cam.position = Vector2(LAWN_X1 - 200.0, ctx.grid.line_stand_y(2) - 60.0)
			await _shot("B_dense_30")
		for z in zs:
			if is_instance_valid(z):
				ctx.request_remove(z)
		for i in 5:
			await get_tree().physics_frame


## 动态交叉：两只僵尸真实行走交叉换位。
func _test_cross() -> void:
	var ctx := await _battle()
	var a := ctx.spawn_zombie(&"zombie_basic", 3, -400.0)
	var b := ctx.spawn_zombie(&"zombie_basic", 3, -520.0)
	if a == null or b == null:
		print("[C] 生成失败")
		return
	var frames := 0
	var bad_order := 0
	var same_z_frames := 0
	var z_changes := 0
	var prev_a := -99999
	var prev_b := -99999
	for i in 240:
		await get_tree().physics_frame
		if not (is_instance_valid(a) and is_instance_valid(b)):
			break
		frames += 1
		var za: int = a.z_index
		var zb: int = b.z_index
		if za != prev_a or zb != prev_b:
			z_changes += 1
		prev_a = za
		prev_b = zb
		var front_is_a: bool = a.global_position.x < b.global_position.x
		var front_z: int = za if front_is_a else zb
		var back_z: int = zb if front_is_a else za
		if front_z == back_z:
			same_z_frames += 1
		elif front_z < back_z:
			bad_order += 1
	print("[C] 交叉 %d 物理帧：顺序错误 %d 帧、同档 %d 帧、z 变更 %d 次（只在必要时写）" % [
		frames, bad_order, same_z_frames, z_changes])
	await _shot("C_cross")


## 混合：三种僵尸 + 植物 + 子弹 + 掉落，回归 C27 的固定层与分带。
func _test_mixed() -> void:
	var ctx := await _battle()
	ctx.spawn_plant(&"sunflower_twin", Vector2i(4, 3), false)
	ctx.spawn_plant(&"cabbagepult", Vector2i(2, 4), false)
	var zs: Array[ZombieBase] = []
	for cfg in [[&"zombie_basic", 2, -620.0], [&"zombie_cone", 2, -560.0],
			[&"zombie_bucket", 3, -500.0], [&"zombie_basic", 4, -430.0]]:
		var z := ctx.spawn_zombie(cfg[0], cfg[1], cfg[2])
		if z != null:
			zs.append(z)
	for i in 90:
		await get_tree().physics_frame
	if not zs.is_empty():
		ctx.deal_damage(zs[0], HitInfo.make(zs[0].health.max_hp * 0.45,
			GameEnums.DamageKind.NORMAL, null))
	for i in 10:
		await get_tree().physics_frame
	var proj_z := -1
	for i in 240:
		for e in ctx.registry.of_kind(GameEnums.KIND_PROJECTILE):
			proj_z = (e as Node2D).z_index
			break
		if proj_z >= 0:
			break
		await get_tree().physics_frame
	var drop_z := -1
	for c in ctx.entity_root.get_children():
		if c is DropPiece:
			drop_z = (c as DropPiece).z_index
	print("[D] 投射物 %d（≥3900=%s）掉落 %d（≥本行顶=%s）| 行2 僵尸 z=%s | 行3 双子=%d" % [
		proj_z, str(proj_z >= 3900), drop_z,
		str(drop_z >= ctx.grid.z_row_top(2)),
		str(zs[0].z_index) + "/" + str(zs[1].z_index),
		ctx.grid.z_plant(3, 4)])
	await _shot("D_mixed")


func _shot(label: String) -> void:
	for i in 3:
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	img.save_png("res://tests/character_z_order_probe/C28_%s.png" % label)
	print("[截图] C28_%s.png" % label)
