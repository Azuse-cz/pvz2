extends Node

## M2 视觉批等价性探针（开发期，只读）。
##
## 目的：证明 `ZombieVisualBatch` 的两种模式在**同一初始状态、同一 tick 数**之后，
## 每个实例写进 MultiMesh 的数据与 `VisualComponent` 的时钟状态**逐位相同**。
##
## 做法：整场重建两次 —— 一次 `MODE_CALL`（逐单位 `tick_batched`），一次
## `MODE_SOA`（数组批），各跑 N tick，按"僵尸出生序号"排序后逐项比较：
##   position / _sa_time / _sa_frame / _last_tint / u.frame / u.tint /
##   MultiMesh transform / MultiMesh custom
##
## 关键前提（不满足就没法比）：两次运行的负载、植物布局、tick 数、时钟倍速完全一致，
## 且**不复用同一份场景**（同场景连跑会一路变慢、僵尸会开始啃，见性能文档 §6）。
##
## 运行：res://tools/_perf_m2_equiv.tscn     PERF_M2_TICKS=120

const ZOMBIE_ID := &"zombie_basic"
const SPACING := 44.0

var _battle: Node = null
var _ctx: BattleContext = null
var _ticks: int = 120
## 手动步长 = 引擎当前逻辑步长（逻辑步长在 `project.godot`，30 Hz）。
var _dt: float = 1.0 / float(Engine.physics_ticks_per_second)


func _ready() -> void:
	print("== M2 视觉批等价性 %s ==" % Time.get_datetime_string_from_system())
	# 逐 tick 把 `_sa_time` / `_sa_frame` 写回组件：本工具逐 tick 读这两个字段做对拍，
	# 而生产默认只在退出批次 / 每 4 tick 同步一次（省掉 1000 对象 × 3 次跨对象写）。
	ZombieVisualBatch.sync_each_tick = true
	if OS.has_environment("PERF_M2_TICKS"):
		_ticks = maxi(1, int(OS.get_environment("PERF_M2_TICKS")))
	var a := await _run_mode(ZombieVisualBatch.MODE_CALL)
	var b := await _run_mode(ZombieVisualBatch.MODE_SOA)

	var ok := 0
	var bad := 0

	if a.size() != b.size():
		print("  FAIL  单位数不一致：CALL=%d SOA=%d" % [a.size(), b.size()])
		bad += 1
	else:
		print("  PASS  单位数一致（%d）" % a.size())
		ok += 1

	var keys: Array = [
		"pos_x", "pos_y", "sa_time", "sa_frame", "tint_r", "tint_g", "tint_b",
		"uframe", "utint_r", "xf_ox", "xf_oy", "xf_sx", "cu_frame", "cu_r", "cu_g", "cu_b",
	]
	var n_cmp: int = mini(a.size(), b.size())
	var diffs: Dictionary = {}
	for i in n_cmp:
		var ra: Dictionary = a[i]
		var rb: Dictionary = b[i]
		for k in keys:
			var va: float = float(ra[k])
			var vb: float = float(rb[k])
			if va == vb:
				continue
			var cur: int = int(diffs.get(k, 0))
			diffs[k] = cur + 1
			if cur < 3:
				print("     差异 #%d key=%s CALL=%s SOA=%s" % [i, k, str(va), str(vb)])
	for k in keys:
		var cnt: int = int(diffs.get(k, 0))
		if cnt == 0:
			ok += 1
		else:
			bad += 1
			print("  FAIL  %s 有 %d 处不一致" % [k, cnt])
	if diffs.is_empty():
		print("  PASS  16 个字段 × %d 单位全部逐位相同" % n_cmp)

	print("\n=== %d/%d ===" % [ok, ok + bad])
	get_tree().quit(0 if bad == 0 else 1)


## 跑一轮并抓快照。每轮重建整场，所以两轮互不影响。
func _run_mode(mode: int) -> Array:
	ZombieVisualBatch.mode = mode
	if _battle != null and is_instance_valid(_battle):
		_battle.queue_free()
		await get_tree().process_frame
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_battle.start_battle([&"sunflower"] as Array[StringName])
	await get_tree().process_frame
	_battle.set_process(false)
	# **必须立刻停掉真实物理回调**：下面每次 `await process_frame` 都会让引擎跑一个
	# 真实物理帧，而两轮运行的 wall time 不可能一样 —— 那会让 `_sa_time` 的初值差出
	# 好几个 tick，测出来的"差异"全是环境噪声。停掉之后所有推进只来自手动调用。
	_ctx.set_physics_process(false)

	# 固定负载：45 株预置向日葵 + 60 只排队僵尸（全部在草坪外，保持 walk 稳态）。
	#
	# **必须固定全局随机种子**：`EntityFactory._jitter()` 用全局 `randf_range` 给每个
	# 单位抽 0.95~1.05 的演出/逻辑速率（`visual.time_scale` / `rate`）。两轮若用不同
	# 种子，同一个 probe_idx 的僵尸速率就不同 —— 测出来的"差异"全是抽签差异。
	seed(777)
	for entry in (_ctx.level.pre_plants if _ctx.level != null else []):
		if entry != null:
			_ctx.spawn_plant(entry.plant_id, entry.cell, false)
	var right: float = _ctx.grid.lawn_right()
	var lines: int = _ctx.grid.rows
	for i in 60:
		# 用 meta 记出生序号：两轮运行必须按**同一个单位**配对，不能按位置排序 ——
		# 位置本身就是被测对象，用它当排序键会让"推进不同"变成"配错单位"。
		var z: ZombieBase = _ctx.spawn_zombie(ZOMBIE_ID, (i % lines) + 1,
			right + 60.0 + float(i / lines) * SPACING)
		if z != null:
			z.set_meta(&"probe_idx", i)
	# 预热两帧：让 GPU attach / 首帧 push / 变体位就位（两轮完全相同的固定量）。
	for i in 2:
		_ctx._physics_process(_dt)

	var t0 := Time.get_ticks_usec()
	var trace: bool = OS.has_environment("PERF_M2_TRACE")
	for i in _ticks:
		_ctx._physics_process(_dt)
		if trace and (i < 6 or i % 30 == 0):
			var z0: ZombieBase = null
			for e in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE):
				var zz := e as ZombieBase
				if zz != null and is_instance_valid(zz) and int(zz.get_meta(&"probe_idx", -2)) == 0:
					z0 = zz
					break
			if z0 != null and z0.visual != null:
				var vv: VisualComponent = z0.visual
				print("    [%s] tick=%d sa_time=%.6f frame=%d ms=%.4f ws=%.4f boost=%.4f x=%.3f gx=%.3f" % [
					"CALL" if mode == ZombieVisualBatch.MODE_CALL else "SOA",
					i, vv._sa_time, vv._sa_frame, vv.motion_scale(), vv.walk_scale,
					vv.speed_boost, z0.position.x,
					z0.move._ground_node.position.x if z0.move != null and z0.move._ground_node != null else -1.0])
	var ms := float(Time.get_ticks_usec() - t0) / float(_ticks) / 1000.0
	var st := {}
	for e in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE):
		var zz2 := e as ZombieBase
		if zz2 != null and zz2.chart != null:
			var k2 := "%s/mv=%s" % [String(zz2.chart.current), str(zz2.move.moving if zz2.move != null else false)]
			st[k2] = int(st.get(k2, 0)) + 1
	print("  [状态] %s" % str(st))
	print("  mode=%s ticks=%d tick=%.3f ms  batched=%d fallback=%d" % [
		"CALL" if mode == ZombieVisualBatch.MODE_CALL else "SOA",
		_ticks, ms, _ctx.visual_batch.batched_last, _ctx.visual_batch.fallback_last])

	return _snapshot()


func _snapshot() -> Array:
	var out: Array = []
	for e in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE):
		var z := e as ZombieBase
		if z == null or not is_instance_valid(z) or z.visual == null:
			continue
		var v: VisualComponent = z.visual
		var u := v.gpu_ref as GpuUnitAnim.UnitRef
		var rec: Dictionary = {
			"probe_idx": float(z.get_meta(&"probe_idx", -1)),
			"pos_x": z.position.x,
			"pos_y": z.position.y,
			"sa_time": v._sa_time,
			"sa_frame": float(v._sa_frame),
			"tint_r": v._last_tint.r,
			"tint_g": v._last_tint.g,
			"tint_b": v._last_tint.b,
			"uframe": floorf(u.frame) if u != null else -999.0,
			"utint_r": u.tint.r if u != null else -999.0,
			"xf_ox": -999.0, "xf_oy": -999.0, "xf_sx": -999.0,
			"cu_frame": -999.0, "cu_r": -999.0, "cu_g": -999.0, "cu_b": -999.0,
		}
		if u != null and u.mm != null and u.idx >= 0:
			var xf: Transform2D = u.mm.get_instance_transform_2d(u.idx)
			rec["xf_ox"] = xf.origin.x
			rec["xf_oy"] = xf.origin.y
			rec["xf_sx"] = xf.x.x
			var cu: Color = u.mm.get_instance_custom_data(u.idx)
			# M9 之后 `custom.r` 是**浮点帧位置**（整数部分=帧号，小数=插值权重），
			# 所以只比较整数部分。SOA 侧带小数（姿态插值），CALL 侧走 `push()` 传整数。
			rec["cu_frame"] = floorf(cu.r)
			rec["cu_r"] = cu.g
			rec["cu_g"] = cu.b
			rec["cu_b"] = cu.a
		out.append(rec)
	# 按出生序号排序（两个运行里同一个 i 就是同一个单位的同一位置）。
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		return int(x["probe_idx"]) < int(y["probe_idx"]))
	return out
