extends Node

## T10 等价性探针（开发期）：`ground_packed` 与旧路径逐项一致。
##
## 旧路径在 `_sa_tick` 每 tick 现算：`Vector2(float(raw[gi][0]), float(raw[gi][1]))`。
## 新路径用 `GpuUnitAnim.type_shared()` 预编译的 `PackedVector2Array`。
## 本探针直接对比两条路径的**最终 Vector2**，要求逐项精确相等（都落到 float32）。
##
## 运行：
##   "D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --path . res://tools/_perf_ground_check.tscn

func _ready() -> void:
	print("== T10 ground_packed 等价性检查 %s ==" % Time.get_datetime_string_from_system())
	var m := GpuUnitAnim.manifest()
	var types := 0
	var anims := 0
	var samples := 0
	var fails := 0
	var missing := 0
	for scene_path in m.keys():
		var data_path := String(m[scene_path])
		var t := GpuUnitAnim.type_shared(data_path)
		if t.is_empty():
			print("   [skip] %s（数据为空）" % data_path)
			continue
		types += 1
		var raw_all: Dictionary = t.get("ground", {}) as Dictionary
		var packed_all: Dictionary = t.get("ground_packed", {}) as Dictionary
		if packed_all.is_empty():
			missing += 1
			print("   [FAIL] %s 没有 ground_packed" % data_path)
			fails += 1
		for k in raw_all.keys():
			var key := String(k)
			anims += 1
			var raw: Array = raw_all[k] as Array
			var pv: Variant = packed_all.get(key)
			if not (pv is PackedVector2Array):
				print("   [FAIL] %s / %s 缺少 packed 样本" % [data_path, key])
				fails += 1
				continue
			var packed: PackedVector2Array = pv
			if packed.size() != raw.size():
				print("   [FAIL] %s / %s 长度 %d != %d" % [
					data_path, key, packed.size(), raw.size()])
				fails += 1
				continue
			var bad := 0
			for i in raw.size():
				var p: Array = raw[i] as Array
				var want := Vector2(float(p[0]), float(p[1]))
				samples += 1
				if packed[i] != want:
					bad += 1
					if bad <= 3:
						print("   [FAIL] %s / %s [%d] packed=%s want=%s" % [
							data_path, key, i, str(packed[i]), str(want)])
			if bad > 0:
				fails += bad
	print("   类型=%d 动画=%d 样本=%d 缺失=%d" % [types, anims, samples, missing])
	print("== 结果：%s（fails=%d）==" % ["PASS" if fails == 0 else "FAIL", fails])
	get_tree().quit(0 if fails == 0 else 1)
