extends Node

## R4 · T27 计时口径校准 + T35 多负载 A/B（开发期探针，不进游戏）。
##
## 回答两个问题：
##   1. 手动连调 `ctx._physics_process()` 的 ms/tick，与**引擎真实物理回调**里的
##      单步耗时是不是同一个数？一个渲染帧里到底跑了几步？（R3 的 425.25 / 8 = 53.16
##      与手动 44.3 对不上，必须查清）
##   2. M0 / M1 / M3 在不同负载下是否都成立（排队移动 / 静止 / 啃食）。
##
## 运行：
##   "D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --path . res://tools/_perf_r4_calib.tscn
## 环境变量：
##   PERF_R4_N=1000          僵尸数
##   PERF_R4_REPS=5          手动 tick 的重复次数（每次重建场景）
##   PERF_R4_LOADS=queued,static,eating
##   PERF_R4_FRAMES=12       真实渲染循环采样帧数（每模式只做 1 次）
##   PERF_R4_MODES=0,1,3     参与的模式
##
## 口径（三者必须分开，不许混用）：
##   A. `manual`   ：关掉引擎驱动，同步连调 `_physics_process(1/60)`，纯 CPU；
##   B. `real_step`：`BattleContext.step_probe = true` 时**引擎回调内部**的累计耗时 / 步数；
##   C. `frame`    ：渲染帧时间，同时记录该帧内物理步数。
##
## 性能测试期间不要并行跑其它 Godot 进程。

const ZOMBIE_ID := &"zombie_basic"
const ZOMBIE_SPACING := 44.0

var _battle: Node = null
var _ctx: BattleContext = null
var _gpu: GpuUnitAnim = null


func _ready() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("== R4 计时校准 %s ==" % Time.get_datetime_string_from_system())
	print("   engine=%s  gpu=%s  window=%s  max_fps=%d vsync=%d  phys_hz=%d max_steps=%d" % [
		Engine.get_version_info()["string"], RenderingServer.get_video_adapter_name(),
		DisplayServer.window_get_size(), Engine.max_fps,
		DisplayServer.window_get_vsync_mode(), Engine.physics_ticks_per_second,
		Engine.max_physics_steps_per_frame])
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_battle.start_battle([&"sunflower"] as Array[StringName])
	await get_tree().process_frame
	_battle.set_process(false)
	_ctx.set_physics_process(false)

	var n: int = 1000
	if OS.has_environment("PERF_R4_N"):
		n = maxi(1, int(OS.get_environment("PERF_R4_N")))
	var reps: int = 5
	if OS.has_environment("PERF_R4_REPS"):
		reps = maxi(1, int(OS.get_environment("PERF_R4_REPS")))
	var frames: int = 12
	if OS.has_environment("PERF_R4_FRAMES"):
		frames = maxi(2, int(OS.get_environment("PERF_R4_FRAMES")))
	var loads: Array = ["queued", "static", "eating"]
	if OS.has_environment("PERF_R4_LOADS"):
		loads = String(OS.get_environment("PERF_R4_LOADS")).split(",")
	var modes: Array = [0, 1, 3]
	if OS.has_environment("PERF_R4_MODES"):
		var ms := String(OS.get_environment("PERF_R4_MODES")).split(",")
		modes = []
		for m in ms:
			modes.append(int(m))

	print("\n=== 环境开关（本轮所有实验默认值）===")
	print("   ZombieSystem.mode=%d  visual_batch.enabled=%s  slot_major=%s" % [
		ZombieSystem.mode, str(_ctx.visual_batch.enabled), str(ZombieVisualBatch.slot_major)])
	print("   push: typed_frames=%s direct_ref=%s  frame_hint=%s" % [
		str(GpuUnitAnim.use_typed_frames), str(GpuUnitAnim.use_direct_ref),
		str(GpuUnitAnim.use_frame_hint)])

	for load in loads:
		await _run_load(String(load), n, reps, frames, modes)

	print("\n== done ==")
	get_tree().quit(0)


# ------------------------------------------------------------------
# 一种负载：手动 tick A/B + 真实回调校准
# ------------------------------------------------------------------

func _run_load(load: String, n: int, reps: int, frames: int, modes: Array) -> void:
	print("\n---- 负载 [%s]  N=%d ----" % [load, n])
	var acc: Dictionary = {}
	for m in modes:
		acc[int(m)] = []
	var calib_done := false
	for rep in reps:
		var order: Array = modes.duplicate()
		for k in rep % maxi(order.size(), 1):
			order.append(order.pop_front())
		for m in order:
			await _setup(n, load)
			_apply_mode(int(m))
			_ctx.set_physics_process(false)
			for i in 2:
				await get_tree().process_frame
			var ticks := 120
			var t0 := Time.get_ticks_usec()
			for i in ticks:
				_ctx._physics_process(1.0 / 60.0)
			var ms := float(Time.get_ticks_usec() - t0) / float(ticks) / 1000.0
			acc[int(m)].append(ms)
			print("   rep%d  M%-2d  manual=%7.3f ms/tick  (僵尸=%d)" % [
				rep, int(m), ms, _ctx.zombie_roster.count])
			# 每个负载只在第一轮做一次真实回调校准（真实循环很慢：8 步/帧 × 40ms）。
			if not calib_done and rep == 0 and int(m) == int(modes[0]):
				calib_done = true
				await _real_loop(frames)

	print("   -- 手动 tick 汇总（ms/tick）--")
	var base := 0.0
	if acc.has(0) and not (acc[0] as Array).is_empty():
		base = _avg(acc[0])
	for m in modes:
		var vals: Array = acc[int(m)]
		if vals.is_empty():
			continue
		var a := _avg(vals)
		var delta := ""
		if int(m) != 0 and base > 0.0:
			delta = "%+6.2f%%" % ((a - base) / base * 100.0)
		print("   M%-2d avg=%7.3f p50=%7.3f p95=%7.3f std=%5.3f min=%7.3f max=%7.3f %s" % [
			int(m), a, _pct(vals, 0.5), _pct(vals, 0.95), _std(vals, a),
			_min_val(vals), _max_val(vals), delta])


## 真实引擎循环：让引擎自己驱动 `_physics_process`，按渲染帧取差分。
func _real_loop(frames: int) -> void:
	_ctx.set_physics_process(true)
	BattleContext.step_probe = true
	BattleContext.reset_step_stats()
	for i in 3:
		await get_tree().process_frame  # 预热（不计入）
	BattleContext.reset_step_stats()
	var prev_steps := Engine.get_physics_frames()
	var prev_ms := Time.get_ticks_usec()
	var rows: Array = []
	while rows.size() < frames:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var steps := Engine.get_physics_frames() - prev_steps
		var cb_us := BattleContext.stat_usec
		var cb_calls := BattleContext.stat_steps
		rows.append([float(now - prev_ms) / 1000.0, steps, cb_us, cb_calls])
		prev_steps += steps
		prev_ms = now
		BattleContext.reset_step_stats()
	BattleContext.step_probe = false
	var f: Array = []
	var st: Array = []
	var per_step: Array = []
	for r in rows:
		f.append(float(r[0]))
		st.append(float(r[1]))
		if int(r[3]) > 0:
			per_step.append(float(r[2]) / float(r[3]) / 1000.0)
	print("   -- 真实渲染循环（%d 帧）--" % rows.size())
	print("      frame avg=%7.2f p50=%7.2f ms   物理步/帧 avg=%.2f max=%d" % [
		_avg(f), _pct(f, 0.5), _avg(st), int(_max_val(st))])
	if not per_step.is_empty():
		print("      回调单步 avg=%7.3f ms（引擎真实调用，含外层）  手动 tick 见上表" % _avg(per_step))
		print("      校准比 = 真实单步 / 手动单步（>1 说明真实循环里每步更贵）")
	_ctx.set_physics_process(false)
	for i in 2:
		await get_tree().process_frame


# ------------------------------------------------------------------
# 模式与场景
# ------------------------------------------------------------------

func _apply_mode(m: int) -> void:
	var entity_major: bool = (m == 2 or m == 3)
	var batch: bool = (m == 1 or m == 3)
	_ctx.zombie_system.mode = ZombieSystem.MODE_ENTITY_MAJOR if entity_major else ZombieSystem.MODE_COMPONENT
	_ctx.visual_batch.set_enabled(batch)


func _setup(n: int, load: String) -> void:
	_ctx.visual_batch.set_enabled(false)
	_ctx.zombie_system.mode = ZombieSystem.MODE_COMPONENT
	ZombieVisualBatch.slot_major = false
	var old_gpu: Node = _ctx.entity_root.get_node_or_null(GpuUnitAnim.LAYER_NAME)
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
	for entry in (_ctx.level.pre_plants if _ctx.level != null else []):
		if entry != null:
			_ctx.spawn_plant(entry.plant_id, entry.cell, false)
	for i in 3:
		await get_tree().process_frame
	var right: float = _ctx.grid.lawn_right()
	var lines: int = _ctx.grid.rows
	for i in n:
		var x: float = right + 60.0 + float(i / lines) * ZOMBIE_SPACING
		if load == "eating":
			x = right - 20.0 - float(i / lines) * ZOMBIE_SPACING
		var z := _ctx.spawn_zombie(ZOMBIE_ID, (i % lines) + 1, x)
		if z == null:
			continue
		if load == "static":
			z.move.stop()
	for i in 4:
		await get_tree().process_frame
	_gpu = _ctx.entity_root.get_node_or_null(GpuUnitAnim.LAYER_NAME) as GpuUnitAnim


# ------------------------------------------------------------------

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
