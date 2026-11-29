extends Node

## R4 · T29 push 分段成本 + T30/T31 强类型绑定与槽位局部性 A/B（开发期探针）。
##
## 三块内容：
##   1. **分段表**：`StageProbe` 在 push 内部按 8 段计时（记录获取 / 守卫 / 帧号 / 绑定 /
##      Transform / set_transform / custom 比较 / set_custom），并给出"空段"校准值；
##   2. **A/B**：v0 现状 → v1 `typed_frames` → v2 `typed+direct_ref` → v3 `typed+direct+slot_major`，
##      同进程、模式轮换、每次重建；
##   3. **输出等价**：同一单位、同一输入下四种方案的 Transform 与 custom data 逐实例比较。
##
## 运行（不要同时跑其它 Godot 进程）：
##   "D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --path . res://tools/_perf_r4_push.tscn
## 环境变量：PERF_R4P_N=1000  PERF_R4P_REPS=5  PERF_R4P_TICKS=120

const ZOMBIE_ID := &"zombie_basic"
const ZOMBIE_SPACING := 44.0

var _battle: Node = null
var _ctx: BattleContext = null
var _gpu: GpuUnitAnim = null


func _ready() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("== R4 push 分段与 A/B %s ==" % Time.get_datetime_string_from_system())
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
	if OS.has_environment("PERF_R4P_N"):
		n = maxi(1, int(OS.get_environment("PERF_R4P_N")))
	var reps: int = 5
	if OS.has_environment("PERF_R4P_REPS"):
		reps = maxi(1, int(OS.get_environment("PERF_R4P_REPS")))
	var ticks: int = 120
	if OS.has_environment("PERF_R4P_TICKS"):
		ticks = maxi(1, int(OS.get_environment("PERF_R4P_TICKS")))

	await _setup(n)
	await _stage_report()
	await _equivalence()
	await _push_ab_isolated(n, reps)

	print("\n== done ==")
	get_tree().quit(0)


# ------------------------------------------------------------------
# 1) 分段表
# ------------------------------------------------------------------

func _stage_report() -> void:
	print("\n---- T29 push 分段（N=%d，批量路径开启，60 tick）----" % _ctx.zombie_roster.count)
	_set_variant(0)
	_ctx.visual_batch.set_enabled(true)
	for i in 10:
		_ctx._physics_process(1.0 / 60.0)  # 预热
	StageProbe.reset()
	StageProbe.enabled = true
	var ticks := 60
	var t0 := Time.get_ticks_usec()
	for i in ticks:
		_ctx._physics_process(1.0 / 60.0)
	var wall_ms := float(Time.get_ticks_usec() - t0) / float(ticks) / 1000.0
	StageProbe.enabled = false
	var noop_ns := StageProbe.noop_cost_ns(20000)
	var rows := StageProbe.report()
	var push_calls := float(StageProbe._calls[StageProbe.P_TOTAL])
	var push_total_us := float(StageProbe._us[StageProbe.P_TOTAL])
	print("   wall=%7.3f ms/tick   push 调用=%.0f 次/tick   空段校准=%.1f ns/次" % [
		wall_ms, push_calls / float(ticks), noop_ns])
	print("   段                        µs/次(原始)   µs/次(扣校准)   占比")
	var push_per := 0.0
	if push_calls > 0.0:
		push_per = push_total_us / push_calls
	var order := [StageProbe.P_LOOKUP, StageProbe.P_GATE, StageProbe.P_FRAME, StageProbe.P_BIND,
		StageProbe.P_XF, StageProbe.P_SET_XF, StageProbe.P_CUSTOM_DIFF, StageProbe.P_SET_CUSTOM]
	var names := ["记录获取", "入口守卫", "帧号换算", "绑定取用", "Transform 组装",
		"set_instance_transform_2d", "custom 比较", "set_instance_custom_data"]
	for i in order.size():
		var slot: int = order[i]
		var per := StageProbe.per_call(slot)
		var adj := maxf(0.0, per - noop_ns / 1000.0)
		var pct := 0.0
		if push_per > 0.0:
			pct = per / push_per * 100.0
		print("   %-24s %7.3f      %7.3f     %5.1f%%" % [names[i], per, adj, pct])
	print("   %-24s %7.3f" % ["push 合计（含校准）", push_per])
	# 非分段路径的对照：直接量 push 本体（无 StageProbe）
	_set_variant(0)
	var units: Array = _collect_units()
	var rounds := 20
	for k in 3:
		for v in units:
			_gpu.push(v, v.current_anim_name, float(k) * 0.01, v._last_tint, false, -1)
	var t1 := Time.get_ticks_usec()
	for k in rounds:
		var tw := float(k + 1) * 0.013
		for v in units:
			_gpu.push(v, v.current_anim_name, tw, v._last_tint, false, -1)
	var per_unit := float(Time.get_ticks_usec() - t1) / float(rounds * units.size())
	print("   -- 直接 push（无分段计时，%d 单位，20 轮）%6.3f µs/单位" % [units.size(), per_unit])
	StageProbe.reset()


# ------------------------------------------------------------------
# 2) 输出等价
# ------------------------------------------------------------------

func _equivalence() -> void:
	print("\n---- T30/T31 输出等价（同一单位、同一输入，逐实例比较）----")
	var units := _collect_units()
	var mismatch_xf := 0
	var mismatch_custom := 0
	var compared := 0
	var variants := [0, 1, 2, 3]
	var t_fixed := 0.5123
	var tint_fixed := Color(0.9, 0.8, 0.7)
	for v in units:
		var u: Variant = _gpu._units.get(v)
		if u == null:
			continue
		var ref := u as GpuUnitAnim.UnitRef
		if ref.mm == null or ref.idx < 0:
			continue
		var xf0: Transform2D
		var c0: Color
		var base_xf: Transform2D
		var base_c: Color
		for k in variants:
			_set_variant(int(k))
			# 强制重写：把缓存打成不可能命中的值
			ref.frame = -12345.0
			ref.tint = Color(0.123, 0.456, 0.789)
			_gpu.push(v as VisualComponent, v.current_anim_name, t_fixed, tint_fixed, false, 7)
			var xf := ref.mm.get_instance_transform_2d(ref.idx)
			var c := ref.mm.get_instance_custom_data(ref.idx)
			if int(k) == 0:
				base_xf = xf
				base_c = c
			else:
				if xf != base_xf:
					mismatch_xf += 1
				if c != base_c:
					mismatch_custom += 1
		compared += 1
	print("   单位数=%d  Transform 不一致=%d  custom 不一致=%d" % [
		compared, mismatch_xf, mismatch_custom])
	print("   => %s" % ("PASS" if (mismatch_xf == 0 and mismatch_custom == 0) else "FAIL"))
	_set_variant(0)


# ------------------------------------------------------------------
# 3) A/B
# ------------------------------------------------------------------

## T30/T31 A/B：**隔离 push**（只跑 push，不跑 tick）——这是低噪声的主判据。
##
## 为什么不用整 tick 当主判据：1000 单位的整 tick 在重建场景之间有 4–5% 的漂移，
## 而 push 只占 tick 的 ~15%，要让"push 变化 10%"在整 tick 上显著，需要几十次重建。
## 隔离测量把被测对象单独拿出来，同一份场景、同一个进程、交替轮换。
func _push_ab_isolated(n: int, reps: int) -> void:
	print("\n---- T30/T31 隔离 push A/B（N=%d，%d 轮 × 20 次重复，交替轮换）----" % [n, reps])
	await _setup(n)
	_ctx.visual_batch.set_enabled(true)
	for i in 5:
		_ctx._physics_process(1.0 / 60.0)
	var units := _collect_units()
	print("   参与单位=%d  槽=%d" % [units.size(), _gpu._slots.size()])
	var names := ["v0 现状", "v1 +typed_frames", "v2 +direct_ref", "v3 +slot_major"]
	var acc: Array = [[], [], [], []]
	var rounds := 20
	for rep in reps:
		var order: Array = [0, 1, 2, 3]
		for k in rep % 4:
			order.append(order.pop_front())
		for k in order:
			_set_variant(int(k))
			for v in units:
				_gpu.push(v, v.current_anim_name, 0.0, v._last_tint, false, -1)
			var t0 := Time.get_ticks_usec()
			for r in rounds:
				var tw := float(r + 1) * 0.013
				for v in units:
					_gpu.push(v, v.current_anim_name, tw, v._last_tint, false, -1)
			var per := float(Time.get_ticks_usec() - t0) / float(rounds * units.size())
			acc[int(k)].append(per)
	print("   -- 每单位 push 耗时（µs）--")
	var base := _avg(acc[0])
	for k in 4:
		var vals: Array = acc[k]
		var a := _avg(vals)
		var delta := ""
		if k > 0 and base > 0.0:
			delta = "%+6.2f%%" % ((a - base) / base * 100.0)
		print("   %-16s avg=%6.3f p50=%6.3f min=%6.3f max=%6.3f %s" % [
			names[k], a, _pct(vals, 0.5), _min_val(vals), _max_val(vals), delta])
	_set_variant(0)


func _set_variant(k: int) -> void:
	GpuUnitAnim.use_typed_frames = (k >= 1)
	GpuUnitAnim.use_direct_ref = (k >= 2)
	ZombieVisualBatch.slot_major = (k >= 3)


func _collect_units() -> Array:
	var out: Array = []
	for e in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE):
		var z := e as ZombieBase
		if z == null or not is_instance_valid(z):
			continue
		var v: VisualComponent = z.visual
		if v != null and v._gpu_attached:
			out.append(v)
	return out


# ------------------------------------------------------------------

func _setup(n: int) -> void:
	_ctx.visual_batch.set_enabled(false)
	_ctx.zombie_system.mode = ZombieSystem.MODE_COMPONENT
	_set_variant(0)
	var old_gpu: Node = _ctx.entity_root.get_node_or_null(GpuUnitAnim.LAYER_NAME)
	if old_gpu != null:
		old_gpu.name = GpuUnitAnim.LAYER_NAME + "Old"
		old_gpu.queue_free()
	_gpu = null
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
		_ctx.spawn_zombie(ZOMBIE_ID, (i % lines) + 1, right + 60.0 + float(i / lines) * ZOMBIE_SPACING)
	for i in 4:
		await get_tree().process_frame
	_gpu = _ctx.entity_root.get_node_or_null(GpuUnitAnim.LAYER_NAME) as GpuUnitAnim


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
