extends Node

## M2 · 视觉批两种模式的同进程 A/B（开发期探针）。
##
## 为什么必须是同进程 A/B：跨运行漂移实测 3–6%，会盖掉 10% 以下的真实差值
## （见 `docs/PROJECT_STATE.md` §5.3）。这里每档重建场景、**交替模式顺序**，
## 同一进程内配对比较。
##
## 模式：
##   CALL = `ZombieVisualBatch.MODE_CALL`，逐单位 `tick_batched()`（M2 之前）
##   SOA  = `ZombieVisualBatch.MODE_SOA`，数组批（生产默认）
##
## 负载与 `_perf_r6_k0` 相同：`level_1` 的 45 株预置向日葵 + N 只 `zombie_basic`
## 在草坪外排队（不啃植物、状态稳定），载体 FX = 0。
##
## 运行：res://tools/_perf_m2_ab.tscn      PERF_M2AB_REPS=5

const ZOMBIE_ID := &"zombie_basic"
const SPACING := 44.0
const TICKS := 120

## 手动步长 = 引擎当前逻辑步长（逻辑步长在 `project.godot`，30 Hz）。
var _dt: float = 1.0 / float(Engine.physics_ticks_per_second)

var _battle: Node = null
var _ctx: BattleContext = null


func _ready() -> void:
	print("== M2 视觉批 A/B %s ==" % Time.get_datetime_string_from_system())
	print("   engine=%s" % Engine.get_version_info()["string"])
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_battle.start_battle([&"sunflower"] as Array[StringName])
	await get_tree().process_frame
	_battle.set_process(false)
	_ctx.set_physics_process(false)

	var reps := 5
	if OS.has_environment("PERF_M2AB_REPS"):
		reps = maxi(1, int(OS.get_environment("PERF_M2AB_REPS")))

	await _run("1000 僵尸 + 45 植物", 1000, reps)
	await _run("100 僵尸 + 45 植物", 100, reps)
	print("\n== done ==")
	get_tree().quit(0)


func _run(label: String, n: int, reps: int) -> void:
	print("\n---- %s（%d 次重建，交替模式顺序）----" % [label, reps])
	var acc: Dictionary = {"CALL": [], "SOA": []}
	for rep in reps:
		var order: Array = ["CALL", "SOA"] if rep % 2 == 0 else ["SOA", "CALL"]
		var line := ""
		for m in order:
			await _setup(n)
			ZombieVisualBatch.mode = ZombieVisualBatch.MODE_CALL if m == "CALL" else ZombieVisualBatch.MODE_SOA
			ZombieVisualBatch.prof = OS.has_environment("PERF_M2AB_PROF")
			ZombieVisualBatch.reset_prof()
			var t0 := Time.get_ticks_usec()
			for i in TICKS:
				_ctx._physics_process(_dt)
			var ms := float(Time.get_ticks_usec() - t0) / float(TICKS) / 1000.0
			(acc[m] as Array).append(ms)
			line += "  %s=%7.3f" % [m, ms]
			if ZombieVisualBatch.prof and m == "SOA":
				line += " (admit=%.2f adv=%.2f ms drops=%d appends=%d n=%d)" % [
					float(ZombieVisualBatch.stat_admit_usec) / float(TICKS) / 1000.0,
					float(ZombieVisualBatch.stat_advance_usec) / float(TICKS) / 1000.0,
					ZombieVisualBatch.stat_drops, ZombieVisualBatch.stat_appends,
					_ctx.visual_batch.batched_last]
		print("   rep%d%s" % [rep, line])
	var base := _avg(acc["CALL"])
	for m in ["CALL", "SOA"]:
		var v: Array = acc[m]
		var d := ""
		if m == "SOA" and base > 0.0:
			d = "  %+6.2f%%" % ((_avg(v) - base) / base * 100.0)
		print("   %-4s avg=%7.3f p50=%7.3f min=%7.3f max=%7.3f std=%6.3f%s" % [
			m, _avg(v), _pct(v, 0.5), _min(v), _max(v), _std(v, _avg(v)), d])


## 重建一场干净的战斗负载（每档必须重建：同场景连跑会一路变慢，见性能文档 §6）。
func _setup(n: int) -> void:
	ZombieVisualBatch.mode = ZombieVisualBatch.MODE_CALL
	# 必须先清空 SoA 数组：上一档的单位正被销毁，数组里留着的引用会变成失效对象，
	# 下一档每 tick 都要逐个判失效再丢（实测 1000 单位多 6ms/tick）。
	_ctx.visual_batch.release_all()
	_ctx.visual_batch.set_enabled(ZombieVisualBatch.DEFAULT_ENABLED)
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
	seed(777)
	for entry in (_ctx.level.pre_plants if _ctx.level != null else []):
		if entry != null:
			_ctx.spawn_plant(entry.plant_id, entry.cell, false)
	var right: float = _ctx.grid.lawn_right()
	var lines: int = _ctx.grid.rows
	for i in n:
		_ctx.spawn_zombie(ZOMBIE_ID, (i % lines) + 1, right + 60.0 + float(i / lines) * SPACING)
	for i in 4:
		await get_tree().process_frame


func _avg(a: Array) -> float:
	var s := 0.0
	for v in a:
		s += float(v)
	return s / maxf(a.size(), 1)


func _std(a: Array, mean: float) -> float:
	var s := 0.0
	for v in a:
		var d := float(v) - mean
		s += d * d
	return sqrt(s / maxf(a.size(), 1))


func _pct(a: Array, p: float) -> float:
	var b := a.duplicate()
	b.sort()
	if b.is_empty():
		return 0.0
	return float(b[clampi(int(float(b.size()) * p), 0, b.size() - 1)])


func _min(a: Array) -> float:
	var m := INF
	for v in a:
		m = minf(m, float(v))
	return m if m < INF else 0.0


func _max(a: Array) -> float:
	var m := -INF
	for v in a:
		m = maxf(m, float(v))
	return m if m > -INF else 0.0
