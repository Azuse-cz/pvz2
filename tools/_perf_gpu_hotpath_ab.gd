extends Node

## G61 / G63 A/B 探针（开发期，不进游戏）：
##   mode 0 = 基线（不复用帧号 + 每 tick 写 transform）
##   mode 1 = G61 复用帧号
##   mode 2 = G63 transform 脏写
##   mode 3 = 组合
##
## 运行（开窗口）：
##   "D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --path . res://tools/_perf_gpu_hotpath_ab.tscn
## 环境变量：PERF_GA_TIERS / PERF_GA_REPS / PERF_GA_TICKS / PERF_GA_MODES
##
## 只测不改：切换 `GpuUnitAnim` 的两个实验开关，不改变逻辑状态。

const ZOMBIE_SPACING := 44.0

var _battle: Node = null
var _ctx: BattleContext = null


func _ready() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("== G61/G63 A/B %s ==" % Time.get_datetime_string_from_system())
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_battle.start_battle([&"sunflower"] as Array[StringName])
	await get_tree().process_frame
	_battle.set_process(false)
	_ctx.set_physics_process(false)
	for i in 8:
		await get_tree().process_frame

	var ticks: int = _env_int("PERF_GA_TICKS", 120)
	var reps: int = _env_int("PERF_GA_REPS", 7)
	var tiers: Array = _tiers()
	var modes: Array = _modes()
	var names: Array = ["base", "frame_hint"]

	var acc: Dictionary = {}
	for n in tiers:
		acc[int(n)] = []
		for m in modes:
			(acc[int(n)] as Array).append([])

	for rep in reps:
		# 轮换模式顺序，避免暖机偏差偏向第一个模式。
		var order: Array = []
		for i in modes.size():
			order.append(i)
		for k in rep % modes.size():
			order.append(order.pop_front())
		for n in tiers:
			for oi in order:
				var mi: int = int(order[oi])
				await _setup(int(n))
				_apply_mode(int(modes[mi]))
				var t0: int = Time.get_ticks_usec()
				for i in ticks:
					_ctx._physics_process(1.0 / 60.0)
				var ms: float = float(Time.get_ticks_usec() - t0) / float(ticks) / 1000.0
				((acc[int(n)] as Array)[mi] as Array).append(ms)

	_apply_mode(0)
	GpuUnitAnim.use_frame_hint = true

	var header: Array = []
	for m in modes:
		header.append("%-10s" % String(names[int(m)]))
	print("\n档位   " + "  ".join(PackedStringArray(header)) + "   （avg / p50 / std ms/tick）")
	for n in tiers:
		var rows: Array = acc[int(n)]
		var line: String = "%-6d" % int(n)
		var base_avg: float = _avg(rows[0])
		for i in rows.size():
			var r: Array = rows[i]
			var a: float = _avg(r)
			var delta: String = ""
			if i > 0 and base_avg > 0.0:
				delta = "(%+.2f%%)" % ((a - base_avg) / base_avg * 100.0)
			line += "  %6.3f/%6.3f/%5.3f%s" % [a, _pct(r, 0.5), _std(r, a), delta]
		print(line)

	await _verify_frames()
	await _diag_counters()
	print("\n== done ==")
	get_tree().quit(0)


## G61 帧号等价性：在 push 内部同一瞬间比较 "hint" 与 "按时间重算"。
## 只比较同一 tick、同一份 anim_time，所以不受状态机在 push 之后重置 `_sa_time` 的影响。
func _verify_frames() -> void:
	print("\n---- G61 帧号等价性（1000 僵尸 + 45 植物，120 tick）----")
	await _setup(1000)
	_apply_mode(1)
	GpuUnitAnim.count_writes = true
	GpuUnitAnim.reset_stats()
	for i in 120:
		_ctx._physics_process(1.0 / 60.0)
	GpuUnitAnim.count_writes = false
	print("   push 次数=%d  未复用帧号的换算次数=%d  hint/重算不一致=%d -> %s" % [
		GpuUnitAnim.stat_xf_writes, GpuUnitAnim.stat_frame_calcs,
		GpuUnitAnim.stat_hint_mismatch,
		"PASS" if GpuUnitAnim.stat_hint_mismatch == 0 else "FAIL"])


## 计一次写入次数（120 tick），用于回答"省掉了多少次 setter"。
func _diag_counters() -> void:
	print("\n---- 写入次数诊断（1000 僵尸 + 45 植物，120 tick）----")
	for pair in [[0, "base"], [1, "frame_hint"]]:
		await _setup(1000)
		_apply_mode(int(pair[0]))
		GpuUnitAnim.count_writes = true
		GpuUnitAnim.reset_stats()
		for i in 120:
			_ctx._physics_process(1.0 / 60.0)
		GpuUnitAnim.count_writes = false
		print("   %-10s xf=%6d  custom=%6d  frame_calcs=%6d （120 tick 合计）" % [
			String(pair[1]), GpuUnitAnim.stat_xf_writes, GpuUnitAnim.stat_custom_writes,
			GpuUnitAnim.stat_frame_calcs])


func _apply_mode(mode: int) -> void:
	GpuUnitAnim.use_frame_hint = mode == 1


func _setup(n: int) -> void:
	_ctx.set_physics_process(true)
	for e in _ctx.registry.all().duplicate():
		if e != null and is_instance_valid(e):
			_ctx._destroy(e)
	_ctx.board.clear()
	_ctx.clear_sun_drops()
	_ctx.result = GameEnums.MatchResult.ONGOING
	_ctx.clock.paused = false
	for i in 3:
		await get_tree().process_frame

	var pre: Array = _ctx.level.pre_plants if _ctx.level != null else []
	for entry in pre:
		if entry == null:
			continue
		_ctx.spawn_plant(entry.plant_id, entry.cell, false)
	for i in 2:
		await get_tree().process_frame

	var lines: int = _ctx.grid.rows
	var right: float = _ctx.grid.lawn_right()
	for i in n:
		var line: int = (i % lines) + 1
		var x: float = right + 60.0 + float(i / lines) * ZOMBIE_SPACING
		_ctx.spawn_zombie(&"zombie_basic", line, x)
	for i in 3:
		await get_tree().process_frame


func _env_int(key: String, fallback: int) -> int:
	if OS.has_environment(key):
		return int(OS.get_environment(key))
	return fallback


func _tiers() -> Array:
	if OS.has_environment("PERF_GA_TIERS"):
		var out: Array = []
		for s in OS.get_environment("PERF_GA_TIERS").split(",", false):
			out.append(int(s))
		return out
	return [100, 300, 500, 1000]


func _modes() -> Array:
	if OS.has_environment("PERF_GA_MODES"):
		var out: Array = []
		for s in OS.get_environment("PERF_GA_MODES").split(",", false):
			out.append(int(s))
		return out
	return [0, 1]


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
