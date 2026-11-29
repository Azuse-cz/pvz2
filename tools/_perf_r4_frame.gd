extends Node

## R4 · T34 无逻辑帧时间归因（开发期探针，不进游戏）。
##
## 目标：把 R3 的"停 tick 后 13–18ms"继续拆开，区分
##   ① SceneTree 节点处理  ② 动画推进  ③ 可见绘制  ④ 引擎/窗口底噪
##
## 同一个 1000 单位场景上**逐步叠加**关闭项（每一步说明它到底改了什么）：
##   empty      : 空战斗（没有单位）
##   full       : 全开（逻辑 + 绘制 + 物理）
##   no_tick    : 停 ctx 逻辑（clock 不再推进，实体不 tick）
##   no_anim    : 再把所有 AnimationPlayer 停掉（plants 的 AP 是本档唯一还在跑的动画推进）
##   no_nodeio  : 再把 entity_root 下所有节点的 _process/_physics_process 关掉
##   no_vis     : 再把 GPU 层/实体树设为不可见（保留节点与处理）
##   no_box     : 再关掉全部 Area2D 碰撞层
##   removed    : 最后把实体节点整棵从树上摘掉
##
## 运行：--path . res://tools/_perf_r4_frame.tscn    环境变量 PERF_R4F_N / PERF_R4F_S / PERF_R4F_MIN_FRAMES

const ZOMBIE_ID := &"zombie_basic"
const ZOMBIE_SPACING := 44.0

var _battle: Node = null
var _ctx: BattleContext = null


func _ready() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, true)
	DisplayServer.window_move_to_foreground()
	print("== R4 T34 帧时间归因 %s ==" % Time.get_datetime_string_from_system())
	print("   engine=%s gpu=%s window=%s max_steps=%d" % [
		Engine.get_version_info()["string"], RenderingServer.get_video_adapter_name(),
		DisplayServer.window_get_size(), Engine.max_physics_steps_per_frame])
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

	var n := 1000
	if OS.has_environment("PERF_R4F_N"):
		n = maxi(1, int(OS.get_environment("PERF_R4F_N")))

	# ---- empty ----
	_clear_all()
	for i in 4:
		await get_tree().process_frame
	await _probe("empty 空战斗（无单位）", {})

	# ---- 铺负载 ----
	var right: float = _ctx.grid.lawn_right()
	var lines: int = _ctx.grid.rows
	for entry in (_ctx.level.pre_plants if _ctx.level != null else []):
		if entry != null:
			_ctx.spawn_plant(entry.plant_id, entry.cell, false)
	for i in n:
		_ctx.spawn_zombie(ZOMBIE_ID, (i % lines) + 1, right + 60.0 + float(i / lines) * ZOMBIE_SPACING)
	for i in 6:
		await get_tree().process_frame
	_report_counts("铺好负载")

	await _probe("full 全开", {})
	await _probe("no_tick 停逻辑", {"tick": false})
	await _probe("no_anim 再停全部 AnimationPlayer", {"tick": false, "anim": false})
	await _probe("no_nodeio 再关 entity_root 全部节点处理", {"tick": false, "anim": false, "nodeio": false})
	await _probe("no_vis 再隐藏（节点与处理保留）", {"tick": false, "anim": false, "nodeio": false, "vis": false})
	await _probe("no_box 再关 Area2D", {"tick": false, "anim": false, "nodeio": false, "vis": false, "box": false})
	await _probe("removed 摘掉实体子树", {"tick": false, "anim": false, "nodeio": false, "vis": false, "box": false, "remove": false})

	print("\n== done ==")
	get_tree().quit(0)


func _probe(label: String, opt: Dictionary) -> void:
	if not bool(opt.get("tick", true)):
		_ctx.set_physics_process(false)
	if not bool(opt.get("anim", true)):
		for ap in _all_of("AnimationPlayer"):
			var a := ap as AnimationPlayer
			if a != null:
				a.active = false
	if not bool(opt.get("nodeio", true)):
		for c in _ctx.entity_root.get_children():
			_set_process_recursive(c, false)
	if not bool(opt.get("vis", true)):
		_ctx.entity_root.visible = false
	if not bool(opt.get("box", true)):
		_set_boxes(false)
	if not bool(opt.get("remove", true)):
		for c in _ctx.entity_root.get_children():
			if c is GpuUnitAnim:
				continue
			c.get_parent().remove_child(c)
			c.queue_free()
	DisplayServer.window_move_to_foreground()
	await _sample(0.4, 1)
	var steps0 := Engine.get_physics_frames()
	var s := await _sample(_secs(), _min_frames())
	var steps := Engine.get_physics_frames() - steps0
	print("-- %-42s %7.2f ms  p50=%7.2f p95=%7.2f -> %4.0f fps  (frames=%d 步/帧=%.2f nodes=%d canvas=%d ap=%d mm=%d draw=%d)" % [
		label, float(s["avg"]) / 1000.0, float(s["p50"]) / 1000.0, float(s["p95"]) / 1000.0,
		float(s["fps"]), int(s["frames"]), float(steps) / maxf(float(s["frames"]), 1.0),
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		_all_of("AnimationPlayer").size(), _count_multimesh(),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))])


func _report_counts(label: String) -> void:
	print("   [%s] nodes=%d canvas=%d ap=%d mm=%d draw=%d" % [
		label, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		_all_of("AnimationPlayer").size(), _count_multimesh(),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))])


func _count_multimesh() -> int:
	var n := 0
	for c in _ctx.entity_root.get_children():
		if c is GpuUnitAnim:
			for key in (c as GpuUnitAnim)._slots:
				n += 1
	return n


func _all_of(cls: String) -> Array:
	return _ctx.entity_root.find_children("*", cls, true, false)


func _set_process_recursive(node: Node, on: bool) -> void:
	node.set_process(on)
	node.set_physics_process(on)
	for c in node.get_children():
		_set_process_recursive(c, on)


func _set_boxes(on: bool) -> void:
	for e in _ctx.registry.all():
		var c := e as CharacterBase
		if c == null or not is_instance_valid(c):
			continue
		for node in c.find_children("*", "Area2D", true, false):
			var a := node as Area2D
			a.collision_layer = 1 if on else 0
			a.collision_mask = 1 if on else 0


func _clear_all() -> void:
	for e in _ctx.registry.all().duplicate():
		if e != null and is_instance_valid(e):
			_ctx._destroy(e)
	_ctx.board.clear()


func _secs() -> float:
	return 3.0 if not OS.has_environment("PERF_R4F_S") else maxf(0.5, float(OS.get_environment("PERF_R4F_S")))


func _min_frames() -> int:
	return 25 if not OS.has_environment("PERF_R4F_MIN_FRAMES") else maxi(1, int(OS.get_environment("PERF_R4F_MIN_FRAMES")))


func _sample(seconds: float, min_frames: int) -> Dictionary:
	var dt_us: Array = []
	var t0 := Time.get_ticks_usec()
	var t_end := t0 + int(seconds * 1e6)
	var hard := t0 + int(25.0 * 1e6)
	var prev := t0
	while true:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		dt_us.append(float(now - prev))
		prev = now
		if now >= hard:
			break
		if now >= t_end and dt_us.size() >= min_frames:
			break
	return {"frames": dt_us.size(), "avg": _avg(dt_us), "p50": _pct(dt_us, 0.5), "p95": _pct(dt_us, 0.95), "fps": 1e6 / maxf(_avg(dt_us), 1.0)}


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
