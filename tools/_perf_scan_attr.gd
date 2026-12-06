extends Node

## 索敌路径归属探针（开发期，只读）。
##
## 要回答一个问题：`AttackComponent.scan()` 先查物理盒（Area2D 重叠）再退回格子数学，
## 最终目标到底是谁给出来的？如果物理盒几乎从不命中，它就是纯开销——
## 1000 僵尸每 50 ms 扫一次 ≈ 每 tick 660 次物理查询，可以整条删掉换成纯格子索引
## （参考实现 `PvzCellMap` 的车道索引就是这么做的，不查物理）。
##
## 负载两档：草坪外排队（走，不啃）与 已贴上植物（真在啃）。
## 运行：res://tools/_perf_scan_attr.tscn     PERF_SA_TICKS=180

const ZOMBIE_ID := &"zombie_basic"
const SPACING := 44.0

var _battle: Node = null
var _ctx: BattleContext = null
var _dt: float = 1.0 / float(Engine.physics_ticks_per_second)


func _ready() -> void:
	print("== 索敌路径归属 %s（tick=%d Hz）==" % [
		Time.get_datetime_string_from_system(), Engine.physics_ticks_per_second])
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_battle.start_battle([&"sunflower"] as Array[StringName])
	await get_tree().process_frame
	_battle.set_process(false)
	_ctx.set_physics_process(false)

	var ticks := 180
	if OS.has_environment("PERF_SA_TICKS"):
		ticks = maxi(1, int(OS.get_environment("PERF_SA_TICKS")))

	await _run("排队走（草坪外，不啃）", 1000, true, ticks)
	await _run("已贴上植物（真在啃）", 200, false, ticks)

	print("\n== done ==")
	get_tree().quit(0)


func _run(label: String, n: int, outside: bool, ticks: int) -> void:
	print("\n---- %s：僵尸=%d ----" % [label, n])
	await _setup(n, outside)
	AttackComponent.reset_scan_stats()
	AttackComponent.count_scan = true
	var t0 := Time.get_ticks_usec()
	for i in ticks:
		_ctx._physics_process(_dt)
	var ms := float(Time.get_ticks_usec() - t0) / float(ticks) / 1000.0
	AttackComponent.count_scan = false

	var scans := AttackComponent.stat_scans
	print("   tick=%.3f ms   scan 次数=%d（%.0f/tick）" % [ms, scans, float(scans) / float(ticks)])
	if scans > 0:
		print("   物理盒命中=%d（%.1f%%）  格子数学命中=%d（%.1f%%）  空扫=%d（%.1f%%）" % [
			AttackComponent.stat_phys_hit,
			100.0 * float(AttackComponent.stat_phys_hit) / float(scans),
			AttackComponent.stat_math_hit,
			100.0 * float(AttackComponent.stat_math_hit) / float(scans),
			AttackComponent.stat_none,
			100.0 * float(AttackComponent.stat_none) / float(scans)])


## 重建负载。`outside = true` 放在草坪外排队（保持 walk 稳态）；
## `false` 放在植物身上（进入 eat，真在啃）。
func _setup(n: int, outside: bool) -> void:
	_ctx.visual_batch.release_all()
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
		var x: float = right + 60.0 + float(i / lines) * SPACING if outside \
			else _ctx.grid.lawn_left() + 40.0 + float(i % 9) * _ctx.grid.cell_size.x
		_ctx.spawn_zombie(ZOMBIE_ID, (i % lines) + 1, x)
	for i in 4:
		await get_tree().process_frame
