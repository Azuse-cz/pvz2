extends SceneTree
## 用 prefab 烘焙数据（视觉基准）校准 XML 烘焙的平移偏移。
##
## 不推算公式：直接拿两边「同一图块尺寸」的部件在同一帧的位置差，
## 取中位数作为该单位的 offset。缩放从 prefab 读，也不猜。
##
## 输出：打印建议 offset，供填进 bake_xfl_xml.gd 的 UNITS。

const PAIRS := [
	{
		"id": "zombie_tutorial",
		"prefab_data": "D:/godot/工程/pvz2同人gpu动画版/assets/anim/zombie/modern/zombie_tutorial/zombie_tutorial/gpu/data.json",
		"xml_data": "D:/godot/工程/pvz2同人gpu动画版/assets/anim/zombie/modern/zombie_tutorial/zombie_tutorial/gpu_xml/data.json",
		"state": "walk",
	},
	{
		# 菜问转 XFL 的标定：拿现有 prefab 采样数据当视觉基准。
		"id": "bonkchoy",
		"prefab_data": "D:/godot/工程/pvz2同人gpu动画版/assets/anim/plant/bonkchoy/bonkchoy/gpu/data.json",
		"xml_data": "D:/godot/工程/pvz2同人gpu动画版/ai_workspace/gpu_xml_bonkchoy/data.json",
		"state": "idle",
	},
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for raw in PAIRS:
		var p: Dictionary = raw
		_calibrate(p)
	quit(0)


func _calibrate(p: Dictionary) -> void:
	var prefab := _load(String(p["prefab_data"]))
	var xml := _load(String(p["xml_data"]))
	if prefab.is_empty() or xml.is_empty():
		print("[cal] 数据读取失败")
		return
	var state := String(p["state"])
	# 取该状态中间的帧，两边都填满
	var ps: Array = (prefab.get("states", {}) as Dictionary).get(state, [0, 1]) as Array
	var xs: Array = (xml.get("states", {}) as Dictionary).get(state, [0, 1]) as Array
	var pf := int(ps[0]) + int(ps[1]) / 2
	var xf := int(xs[0]) + int(xs[1]) / 2
	# prefab: base_px -> 位置（同尺寸只取第一个可见）
	var pmap := {}
	for part in (prefab.get("parts", []) as Array):
		var pd: Dictionary = part
		var row: Array = pd["frames"][pf]
		if float(row[6]) < 0.5:
			continue
		var key := "%dx%d" % [int(float((pd["base_px"] as Array)[0])), int(float((pd["base_px"] as Array)[1]))]
		if not pmap.has(key):
			pmap[key] = Vector2(float(row[4]), float(row[5]))
	var deltas: Array = []
	for part in (xml.get("parts", []) as Array):
		var xd: Dictionary = part
		var row2: Array = xd["frames"][xf]
		if float(row2[6]) < 0.5:
			continue
		var key2 := "%dx%d" % [int(float((xd["base_px"] as Array)[0])), int(float((xd["base_px"] as Array)[1]))]
		if not pmap.has(key2):
			continue
		var d: Vector2 = (pmap[key2] as Vector2) - Vector2(float(row2[4]), float(row2[5]))
		deltas.append(d)
	if deltas.is_empty():
		print("[cal] %s 没有匹配到同尺寸部件" % String(p["id"]))
		return
	deltas.sort_custom(func(a, b): return a.x < b.x)
	var med: Vector2 = deltas[deltas.size() / 2]
	print("[cal] %s matched=%d  offset=(%.2f, %.2f)" % [String(p["id"]), deltas.size(), med.x, med.y])
	# 分布：看是不是常数（常数才说明只差平移）
	var mx := 0.0
	for d in deltas:
		mx = maxf(mx, ((d as Vector2) - med).length())
	print("[cal] %s 偏离中位数的最大距离=%.2f（越小越可信）" % [String(p["id"]), mx])


func _load(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}
