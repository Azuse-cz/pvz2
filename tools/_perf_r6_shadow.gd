extends Node

## R6 · T49 ZombieShadowBatch A/B（开发期探针）。
##
## 只看**渲染侧**是否有收益：单 tick 成本几乎不变（多 N 次 setter），
## 但 1000 个 CanvasItem 应当变成 1 个 MultiMeshInstance2D。
##
## 三组：
##   M0 原路径（每单位一个 Shadow Sprite2D）
##   M2 ShadowBatch（原精灵隐藏 + 1 个 MultiMesh）
##   M6 阴影全关（性能上限，不是产品方案）
##
## 负载：
##   visible100 : 100 僵尸**草坪内可见** + 45 植物（用户真实战斗规模）
##   queued1000 : 1000 僵尸草坪外排队（压测档）
##
## 运行（单独跑）：res://tools/_perf_r6_shadow.tscn
##   PERF_R6S_S=2.0 PERF_R6S_REPS=5 PERF_R6S_LOADS=visible100,queued1000

const ZOMBIE_ID := &"zombie_basic"
const SPACING := 44.0

var _battle: Node = null
var _ctx: BattleContext = null


func _ready() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, true)
	DisplayServer.window_move_to_foreground()
	print("== R6 T49 阴影批次 A/B %s ==" % Time.get_datetime_string_from_system())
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
	if OS.has_environment("PERF_R6S_REPS"):
		reps = maxi(1, int(OS.get_environment("PERF_R6S_REPS")))
	var secs := 2.0
	if OS.has_environment("PERF_R6S_S"):
		secs = maxf(0.5, float(OS.get_environment("PERF_R6S_S")))
	var loads: Array = ["visible100", "queued1000"]
	if OS.has_environment("PERF_R6S_LOADS"):
		loads = String(OS.get_environment("PERF_R6S_LOADS")).split(",")

	for load in loads:
		await _run_load(String(load), reps, secs)
	print("\n== done ==")
	get_tree().quit(0)


func _run_load(load: String, reps: int, secs: float) -> void:
	print("\n---- 负载 [%s] ----" % load)
	var acc: Dictionary = {"M0": [], "M2": [], "M6": []}
	var info: Dictionary = {}
	for rep in reps:
		var order: Array = ["M0", "M2", "M6"]
		for k in rep % 3:
			order.append(order.pop_front())
		for m in order:
			info = await _setup(load, String(m))
			await _sample(0.4, 1)
			var s := await _sample(secs, 20)
			(acc[String(m)] as Array).append(float(s["avg"]) / 1000.0)
			print("   rep%d %-3s %7.2f ms  p50=%7.2f p95=%7.2f -> %4.0f fps  (canvas=%d draw=%d nodes=%d 阴影槽=%d 实例=%d)" % [
				rep, String(m), float(s["avg"]) / 1000.0, float(s["p50"]) / 1000.0,
				float(s["p95"]) / 1000.0, float(s["fps"]),
				int(info["canvas"]), int(info["draw"]), int(info["nodes"]),
				int(info["slots"]), int(info["inst"])])
	print("   -- 汇总（帧时间 ms）--")
	for key in ["M0", "M2", "M6"]:
		var vals: Array = acc[key]
		print("   %-3s avg=%7.2f p50=%7.2f min=%7.2f max=%7.2f" % [
			key, _avg(vals), _pct(vals, 0.5), _min_val(vals), _max_val(vals)])


func _setup(load: String, mode: String) -> Dictionary:
	ZombieShadowBatch.enabled = (mode == "M2")
	var shadows_off := (mode == "M6")
	var old := _ctx.entity_root.get_node_or_null(GpuUnitAnim.LAYER_NAME)
	if old != null:
		old.name = GpuUnitAnim.LAYER_NAME + "Old"
		old.queue_free()
	if _ctx.shadow_batch != null:
		_ctx.shadow_batch.clear_all()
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
	var n := 100
	var inside := false
	if load == "queued1000":
		n = 1000
	if load == "visible100":
		inside = true
	for i in n:
		var x: float = right - 30.0 - float(i / lines) * SPACING if inside \
			else right + 60.0 + float(i / lines) * SPACING
		_ctx.spawn_zombie(ZOMBIE_ID, (i % lines) + 1, x)
	for i in 5:
		await get_tree().process_frame
	if shadows_off:
		for e in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE):
			var z := e as ZombieBase
			if z == null:
				continue
			var sh := z.get_node_or_null("Shadow")
			if sh is CanvasItem:
				(sh as CanvasItem).visible = false
	var st: Dictionary = _ctx.shadow_batch.stats() if _ctx.shadow_batch != null else {"slots": 0, "instances": 0}
	return {
		"canvas": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		"draw": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"slots": int(st["slots"]),
		"inst": int(st["instances"]),
	}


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
