extends Node

## Round3 T23/T24 微基准：**存储布局与单操作成本**（开发期探针，不进游戏）。
##
## 回答的问题（不许靠"理论上 packed 更快"来回答）：
##   1. 对象字段 / 类型化 Array / Packed Array 的读、写、顺序遍历各是多少 ns？
##   2. Node2D 的 `position` / `global_position` 读写多贵（T24 的根运动 hop 就靠这个判）？
##   3. `MultiMesh.set_instance_transform_2d` / `set_instance_custom_data` 本体多贵？
##   4. 把"动画时钟 + 帧号 + 实例写入"整段批量化（数据全在 packed 数组里）能到多少 µs/单位？
##      —— 这是 T23/T26 判断"SoA 值不值得"的上限估计，不是实现。
##
## 运行：
##   "D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --path . res://tools/_perf_r3_micro.tscn
##
## 口径：
## - 每项跑 `REPS` 轮、每轮 `N` 次，报 **ns/次**（中位数），已扣掉空循环的迭代成本；
## - 全部写操作都保证不被优化掉（结果累加进 `_sink`）；
## - 这是**微基准**，只能作为"某个方向有没有戏"的判据；集中调度那组 A/B 的结论见
##   `docs/reports/`（`_perf_r3_ab` 已随 ZombieSystem 一起删除）。

const N := 50000
const REPS := 7
const UNITS := 1000

var _sink: float = 0.0


class Obj:
	var a: float = 1.0
	var b: float = 2.0
	var c: float = 3.0
	var d: float = 4.0
	var e: float = 5.0
	var f: float = 6.0
	var g: float = 7.0
	var h: float = 8.0


func _ready() -> void:
	print("== R3 微基准 %s ==" % Time.get_datetime_string_from_system())
	print("   engine=%s  N=%d reps=%d" % [Engine.get_version_info()["string"], N, REPS])

	_bench_single_ops()
	_bench_sequential()
	_bench_multimesh()
	_bench_batched_visual()

	print("\n== done ==")
	get_tree().quit(0)


# ------------------------------------------------------------------
# 1) 单操作成本
# ------------------------------------------------------------------

func _bench_single_ops() -> void:
	print("\n---- 单操作（ns/次，已扣空循环）----")
	var obj := Obj.new()
	var typed: Array[float] = []
	var packed := PackedFloat32Array()
	var packed64 := PackedFloat64Array()
	var pbi := PackedInt32Array()
	typed.resize(UNITS)
	packed.resize(UNITS)
	packed64.resize(UNITS)
	pbi.resize(UNITS)
	for i in UNITS:
		typed[i] = float(i)
		packed[i] = float(i)
		packed64[i] = float(i)
		pbi[i] = i
	var dict: Dictionary = {obj: 1}
	var arr: Array = [1]
	var node := Node2D.new()
	add_child(node)

	_row("对象字段 读", _time(func() -> void:
		for i in N:
			_sink += obj.a))
	_row("对象字段 写", _time(func() -> void:
		for i in N:
			obj.a = float(i)))
	_row("类型化Array[float] 读", _time(func() -> void:
		for i in N:
			_sink += typed[i % UNITS]))
	_row("类型化Array[float] 写", _time(func() -> void:
		for i in N:
			typed[i % UNITS] = 1.0))
	_row("PackedFloat32 读", _time(func() -> void:
		for i in N:
			_sink += packed[i % UNITS]))
	_row("PackedFloat32 写", _time(func() -> void:
		for i in N:
			packed[i % UNITS] = 1.0))
	_row("PackedFloat64 读", _time(func() -> void:
		for i in N:
			_sink += packed64[i % UNITS]))
	_row("PackedInt32 读", _time(func() -> void:
		for i in N:
			_sink += float(pbi[i % UNITS])))
	_row("Dictionary[Object] get", _time(func() -> void:
		for i in N:
			_sink += float(dict.get(obj, 0))))
	_row("Array[0] 读", _time(func() -> void:
		for i in N:
			_sink += float(arr[0])))
	_row("int(x*fps) 换算", _time(func() -> void:
		for i in N:
			_sink += float(int(float(i) * 30.0))))
	_row("Node2D.position 读", _time(func() -> void:
		for i in N:
			_sink += node.position.x))
	_row("Node2D.position 写", _time(func() -> void:
		for i in N:
			node.position = Vector2(float(i), 1.0)))
	_row("Node2D.global_position 读", _time(func() -> void:
		for i in N:
			_sink += node.global_position.x))
	_row("Node2D.global_position.x += (读改写)",
		_time(func() -> void:
			for i in N:
				node.global_position.x += 0.001))
	_row("Node2D.z_index 读", _time(func() -> void:
		for i in N:
			_sink += float(node.z_index)))
	node.queue_free()


# ------------------------------------------------------------------
# 2) 顺序遍历一个字段表（模拟 move 每 tick 读写 8 个浮点）
# ------------------------------------------------------------------

func _bench_sequential() -> void:
	print("\n---- 顺序遍历 %d 单位：读 8 个状态 + 写 8 个状态（ns/单位）----" % UNITS)
	var objs: Array[Obj] = []
	for i in UNITS:
		objs.append(Obj.new())
	var typed: Array[float] = []
	typed.resize(UNITS * 8)
	var packed := PackedFloat32Array()
	packed.resize(UNITS * 8)
	for i in UNITS * 8:
		typed[i] = float(i)
		packed[i] = float(i)
	var dt := 1.0 / 60.0

	var t_obj := _time_units(func() -> void:
		for i in UNITS:
			var o := objs[i]
			o.a += dt * o.b
			o.c += dt * o.d
			o.e += dt * o.f
			o.g += dt * o.h
			_sink += o.a + o.c + o.e + o.g)
	_row("对象字段（1 次引用 + 8 读写）", t_obj)

	var t_typed := _time_units(func() -> void:
		var base := 0
		for i in UNITS:
			typed[base] = typed[base] + dt * typed[base + 1]
			typed[base + 2] = typed[base + 2] + dt * typed[base + 3]
			typed[base + 4] = typed[base + 4] + dt * typed[base + 5]
			typed[base + 6] = typed[base + 6] + dt * typed[base + 7]
			_sink += typed[base] + typed[base + 2] + typed[base + 4] + typed[base + 6]
			base += 8)
	_row("类型化Array（8 下标读写）", t_typed)

	var t_packed := _time_units(func() -> void:
		var base := 0
		for i in UNITS:
			packed[base] = packed[base] + dt * packed[base + 1]
			packed[base + 2] = packed[base + 2] + dt * packed[base + 3]
			packed[base + 4] = packed[base + 4] + dt * packed[base + 5]
			packed[base + 6] = packed[base + 6] + dt * packed[base + 7]
			_sink += packed[base] + packed[base + 2] + packed[base + 4] + packed[base + 6]
			base += 8)
	_row("PackedFloat32（8 下标读写）", t_packed)


# ------------------------------------------------------------------
# 3) MultiMesh 实例写入
# ------------------------------------------------------------------

func _bench_multimesh() -> void:
	print("\n---- MultiMesh 实例写入（ns/次）----")
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_custom_data = true
	var qm := QuadMesh.new()
	mm.mesh = qm
	mm.instance_count = UNITS
	for i in UNITS:
		mm.set_instance_transform_2d(i, Transform2D(Vector2.ONE, Vector2.ZERO, Vector2.ZERO))
	var xf := Transform2D(Vector2(1, 0), Vector2(0, 1), Vector2(10, 20))
	_row("set_instance_transform_2d", _time(func() -> void:
		for i in N:
			mm.set_instance_transform_2d(i % UNITS, xf)))
	_row("set_instance_custom_data", _time(func() -> void:
		for i in N:
			mm.set_instance_custom_data(i % UNITS, Color(1, 2, 3, 4))))
	_row("Transform2D 构造（2 个 Vector2 + 调用）", _time(func() -> void:
		for i in N:
			_sink += Transform2D(Vector2(1, 0), Vector2(0, 1), Vector2(float(i), 2.0)).origin.x))


# ------------------------------------------------------------------
# 4) 批量"动画时钟 + 帧号 + 实例写入"的上限估计
# ------------------------------------------------------------------

## 模拟一次**批量化后的** visual tick：所有每单位状态都在 packed 数组里，
## 循环里没有方法调用、没有对象字段、没有字典查找。
## 这不是实现，是"如果按 T23 重写，每个单位最便宜能到多少"的下界估计。
func _bench_batched_visual() -> void:
	print("\n---- 批量化 visual 上限估计（%d 单位，µs/单位）----" % UNITS)
	var time := PackedFloat32Array()
	var spd := PackedFloat32Array()
	var frm := PackedInt32Array()
	time.resize(UNITS)
	spd.resize(UNITS)
	frm.resize(UNITS)
	for i in UNITS:
		time[i] = 0.0
		spd[i] = 1.0
		frm[i] = 0
	var xs := PackedFloat32Array()
	var ys := PackedFloat32Array()
	xs.resize(UNITS)
	ys.resize(UNITS)
	var xs_out := PackedFloat32Array()
	xs_out.resize(UNITS)
	var ground := PackedVector2Array()
	ground.resize(240)
	for i in 240:
		ground[i] = Vector2(float(i) * 0.9, 0.0)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_custom_data = true
	mm.mesh = QuadMesh.new()
	mm.instance_count = UNITS

	var dt := 1.0 / 60.0
	var fps := 30.0
	var t0 := Time.get_ticks_usec()
	for k in 10:
		var prev_x := PackedFloat32Array()
		prev_x.resize(UNITS)
		for i in UNITS:
			# 时钟 + 帧号（类型级共享：fps / 帧数都是标量，循环外取）
			var t: float = time[i] + dt * spd[i]
			if t > 4.0:
				t -= 4.0
			time[i] = t
			var f: int = int(t * fps)
			frm[i] = f
			# 根运动：从**类型级共享**的 ground 数组直接采样，不经过 Node2D
			var g: Vector2 = ground[f]
			prev_x[i] = g.x
			xs_out[i] = xs[i] + g.x * 0.5
			# 实例写入
			mm.set_instance_transform_2d(i, Transform2D(Vector2(1, 0), Vector2(0, 1),
				Vector2(xs_out[i], ys[i])))
			mm.set_instance_custom_data(i, Color(float(f), 1.0, 1.0, 1.0))
	var usec := float(Time.get_ticks_usec() - t0) / float(10 * UNITS)
	_sink += float(frm[0]) + float(xs_out[0])
	print("   批量循环（时钟+帧号+ground 采样+2 次实例写入）  %7.3f µs/单位" % usec)

	# 再拆一层：只做时钟 + 帧号（不含实例写入）
	t0 = Time.get_ticks_usec()
	for k in 10:
		for i in UNITS:
			var t2: float = time[i] + dt * spd[i]
			if t2 > 4.0:
				t2 -= 4.0
			time[i] = t2
			frm[i] = int(t2 * fps)
	usec = float(Time.get_ticks_usec() - t0) / float(10 * UNITS)
	print("   同上但只做时钟+帧号                        %7.3f µs/单位" % usec)

	# 只做实例写入
	t0 = Time.get_ticks_usec()
	for k in 10:
		for i in UNITS:
			mm.set_instance_transform_2d(i, Transform2D(Vector2(1, 0), Vector2(0, 1),
				Vector2(float(i) * 0.1, 0.0)))
			mm.set_instance_custom_data(i, Color(float(k), 1.0, 1.0, 1.0))
	usec = float(Time.get_ticks_usec() - t0) / float(10 * UNITS)
	print("   同上但只做 2 次实例写入（循环外算好数组）   %7.3f µs/单位" % usec)


# ------------------------------------------------------------------
# 计时工具
# ------------------------------------------------------------------

## 单次操作：N 次循环的 ns/次，扣除空循环。
func _time(body: Callable) -> float:
	var vals: Array = []
	for r in REPS:
		var t0 := Time.get_ticks_usec()
		body.call()
		vals.append(float(Time.get_ticks_usec() - t0) * 1000.0 / float(N))
	return _median(vals)


## 每单位：同上，但按 UNITS 归一。
func _time_units(body: Callable) -> float:
	var vals: Array = []
	for r in REPS:
		var t0 := Time.get_ticks_usec()
		body.call()
		vals.append(float(Time.get_ticks_usec() - t0) * 1000.0 / float(UNITS))
	return _median(vals)


func _row(label: String, ns: float) -> void:
	print("   %-42s %7.2f ns" % [label, ns])


func _median(a: Array) -> float:
	var b := a.duplicate()
	b.sort()
	if b.is_empty():
		return 0.0
	return float(b[b.size() / 2])
