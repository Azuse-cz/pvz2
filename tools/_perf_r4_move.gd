extends Node

## R4 · T32 MoveComponent 子路径成本拆解（开发期探针，不进游戏）。
##
## 把 `move.tick()` 按真实代码顺序切成 8 段（入口 / boost / 动画名 / 地面采样 /
## 步幅标定 / 位置写入 / 速度平滑 / 格位同步 / 失败线），并在**多种负载**下测：
##   walk      : 草坪外排队、持续行走（off-lawn boost 生效）
##   knockback : 同上但每只挂一次击退
##   eating    : 站在植物身上啃食（move 已 stop，只剩击退分支）
##   lawn      : 草坪内行走（无 boost）
##
## 运行（不要同时跑其它 Godot 进程）：
##   "D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --path . res://tools/_perf_r4_move.tscn
## 环境变量：PERF_R4M_N=1000  PERF_R4M_TICKS=60

const ZOMBIE_ID := &"zombie_basic"
const ZOMBIE_SPACING := 44.0
var _dt: float = 1.0 / float(Engine.physics_ticks_per_second)

var _battle: Node = null
var _ctx: BattleContext = null


func _ready() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("== R4 Move 分段 %s ==" % Time.get_datetime_string_from_system())
	print("   engine=%s  gpu=%s" % [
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

	var n: int = 1000
	if OS.has_environment("PERF_R4M_N"):
		n = maxi(1, int(OS.get_environment("PERF_R4M_N")))
	var ticks: int = 60
	if OS.has_environment("PERF_R4M_TICKS"):
		ticks = maxi(1, int(OS.get_environment("PERF_R4M_TICKS")))

	for load in ["walk", "lawn", "knockback", "eating"]:
		await _run(String(load), n, ticks)

	print("\n== done ==")
	get_tree().quit(0)


func _run(load: String, n: int, ticks: int) -> void:
	await _setup(n, load)
	# 预热（不计入）：让 boost / 标定 / 动画名缓存进入稳态
	for i in 10:
		_ctx._physics_process(_dt)
	MoveComponent.reset_branch_stats()
	StageProbe.reset()
	StageProbe.move_enabled = true
	var t0 := Time.get_ticks_usec()
	for i in ticks:
		_ctx._physics_process(_dt)
	var wall := float(Time.get_ticks_usec() - t0) / float(ticks) / 1000.0
	StageProbe.move_enabled = false
	var zc: int = _ctx.zombie_roster.count
	var noop := StageProbe.noop_cost_ns(20000)
	print("\n---- 负载 [%s]  僵尸=%d  wall=%7.3f ms/tick  空段=%.0f ns ----" % [
		load, zc, wall, noop])
	print("   分支命中/帧：地面=%d 速度驱动=%d boost=%d 击退=%d 跨格=%d" % [
		int(MoveComponent.stat_ground / ticks), int(MoveComponent.stat_speed / ticks),
		int(MoveComponent.stat_boost / ticks), int(MoveComponent.stat_knock / ticks),
		int(MoveComponent.stat_cross / ticks)])
	var total := StageProbe.per_call(StageProbe.M_TOTAL)
	print("   段                  µs/次(原始)  µs/次(扣校准)  µs/单位 占比")
	var segs := [
		[StageProbe.M_ENTRY, "入口/击退"],
		[StageProbe.M_BOOST, "off-lawn boost"],
		[StageProbe.M_ANIM, "动画名/重标定"],
		[StageProbe.M_GROUND, "地面采样"],
		[StageProbe.M_CAL, "步幅标定"],
		[StageProbe.M_WRITE, "位置写入"],
		[StageProbe.M_SPEED, "速度平滑"],
		[StageProbe.M_GRID, "格位同步"],
		[StageProbe.M_HOME, "失败线"],
	]
	var sum := 0.0
	for s in segs:
		var slot: int = s[0]
		var per := StageProbe.per_call(slot)
		var adj := maxf(0.0, per - noop / 1000.0)
		var calls := float(StageProbe._calls[slot])
		var per_unit_ms := per * calls / float(ticks) / 1000.0
		sum += per * calls
		var pct := 0.0
		if total > 0.0:
			pct = per / total * 100.0
		print("   %-18s %7.3f      %7.3f      %7.3f  %5.1f%%" % [
			String(s[1]), per, adj, per_unit_ms, pct])
	print("   %-18s %7.3f   （调用/帧=%.0f）" % [
		"move 合计", total, float(StageProbe._calls[StageProbe.M_TOTAL]) / float(ticks)])
	print("   注：各段为**互斥**分段（同一 tick 内只命中一条分支），可直接相加。")
	StageProbe.move_enabled = false


func _setup(n: int, load: String) -> void:
	_ctx.visual_batch.set_enabled(false)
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
	for i in n:
		var x: float = right + 60.0 + float(i / lines) * ZOMBIE_SPACING
		if load == "eating":
			x = right - 20.0 - float(i / lines) * ZOMBIE_SPACING
		elif load == "lawn":
			x = right - 300.0 - float(i % 40) * 4.0
		var z := _ctx.spawn_zombie(ZOMBIE_ID, (i % lines) + 1, x)
		if z == null:
			continue
		if load == "knockback" and z.move != null:
			z.move.push(128.0)
	for i in 4:
		await get_tree().process_frame
