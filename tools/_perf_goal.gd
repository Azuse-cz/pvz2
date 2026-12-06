extends Node

## 目标验收探针：modern 第一天（level_1）真实战斗场景的帧率。
##
## 运行：
##   Godot_v4.7-stable_win64_console.exe --path . res://tools/_perf_goal.tscn
##
## 环境变量：
##   GOAL_MODE=idle|1000|both   默认 both
##   GOAL_WINDOW=8              每个场景采样秒数
##   GOAL_TICK=1                额外测 1000 档单 tick 成本
##   GOAL_LEVEL=level_2         换关（默认 level_1）
##   GOAL_NATURAL=1             保留关卡自己的出怪时间轴（测真实波次）
##   GOAL_COUNT=1000            补充多少只
##   GOAL_MIX=basic|mixed|giant 补充单位的类型（mixed = 普通/巨人交替）
##   GOAL_ONLAWN=1              把补充单位**铺在草坪上**（满屏稳态 A/B，与排队档不可比）
##   GOAL_STACK=1               全部堆在出生点
##   GOAL_SETTLE=240            先手动快步推进 N tick 再量（进入吃/砸稳态）
##   GOAL_PROFILE=1             组件 / 分段剖析 + 批内统计（含 `[dbg*]` 行）
##   GOAL_FLOOR=1               关逻辑后的帧时间地板 + 槽数 / draw call
##   GOAL_SHOT=path.png         采样结束后截图
##   GOAL_FPS=1                 打开 HUD 的 debug 帧率显示
##
## 两个场景都用 `scenes/battle.tscn` 本体（不是另建压测场）：
##   idle  ：关卡原样（预置植物 + 关卡自己的波次时间轴）
##   1000  ：同场景再补 N 只僵尸（默认草坪外排队）
##
## **"1000 普通 vs 500 普通 + 500 巨人"的公平对比**：
##   GOAL_LEVEL=level_1 GOAL_MODE=1000 GOAL_COUNT=1000 GOAL_ONLAWN=1 GOAL_SETTLE=300
##   再加上 GOAL_MIX=mixed（或 giant）。排队档大多数单位在屏幕外，`_advance` 会直接跳过，
##   和"满屏都在吃/砸"的档位不可比 —— 必须用 `GOAL_ONLAWN`。
##
## 量的是**引擎驱动的真实渲染帧**（vsync 关、max_fps 0），与 `_perf_bench` 的帧探针同口径。

const LEVEL_ZOMBIE := &"zombie_basic"
const SPACING := 44.0

const SPAWN_EXTRA := 1000

var _battle: Node = null
var _ctx: BattleContext = null


func _ready() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, true)
	DisplayServer.window_move_to_foreground()
	print("== goal probe %s ==" % Time.get_datetime_string_from_system())
	print("   engine=%s debug=%s gpu=%s window=%s" % [
		Engine.get_version_info()["string"], str(OS.is_debug_build()),
		RenderingServer.get_video_adapter_name(), str(DisplayServer.window_get_size())])

	var mode := "both"
	if OS.has_environment("GOAL_MODE"):
		mode = OS.get_environment("GOAL_MODE")
	var win := 8.0
	if OS.has_environment("GOAL_WINDOW"):
		win = maxf(3.0, float(OS.get_environment("GOAL_WINDOW")))

	var reps := 1
	if OS.has_environment("GOAL_REPS"):
		reps = maxi(1, int(OS.get_environment("GOAL_REPS")))

	if mode == "idle" or mode == "both":
		for r in reps:
			await _boot_battle(false)
			await _probe("idle · modern day1 本体（预置植物 + 关卡波次） rep%d" % (r + 1), win)
			if r == reps - 1:
				await _tick_cost("idle · 同场景单 tick")
			await _teardown()

	if mode == "1000" or mode == "both":
		for r in reps:
			await _boot_battle(true)
			await _probe("1000 · 同场景 + 1000 僵尸%s rep%d" % [
				"（堆在出生点）" if OS.has_environment("GOAL_STACK") else "（草坪外排队）", r + 1], win)
			if r == reps - 1:
				await _tick_cost("1000 · 同场景单 tick")
			await _teardown()

	print("\n== goal done ==")
	get_tree().quit(0)


## 新建一场战斗。`with_horde=true` 时补 1000 只僵尸。
func _boot_battle(with_horde: bool) -> void:
	_battle = load("res://scenes/battle.tscn").instantiate()
	# `GOAL_LEVEL=level_2`：换关测（必须在 add_child 之前设，`_ready` 里就要用）。
	if OS.has_environment("GOAL_LEVEL"):
		_battle.level_id = StringName(OS.get_environment("GOAL_LEVEL"))
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_battle.start_battle([] as Array[StringName])
	await get_tree().process_frame
	# 默认关掉 battle 的 `_process`：本探针自己刷僵尸、自己计时，不要关卡波次插进来。
	# `GOAL_NATURAL=1` 时保留 —— 用来测"关卡自己的出怪时间轴"（例如 level_2 的千尸压测关）。
	if not OS.has_environment("GOAL_NATURAL"):
		_battle.set_process(false)
	for i in 12:
		await get_tree().process_frame
	if with_horde:
		var right: float = _ctx.grid.lawn_right()
		var lines: int = _ctx.grid.rows
		var t0 := Time.get_ticks_usec()
		var stack := OS.has_environment("GOAL_STACK")
		var count := SPAWN_EXTRA
		if OS.has_environment("GOAL_COUNT"):
			count = maxi(1, int(OS.get_environment("GOAL_COUNT")))
		# `GOAL_ONLAWN=1`：把补充的僵尸**铺在草坪上**（而不是草坪外排队），
		# 用来做"同场景、同屏、都已开打"的 A/B —— 排队档的多数单位在屏幕外，
		# `_advance` 会直接跳过写实例，和满屏档不可比。
		var onlawn := OS.has_environment("GOAL_ONLAWN")
		# `GOAL_MIX=mixed|giant|basic`：补充单位的类型（mixed = 普通/巨人交替）。
		var mix := "basic"
		if OS.has_environment("GOAL_MIX"):
			mix = OS.get_environment("GOAL_MIX")
		var left: float = _ctx.grid.lawn_left()
		var span: float = maxf(1.0, right - left - 80.0)
		for i in count:
			var line := (i % lines) + 1
			var x := right + 60.0
			if onlawn:
				# 从草坪左 30% 处开始铺：太靠左会走进房子被小推车清掉，
				# 各档死亡数不同就不可比（实测直接把 die 数打到 200）。
				x = left + span * 0.3 + fmod(float(i / lines) * SPACING * 1.6, span * 0.65)
			elif not stack:
				x += float(i / lines) * SPACING
			var zid := LEVEL_ZOMBIE
			if mix == "giant":
				zid = &"zombie_gargantuar"
			elif mix == "mixed":
				zid = &"zombie_gargantuar" if (i % 2) == 1 else LEVEL_ZOMBIE
			_ctx.spawn_zombie(zid, line, x)
		for i in 6:
			await get_tree().process_frame
		print("   补充僵尸 %d 只（%.0f ms），场上僵尸=%d 植物=%d 节点=%d" % [
			count, float(Time.get_ticks_usec() - t0) / 1000.0,
			_ctx.registry.count_kind(GameEnums.KIND_ZOMBIE),
			_ctx.registry.count_kind(GameEnums.KIND_PLANT),
			Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
	print("   场上僵尸=%d 植物=%d 节点=%d" % [
		_ctx.registry.count_kind(GameEnums.KIND_ZOMBIE),
		_ctx.registry.count_kind(GameEnums.KIND_PLANT),
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
	# `GOAL_FPS=1`：打开左上角 debug 帧率显示（截图核对排版 / 数值用）。
	if OS.has_environment("GOAL_FPS") and _battle.get("hud") != null:
		(_battle.get("hud") as Node).call(&"toggle_fps")
	if OS.has_environment("GOAL_NOBOX"):
		# 消融：把僵尸的 Area2D 碰撞层清零（不再产生任何重叠对），量引擎物理宽相的成本。
		for e2 in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE):
			var c2 := e2 as CharacterBase
			if c2 == null:
				continue
			for node in c2.find_children("*", "Area2D", true, false):
				var a2 := node as Area2D
				a2.collision_layer = 0
				a2.collision_mask = 0
	if OS.has_environment("GOAL_SETTLE"):
		# 先快步推进：让僵尸走到植物身边进入稳态，再量"打起来以后"的成本。
		var settle := maxi(1, int(OS.get_environment("GOAL_SETTLE")))
		_ctx.set_physics_process(false)
		for i in settle:
			_ctx._physics_process(1.0 / 60.0)
		_ctx.set_physics_process(true)
		var st := {}
		for e3 in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE):
			var z3 := e3 as ZombieBase
			if z3 != null and z3.chart != null:
				st[String(z3.chart.current)] = int(st.get(String(z3.chart.current), 0)) + 1
		print("   稳态 %d tick 后：%s" % [settle, str(st)])
	DisplayServer.window_move_to_foreground()


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	img.save_png(path)
	print("   [shot] %s %dx%d" % [path, img.get_width(), img.get_height()])


func _probe(label: String, seconds: float) -> void:
	# 预热 2s：首帧要编译 shader / 上传纹理 / 首次 attach 槽位，头一秒的数字不代表稳态。
	await _sample(2.0)
	var s: Dictionary = await _sample(seconds)
	print("-- %-46s avg=%6.2fms p50=%6.2f p95=%6.2f -> %5.1f fps | 1s 最低 %5.1f fps | steps/s=%.1f" % [
		label, float(s["avg"]) / 1000.0, float(s["p50"]) / 1000.0, float(s["p95"]) / 1000.0,
		float(s["fps"]), float(s["worst_second"]), float(s["steps_per_s"])])
	print("   frames=%d bins=%s" % [int(s["frames"]), str(s["bins"])])
	if not (s["counts"] as Array).is_empty():
		print("   僵尸数=%s" % str(s["counts"]))
	if OS.has_environment("GOAL_SHOT"):
		await _shot(OS.get_environment("GOAL_SHOT"))


func _sample(seconds: float) -> Dictionary:
	var dt_us: Array = []
	var bins: Array = []
	var bin_counts: Array = []
	var bin_frames := 0
	var bin_start := Time.get_ticks_usec()
	var steps0 := Engine.get_physics_frames()
	var t_end := Time.get_ticks_usec() + int(seconds * 1e6)
	var prev := Time.get_ticks_usec()
	while Time.get_ticks_usec() < t_end:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		dt_us.append(float(now - prev))
		prev = now
		bin_frames += 1
		var span := now - bin_start
		if span >= 1000000:
			bins.append(snappedf(float(bin_frames) * 1e6 / float(span), 0.1))
			if _ctx != null:
				bin_counts.append(_ctx.registry.count_kind(GameEnums.KIND_ZOMBIE))
			bin_frames = 0
			bin_start = now
	var worst := 1e9
	for b in bins:
		worst = minf(worst, float(b))
	if bins.is_empty():
		worst = 0.0
	var elapsed := float(Time.get_ticks_usec() - (t_end - int(seconds * 1e6)))
	return {
		"frames": dt_us.size(),
		"avg": _avg(dt_us),
		"p50": _pct(dt_us, 0.5),
		"p95": _pct(dt_us, 0.95),
		"fps": 1e6 / maxf(_avg(dt_us), 1.0),
		"worst_second": worst,
		"bins": bins,
		"counts": bin_counts,
		"steps_per_s": float(Engine.get_physics_frames() - steps0) / maxf(elapsed / 1e6, 0.001),
	}


## 单 tick 纯 CPU（关掉引擎驱动，手动同步推进）。
func _tick_cost(label: String) -> void:
	_ctx.set_physics_process(false)
	for i in 4:
		await get_tree().process_frame
	var ticks := 120
	var t0 := Time.get_ticks_usec()
	for i in ticks:
		_ctx._physics_process(1.0 / 60.0)
	var ms := float(Time.get_ticks_usec() - t0) / float(ticks) / 1000.0
	print("-- %-46s %6.2f ms/tick  (僵尸=%d 植物=%d)" % [
		label, ms, _ctx.registry.count_kind(GameEnums.KIND_ZOMBIE),
		_ctx.registry.count_kind(GameEnums.KIND_PLANT)])
	if OS.has_environment("GOAL_PROFILE"):
		await _profile(label)
	_ctx.set_physics_process(true)


## 组件 / 分段剖析（同一场战斗里连续跑，不重建场景，避免失效引用污染）。
func _profile(label: String) -> void:
	var ticks := 60
	PerfProbe.reset()
	PerfProbe.comp_reset()
	StageProbe.reset()
	StageProbe.move_enabled = true
	ZombieVisualBatch.reset_prof()
	ZombieVisualBatch.stat_reason.clear()
	ZombieVisualBatch.prof = true
	PerfProbe.enabled = true
	PerfProbe.comp_profiling = true
	var t0 := Time.get_ticks_usec()
	for i in ticks:
		_ctx._physics_process(1.0 / 60.0)
	var prof_ms := float(Time.get_ticks_usec() - t0) / float(ticks) / 1000.0
	PerfProbe.comp_profiling = false
	PerfProbe.enabled = false
	ZombieVisualBatch.prof = false
	StageProbe.move_enabled = false
	var acc := PerfProbe.comp_snapshot()
	var sec := PerfProbe.snapshot()
	print("---- 剖析 %s（%d tick，profiled=%.2f ms/tick，含计时器）----" % [label, ticks, prof_ms])
	print("   [batch] admit=%.3f ms  advance=%.3f ms  drops=%d appends=%d  批内=%d 退回=%d" % [
		float(ZombieVisualBatch.stat_admit_usec) / float(ticks) / 1000.0,
		float(ZombieVisualBatch.stat_advance_usec) / float(ticks) / 1000.0,
		ZombieVisualBatch.stat_drops, ZombieVisualBatch.stat_appends,
		_ctx.visual_batch.batched_last, _ctx.visual_batch.fallback_last])
	print("   [drop 原因] %s" % str(ZombieVisualBatch.stat_reason))
	var states := {"walk": 0, "eat": 0, "die": 0}
	for e in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE):
		var z := e as ZombieBase
		if z != null and z.chart != null:
			states[String(z.chart.current)] = int(states.get(String(z.chart.current), 0)) + 1
	print("   [状态] %s" % str(states))
	var hm := 0
	var moved := 0
	var vb := _ctx.visual_batch
	for k in vb._n:
		hm += int(vb._hasmove[k])
	for e in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE):
		var zz := e as ZombieBase
		if zz != null and zz._swarm_owned:
			moved += 1
	print("   [hasmove] %d / %d   owned_now=%d" % [hm, vb._n, moved])
	for k in mini(3, vb._n):
		var zz2 := vb._zobj[k] as ZombieBase
		var mm2: MoveComponent = vb._move[k]
		print("   [dbg %d] move=%s moving=%s gn=%d node=%s spd=%.1f knock=%.2f bleeds=%s state=%s hasmove=%d sa=%s" % [
			k, str(mm2 != null), str(mm2.moving if mm2 != null else false), int(vb._gn[k]),
			str(vb._gnode[k] != null), float(mm2.speed if mm2 != null else -1.0),
			float(mm2._knock_left if mm2 != null else -1.0), str(zz2._bleeds),
			str(zz2.chart.current if zz2.chart != null else &"?"), int(vb._hasmove[k]),
			str(zz2.visual._sa)])
	var floor_us := 0.0
	if acc.has("health"):
		var h: Array = acc["health"]
		if int(h[1]) > 0:
			floor_us = float(h[0]) / float(h[1])
	var rows2: Array = []
	for k in acc.keys():
		var r: Array = acc[k]
		if int(r[1]) <= 0:
			continue
		var per_call := float(r[0]) / float(r[1])
		var per_tick := float(r[0]) / float(ticks) / 1000.0
		rows2.append([String(k), per_call, per_call - floor_us, per_tick, per_tick / prof_ms * 100.0])
	rows2.sort_custom(func(a: Array, b: Array) -> bool: return float(a[3]) > float(b[3]))
	for row in rows2:
		print("   %-14s %7.3f µs/次  校正 %7.3f  %7.3f ms/tick  %5.1f%%" % [
			String(row[0]), float(row[1]), float(row[2]), float(row[3]), float(row[4])])
	print("   （计时器空组件下限 health = %.3f µs/次）" % floor_us)
	var srows: Array = []
	for k in sec.keys():
		var sr: Array = sec[k]
		srows.append([String(k), float(sr[0]) / float(ticks) / 1000.0, float(sr[1]) / float(ticks)])
	srows.sort_custom(func(a: Array, b: Array) -> bool: return float(a[1]) > float(b[1]))
	for row in srows:
		print("   分段 %-22s %7.3f ms/tick  调用/帧=%.1f" % [
			String(row[0]), float(row[1]), float(row[2])])
	_print_stage("move")
	_print_stage("push")
	if OS.has_environment("GOAL_ABLATE"):
		await _ablate(label)
	if OS.has_environment("GOAL_ABLATE2"):
		var t2 := 45
		print("   [消融2] 基线 %.2f ms/tick" % (await _bare_ticks(t2)))
		ZombieVisualBatch.skip_verify_probe = true
		print("   [消融2] 跳过 _verify -> %.2f ms/tick" % (await _bare_ticks(t2)))
		ZombieVisualBatch.skip_verify_probe = false
	if OS.has_environment("GOAL_FLOOR"):
		# 零逻辑地板：停掉 ctx 的物理回调，只留渲染 + 引擎。
		# 它决定"帧率的上限"——tick 优化到 0 也超不过这个数。
		_ctx.set_physics_process(false)
		for i in 4:
			await get_tree().process_frame
		var gpu_layer := _ctx.entity_root.get_node_or_null(GpuUnitAnim.LAYER_NAME) as GpuUnitAnim
		if OS.has_environment("GOAL_HIDE") and gpu_layer != null:
			gpu_layer.visible = false
			for i in 3:
				await get_tree().process_frame
		print("   [层] slots=%d visible_inst=%d" % [
			gpu_layer._slots.size() if gpu_layer != null else 0,
			_visible_inst(gpu_layer)])
		var f := await _sample(3.0)
		print("   [地板] 无逻辑帧 avg=%.2f p50=%.2f p95=%.2f -> %.0f fps  nodes=%d draw=%d" % [
			float(f["avg"]) / 1000.0, float(f["p50"]) / 1000.0, float(f["p95"]) / 1000.0,
			float(f["fps"]), Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
		_ctx.set_physics_process(true)
	if OS.has_environment("GOAL_STEP"):
		# 引擎真实物理回调的单步成本（与手动循环区分：含引擎调度 + 缓存状态）。
		BattleContext.reset_step_stats()
		BattleContext.step_probe = true
		var s0 := await _sample(3.0)
		BattleContext.step_probe = false
		var steps := BattleContext.stat_steps
		var usec := BattleContext.stat_usec
		print("   [真实步] %d 步 / %.2fs = %.1f 步/s，单步 %.2f ms，帧 %.2f ms（8 步上限 %.1f）" % [
			steps, 3.0, float(steps) / 3.0, float(usec) / 1000.0 / maxf(float(steps), 1.0),
			float(s0["avg"]) / 1000.0, float(s0["avg"]) / 1000.0])


## 消融：逐项关掉一段，量"这一段的边际成本"（每次都是从同一场战斗连续跑，
## 不重建场景；只用于排序，不能相加）。
func _ablate(label: String) -> void:
	var ticks := 45
	var base := await _bare_ticks(ticks)
	print("   [消融] 基线 %.2f ms/tick" % base)
	AttackComponent.probe_disable_strike = true
	print("   [消融] 关掉啃咬伤害 -> %.2f ms/tick" % (await _bare_ticks(ticks)))
	AttackComponent.probe_disable_strike = false
	var old_depth := BattleContext.depth_use_bucket
	BattleContext.depth_use_bucket = false
	print("   [消融] 深度排序走 of_kind 复制 -> %.2f ms/tick" % (await _bare_ticks(ticks)))
	BattleContext.depth_use_bucket = old_depth
	var vb := _ctx.visual_batch
	vb.set_enabled(false)
	print("   [消融] 关闭僵尸批（回逐单位视觉） -> %.2f ms/tick" % (await _bare_ticks(ticks)))
	vb.set_enabled(true)
	for i in 3:
		_ctx._physics_process(1.0 / 60.0)


func _bare_ticks(ticks: int) -> float:
	var t0 := Time.get_ticks_usec()
	for i in ticks:
		_ctx._physics_process(1.0 / 60.0)
	return float(Time.get_ticks_usec() - t0) / float(ticks) / 1000.0


func _print_stage(tag: String) -> void:
	var rows: Array = []
	for r in StageProbe.report():
		var raw_name := String(r[0])
		if not raw_name.begins_with(tag):
			continue
		rows.append([raw_name, float(r[1]) / 60.0 / 1000.0, int(r[2])])
	if rows.is_empty():
		return
	print("   [stage %s] 每 tick ms" % tag)
	for row in rows:
		print("     %-18s %7.3f ms/tick" % [String(row[0]), float(row[1])])


func _visible_inst(gpu_layer: GpuUnitAnim) -> int:
	if gpu_layer == null:
		return 0
	var n := 0
	for key in gpu_layer._slots.keys():
		n += int((gpu_layer._slots[key]["mm"] as MultiMesh).visible_instance_count)
	return n


func _teardown() -> void:
	if _battle != null and is_instance_valid(_battle):
		_battle.queue_free()
		_battle = null
	_ctx = null
	for i in 8:
		await get_tree().process_frame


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
