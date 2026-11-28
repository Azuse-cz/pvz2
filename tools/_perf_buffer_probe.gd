extends Node

## T02 独立实验：MultiMesh.buffer 整槽写入 vs 逐实例 Setter A/B（不改正式路径）。
##
## 运行（必须开窗口，headless 下 MultiMesh.get_instance_* 返回值不可靠）：
##   "D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --path . res://tools/_perf_buffer_probe.tscn

const STRIDE := 12 # TRANSFORM_2D (8 floats) + CUSTOM_DATA (4 floats)
const ROUNDS := 30
const WARMUP := 5

func _ready() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("== T02 MultiMesh.buffer A/B probe %s ==" % Time.get_datetime_string_from_system())
	print("   engine=%s  gpu=%s" % [
		Engine.get_version_info()["string"], RenderingServer.get_video_adapter_name()])

	var ok := await _verify_correctness()
	print("CORRECTNESS_CHECK=%s" % ("PASS" if ok else "FAIL"))
	if not ok:
		get_tree().quit(1)
		return

	print("\n---- 单槽 A/B（每槽 N 实例，30 轮均值）----")
	for n in [10, 100, 300, 500, 1000]:
		_bench_single_slot(n, "all_moving")
		_bench_single_slot(n, "anim_only")
		_bench_single_slot(n, "static_all")

	print("\n---- 真实混合分槽 A/B（45 植物分 10 槽 + N 僵尸分 155 槽）----")
	for nz in [100, 300, 500, 1000]:
		_bench_mixed_slots(45, nz)

	print("\n---- 扩容后写入 A/B（128 -> 256 -> 512）----")
	await _bench_capacity_expansion()

	print("\n== T02 done ==")
	get_tree().quit(0)


func _make_mm(cap: int, vis: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_custom_data = true
	var quad := QuadMesh.new()
	quad.size = Vector2(32, 32)
	mm.mesh = quad
	mm.instance_count = cap
	mm.visible_instance_count = vis
	var mi := MultiMeshInstance2D.new()
	mi.multimesh = mm
	add_child(mi)
	return mm


func _verify_correctness() -> bool:
	var mm := _make_mm(128, 4)
	var buf := PackedFloat32Array()
	buf.resize(128 * STRIDE)
	buf.fill(0.0)
	var expected_pos: Array[Vector2] = [
		Vector2(100.5, 200.25), Vector2(-320.0, 450.5),
		Vector2(880.75, 120.0), Vector2(42.0, -77.5)
	]
	var expected_scale: Array[float] = [1.0, 1.37, 0.85, 1.2]
	var expected_col: Array[Color] = [
		Color(12.0, 1.0, 1.0, 1.0),
		Color(45.0, 0.62, 0.82, 1.35),
		Color(0.0, 0.85, 1.12, 0.85),
		Color(99.0, 1.5, 1.5, 1.5)
	]
	for i in 4:
		var s := expected_scale[i]
		var p := expected_pos[i]
		var base := i * STRIDE
		buf[base + 0] = s
		buf[base + 1] = 0.0
		buf[base + 2] = 0.0
		buf[base + 3] = p.x
		buf[base + 4] = 0.0
		buf[base + 5] = s
		buf[base + 6] = 0.0
		buf[base + 7] = p.y
		var c := expected_col[i]
		buf[base + 8] = c.r
		buf[base + 9] = c.g
		buf[base + 10] = c.b
		buf[base + 11] = c.a
	mm.buffer = buf
	await get_tree().process_frame
	await get_tree().process_frame

	var ok := true
	if mm.buffer.size() != 128 * STRIDE:
		print("FAIL buffer.size=%d expected=%d" % [mm.buffer.size(), 128 * STRIDE])
		ok = false
	if mm.visible_instance_count != 4:
		print("FAIL visible_instance_count=%d" % mm.visible_instance_count)
		ok = false
	for i in 4:
		var xf := mm.get_instance_transform_2d(i)
		var cd := mm.get_instance_custom_data(i)
		var want_xf := Transform2D(Vector2(expected_scale[i], 0.0), Vector2(0.0, expected_scale[i]), expected_pos[i])
		if not xf.is_equal_approx(want_xf):
			print("FAIL xf[%d]=%s want=%s" % [i, xf, want_xf])
			ok = false
		if not cd.is_equal_approx(expected_col[i]):
			print("FAIL custom[%d]=%s want=%s" % [i, cd, expected_col[i]])
			ok = false

	# 扩容后写入检查
	mm.instance_count = 256
	mm.visible_instance_count = 150
	buf.resize(256 * STRIDE)
	buf.fill(0.0)
	for i in 150:
		var base := i * STRIDE
		buf[base + 0] = 1.0
		buf[base + 3] = float(i) * 3.0
		buf[base + 5] = 1.0
		buf[base + 7] = 50.0
		buf[base + 8] = float(i)
		buf[base + 9] = 1.0
		buf[base + 10] = 1.0
		buf[base + 11] = 1.0
	mm.buffer = buf
	await get_tree().process_frame
	var xf_last := mm.get_instance_transform_2d(149)
	var cd_last := mm.get_instance_custom_data(149)
	if not is_equal_approx(xf_last.origin.x, 149.0 * 3.0) or not is_equal_approx(cd_last.r, 149.0):
		print("FAIL expanded write xf=%s cd=%s" % [xf_last, cd_last])
		ok = false
	for c in get_children():
		c.queue_free()
	await get_tree().process_frame
	return ok


func _bench_single_slot(n: int, mode: String) -> void:
	var cap := 128
	while cap < n:
		cap *= 2
	var mm_a := _make_mm(cap, n)
	var mm_b := _make_mm(cap, n)

	var pos_arr := PackedVector2Array()
	pos_arr.resize(n)
	var scale_arr := PackedFloat32Array()
	scale_arr.resize(n)
	var frame_arr := PackedFloat32Array()
	frame_arr.resize(n)
	var prev_frame := PackedFloat32Array()
	prev_frame.resize(n)
	prev_frame.fill(-1.0)
	for i in n:
		pos_arr[i] = Vector2(float(i) * 4.0, float(i % 5) * 100.0)
		scale_arr[i] = 1.0
		frame_arr[i] = float(i % 30)

	# 预填 B 的缓存 buffer
	var buf := PackedFloat32Array()
	buf.resize(cap * STRIDE)
	buf.fill(0.0)

	# Warmup A & B
	for r in WARMUP:
		_run_setter(mm_a, n, pos_arr, scale_arr, frame_arr, prev_frame, mode, r)
		_run_buffer_reuse(mm_b, buf, n, pos_arr, scale_arr, frame_arr, mode, r)

	# Measure A (Setter)
	prev_frame.fill(0.0)
	if mode != "static_all":
		prev_frame.fill(-1.0)
	var ta0 := Time.get_ticks_usec()
	for r in ROUNDS:
		_run_setter(mm_a, n, pos_arr, scale_arr, frame_arr, prev_frame, mode, r)
	var ta_us := float(Time.get_ticks_usec() - ta0) / float(ROUNDS)

	# Measure B1 (Buffer with pre-allocated PackedFloat32Array)
	var tb_fill_total := 0
	var tb_set_total := 0
	for r in ROUNDS:
		var t1 := Time.get_ticks_usec()
		_fill_buffer(buf, n, pos_arr, scale_arr, frame_arr, mode, r)
		var t2 := Time.get_ticks_usec()
		mm_b.buffer = buf
		var t3 := Time.get_ticks_usec()
		tb_fill_total += (t2 - t1)
		tb_set_total += (t3 - t2)
	var tb_fill_us := float(tb_fill_total) / float(ROUNDS)
	var tb_set_us := float(tb_set_total) / float(ROUNDS)
	var tb_us := tb_fill_us + tb_set_us

	# Measure B2 (Buffer reallocating PackedFloat32Array each round)
	var tb_alloc_total := 0
	for r in ROUNDS:
		var t1 := Time.get_ticks_usec()
		var fresh := PackedFloat32Array()
		fresh.resize(cap * STRIDE)
		_fill_buffer(fresh, n, pos_arr, scale_arr, frame_arr, mode, r)
		mm_b.buffer = fresh
		tb_alloc_total += (Time.get_ticks_usec() - t1)
	var tb_alloc_us := float(tb_alloc_total) / float(ROUNDS)

	print("  N=%-4d %-10s | Setter=%7.1f us | BufReuse=%7.1f us (fill=%5.1f set=%5.1f) | BufAlloc=%7.1f us | ratio(Reuse/Set)=%.2fx" % [
		n, mode, ta_us, tb_us, tb_fill_us, tb_set_us, tb_alloc_us, tb_us / maxf(ta_us, 0.1)])

	for c in get_children():
		c.queue_free()


func _run_setter(mm: MultiMesh, n: int, pos_arr: PackedVector2Array, scale_arr: PackedFloat32Array,
		frame_arr: PackedFloat32Array, prev_frame: PackedFloat32Array, mode: String, r: int) -> void:
	var move_dx := float(r) * 0.5 if mode == "all_moving" else 0.0
	for i in n:
		var vs := scale_arr[i]
		var pos := pos_arr[i]
		if mode == "all_moving":
			pos.x -= move_dx
		mm.set_instance_transform_2d(i, Transform2D(Vector2(vs, 0.0), Vector2(0.0, vs), pos))
		var f := frame_arr[i]
		if mode != "static_all":
			f = float((int(f) + r) % 30)
		if prev_frame[i] != f:
			mm.set_instance_custom_data(i, Color(f, 1.0, 1.0, 1.0))
			prev_frame[i] = f


func _fill_buffer(buf: PackedFloat32Array, n: int, pos_arr: PackedVector2Array, scale_arr: PackedFloat32Array,
		frame_arr: PackedFloat32Array, mode: String, r: int) -> void:
	var move_dx := float(r) * 0.5 if mode == "all_moving" else 0.0
	for i in n:
		var vs := scale_arr[i]
		var pos := pos_arr[i]
		if mode == "all_moving":
			pos.x -= move_dx
		var f := frame_arr[i]
		if mode != "static_all":
			f = float((int(f) + r) % 30)
		var base := i * STRIDE
		buf[base + 0] = vs
		buf[base + 3] = pos.x
		buf[base + 5] = vs
		buf[base + 7] = pos.y
		buf[base + 8] = f
		buf[base + 9] = 1.0
		buf[base + 10] = 1.0
		buf[base + 11] = 1.0


func _run_buffer_reuse(mm: MultiMesh, buf: PackedFloat32Array, n: int, pos_arr: PackedVector2Array,
		scale_arr: PackedFloat32Array, frame_arr: PackedFloat32Array, mode: String, r: int) -> void:
	_fill_buffer(buf, n, pos_arr, scale_arr, frame_arr, mode, r)
	mm.buffer = buf


func _bench_mixed_slots(n_plants: int, n_zombies: int) -> void:
	# 模拟真实场景分槽：植物 10 槽（cap=128），僵尸 155 槽（cap=128，高负载下每槽约 1~7 只）
	var plant_slots := 10
	var zombie_slots := 155
	var total_slots := plant_slots + zombie_slots
	var mms_a: Array[MultiMesh] = []
	var mms_b: Array[MultiMesh] = []
	var bufs: Array[PackedFloat32Array] = []
	var counts: Array[int] = []

	for s in total_slots:
		var cnt := 0
		if s < plant_slots:
			cnt = n_plants / plant_slots + (1 if s < (n_plants % plant_slots) else 0)
		else:
			var zi := s - plant_slots
			cnt = n_zombies / zombie_slots + (1 if zi < (n_zombies % zombie_slots) else 0)
		counts.append(cnt)
		mms_a.append(_make_mm(128, cnt))
		mms_b.append(_make_mm(128, cnt))
		var b := PackedFloat32Array()
		b.resize(128 * STRIDE)
		b.fill(0.0)
		for i in cnt:
			var base := i * STRIDE
			b[base + 0] = 1.0
			b[base + 5] = 1.0
			b[base + 9] = 1.0
			b[base + 10] = 1.0
			b[base + 11] = 1.0
		bufs.append(b)

	# Warmup
	for r in WARMUP:
		for s in total_slots:
			var cnt: int = counts[s]
			var mm: MultiMesh = mms_a[s]
			for i in cnt:
				mm.set_instance_transform_2d(i, Transform2D(Vector2.RIGHT, Vector2.DOWN, Vector2(float(i) + float(r), 100.0)))
				mm.set_instance_custom_data(i, Color(float(r % 30), 1.0, 1.0, 1.0))

	var ta0 := Time.get_ticks_usec()
	for r in ROUNDS:
		for s in total_slots:
			var cnt: int = counts[s]
			var mm: MultiMesh = mms_a[s]
			var is_z := s >= plant_slots
			for i in cnt:
				var px := float(i * 44) - (float(r) * 0.5 if is_z else 0.0)
				mm.set_instance_transform_2d(i, Transform2D(Vector2.RIGHT, Vector2.DOWN, Vector2(px, 100.0)))
				if (r % 2) == 0:
					mm.set_instance_custom_data(i, Color(float(r % 30), 1.0, 1.0, 1.0))
	var ta_us := float(Time.get_ticks_usec() - ta0) / float(ROUNDS)

	var tb_fill := 0
	var tb_set := 0
	for r in ROUNDS:
		for s in total_slots:
			var cnt: int = counts[s]
			var mm: MultiMesh = mms_b[s]
			var b: PackedFloat32Array = bufs[s]
			var is_z := s >= plant_slots
			var t1 := Time.get_ticks_usec()
			for i in cnt:
				var base := i * STRIDE
				var px := float(i * 44) - (float(r) * 0.5 if is_z else 0.0)
				b[base + 0] = 1.0
				b[base + 3] = px
				b[base + 5] = 1.0
				b[base + 7] = 100.0
				b[base + 8] = float(r % 30)
			var t2 := Time.get_ticks_usec()
			mm.buffer = b
			var t3 := Time.get_ticks_usec()
			tb_fill += (t2 - t1)
			tb_set += (t3 - t2)
	var tb_fill_us := float(tb_fill) / float(ROUNDS)
	var tb_set_us := float(tb_set) / float(ROUNDS)
	var tb_us := tb_fill_us + tb_set_us
	print("  Mixed 45+%4d (slots=%d) | Setter=%7.1f us | BufReuse=%7.1f us (fill=%5.1f set=%5.1f) | ratio=%.2fx" % [
		n_zombies, total_slots, ta_us, tb_us, tb_fill_us, tb_set_us, tb_us / maxf(ta_us, 0.1)])

	for c in get_children():
		c.queue_free()


func _bench_capacity_expansion() -> void:
	var mm_a := _make_mm(128, 128)
	var mm_b := _make_mm(128, 128)
	var buf := PackedFloat32Array()
	buf.resize(128 * STRIDE)
	buf.fill(0.0)
	var t_a0 := Time.get_ticks_usec()
	mm_a.instance_count = 256
	mm_a.visible_instance_count = 200
	for i in 200:
		mm_a.set_instance_transform_2d(i, Transform2D(Vector2.RIGHT, Vector2.DOWN, Vector2(float(i), 0.0)))
		mm_a.set_instance_custom_data(i, Color(float(i % 30), 1.0, 1.0, 1.0))
	var t_a := Time.get_ticks_usec() - t_a0

	var t_b0 := Time.get_ticks_usec()
	mm_b.instance_count = 256
	mm_b.visible_instance_count = 200
	buf.resize(256 * STRIDE)
	for i in 200:
		var base := i * STRIDE
		buf[base + 0] = 1.0
		buf[base + 3] = float(i)
		buf[base + 5] = 1.0
		buf[base + 8] = float(i % 30)
		buf[base + 9] = 1.0
		buf[base + 10] = 1.0
		buf[base + 11] = 1.0
	mm_b.buffer = buf
	var t_b := Time.get_ticks_usec() - t_b0
	await get_tree().process_frame
	print("  Expand 128->256 (200 vis) | Setter=%d us | Buf=%d us" % [t_a, t_b])
	for c in get_children():
		c.queue_free()
