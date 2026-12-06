extends Node

## T42 组件级 / 状态机级成本细分（开发期探针，不进游戏）。
##
## 回答的问题：第二轮报告里 `ent 组件 32.562 ms` 是聚合值，具体分给哪个组件？
##
## 运行（开窗口，与 `_perf_bench` 同一条渲染路径）：
##   "D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --path . res://tools/_perf_dispatch_profile.tscn
##
## 可选环境变量：
##   PERF_DP_TIERS=100,300,500,1000   只跑指定档
##   PERF_DP_REPS=5                   每档重复次数
##   PERF_DP_TYPES=0                  跳过"按僵尸类型"的那组
##
## 口径：
## - **bare**：`comp_profiling=false` 的整段 tick 成本（与 `_perf_bench` 同口径）；
## - **profiled**：`comp_profiling=true` + `PerfProbe.enabled=true`，
##   每个组件多两次 `Time.get_ticks_usec()`；
## - 组件 `µs/次(校正)` = 原值 − **空组件下限**（`health` 的 tick 是空函数，
##   只剩分发 + 计时器开销），用来把计时器成本从业务逻辑里剥掉；
## - 计时器成本按"调用次数"均摊，不看单档总差（总差里还有 PerfProbe 分段开销）。
##
## 不改执行顺序、不改 `enabled`、不改 tick 频率、不改负载内容：
## 只替换"计时分支开/关"，每个组件每 tick 仍然只 tick 一次。

const ZOMBIE_SPACING := 44.0
const BARE_TICKS := 120
const PROBE_TICKS := 60
const TICKS_FOR_TYPES := [300]

## 手动步长 = 引擎当前逻辑步长（project.godot，30 Hz）。
var _dt: float = 1.0 / float(Engine.physics_ticks_per_second)

var _battle: Node = null
var _ctx: BattleContext = null


func _ready() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("== T42 组件级剖析 %s ==" % Time.get_datetime_string_from_system())
	print("   engine=%s  gpu=%s  window=%s" % [
		Engine.get_version_info()["string"], RenderingServer.get_video_adapter_name(),
		DisplayServer.window_get_size()])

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

	var reps: int = _reps()
	var tiers: Array = _tiers()
	print("\n---- 分档（45 向日葵 + N 普通僵尸，每档 %d 次重建）----" % reps)
	for n in tiers:
		await _run_scale(int(n), reps)

	if not OS.has_environment("PERF_DP_TYPES"):
		var types: Array = [&"zombie_basic", &"zombie_cone", &"zombie_newspaper"]
		print("\n---- 按僵尸类型（45 向日葵 + 300 只同类僵尸，每型 3 次重建）----")
		for t in types:
			await _run_type(t, int(TICKS_FOR_TYPES[0]), 3)

	print("\n== done ==")
	get_tree().quit(0)


func _reps() -> int:
	if OS.has_environment("PERF_DP_REPS"):
		return maxi(1, int(OS.get_environment("PERF_DP_REPS")))
	return 5


func _tiers() -> Array:
	if OS.has_environment("PERF_DP_TIERS"):
		var out: Array = []
		for s in OS.get_environment("PERF_DP_TIERS").split(",", false):
			out.append(int(s))
		return out
	return [100, 300, 500, 1000]


# ------------------------------------------------------------------
# 分档扫
# ------------------------------------------------------------------

func _run_scale(n: int, reps: int) -> void:
	var bare_vals: Array = []
	var prof_vals: Array = []
	var acc: Dictionary = {}
	var sections: Dictionary = {}
	var sec_calls: Dictionary = {}
	var inventory_count: Dictionary = {}
	var inventory_ids: Dictionary = {}

	for rep in reps:
		await _setup({&"zombie_basic": n})
		if rep == 0:
			_collect_inventory(inventory_count, inventory_ids)

		# 1) bare（与 _perf_bench 完全一致）
		var t0: int = Time.get_ticks_usec()
		for i in BARE_TICKS:
			_ctx._physics_process(_dt)
		bare_vals.append(float(Time.get_ticks_usec() - t0) / float(BARE_TICKS) / 1000.0)

		# 2) profiled
		PerfProbe.reset()
		PerfProbe.comp_reset()
		PerfProbe.enabled = true
		PerfProbe.comp_profiling = true
		var t1: int = Time.get_ticks_usec()
		for i in PROBE_TICKS:
			_ctx._physics_process(_dt)
		var prof_ms: float = float(Time.get_ticks_usec() - t1) / float(PROBE_TICKS) / 1000.0
		PerfProbe.comp_profiling = false
		PerfProbe.enabled = false
		prof_vals.append(prof_ms)

		var snap: Dictionary = PerfProbe.comp_snapshot()
		for k in snap.keys():
			var row: Array = acc.get(k, [0, 0, 0])
			var r: Array = snap[k]
			acc[k] = [int(row[0]) + int(r[0]), int(row[1]) + int(r[1]), int(row[2]) + int(r[2])]
		var sec: Dictionary = PerfProbe.snapshot()
		for k in sec.keys():
			var sr: Array = sec[k]
			sections[k] = float(sections.get(k, 0.0)) + float(sr[0]) / float(PROBE_TICKS) / 1000.0
			sec_calls[k] = float(sec_calls.get(k, 0.0)) + float(sr[1]) / float(PROBE_TICKS)

	var bare_avg: float = _avg(bare_vals)
	var bare_std: float = _std(bare_vals, bare_avg)
	var prof_avg: float = _avg(prof_vals)
	print("\n-- [N=%d] bare=%.3f ms/tick (std=%.3f)  profiled=%.3f  (差=%.3f，含分段+计时器)" % [
		n, bare_avg, bare_std, prof_avg, prof_avg - bare_avg])
	print("   [构成] %s" % _inventory_text(inventory_count, inventory_ids))
	_print_component_table(acc, reps * PROBE_TICKS, bare_avg)
	_print_sections(sections, sec_calls, reps, prof_avg)


func _run_type(type_id: StringName, n: int, reps: int) -> void:
	var acc: Dictionary = {}
	var prof_vals: Array = []
	var bare_vals: Array = []
	var sections: Dictionary = {}
	var sec_calls: Dictionary = {}
	var inventory_count: Dictionary = {}
	var inventory_ids: Dictionary = {}

	for rep in reps:
		await _setup({type_id: n})
		if rep == 0:
			_collect_inventory(inventory_count, inventory_ids)
		var t0: int = Time.get_ticks_usec()
		for i in BARE_TICKS:
			_ctx._physics_process(_dt)
		bare_vals.append(float(Time.get_ticks_usec() - t0) / float(BARE_TICKS) / 1000.0)

		PerfProbe.reset()
		PerfProbe.comp_reset()
		PerfProbe.enabled = true
		PerfProbe.comp_profiling = true
		var t1: int = Time.get_ticks_usec()
		for i in PROBE_TICKS:
			_ctx._physics_process(_dt)
		var prof_ms: float = float(Time.get_ticks_usec() - t1) / float(PROBE_TICKS) / 1000.0
		PerfProbe.comp_profiling = false
		PerfProbe.enabled = false
		prof_vals.append(prof_ms)

		var snap: Dictionary = PerfProbe.comp_snapshot()
		for k in snap.keys():
			var row: Array = acc.get(k, [0, 0, 0])
			var r: Array = snap[k]
			acc[k] = [int(row[0]) + int(r[0]), int(row[1]) + int(r[1]), int(row[2]) + int(r[2])]
		var sec: Dictionary = PerfProbe.snapshot()
		for k in sec.keys():
			var sr: Array = sec[k]
			sections[k] = float(sections.get(k, 0.0)) + float(sr[0]) / float(PROBE_TICKS) / 1000.0
			sec_calls[k] = float(sec_calls.get(k, 0.0)) + float(sr[1]) / float(PROBE_TICKS)

	var bare_avg: float = _avg(bare_vals)
	var prof_avg: float = _avg(prof_vals)
	print("\n-- [类型 %s × %d] bare=%.3f ms/tick  profiled=%.3f" % [
		String(type_id), n, bare_avg, prof_avg])
	print("   [构成] %s" % _inventory_text(inventory_count, inventory_ids))
	_print_component_table(acc, reps * PROBE_TICKS, bare_avg)


# ------------------------------------------------------------------
# 报表
# ------------------------------------------------------------------

func _print_component_table(acc: Dictionary, total_ticks: int, base_ms: float) -> void:
	var floor_us: float = 0.0
	if acc.has("health"):
		var h: Array = acc["health"]
		if int(h[1]) > 0:
			floor_us = float(h[0]) / float(h[1])

	var rows: Array = []
	for k in acc.keys():
		var r: Array = acc[k]
		var calls: int = int(r[1])
		var usec: int = int(r[0])
		if calls <= 0:
			rows.append([String(k), 0.0, 0.0, 0.0, 0.0, 0.0, float(r[2]) / float(total_ticks)])
			continue
		var per_call: float = float(usec) / float(calls)
		var per_tick_ms: float = float(usec) / float(total_ticks) / 1000.0
		# 占比以 **bare** 为分母：profiled 里含探针自身开销，不能当分母。
		var pct: float = per_tick_ms / base_ms * 100.0 if base_ms > 0.0 else 0.0
		rows.append([String(k), per_call, per_call - floor_us, per_tick_ms, pct,
			float(calls) / float(total_ticks), float(r[2]) / float(total_ticks)])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return float(a[3]) > float(b[3]))

	print("   组件             µs/次   校正后   ms/tick   占比   调用/帧  跳过/帧")
	for row in rows:
		print("   %-14s %7.3f  %7.3f  %7.3f  %5.1f%%  %7.2f  %7.2f" % [
			String(row[0]), float(row[1]), float(row[2]), float(row[3]), float(row[4]),
			float(row[5]), float(row[6])])
	print("   （空组件下限 = Health 的 tick 为空函数：%.3f µs/次，已从「校正后」扣除）" % floor_us)


func _print_sections(sections: Dictionary, calls: Dictionary, reps: int, base_ms: float) -> void:
	var rows: Array = []
	for k in sections.keys():
		var ms: float = float(sections[k]) / float(reps)
		var pct: float = ms / base_ms * 100.0 if base_ms > 0.0 else 0.0
		rows.append([String(k), ms, pct, float(calls.get(k, 0.0)) / float(reps)])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return float(a[1]) > float(b[1]))
	print("   分段（含式，禁止相加）")
	for row in rows:
		print("     %-22s %7.3f ms/tick  %5.1f%%  调用=%.0f" % [
			String(row[0]), float(row[1]), float(row[2]), float(row[3])])


func _inventory_text(count: Dictionary, ids: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for k in count.keys():
		var name_list: Array = ids.get(k, [])
		var joined: String = ", ".join(PackedStringArray(name_list))
		parts.append("%s×%d{%s}" % [String(k), int(count[k]), joined])
	return "  ".join(parts)


# ------------------------------------------------------------------
# 场景搭建
# ------------------------------------------------------------------

## 清场 -> 预置 45 株植物 -> 按 {zombie_id: 数量} 在草坪右外侧排队。
## 与 `_perf_bench._setup` 同源；这里不重建 GPU 图层（不影响组件成本）。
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


func _collect_inventory(count: Dictionary, ids: Dictionary) -> void:
	for e in _ctx.registry.all():
		if e == null or not is_instance_valid(e):
			continue
		var eb := e as EntityBase
		if eb == null:
			continue
		var key: String = String(eb.kind_tag)
		if eb is CharacterBase:
			var cb := eb as CharacterBase
			if cb.data != null:
				key = String(cb.data.id)
		count[key] = int(count.get(key, 0)) + 1
		if not ids.has(key):
			var names: Array = []
			for c in eb._tick_order:
				names.append(String(c.component_id) + ("" if c.enabled else "*"))
			ids[key] = names


# ------------------------------------------------------------------
# 小工具
# ------------------------------------------------------------------

func _avg(a: Array) -> float:
	var s := 0.0
	for v in a:
		s += float(v)
	return s / maxf(a.size(), 1)


func _std(a: Array, mean: float) -> float:
	if a.size() <= 1:
		return 0.0
	var s := 0.0
	for v in a:
		var d := float(v) - mean
		s += d * d
	return sqrt(s / float(a.size()))
