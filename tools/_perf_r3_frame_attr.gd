extends Node

## Round3 T19 附加实验：**真实窗口帧预算归属**（开发期探针，不进游戏）。
##
## 回答的问题：1000 僵尸档的真实帧时间 ≈380ms，而单 tick 只有 ≈38ms。
## 剩下 340ms 到底是谁的？如果大头既不是逻辑 tick 也不是单位绘制，
## 那么"把 tick 压到 6ms"就不可能换来 120fps —— 这个结论必须先量出来。
##
## 运行（开窗口，必须真实渲染循环）：
##   "D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --path . res://tools/_perf_r3_frame_attr.tscn
##
## 环境变量：
##   PERF_FA_N=1000      僵尸数（默认 1000）
##   PERF_FA_S=3.0       每个模式的最短采样秒数（默认 3.0）
##   PERF_FA_MIN_FRAMES=30  最少帧数（低帧率档自动延长，默认 30）
##
## 口径：
## - 各模式在**同一个场景**上依次叠加关闭项（只关不重建），所以帧时间单调下降；
## - `full` 是基线；`no_*` 每一项回答"这一项占多少"；
## - 关闭项只是诊断手段，**不是**候选优化（尤其 `no_tick` 违反"不得降低逻辑频率"）。

const ZOMBIE_ID := &"zombie_basic"
const ZOMBIE_SPACING := 44.0


func _ready() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, true)
	DisplayServer.window_move_to_foreground()
	print("== R3 帧预算归属 %s ==" % Time.get_datetime_string_from_system())
	print("   engine=%s  gpu=%s  window=%s" % [
		Engine.get_version_info()["string"], RenderingServer.get_video_adapter_name(),
		DisplayServer.window_get_size()])

	var battle: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(battle)
	battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	var ctx: BattleContext = battle.ctx
	battle.start_battle([&"sunflower"] as Array[StringName])
	await get_tree().process_frame
	battle.set_process(false)
	for i in 20:
		await get_tree().process_frame

	var n: int = 1000
	if OS.has_environment("PERF_FA_N"):
		n = maxi(1, int(OS.get_environment("PERF_FA_N")))
	print("\n---- 搭建：45 向日葵 + %d 普通僵尸（草坪外排队，全部 moving）----" % n)
	var plants := 0
	for e in ctx.registry.all().duplicate():
		if e != null and is_instance_valid(e):
			ctx._destroy(e)
	ctx.board.clear()
	for i in 4:
		await get_tree().process_frame
	for entry in (ctx.level.pre_plants if ctx.level != null else []):
		if entry != null and ctx.spawn_plant(entry.plant_id, entry.cell, false) != null:
			plants += 1
	var right: float = ctx.grid.lawn_right()
	var lines: int = ctx.grid.rows
	for i in n:
		ctx.spawn_zombie(ZOMBIE_ID, (i % lines) + 1, right + 60.0 + float(i / lines) * ZOMBIE_SPACING)
	for i in 6:
		await get_tree().process_frame
	var gpu: GpuUnitAnim = ctx.entity_root.get_node_or_null(GpuUnitAnim.LAYER_NAME) as GpuUnitAnim
	print("   植物=%d 僵尸=%d nodes=%d draw=%d" % [
		plants, ctx.registry.count_kind(GameEnums.KIND_ZOMBIE),
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))])

	print("\n---- 逐项关闭（同一场景，只关不重建）----")
	var base := await _probe(ctx, "full（全开）", {})
	await _probe(ctx, "no_units（隐藏 GPU 单位层）", {"units": false})
	await _probe(ctx, "no_units+no_boxes（再关全部 Area2D）", {"units": false, "boxes": false})
	await _probe(ctx, "no_units+no_boxes+no_tick（再停逻辑）", {"units": false, "boxes": false, "tick": false})
	await _probe(ctx, "no_units+no_boxes+no_art（再藏整棵实体树）", {
		"units": false, "boxes": false, "tick": false, "art": false})

	# 反过来：只关逻辑（保留绘制 / 物理），单独确认"逻辑 tick 在真实帧里占多少"。
	_restore(ctx, gpu)
	await _probe(ctx, "no_tick_only（只停逻辑，绘制+物理保留）", {"tick": false})
	_restore(ctx, gpu)
	await _probe(ctx, "no_boxes_only（只关物理盒）", {"boxes": false})
	_restore(ctx, gpu)

	print("\n---- 结论口径 ----")
	print("   full=%.2f ms；逐项差值只说明\"关掉这一项能省多少\"，" % base)
	print("   不能反推成\"优化这一项就能拿到该帧率\"（关逻辑违反 AGENTS §0.11）。")
	print("\n== done ==")
	get_tree().quit(0)


func _restore(ctx: BattleContext, gpu: GpuUnitAnim) -> void:
	ctx.set_physics_process(true)
	ctx.entity_root.visible = true
	if gpu != null:
		gpu.visible = true
	_set_boxes(ctx, true)
	for i in 2:
		await get_tree().process_frame


func _probe(ctx: BattleContext, label: String, opt: Dictionary) -> float:
	if not bool(opt.get("units", true)):
		var gpu: GpuUnitAnim = ctx.entity_root.get_node_or_null(GpuUnitAnim.LAYER_NAME) as GpuUnitAnim
		if gpu != null:
			gpu.visible = false
	if not bool(opt.get("boxes", true)):
		_set_boxes(ctx, false)
	if not bool(opt.get("tick", true)):
		ctx.set_physics_process(false)
	if not bool(opt.get("art", true)):
		ctx.entity_root.visible = false
	DisplayServer.window_move_to_foreground()
	await _sample(0.4)
	var phys0 := Engine.get_physics_frames()
	var proc0 := Engine.get_process_frames()
	var s := await _sample(_seconds(), _min_frames())
	var phys := Engine.get_physics_frames() - phys0
	var proc := Engine.get_process_frames() - proc0
	print("-- %-42s %7.2f ms  p50=%7.2f p95=%7.2f -> %5.0f fps   (frames=%d phys=%d 每秒物理步/渲染帧=%.1f nodes=%d draw=%d)" % [
		label, float(s["avg"]) / 1000.0, float(s["p50"]) / 1000.0, float(s["p95"]) / 1000.0,
		float(s["fps"]), int(s["frames"]), phys, float(phys) / maxf(float(proc), 1.0),
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))])
	return float(s["avg"]) / 1000.0


func _seconds() -> float:
	if OS.has_environment("PERF_FA_S"):
		return maxf(0.5, float(OS.get_environment("PERF_FA_S")))
	return 3.0


func _min_frames() -> int:
	if OS.has_environment("PERF_FA_MIN_FRAMES"):
		return maxi(1, int(OS.get_environment("PERF_FA_MIN_FRAMES")))
	return 30


## 采到「至少 min_frames 帧」且「至少 seconds 秒」为止，硬上限 20s。
func _sample(seconds: float, min_frames: int = 1) -> Dictionary:
	var dt_us: Array = []
	var t0 := Time.get_ticks_usec()
	var t_end := t0 + int(seconds * 1e6)
	var hard_end := t0 + int(20.0 * 1e6)
	var prev := t0
	while true:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		dt_us.append(float(now - prev))
		prev = now
		if now >= hard_end:
			break
		if now >= t_end and dt_us.size() >= min_frames:
			break
	return {
		"frames": dt_us.size(), "avg": _avg(dt_us),
		"p50": _pct(dt_us, 0.5), "p95": _pct(dt_us, 0.95),
		"fps": 1e6 / maxf(_avg(dt_us), 1.0),
	}


func _set_boxes(ctx: BattleContext, on: bool) -> void:
	for e in ctx.registry.all():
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
