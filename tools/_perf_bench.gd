extends Node

## 性能基准（开发期，不进游戏）。复现 "modern day 1（45 株向日葵）+ 100 只僵尸"。
##
## 运行：
##   "D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --path <项目> res://tools/_perf_bench.tscn
##
## 两种测法，回答两个不同的问题：
##
##  1) 帧时间（`_frame_probe`）：按真实渲染循环跑固定时间窗，报 fps。
##     —— 回答"玩家看到的 200fps 是多少毫秒、减掉什么会变快"。
##     缺点：渲染/调度抖动大，p50 比 avg 更能说明问题。
##
##  2) 单 tick 成本（`_tick_cost`）：关掉引擎驱动，手动同步调 `ctx._physics_process(1/60)`
##     若干次，计时总和。
##     —— 回答"一场战斗 145 个单位，一个 60Hz 逻辑帧要花多少 CPU、花在哪一段"。
##     这是纯 CPU 测量，不受渲染/垂直同步/调度影响，重复性好。
##
## 规矩：**每一档都重建场景**。僵尸会走进草坪开始啃食、植物会被吃掉、档位排名会变，
## 同一个场景连测几档会一路变慢（实测 220fps → 145fps 后稳定），不重建就不可比。

const ZOMBIE_ID := &"zombie_basic"
const ZOMBIE_COUNT := 100
const PLANT_ID := &"sunflower"
const PLANT_COUNT := 45
const ZOMBIE_SPACING := 44.0
const WINDOW_S := 1.5
const WARMUP_S := 0.4
const TICKS := 240
## 压力档位（每档都重建场景）。1000 档只在 PERF_SCALE=1 时跑，常规迭代保持快。
const ZOMBIE_TIERS := [100, 300, 500, 1000]

var _battle: Node = null
var _ctx: BattleContext = null
var _gpu: GpuUnitAnim = null


func _ready() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, true)
	DisplayServer.window_move_to_foreground()
	print("== perf bench %s ==" % Time.get_datetime_string_from_system())
	print("   engine=%s  gpu=%s  window=%s" % [
		Engine.get_version_info()["string"], RenderingServer.get_video_adapter_name(),
		DisplayServer.window_get_size()])
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_battle.start_battle([&"sunflower"] as Array[StringName])
	await get_tree().process_frame
	_battle.set_process(false)
	for i in 20:
		await get_tree().process_frame

	print("\n---- 帧时间（真实渲染循环）----")
	var tiers_only: bool = OS.has_environment("PERF_TIERS_ONLY")
	if not tiers_only:
		await _frame_probe("A · 只有 45 株向日葵", {"zombies": 0})
		await _frame_probe("B · 45 向日葵 + 100 僵尸（草坪外排队）", {})
		await _frame_probe("B2 · 同上，僵尸贴着植物（已在啃）", {"zombies": ZOMBIE_COUNT, "inside": true})
		await _frame_probe("C · 同 B2，但隐藏 GPU 层（不画单位）", {"zombies": ZOMBIE_COUNT, "inside": true, "hide_gpu": true})
	var tiers: Array = [ZOMBIE_COUNT]
	if OS.has_environment("PERF_SCALE") or tiers_only:
		tiers = ZOMBIE_TIERS
	for n in tiers:
		if int(n) == ZOMBIE_COUNT:
			continue
		await _frame_probe("B%d · 45 向日葵 + %d 僵尸（草坪外排队）" % [int(n), int(n)], {"zombies": int(n)})

	print("\n---- 单 tick 成本（手动同步 tick，纯 CPU）----")
	if not tiers_only:
		await _tick_cost("A · 45 植物", {"zombies": 0})
		await _tick_cost("B · 45 植物 + 100 僵尸", {})
		await _tick_cost("B# · 同上 + 分段", {"probe": true})
		await _tick_cost("C · 同上但僵尸原地不动", {"frozen": true})
		await _tick_cost("D · 同上但删掉僵尸美术子树", {"no_art": true})
		await _tick_cost("E · 同上但关掉全部 Area2D 碰撞", {"boxes": false})
	for n in tiers:
		if int(n) == ZOMBIE_COUNT:
			continue
		await _tick_cost("B%d · 45 植物 + %d 僵尸" % [int(n), int(n)], {"zombies": int(n)})

	print("\n---- GpuUnitAnim.push 直接成本（关闭分段计时）----")
	await _push_cost("B · 100 僵尸 + 45 植物", {})

	if OS.has_environment("PERF_T01"):
		await _run_t01_suite()

	print("\n== done ==")
	get_tree().quit(0)


# ------------------------------------------------------------------
# 1) 帧时间
# ------------------------------------------------------------------

func _frame_probe(label: String, opt: Dictionary) -> void:
	await _setup(opt)
	DisplayServer.window_move_to_foreground()
	print("   [diag] vsync=%d max_fps=%d focused=%s gpu_visible=%s slots=%d vis_inst=%d" % [
		DisplayServer.window_get_vsync_mode(),
		Engine.max_fps,
		str(DisplayServer.window_is_focused()),
		str(_gpu.visible) if _gpu != null else "null",
		_gpu._slots.size() if _gpu != null else 0,
		_visible_instances()])
	var s := await _sample(WARMUP_S)
	DisplayServer.window_move_to_foreground()
	s = await _sample(_window_seconds())
	print("-- %-40s %5.2f ms  p50=%5.2f p95=%5.2f  -> %4.0f fps  (僵尸=%d 植物=%d 节点=%d draw=%d)" % [
		label, float(s["avg"]) / 1000.0, float(s["p50"]) / 1000.0, float(s["p95"]) / 1000.0,
		float(s["fps"]), _ctx.registry.count_kind(GameEnums.KIND_ZOMBIE),
		_ctx.registry.count_kind(GameEnums.KIND_PLANT),
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])


## 帧时间采样窗口（秒）。T49 要求 ≥10 秒有效窗口，用 `PERF_WINDOW_S` 覆盖；
## 不设时仍是 1.5s，保持日常迭代快。
func _window_seconds() -> float:
	if OS.has_environment("PERF_WINDOW_S"):
		return maxf(1.0, float(OS.get_environment("PERF_WINDOW_S")))
	return WINDOW_S


func _visible_instances() -> int:
	if _gpu == null:
		return 0
	var n := 0
	for key in _gpu._slots.keys():
		var slot: Dictionary = _gpu._slots[key]
		n += int((slot["mm"] as MultiMesh).visible_instance_count)
	return n


func _sample(seconds: float) -> Dictionary:
	var dt_us: Array = []
	var t_end := Time.get_ticks_usec() + int(seconds * 1e6)
	var prev := Time.get_ticks_usec()
	while Time.get_ticks_usec() < t_end:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		dt_us.append(float(now - prev))
		prev = now
	return {
		"frames": dt_us.size(), "avg": _avg(dt_us),
		"p50": _pct(dt_us, 0.5), "p95": _pct(dt_us, 0.95),
		"fps": 1e6 / maxf(_avg(dt_us), 1.0),
	}


# ------------------------------------------------------------------
# 2) 单 tick 成本
# ------------------------------------------------------------------

func _tick_cost(label: String, opt: Dictionary) -> void:
	await _setup(opt)
	var sections: bool = bool(opt.get("probe", false))
	# 关掉引擎驱动：下面的 tick 完全由本循环同步推进，避免与渲染帧交错。
	_ctx.set_physics_process(false)
	for i in 4:
		await get_tree().process_frame
	PerfProbe.reset()
	PerfProbe.enabled = sections
	var t0 := Time.get_ticks_usec()
	for i in TICKS:
		_ctx._physics_process(1.0 / 60.0)
	var total := Time.get_ticks_usec() - t0
	PerfProbe.enabled = false
	var sec_sum := PerfProbe.snapshot()
	var per_tick := float(total) / float(TICKS) / 1000.0
	print("-- %-40s %5.2f ms / tick   (僵尸=%d 植物=%d)  -> 60Hz 占 %.0f%% 一核" % [
		label, per_tick, _ctx.registry.count_kind(GameEnums.KIND_ZOMBIE),
		_ctx.registry.count_kind(GameEnums.KIND_PLANT), per_tick / 16.67 * 100.0])
	if sections:
		var rows: Array = []
		for k in sec_sum.keys():
			var r: Array = sec_sum[k]
			rows.append([String(k), float(r[0]) / float(TICKS) / 1000.0, int(r[1]) / TICKS])
		rows.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
		var base := 0.0
		for row in rows:
			if String(row[0]) == "ctx 整个帧":
				base = float(row[1])
		for row in rows:
			var pct := 0.0
			if base > 0.0:
				pct = float(row[1]) / base * 100.0
			print("     %-24s %6.3f ms/tick  %5.1f%%  调用=%d" % [
				row[0], float(row[1]), pct, int(row[2])])
		# 计时器自身开销：同一场景再跑一遍关掉分段。
		PerfProbe.reset()
		var t1 := Time.get_ticks_usec()
		for i in TICKS:
			_ctx._physics_process(1.0 / 60.0)
		var bare := float(Time.get_ticks_usec() - t1) / float(TICKS) / 1000.0
		print("     （关掉分段计时 = %.2f ms/tick，计时器开销 %.2f ms/tick）" % [
			bare, per_tick - bare])
	_ctx.set_physics_process(true)


# ------------------------------------------------------------------
# 3) push 直接成本：绕过组件层，只量 GpuUnitAnim.push 本体的每单位开销
# ------------------------------------------------------------------

func _push_cost(label: String, opt: Dictionary) -> void:
	await _setup(opt)
	var units: Array = []
	for e in _ctx.registry.all():
		var v := (e as EntityBase).get_component(&"visual") as VisualComponent
		if v != null and v._gpu_attached:
			units.append(v)
	if units.is_empty() or _gpu == null:
		print("-- %-40s 没有已挂载 GPU 的单位，跳过" % label)
		return
	var rounds := 20
	for k in 5:
		var tw := float(k) * 0.013
		for v in units:
			_gpu.push(v, v.current_anim_name, tw, v._last_tint, false)
	var t0 := Time.get_ticks_usec()
	for k in rounds:
		var t: float = float(k) * 0.013
		for v in units:
			_gpu.push(v, v.current_anim_name, t, v._last_tint, false)
	var usec := float(Time.get_ticks_usec() - t0) / float(rounds * units.size())
	print("-- %-40s %6.3f µs/单位  (单位=%d 槽=%d)" % [
		label, usec, units.size(), _gpu._slots.size()])


# ------------------------------------------------------------------
# 场景搭建
# ------------------------------------------------------------------

## 清场 -> 铺植物 -> 放僵尸 -> 应用该档的开关。
func _setup(opt: Dictionary) -> void:
	_ctx.set_physics_process(true)
	_ctx.clear_sun_drops()
	# GPU 图层也重建：空槽（visible_instance_count=0 的 MultiMeshInstance2D）不会自动回收，
	# 复用同一个图层会让后一档继承前一档的槽位/节点，污染"重建场景"的对比。
	# 改名后延迟释放，`ensure()` 才会新建一个；共享烘焙数据是进程级缓存，不受影响。
	var old_gpu := _ctx.entity_root.get_node_or_null(GpuUnitAnim.LAYER_NAME)
	if old_gpu != null:
		old_gpu.name = GpuUnitAnim.LAYER_NAME + "Old"
		old_gpu.queue_free()
	_gpu = null
	for e in _ctx.registry.all().duplicate():
		if e != null and is_instance_valid(e):
			_ctx._destroy(e)
	_ctx.board.clear()
	_ctx.result = GameEnums.MatchResult.ONGOING
	_ctx.clock.paused = false
	for i in 4:
		await get_tree().process_frame

	# 阵型用关卡数据本身（level_1 的 pre_plants：9 列 × 5 行，每格一株 = 45 株）。
	var n := 0
	var pre: Array = _ctx.level.pre_plants if _ctx.level != null else []
	for entry in pre:
		if entry == null:
			continue
		if _ctx.spawn_plant(entry.plant_id, entry.cell, false) != null:
			n += 1
	print("   预置植物 %d 株" % n)
	for i in 3:
		await get_tree().process_frame

	var count := int(opt.get("zombies", ZOMBIE_COUNT))
	var lines: int = _ctx.grid.rows
	var right: float = _ctx.grid.lawn_right()
	for i in count:
		var line := (i % lines) + 1
		var x := right + 60.0 + float(i / lines) * ZOMBIE_SPACING
		if bool(opt.get("inside", false)):
			# 直接站在植物身边（草坪内从右往左排），开测时已经在啃 —— 这是"打起来"的真实状态。
			x = right - 20.0 - float(i / lines) * ZOMBIE_SPACING
		var z := _ctx.spawn_zombie(ZOMBIE_ID, line, x)
		if z == null:
			continue
		if bool(opt.get("frozen", false)):
			z.move.stop()
		if bool(opt.get("no_art", false)):
			var pt := z.get_node_or_null("Point")
			if pt != null:
				pt.queue_free()
	for i in 4:
		await get_tree().process_frame

	_gpu = _ctx.entity_root.get_node_or_null(GpuUnitAnim.LAYER_NAME) as GpuUnitAnim
	if _gpu != null:
		_gpu.visible = not bool(opt.get("hide_gpu", false))
	if not bool(opt.get("boxes", true)):
		_set_boxes(false)
	else:
		_set_boxes(true)


## 一次性把场上所有 Area2D 的碰撞层/掩码清零（= 不再产生任何重叠对）。
## 不能用 monitoring=false：那样 `get_overlapping_areas()` 会每帧刷错误。
func _set_boxes(on: bool) -> void:
	for e in _ctx.registry.all():
		var c := e as CharacterBase
		if c == null or not is_instance_valid(c):
			continue
		for node in c.find_children("*", "Area2D", true, false):
			var a := node as Area2D
			a.collision_layer = 1 if on else 0
			a.collision_mask = 1 if on else 0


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


# ------------------------------------------------------------------
# T01 扩展：100/300/500/1000 多轮重复 + 分段对比 + push 四模式子测量
# ------------------------------------------------------------------

func _run_t01_suite() -> void:
	print("\n==== T01 1000 单位性能拆解（每档 5 次重建，bare + probe）====")
	var repeats := 5
	# 验收（T49）要求每档 ≥7 次重建；日常迭代保持 5 次。
	if OS.has_environment("PERF_T01_REPS"):
		repeats = maxi(1, int(OS.get_environment("PERF_T01_REPS")))
	var bare_ticks := 120
	var probe_ticks := 60
	# 逐项 A/B 时只跑单档，省掉不相干的档位（`PERF_ONLY_N=1000`）。
	# 不设该环境变量时行为与原来完全一致（跑 ZOMBIE_TIERS 全档）。
	var tiers: Array = ZOMBIE_TIERS
	if OS.has_environment("PERF_ONLY_N"):
		tiers = [int(OS.get_environment("PERF_ONLY_N"))]
	for n in tiers:
		var bare_vals: Array = []
		var probe_vals: Array = []
		var sec_acc: Dictionary = {}
		var sec_calls: Dictionary = {}
		var diag_moving := 0
		var diag_eating := 0
		var diag_plants_start := 0
		var diag_plants_end := 0
		var diag_zombies_end := 0
		for rep in repeats:
			await _setup({"zombies": int(n)})
			if rep == 0:
				diag_plants_start = _ctx.registry.count_kind(GameEnums.KIND_PLANT)
			_ctx.set_physics_process(false)
			for i in 2:
				await get_tree().process_frame

			PerfProbe.reset()
			PerfProbe.enabled = false
			var tb0 := Time.get_ticks_usec()
			for i in bare_ticks:
				_ctx._physics_process(1.0 / 60.0)
			var bare_ms := float(Time.get_ticks_usec() - tb0) / float(bare_ticks) / 1000.0
			bare_vals.append(bare_ms)

			PerfProbe.reset()
			PerfProbe.enabled = true
			var tp0 := Time.get_ticks_usec()
			for i in probe_ticks:
				_ctx._physics_process(1.0 / 60.0)
			var probe_ms := float(Time.get_ticks_usec() - tp0) / float(probe_ticks) / 1000.0
			PerfProbe.enabled = false
			probe_vals.append(probe_ms)

			var snap := PerfProbe.snapshot()
			for k in snap.keys():
				var r: Array = snap[k]
				sec_acc[k] = float(sec_acc.get(k, 0.0)) + float(r[0]) / float(probe_ticks) / 1000.0
				sec_calls[k] = float(sec_calls.get(k, 0.0)) + float(r[1]) / float(probe_ticks)

			if rep == repeats - 1:
				diag_plants_end = _ctx.registry.count_kind(GameEnums.KIND_PLANT)
				diag_zombies_end = _ctx.registry.count_kind(GameEnums.KIND_ZOMBIE)
				for e in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE):
					var z := e as ZombieBase
					if z == null or not is_instance_valid(z):
						continue
					if z.move != null and z.move.moving:
						diag_moving += 1
					if z.chart != null and z.chart.current == &"eat":
						diag_eating += 1
			_ctx.set_physics_process(true)

		var b_avg := _avg(bare_vals)
		var b_p50 := _pct(bare_vals, 0.5)
		var b_std := _std(bare_vals, b_avg)
		var b_min := _min_val(bare_vals)
		var b_max := _max_val(bare_vals)
		var p_avg := _avg(probe_vals)
		print("-- T01 N=%4d (rep=%d) | bare avg=%.3f p50=%.3f std=%.3f min=%.3f max=%.3f ms/tick | probe avg=%.3f (overhead=%.3f ms)" % [
			int(n), repeats, b_avg, b_p50, b_std, b_min, b_max, p_avg, p_avg - b_avg])
		print("   [负载] plants=%d->%d zombies=%d moving=%d eating=%d" % [
			diag_plants_start, diag_plants_end, diag_zombies_end, diag_moving, diag_eating])
		var rows: Array = []
		var base := float(sec_acc.get("ctx 整个帧", 0.0)) / float(repeats)
		for k in sec_acc.keys():
			var ms_v := float(sec_acc[k]) / float(repeats)
			var calls_v := float(sec_calls[k]) / float(repeats)
			rows.append([String(k), ms_v, calls_v])
		rows.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
		for row in rows:
			var pct := float(row[1]) / base * 100.0 if base > 0.0 else 0.0
			print("     %-24s %6.3f ms/tick  %5.1f%%  调用=%.0f" % [
				row[0], float(row[1]), pct, float(row[2])])

	print("\n---- T01 GpuUnitAnim.push 四模式子测量（5 次重复，100 & 1000 僵尸 + 45 植物）----")
	var push_tiers: Array = [100, 1000]
	if OS.has_environment("PERF_ONLY_N"):
		push_tiers = [int(OS.get_environment("PERF_ONLY_N"))]
	for nz in push_tiers:
		await _push_sub_bench(int(nz), 5)


func _push_sub_bench(nz: int, repeats: int) -> void:
	await _setup({"zombies": nz})
	var units: Array = []
	for e in _ctx.registry.all():
		var v := (e as EntityBase).get_component(&"visual") as VisualComponent
		if v != null and v._gpu_attached:
			units.append(v)
	if units.is_empty() or _gpu == null:
		print("-- push_sub N=%d 跳过（无挂载单位）" % nz)
		return
	var modes := ["stationary", "moving", "animation_only", "static_all"]
	var rounds := 20
	for mode in modes:
		var vals: Array = []
		for rep in repeats:
			# 预热同步一次
			for v in units:
				_gpu.push(v, v.current_anim_name, 0.0, v._last_tint, false)
			var t0 := Time.get_ticks_usec()
			for k in rounds:
				var tw := 0.0 if mode == "static_all" else float(k + 1) * 0.04
				for v in units:
					var vis := v as VisualComponent
					if mode == "moving":
						vis.host.global_position.x -= 0.5
					_gpu.push(vis, vis.current_anim_name, tw, vis._last_tint, false)
			var us_per := float(Time.get_ticks_usec() - t0) / float(rounds * units.size())
			vals.append(us_per)
		var avg_v := _avg(vals)
		var p50_v := _pct(vals, 0.5)
		print("  push_sub nz=%-4d (units=%4d slots=%3d) %-15s | avg=%.3f p50=%.3f us/unit" % [
			nz, units.size(), _gpu._slots.size(), mode, avg_v, p50_v])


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
