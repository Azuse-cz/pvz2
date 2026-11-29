extends Node

## Round3 T22 / T23 / T25 A/B 探针（开发期，不进游戏）。
##
## 同进程、同负载、**模式轮换**比较四条执行路径：
##
##   M0  原组件分发（`ctx._tick_kind` → `EntityBase.tick` → `_run_order`）          基线
##   M1  原组件分发 + 视觉批量（`ZombieVisualBatch`）
##   M2  集中直调（`ZombieSystem`，缓存强类型引用）
##   M3  集中直调 + 视觉批量
##
## 同时做：
##   - **状态等价性**：同 tick 数后逐单位比较 `x / _sa_time / _sa_frame / walk_scale /
##     moving`，报最大绝对差与不一致项数（同代码两次跑也会差，所以先跑两遍 M0 当噪声底）；
##   - **T25 深度排序**：`of_kind`（复制）vs `bucket_of`（不复制）交替计时，并比较 z_index 结果。
##
## 运行：
##   "D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --path . res://tools/_perf_r3_ab.tscn
## 环境变量：
##   PERF_AB_N=1000      僵尸数
##   PERF_AB_REPS=3      每模式重建次数
##   PERF_AB_TICKS=120   每次重建后 tick 数

const ZOMBIE_ID := &"zombie_basic"
const ZOMBIE_SPACING := 44.0

var _battle: Node = null
var _ctx: BattleContext = null
var _gpu: GpuUnitAnim = null


func _ready() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("== R3 A/B %s ==" % Time.get_datetime_string_from_system())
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
	if OS.has_environment("PERF_AB_N"):
		n = maxi(1, int(OS.get_environment("PERF_AB_N")))
	var reps: int = 3
	if OS.has_environment("PERF_AB_REPS"):
		reps = maxi(1, int(OS.get_environment("PERF_AB_REPS")))
	var ticks: int = 120
	if OS.has_environment("PERF_AB_TICKS"):
		ticks = maxi(1, int(OS.get_environment("PERF_AB_TICKS")))

	# 只跑等价性：`PERF_AB_EQ_ONLY=1`（省掉 12 次重建，1 分钟内出结论）。
	if OS.has_environment("PERF_AB_EQ_ONLY"):
		await _setup(n)
		_apply_mode(1)
		for i in 5:
			_ctx._physics_process(1.0 / 60.0)
		_equivalence(0)
		print("\n== done ==")
		get_tree().quit(0)
		return

	print("\n---- 执行路径 A/B（N=%d，每模式 %d 次重建，每次 %d tick）----" % [n, reps, ticks])
	var names := ["M0 原组件分发", "M1 组件+视觉批量", "M2 集中直调", "M3 直调+视觉批量"]
	var acc: Array = [[], [], [], []]
	var fp_ref: PackedFloat64Array = PackedFloat64Array()
	var fp_noise: PackedFloat64Array = PackedFloat64Array()
	var diffs: Array = [["-", 0, 0.0], ["-", 0, 0.0], ["-", 0, 0.0], ["-", 0, 0.0]]
	for rep in reps:
		# 模式顺序每轮轮换，抵消"先跑的先受缓存/温度影响"。
		var order: Array = [0, 1, 2, 3]
		for k in rep % 4:
			order.append(order.pop_front())
		for m in order:
			await _setup(n)
			_apply_mode(int(m))
			var t0 := Time.get_ticks_usec()
			for i in ticks:
				_ctx._physics_process(1.0 / 60.0)
			var ms := float(Time.get_ticks_usec() - t0) / float(ticks) / 1000.0
			acc[int(m)].append(ms)
			var fp := _fingerprint()
			if int(m) == 0:
				if fp_ref.is_empty():
					fp_ref = fp
				elif fp_noise.is_empty():
					# 同一模式（M0）第二次 → 这就是"同代码重复跑"的噪声底。
					fp_noise = fp
					diffs[0] = _diff("M0 vs M0（噪声底）", fp_ref, fp)
			elif not fp_ref.is_empty():
				diffs[int(m)] = _diff(String(names[int(m)]), fp_ref, fp)
			print("   rep%d  %-18s %7.3f ms/tick  (僵尸=%d 批=%d/%d 直调=%d/%d)" % [
				rep, names[int(m)], ms, _ctx.zombie_roster.count,
				_ctx.visual_batch.batched_last, _ctx.visual_batch.fallback_last,
				_ctx.zombie_system.fast_last, _ctx.zombie_system.slow_last])

	print("\n---- 汇总（ms/tick）----")
	var base_avg := _avg(acc[0])
	for m in 4:
		var vals: Array = acc[m]
		var a := _avg(vals)
		var p50 := _pct(vals, 0.5)
		var sd := _std(vals, a)
		var delta := ""
		if m > 0 and base_avg > 0.0:
			delta = "%+6.2f%%" % ((a - base_avg) / base_avg * 100.0)
		print("   %-18s avg=%7.3f p50=%7.3f std=%5.3f min=%7.3f max=%7.3f  %s" % [
			names[m], a, p50, sd, _min_val(vals), _max_val(vals), delta])

	# 跨运行的指纹比较**不可用**：同一份代码两次搭建场景，120 tick 后 1000/1000 单位都不同
	# （噪声底 = 满员不一致，见报告 §等价性），因为出生位置/随机携带者/GPU 挂载时机在
	# 两次搭建之间不完全可复现。所以等价性改成**同一单位、同一状态、同时刻**的 A/B：
	# 存状态 → 走原路径 → 还原状态 → 走批量路径 → 逐字段精确比较。
	_equivalence(ticks)

	await _depth_ab()

	print("\n== done ==")
	get_tree().quit(0)


func _apply_mode(m: int) -> void:
	var entity_major: bool = (m == 2 or m == 3)
	var batch: bool = (m == 1 or m == 3)
	_ctx.zombie_system.mode = ZombieSystem.MODE_ENTITY_MAJOR if entity_major else ZombieSystem.MODE_COMPONENT
	_ctx.visual_batch.set_enabled(batch)


# ------------------------------------------------------------------
# T25：深度排序 A/B
# ------------------------------------------------------------------

## 严格等价性：对每只僵尸，把"上一步状态"存下来，先走原路径 `tick()`，
## 再还原状态走 `tick_batched()`，逐字段**精确**比较（浮点应逐位相同：
## 两条路径的表达式与乘法顺序完全一致）。
##
## 比较项：`_sa_time`、`_sa_frame`、`GpuRootMotion.position`、`_last_tint`、
## 以及真正写进 MultiMesh 的 custom data（帧号 / tint）。这些正好覆盖
## "动画时间推进 → 帧号 → 根运动位移 → 染色 → GPU 实例" 整条链。
func _equivalence(ticks: int) -> void:
	print("\n---- 等价性（同一单位 / 同一状态，原路径 vs 批量路径，逐项精确比较）----")
	var roster := _ctx.zombie_roster
	var units := roster.entities()
	var dt := 1.0 / 60.0
	var base := maxf(0.1, _ctx.clock.speed)
	var compared := 0
	var skipped := 0
	var bad_time := 0
	var bad_frame := 0
	var bad_ground := 0
	var bad_tint := 0
	var bad_gpu := 0
	var max_time := 0.0
	var max_ground := 0.0
	for i in roster.count:
		var z: ZombieBase = units[i]
		if z == null or z.visual == null:
			continue
		var v: VisualComponent = z.visual
		if not v.batch_ready():
			skipped += 1
			continue
		v.batch_driver = null
		# 保存本 tick 前状态
		var t0: float = v._sa_time
		var f0: int = v._sa_frame
		var lt0: Color = v._last_tint
		var gt0: float = v._gpu_time
		var dirty0: bool = v._gpu_variant_dirty
		var gnode: Node2D = v._ground_motion
		var g0: Vector2 = gnode.position if gnode != null else Vector2.ZERO
		# 路径 A：原组件 tick
		v.tick(dt)
		var ta: float = v._sa_time
		var fa: int = v._sa_frame
		var ga: Vector2 = gnode.position if gnode != null else Vector2.ZERO
		var la: Color = v._last_tint
		var gpu_a := _gpu_custom(v)
		# 还原
		v._sa_time = t0
		v._sa_frame = f0
		v._last_tint = lt0
		v._gpu_time = gt0
		v._gpu_variant_dirty = dirty0
		if gnode != null:
			gnode.position = g0
		# 路径 B：批量 tick
		v.tick_batched(dt, base)
		var tb: float = v._sa_time
		var fb: int = v._sa_frame
		var gb: Vector2 = gnode.position if gnode != null else Vector2.ZERO
		var lb: Color = v._last_tint
		var gpu_b := _gpu_custom(v)
		compared += 1
		if ta != tb:
			bad_time += 1
			max_time = maxf(max_time, absf(ta - tb))
		if fa != fb:
			bad_frame += 1
		if ga != gb:
			bad_ground += 1
			max_ground = maxf(max_ground, (ga - gb).length())
		if la != lb:
			bad_tint += 1
		if gpu_a != gpu_b:
			bad_gpu += 1
	print("   参与比较=%d  跳过（当期不满足批量前提）=%d" % [compared, skipped])
	print("   _sa_time   不一致=%d  最大差=%.12f" % [bad_time, max_time])
	print("   _sa_frame  不一致=%d" % bad_frame)
	print("   根运动位置  不一致=%d  最大差=%.9f" % [bad_ground, max_ground])
	print("   _last_tint 不一致=%d" % bad_tint)
	print("   GPU 实例 custom（帧号/tint）不一致=%d" % bad_gpu)
	var ok := (bad_time == 0 and bad_frame == 0 and bad_ground == 0 and bad_tint == 0 and bad_gpu == 0)
	print("   => %s" % ("PASS（逐位相同）" if ok else "FAIL"))


## 读某单位当前写进 MultiMesh 的 custom data（帧号在 r，tint 在 g/b/a）。
func _gpu_custom(v: VisualComponent) -> Color:
	if v._gpu_layer == null:
		return Color(-1, -1, -1, -1)
	var u: Variant = v._gpu_layer._units.get(v)
	if u == null:
		return Color(-1, -1, -1, -1)
	var ref := u as GpuUnitAnim.UnitRef
	if ref == null or ref.mm == null or ref.idx < 0:
		return Color(-1, -1, -1, -1)
	return ref.mm.get_instance_custom_data(ref.idx)


func _depth_ab() -> void:
	print("\n---- T25 深度排序（%d 单位，交替计时 40 轮）----" % _ctx.zombie_roster.count)
	var rounds := 40
	var t_of: Array = []
	var t_bucket: Array = []
	# 先各自跑一轮预热，避免第一次分配算到某一侧。
	BattleContext.depth_use_bucket = false
	_ctx.refresh_zombie_depth()
	BattleContext.depth_use_bucket = true
	_ctx.refresh_zombie_depth()
	for r in rounds:
		BattleContext.depth_use_bucket = false
		var t0 := Time.get_ticks_usec()
		_ctx.refresh_zombie_depth()
		t_of.append(float(Time.get_ticks_usec() - t0) / 1000.0)
		var zs_of := _z_fingerprint()
		BattleContext.depth_use_bucket = true
		var t1 := Time.get_ticks_usec()
		_ctx.refresh_zombie_depth()
		t_bucket.append(float(Time.get_ticks_usec() - t1) / 1000.0)
		var zs_bk := _z_fingerprint()
		if r == 0:
			print("   z_index 结果一致=%s" % str(zs_of == zs_bk))
	print("   of_kind（复制数组）   avg=%.3f ms  p50=%.3f" % [_avg(t_of), _pct(t_of, 0.5)])
	print("   bucket_of（不复制）   avg=%.3f ms  p50=%.3f" % [_avg(t_bucket), _pct(t_bucket, 0.5)])
	BattleContext.depth_use_bucket = true


func _z_fingerprint() -> PackedInt32Array:
	var out := PackedInt32Array()
	var units := _ctx.zombie_roster.entities()
	for i in _ctx.zombie_roster.count:
		var z: ZombieBase = units[i]
		out.append(z.z_index if z != null else 0)
	return out


# ------------------------------------------------------------------
# 状态指纹
# ------------------------------------------------------------------

## 每单位 5 个量：x、动画时间、帧号、walk_scale、moving。
## 全部按 roster 顺序展开，便于逐项比较。
func _fingerprint() -> PackedFloat64Array:
	var out := PackedFloat64Array()
	var units := _ctx.zombie_roster.entities()
	for i in _ctx.zombie_roster.count:
		var z: ZombieBase = units[i]
		if z == null:
			out.append(-1.0)
			out.append(-1.0)
			out.append(-1.0)
			out.append(-1.0)
			out.append(-1.0)
			continue
		var v: VisualComponent = z.visual
		out.append(z.global_position.x)
		out.append(v._sa_time if v != null else 0.0)
		out.append(float(v._sa_frame) if v != null else 0.0)
		out.append(v.walk_scale if v != null else 0.0)
		out.append(1.0 if (z.move != null and z.move.moving) else 0.0)
	return out


func _diff(label: String, a: PackedFloat64Array, b: PackedFloat64Array) -> Array:
	var bad := 0
	var maxd := 0.0
	var n := mini(a.size(), b.size())
	var i := 0
	while i + 5 <= n:
		var unit_bad := false
		for k in 5:
			var d: float = absf(a[i + k] - b[i + k])
			if d > maxd:
				maxd = d
			if d > 1e-6:
				unit_bad = true
		if unit_bad:
			bad += 1
		i += 5
	return [label, bad, maxd]


# ------------------------------------------------------------------
# 场景搭建（与 `_perf_bench` 同负载：45 向日葵 + N 僵尸，草坪外排队）
# ------------------------------------------------------------------

func _setup(n: int) -> void:
	_ctx.visual_batch.set_enabled(false)
	_ctx.zombie_system.mode = ZombieSystem.MODE_COMPONENT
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
