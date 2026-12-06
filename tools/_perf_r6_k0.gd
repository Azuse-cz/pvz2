extends Node

## R6 · T53 K0 核心基准 + T51 真实帧 A/B（开发期探针）。
##
## K0 规则（本文件严格遵循）：
## - **载体 FX 固定 0 个**：不调用 `set_plantfood_carrier`，生产出怪已无随机携带者；
## - 单位类型/数量/位置/植物布局/时长/预热/渲染设置固定；
## - 两组规模：**100 僵尸 + 45 植物（屏内真实战斗）**、**1000 僵尸（屏外压力）**。
##
## 模式：
##   M0 = 生产默认（组件分发 + 原始 push + Move 原始）
##   M4 = M0 + VisualBatch（T51 ship gate 的候选正式路径）
##
## 100 档用**真实渲染循环**（帧时间）；1000 档用手动 tick（帧时间 = 8×tick 不可判读）。
##
## 运行：res://tools/_perf_r6_k0.tscn   PERF_R6K_REPS=5

const ZOMBIE_ID := &"zombie_basic"
const SPACING := 44.0

## 手动步长 = 引擎当前的逻辑步长（**不要写死 1/60**：`project.godot` 的逻辑步长
## 已改成 30 Hz，写死会让手动 tick 跑成半速，量出来的位移/标定全不对）。
var _dt: float = 1.0 / float(Engine.physics_ticks_per_second)

var _battle: Node = null
var _ctx: BattleContext = null


func _ready() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, true)
	DisplayServer.window_move_to_foreground()
	print("== R6 K0 核心基准 %s ==" % Time.get_datetime_string_from_system())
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

	var reps := 5
	if OS.has_environment("PERF_R6K_REPS"):
		reps = maxi(1, int(OS.get_environment("PERF_R6K_REPS")))

	await _run("k0_100_visible", 100, true, reps)
	await _run("k0_1000_queued", 1000, false, reps)

	print("\n== done ==")
	get_tree().quit(0)


func _run(load: String, n: int, visible: bool, reps: int) -> void:
	print("\n---- %s（僵尸=%d，植物=45，载体 FX=0）----" % [load, n])
	var frame_acc: Dictionary = {"M0": [], "M4": []}
	var tick_acc: Dictionary = {"M0": [], "M4": []}
	for rep in reps:
		var order: Array = ["M0", "M4"]
		if rep % 2 == 1:
			order = ["M4", "M0"]
		for m in order:
			await _setup(n, visible, String(m))
			# --- 手动 tick ---
			_ctx.set_physics_process(false)
			for i in 2:
				await get_tree().process_frame
			var t0 := Time.get_ticks_usec()
			for i in 120:
				_ctx._physics_process(_dt)
			var tick_ms := float(Time.get_ticks_usec() - t0) / 120.0 / 1000.0
			(tick_acc[String(m)] as Array).append(tick_ms)
			# --- 真实帧（只在屏内档做；1000 档 8 步/帧不可判读）---
			var frame_ms := -1.0
			if visible:
				_ctx.set_physics_process(true)
				await _sample(0.4, 1)
				var s := await _sample(1.5, 25)
				frame_ms = float(s["avg"]) / 1000.0
				(frame_acc[String(m)] as Array).append(frame_ms)
				print("   rep%d %-3s tick=%7.3f ms  frame=%7.2f ms p50=%7.2f p95=%7.2f -> %4.0f fps  (canvas=%d draw=%d)" % [
					rep, String(m), tick_ms, frame_ms, float(s["p50"]) / 1000.0,
					float(s["p95"]) / 1000.0, float(s["fps"]),
					int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
					int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))])
			else:
				print("   rep%d %-3s tick=%7.3f ms" % [rep, String(m), tick_ms])
			_ctx.set_physics_process(true)
	print("   -- 汇总 --")
	var base_t := _avg(tick_acc["M0"])
	for key in ["M0", "M4"]:
		var tv: Array = tick_acc[key]
		var d := ""
		if key == "M4" and base_t > 0.0:
			d = "%+6.2f%%" % ((_avg(tv) - base_t) / base_t * 100.0)
		print("   %-3s tick avg=%7.3f p50=%7.3f min=%7.3f max=%7.3f %s" % [
			key, _avg(tv), _pct(tv, 0.5), _min_val(tv), _max_val(tv), d])
		if not (frame_acc[key] as Array).is_empty():
			var fv: Array = frame_acc[key]
			print("       frame avg=%7.2f p50=%7.2f min=%7.2f max=%7.2f" % [
				_avg(fv), _pct(fv, 0.5), _min_val(fv), _max_val(fv)])


func _setup(n: int, visible: bool, mode: String) -> void:
	_ctx.visual_batch.set_enabled(mode == "M4")
	var old := _ctx.entity_root.get_node_or_null(GpuUnitAnim.LAYER_NAME)
	if old != null:
		old.name = GpuUnitAnim.LAYER_NAME + "Old"
		old.queue_free()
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
		var x: float = right - 30.0 - float(i / lines) * SPACING if visible \
			else right + 60.0 + float(i / lines) * SPACING
		_ctx.spawn_zombie(ZOMBIE_ID, (i % lines) + 1, x)
	for i in 4:
		await get_tree().process_frame


func _sample(seconds: float, min_frames: int) -> Dictionary:
	var dt: Array = []
	var t0 := Time.get_ticks_usec()
	var t_end := t0 + int(seconds * 1e6)
	var hard := t0 + int(20.0 * 1e6)
	var prev := t0
	while true:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		dt.append(float(now - prev))
		prev = now
		if now >= hard:
			break
		if now >= t_end and dt.size() >= min_frames:
			break
	return {"frames": dt.size(), "avg": _avg(dt), "p50": _pct(dt, 0.5), "p95": _pct(dt, 0.95), "fps": 1e6 / maxf(_avg(dt), 1.0)}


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
