extends Node

## T43 / T44 验证探针（开发期，不进游戏）：
##   1) **执行记录等价性**：每个实体的 `_run_order` 必须是 `_tick_order` 的有序子序列
##      （同一实例、相对顺序不变），且省略的组件只能是空 tick 的四个；
##   2) **old/new A/B**：同一份代码里切换 `EntityBase.dispatch_mode`，四档 bare tick。
##
## 运行（开窗口）：
##   "D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --path . res://tools/_perf_dispatch_ab.tscn
## 环境变量：
##   PERF_AB_TIERS=100,300,500,1000   PERF_AB_REPS=5   PERF_AB_TICKS=120

const ZOMBIE_SPACING := 44.0
const EMPTY_TICK_IDS: Array = [&"health", &"armor", &"attack", &"damage_stage"]

var _battle: Node = null
var _ctx: BattleContext = null


func _ready() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("== T43/T44 dispatch A/B %s ==" % Time.get_datetime_string_from_system())
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_battle.start_battle([&"sunflower"] as Array[StringName])
	await get_tree().process_frame
	_battle.set_process(false)
	_ctx.set_physics_process(false)
	for i in 10:
		await get_tree().process_frame

	await _check_plan_equivalence()

	var ticks: int = _env_int("PERF_AB_TICKS", 120)
	var reps: int = _env_int("PERF_AB_REPS", 5)
	var tiers: Array = _tiers()
	var modes: Array = [EntityBase.MODE_GENERIC, EntityBase.MODE_COMPACT]
	print("\n---- old/compact A/B（bare tick，%d ticks/次，%d 次重建）----" % [ticks, reps])
	var acc: Dictionary = {}
	for n in tiers:
		acc[int(n)] = [[], []]
	for rep in reps:
		# 轮换模式顺序，避免"第一个测的模式"吃到场景暖机偏差。
		var order: Array = [0, 1]
		if rep % 2 == 1:
			order = [1, 0]
		for n in tiers:
			for mi in order:
				await _setup({&"zombie_basic": int(n)})
				EntityBase.dispatch_mode = int(modes[int(mi)])
				var t0: int = Time.get_ticks_usec()
				for i in ticks:
					_ctx._physics_process(1.0 / 60.0)
				var ms: float = float(Time.get_ticks_usec() - t0) / float(ticks) / 1000.0
				((acc[int(n)] as Array)[int(mi)] as Array).append(ms)
	EntityBase.dispatch_mode = EntityBase.MODE_COMPACT

	print("\n档位    generic avg/p50/std      compact avg/p50/std      Δavg      Δp50")
	for n in tiers:
		var rows: Array = acc[int(n)]
		var g: Array = rows[0]
		var c: Array = rows[1]
		var ga: float = _avg(g)
		var ca: float = _avg(c)
		print("%-6d %6.3f/%6.3f/%.3f  %6.3f/%6.3f/%.3f  %+7.2f%%  %+7.2f%%" % [
			int(n), ga, _pct(g, 0.5), _std(g, ga), ca, _pct(c, 0.5), _std(c, ca),
			(ca - ga) / ga * 100.0 if ga > 0.0 else 0.0,
			(_pct(c, 0.5) - _pct(g, 0.5)) / _pct(g, 0.5) * 100.0 if _pct(g, 0.5) > 0.0 else 0.0])

	print("\n== done ==")
	get_tree().quit(0)


# ------------------------------------------------------------------
# 1) 执行记录等价性
# ------------------------------------------------------------------

func _check_plan_equivalence() -> void:
	print("\n---- T43 执行记录等价性 ----")
	var cases: Array = [
		{&"zombie_basic": 2},
		{&"zombie_newspaper": 2},
		{&"zombie_cone": 2},
	]
	var fails: int = 0
	var checked: int = 0
	for mix in cases:
		await _setup(mix)
		for e in _ctx.registry.all():
			if e == null or not is_instance_valid(e):
				continue
			var eb := e as EntityBase
			if eb == null:
				continue
			checked += 1
			if not _is_ordered_subsequence(eb):
				fails += 1
				print("   FAIL 执行记录不是 _tick_order 的有序子序列：%s" % eb.name)
		_print_one_plan(mix)
	print("   对照：实体=%d 不一致=%d -> %s" % [checked, fails, "PASS" if fails == 0 else "FAIL"])


## `_run_order` 的每一项必须按顺序出现在 `_tick_order` 里（同一实例），
## 且 `_tick_order` 里被省略的只能是空 tick 组件。
func _is_ordered_subsequence(eb: EntityBase) -> bool:
	var j: int = 0
	for i in eb._tick_order.size():
		var c: ComponentBase = eb._tick_order[i]
		if j < eb._run_order.size() and eb._run_order[j] == c:
			j += 1
			continue
		if not EMPTY_TICK_IDS.has(c.component_id):
			return false
	return j == eb._run_order.size()


func _print_one_plan(mix: Dictionary) -> void:
	var plant_txt: String = ""
	var zombie_txt: String = ""
	for e in _ctx.registry.all():
		var eb := e as EntityBase
		if eb == null:
			continue
		if plant_txt.is_empty() and eb is PlantBase:
			plant_txt = "%s[%s]->run[%s]" % [eb.name, _ids(eb._tick_order), _ids(eb._run_order)]
		elif zombie_txt.is_empty() and eb is ZombieBase:
			zombie_txt = "%s[%s]->run[%s]" % [eb.name, _ids(eb._tick_order), _ids(eb._run_order)]
	print("   %s -> plant %s | zombie %s" % [str(mix.keys()), plant_txt, zombie_txt])


func _ids(arr: Array[ComponentBase]) -> String:
	var out: PackedStringArray = PackedStringArray()
	for c in arr:
		out.append(String(c.component_id))
	return ",".join(out)


# ------------------------------------------------------------------
# 场景搭建（与 T42 探针同源）
# ------------------------------------------------------------------

func _setup(zombie_counts: Dictionary) -> void:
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
	for type_id in zombie_counts.keys():
		var count: int = int(zombie_counts[type_id])
		for i in count:
			var line: int = (i % lines) + 1
			var x: float = right + 60.0 + float(i / lines) * ZOMBIE_SPACING
			_ctx.spawn_zombie(StringName(type_id), line, x)
	for i in 3:
		await get_tree().process_frame


func _env_int(key: String, fallback: int) -> int:
	if OS.has_environment(key):
		return int(OS.get_environment(key))
	return fallback


func _tiers() -> Array:
	if OS.has_environment("PERF_AB_TIERS"):
		var out: Array = []
		for s in OS.get_environment("PERF_AB_TIERS").split(",", false):
			out.append(int(s))
		return out
	return [100, 300, 500, 1000]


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
