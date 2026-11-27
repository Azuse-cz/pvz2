extends Node

## 加载成本探针（开发期）：量 GpuUnitAnim 的烘焙数据解析成本。
##   godot --path <项目> res://tools/_perf_load.tscn
##
## 三件事：
##   1. 每份数据的冷启动耗时（= 一次重开战斗要付的钱，改动前）
##   2. warm_up() 全量冷启动 / 第二次调用（命中进程级缓存）
##   3. 命中缓存时单次 type_shared() 的成本（战斗热路径）

func _ready() -> void:
	var manifest: Dictionary = GpuUnitAnim.manifest()
	var seen := {}
	var paths: Array = []
	for k in manifest.keys():
		var p := String(manifest[k])
		if not seen.has(p):
			seen[p] = true
			paths.append(p)

	print("== 逐份冷启动解析（%d 份）==" % paths.size())
	var total := 0.0
	for p in paths:
		GpuUnitAnim.clear_cache()
		var t0 := Time.get_ticks_usec()
		GpuUnitAnim.type_shared(p)
		var dt := float(Time.get_ticks_usec() - t0) / 1000.0
		total += dt
		var t: Dictionary = GpuUnitAnim.type_shared(p)
		var parts: int = (t.get("parts", []) as Array).size()
		var frames: int = int((t.get("doc", {}) as Dictionary).get("frames", 0))
		var kb: int = FileAccess.get_file_as_bytes(p).size() / 1024
		print("  %-58s %6.1f ms  parts=%3d frames=%4d  json=%5d KB" % [
			p.trim_prefix("res://assets/anim/"), dt, parts, frames, kb])
	print("  冷启动合计 %.0f ms（改前：每次重开战斗都要付一次）" % total)

	GpuUnitAnim.clear_cache()
	var t1 := Time.get_ticks_usec()
	GpuUnitAnim.warm_up()
	var cold := float(Time.get_ticks_usec() - t1) / 1000.0
	var t2 := Time.get_ticks_usec()
	GpuUnitAnim.warm_up()
	var hot := float(Time.get_ticks_usec() - t2) / 1000.0
	var t3 := Time.get_ticks_usec()
	for i in 5000:
		GpuUnitAnim.type_shared(paths[0])
	var per := float(Time.get_ticks_usec() - t3) / 5000.0
	print("  warm_up 首次=%.0f ms  第二次=%.1f ms  命中缓存单次=%.3f us" % [cold, hot, per])
	get_tree().quit(0)
