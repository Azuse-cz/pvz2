extends Node

## R5 · T39 / T43 / T44 整合探针（开发期，不进游戏）。
##
## 四种执行组（都由静态开关组合，互不冲突）：
##   A  M0 原组件分发 + 原始 push + Move 原始（全部实验关闭）
##   B  M1 = A + 视觉批量（visual_batch.enabled）
##   C  M2 = A + typed_frames（只换 push 内部的帧数据形态）
##   D  M3 = 视觉批量 + typed_frames + 棋盘常量缓存（T41-A）
##
## 四种负载（语义都经过计数验证，不再用"调了 stop() 就叫静止"）：
##   queued : 草坪外排队、全部 moving（R3/R4 基准）
##   idle   : 单位存在但 `move.enabled = false` —— 位置确实不变、Move.tick 不执行，
##            视觉与状态机仍在跑（这才是"固定调度 + 视觉推进"的口径）
##   eating : 站在植物身上进入 eat，验证确实有啃食与伤害
##   mixed  : 普通 / 铁桶 / 读报 / 巨人 混合，记录各类实际数量
##
## 运行（单独跑）：
##   PERF_R5L_SET=queued PERF_R5L_REPS=5 ... res://tools/_perf_r5_final.tscn
##   PERF_R5L_SET=loads  PERF_R5L_REPS=3 ...

const ZOMBIE_SPACING := 44.0
const BASIC := &"zombie_basic"

var _battle: Node = null
var _ctx: BattleContext = null

const MODES := ["A M0 原始", "B M1 视觉批量", "C M2 typed_frames", "D M3 批量+typed+棋盘"]


func _ready() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("== R5 整合 A/B %s ==" % Time.get_datetime_string_from_system())
	print("   engine=%s gpu=%s" % [
		Engine.get_version_info()["string"], RenderingServer.get_video_adapter_name()])
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_battle.start_battle([&"sunflower"] as Array[StringName])
	await get_tree().process_frame
	_battle.set_process(false)
	_ctx.set_physics_process(false)

	var n := 1000
	if OS.has_environment("PERF_R5L_N"):
		n = maxi(1, int(OS.get_environment("PERF_R5L_N")))
	var reps := 5
	if OS.has_environment("PERF_R5L_REPS"):
		reps = maxi(1, int(OS.get_environment("PERF_R5L_REPS")))
	var ticks := 120
	if OS.has_environment("PERF_R5L_TICKS"):
		ticks = maxi(1, int(OS.get_environment("PERF_R5L_TICKS")))
	var set_name := "queued"
	if OS.has_environment("PERF_R5L_SET"):
		set_name = String(OS.get_environment("PERF_R5L_SET"))

	if set_name == "queued":
		await _run_set("queued", n, reps, ticks, [0, 1, 2, 3])
	else:
		for load in ["idle", "eating", "mixed"]:
			await _run_set(String(load), n, maxi(1, reps), ticks, [0, 3])

	print("\n== done ==")
	get_tree().quit(0)


func _run_set(load: String, n: int, reps: int, ticks: int, modes: Array) -> void:
	print("\n---- 负载 [%s]  N=%d  %d 轮 × %d tick ----" % [load, n, reps, ticks])
	var acc: Dictionary = {}
	for m in modes:
		acc[int(m)] = []
	var diag := ""
	for rep in reps:
		var order: Array = modes.duplicate()
		for k in rep % maxi(order.size(), 1):
			order.append(order.pop_front())
		for m in order:
			diag = await _setup(n, load)
			_apply(int(m))
			_ctx.set_physics_process(false)
			for i in 2:
				await get_tree().process_frame
			var t0 := Time.get_ticks_usec()
			for i in ticks:
				_ctx._physics_process(1.0 / 60.0)
			var ms := float(Time.get_ticks_usec() - t0) / float(ticks) / 1000.0
			(acc[int(m)] as Array).append(ms)
			print("   rep%d  %-20s %7.3f ms/tick" % [rep, MODES[int(m)], ms])
	print("   [负载自检] %s" % diag)
	var base := 0.0
	if not (acc[int(modes[0])] as Array).is_empty():
		base = _avg(acc[int(modes[0])])
	print("   -- 汇总（ms/tick）--")
	for m in modes:
		var vals: Array = acc[int(m)]
		var a := _avg(vals)
		var d := ""
		if int(m) != int(modes[0]) and base > 0.0:
			d = "%+6.2f%%" % ((a - base) / base * 100.0)
		print("   %-20s avg=%7.3f p50=%7.3f p95=%7.3f std=%5.3f min=%7.3f max=%7.3f %s" % [
			MODES[int(m)], a, _pct(vals, 0.5), _pct(vals, 0.95), _std(vals, a),
			_min_val(vals), _max_val(vals), d])


func _apply(m: int) -> void:
	var batch: bool = (m == 1 or m == 3)
	var typed: bool = (m == 2 or m == 3)
	var board: bool = (m == 3)
	_ctx.zombie_system.mode = ZombieSystem.MODE_COMPONENT
	_ctx.visual_batch.set_enabled(batch)
	GpuUnitAnim.use_typed_frames = typed
	MoveComponent.board_cache = board
	if board:
		for e in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE):
			var z := e as ZombieBase
			if z != null and z.move != null:
				z.move.refresh_board_cache()


## 返回负载自检字符串（数量 / 状态 / 行为覆盖率）。
func _setup(n: int, load: String) -> String:
	_ctx.visual_batch.set_enabled(false)
	GpuUnitAnim.use_typed_frames = false
	MoveComponent.board_cache = false
	var old_gpu: Node = _ctx.entity_root.get_node_or_null(GpuUnitAnim.LAYER_NAME)
	if old_gpu != null:
		old_gpu.name = GpuUnitAnim.LAYER_NAME + "Old"
		old_gpu.queue_free()
	for e in _ctx.registry.all().duplicate():
		if e != null and is_instance_valid(e):
			_ctx._destroy(e)
	_ctx.board.clear()
	_ctx.result = GameEnums.MatchResult.ONGOING
	_ctx.clock.paused = false
	for i in 4:
		await get_tree().process_frame
	for entry in (_ctx.level.pre_plants if _ctx.level != null else []):
		if entry != null:
			_ctx.spawn_plant(entry.plant_id, entry.cell, false)
	for i in 3:
		await get_tree().process_frame
	var right: float = _ctx.grid.lawn_right()
	var lines: int = _ctx.grid.rows
	var kinds: Dictionary = {}
	var xs_before: Array = []
	if load == "mixed":
		var ids: Array = [BASIC, &"zombie_cone", &"zombie_bucket", &"zombie_modern_newspaper", &"tutorial_gargantuar"]
		for i in n:
			var id: StringName = ids[i % ids.size()]
			var z := _ctx.spawn_zombie(id, (i % lines) + 1, right + 60.0 + float(i / lines) * ZOMBIE_SPACING)
			if z != null:
				var key := String(id)
				kinds[key] = int(kinds.get(key, 0)) + 1
	else:
		for i in n:
			var x: float = right + 60.0 + float(i / lines) * ZOMBIE_SPACING
			if load == "eating":
				x = right - 20.0 - float(i / lines) * ZOMBIE_SPACING
			var z := _ctx.spawn_zombie(BASIC, (i % lines) + 1, x)
			if z == null:
				continue
			if load == "idle" and z.move != null:
				# **真正的静止**：关掉 Move 组件（tick 不执行、位置不变），
				# 视觉与状态机照常跑。不是"调 stop() 然后被 walk 状态重启"。
				z.move.enabled = false
	for i in 4:
		await get_tree().process_frame
	for e in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE):
		var zz := e as ZombieBase
		if zz != null:
			xs_before.append(zz.global_position.x)
	# 跑 30 tick 取行为证据
	var plants0: int = _ctx.registry.count_kind(GameEnums.KIND_PLANT)
	var hp0: float = _plant_hp()
	for i in 30:
		_ctx._physics_process(1.0 / 60.0)
	var eating := 0
	var moved := 0
	for idx in _ctx.zombie_roster.count:
		var z2: ZombieBase = _ctx.zombie_roster.entity_of(idx)
		if z2 == null:
			continue
		if z2.chart != null and z2.chart.current == &"eat":
			eating += 1
		if idx < xs_before.size() and absf(z2.global_position.x - float(xs_before[idx])) > 0.001:
			moved += 1
	var hp1: float = _plant_hp()
	var plants1: int = _ctx.registry.count_kind(GameEnums.KIND_PLANT)
	var txt := "僵尸=%d 移动过的=%d 处于 eat=%d 植物 %d→%d 植物总血 %.0f→%.0f" % [
		_ctx.zombie_roster.count, moved, eating, plants0, plants1, hp0, hp1]
	if load == "mixed":
		txt += " 类型=" + JSON.stringify(kinds)
	return txt


func _plant_hp() -> float:
	var sum := 0.0
	for e in _ctx.registry.bucket_of(GameEnums.KIND_PLANT):
		var p := e as PlantBase
		if p != null and p.health != null:
			sum += p.health.hp
	return sum


func _avg(a: Array) -> float:
	var s := 0.0
	for v in a:
		s += float(v)
	return s / maxf(a.size(), 1)


func _pct(a: Array, p: float) -> float:
	var b := a.duplicate()
	b.sort()
	if b.is_empty():
		return 0.0
	return float(b[clampi(int(float(b.size()) * p), 0, b.size() - 1)])


func _std(a: Array, mean: float) -> float:
	if a.size() <= 1:
		return 0.0
	var s := 0.0
	for v in a:
		var d := float(v) - mean
		s += d * d
	return sqrt(s / float(a.size()))


func _min_val(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var m := float(a[0])
	for v in a:
		m = minf(m, float(v))
	return m


func _max_val(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var m := float(a[0])
	for v in a:
		m = maxf(m, float(v))
	return m
