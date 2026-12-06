extends SceneTree
## 把分段烘焙产物合并成一份标准 data.json + atlas.png。
##
## 为什么合并而不是改运行时：
## 现有 GpuUnitAnim 只认「一个 data.json + 一张 atlas」，但它支持 state_orders
## （每状态一份绘制顺序）。分段数据本来就有正确的段内顺序，合并时保留
## state_orders 即可，运行时和事件触发链一行都不用改。
##
## 输入：<seg_dir>/<state>/{data.json, atlas.png}
## 输出：<seg_dir>/{data.json, atlas.png}

const UNITS := [
	{
		"id": "sunflower",
		"seg_dir": "D:/godot/工程/pvz2同人gpu动画版/assets/anim/plant/sunflower/sunflower/gpu_xml",
		"pieces_dir": "D:/PVZ/资源图片/动画/植物/向日葵/images/images/1536/initial/plant/sunflower",
		"out": "D:/godot/工程/pvz2同人gpu动画版/assets/anim/plant/sunflower/sunflower/gpu_xml",
		"states": ["idle", "special", "plantfood_on", "plantfood", "plantfood_off", "water"],
		# 循环是「状态内」语义（动画资源本身不循环）。攻击/植物food 不循环。
		"loops": {"idle": true, "special": false, "plantfood_on": false,
			"plantfood": false, "plantfood_off": false, "water": false},
	},
	{
		"id": "zombie_tutorial",
		"seg_dir": "D:/godot/工程/pvz2同人gpu动画版/assets/anim/zombie/modern/zombie_tutorial/zombie_tutorial/gpu_xml",
		"pieces_dir": "D:/PVZ/资源图片/动画/僵尸/普通僵尸/images/images/1536/initial/zombie/zombie_tutorial",
		"out": "D:/godot/工程/pvz2同人gpu动画版/assets/anim/zombie/modern/zombie_tutorial/zombie_tutorial/gpu_xml",
		"states": ["idle", "walk", "eat", "die"],
		# 走路/啃食在状态内循环；die 只播一次。
		"loops": {"idle": true, "walk": true, "eat": true, "die": false},
	},
	# 2026-12-06 菜问转 XFL（与 prefab 采样相比：`plantfood_on` 从 7 帧恢复成 30 帧）。
	{
		"id": "bonkchoy",
		"seg_dir": "D:/godot/工程/pvz2同人gpu动画版/assets/anim/plant/bonkchoy/bonkchoy/gpu_xml",
		"pieces_dir": "D:/PVZ/资源图片/动画/植物/菜问/images/images/1536/initial/plant/bonkchoy",
		"out": "D:/godot/工程/pvz2同人gpu动画版/assets/anim/plant/bonkchoy/bonkchoy/gpu_xml",
		"states": ["idle", "idle2", "idle3", "attack", "attack2", "attack3", "attack4",
			"attack5", "plantfood_on", "plantfood", "plantfood_off", "water"],
		# 只有 idle 循环；其余（含待机轮播名单里的 idle2/idle3）由
		# `VisualComponent.idle_playlist` 强制非循环，与 prefab 采样数据一致。
		"loops": {"idle": true},
		# 与现有 `gpu/data.json` 一样是独立 GPU（删 AP、不要美术树）。
		"standalone": true,
		"strip_tree": false,
	},
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var only := OS.get_environment("PVZ_UNIT")
	for raw in UNITS:
		var u: Dictionary = raw
		if not only.is_empty() and String(u["id"]) != only:
			continue
		_merge_one(u)
	quit(0)


func _merge_one(u: Dictionary) -> void:
	var seg_dir := String(u["seg_dir"])
	var out_dir := String(u["out"])
	# 1) 全量碎图打包成一张 atlas
	var imgs := _load_pieces(String(u["pieces_dir"]))
	if imgs.is_empty():
		push_error("[merge] 碎图加载失败")
		quit(1)
		return
	var packed := _pack(imgs)
	var atlas: Image = packed["image"]
	var rects: Dictionary = packed["rects"]
	atlas.save_png(out_dir.path_join("atlas.png"))
	var aw := float(atlas.get_width())
	var ah := float(atlas.get_height())

	# 2) 读各段，收集部件并集（按段的出现顺序）
	var segments: Array = []
	var part_order: Array = []
	var seen := {}
	for st in (u["states"] as Array):
		var p := seg_dir.path_join(String(st)).path_join("data.json")
		if not FileAccess.file_exists(p):
			continue
		var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(p))
		var names: Array = []
		for part in (doc.get("parts", []) as Array):
			var nm := String((part as Dictionary)["name"])
			names.append(nm)
			if not seen.has(nm):
				seen[nm] = true
				part_order.append(nm)
		segments.append({
			"state": String(st), "doc": doc, "count": int(doc.get("frames", 0)),
			"order": names,
		})

	var total := 0
	var offsets := {}
	for seg in segments:
		offsets[String((seg as Dictionary)["state"])] = total
		total += int((seg as Dictionary)["count"])

	# 3) 合并 parts：每段区间用自己的行（UV 重映射），区间外零行
	var parts_out: Array = []
	for pid in part_order:
		var rows: Array = []
		rows.resize(total)
		for i in total:
			rows[i] = _zero_row()
		var base := Vector2.ONE
		var groups: Array = []
		var pname := String(pid).get_file()
		var src_rect: Rect2 = rects.get(pname, Rect2())
		if src_rect.size.x > 0.0:
			base = src_rect.size
		for seg in segments:
			var sd: Dictionary = seg
			var doc: Dictionary = sd["doc"]
			var src_part: Dictionary = {}
			for part in (doc.get("parts", []) as Array):
				if String((part as Dictionary)["name"]) == String(pid):
					src_part = part
					break
			if src_part.is_empty():
				continue
			if (src_part.get("groups", []) as Array).size() > 0 and groups.is_empty():
				groups = (src_part["groups"] as Array).duplicate()
			var off := int(offsets[String(sd["state"])])
			var src_rows: Array = src_part["frames"]
			for k in int(sd["count"]):
				var row: Array = (src_rows[k] as Array).duplicate()
				if float(row[6]) >= 0.5 and src_rect.size.x > 0.0:
					row[7] = src_rect.position.x / aw
					row[8] = src_rect.position.y / ah
					row[9] = src_rect.end.x / aw
					row[10] = src_rect.end.y / ah
				rows[off + k] = row
		parts_out.append({
			"name": pid, "base_px": [base.x, base.y], "centered": false,
			"offset": [0, 0], "z": part_order.find(pid), "frames": rows,
			"groups": groups,
		})

	# 4) states / state_orders / lengths / loops
	var states := {}
	var state_orders := {}
	var lengths := {}
	var loops := {}
	for seg in segments:
		var sd2: Dictionary = seg
		var st := String(sd2["state"])
		var cnt := int(sd2["count"])
		states[st] = [int(offsets[st]), cnt]
		lengths[st] = float(cnt) / 30.0
		loops[st] = bool((u.get("loops", {}) as Dictionary).get(st, st == "idle"))
		# 该段的绘制顺序 → 全局 parts 索引
		var order: Array = []
		for nm in (sd2["order"] as Array):
			var gi := part_order.find(nm)
			if gi >= 0 and not order.has(gi):
				order.append(gi)
		# 补齐该段用到但顺序表漏掉的
		for i in part_order.size():
			if not order.has(i):
				var in_seg := false
				for part in ((sd2["doc"] as Dictionary).get("parts", []) as Array):
					if String((part as Dictionary)["name"]) == String(part_order[i]):
						in_seg = true
						break
				if in_seg:
					order.append(i)
		state_orders[st] = order

	# 根运动（ground）与动画方法事件（methods）沿用原 gpu/data.json：
	# XFL 的 XML 只描述图形层，不带逐帧位移与 Call Method 轨道。
	# 丢了 ground 僵尸会"卡在原地"；丢了 methods 向日葵的大招/产出不会触发。
	var ground: Dictionary = {}
	var methods: Dictionary = {}
	var default_vkey := ""
	var old_path := out_dir.get_base_dir().path_join("gpu/data.json")
	if FileAccess.file_exists(old_path):
		var old_doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(old_path))
		if old_doc != null:
			ground = old_doc.get("ground", {}) as Dictionary
			methods = old_doc.get("methods", {}) as Dictionary
			default_vkey = String(old_doc.get("default_vkey", ""))
	# 变体位契约：`groups` 由烘焙器产出（XFL 只能分辨 gate_skin_custom 这一类），
	# `default_vkey` 必须与 groups 等长，否则运行时 `group_variant_key()` 会退回全 0。
	# 沿用旧值时长度对不上就重置成全 0 —— 不猜哪一位该是 1。
	var out_groups: Array = []
	for part in parts_out:
		for g in ((part as Dictionary).get("groups", []) as Array):
			if not out_groups.has(String(g)):
				out_groups.append(String(g))
	if default_vkey.length() != out_groups.size():
		default_vkey = "0".repeat(out_groups.size())
	# 根运动沿用旧数据时**按新片段帧数重排**：XFL 的段帧数与 prefab 采样往往不同
	# （菜问 plantfood 75→30、plantfood_on 7→30），直接照抄会让数组长度和 `states` 对不上。
	# 长截短补（补最后一个样本；旧数据没有该段就补零），语义与原来逐帧取第 i 个样本一致。
	var ground_fixed: Dictionary = {}
	for st in (states as Dictionary).keys():
		var cnt2 := int((states as Dictionary)[st][1])
		var src2: Array = (ground.get(st, []) as Array)
		var rows2: Array = []
		rows2.resize(cnt2)
		for i in cnt2:
			if src2.is_empty():
				rows2[i] = [0.0, 0.0]
			elif i < src2.size():
				rows2[i] = src2[i]
			else:
				rows2[i] = src2[src2.size() - 1]
		ground_fixed[st] = rows2
	ground = ground_fixed
	var out := {
		"id": String(u["id"]), "fps": 30.0, "frames": total, "states": states,
		"atlas_size": [aw, ah], "stride": 4, "parts": parts_out,
		"lengths": lengths, "loops": loops, "methods": methods, "ground": ground,
		# `standalone`：独立 GPU（删主 AP、烘焙数据自驱）= true；仍要用 AP 跑方法轨 /
		# 根运动的混合路径 = false（默认）。**不要无条件写 false**：植物早就走独立路径，
		# 写 false 会把它退回混合路径（TD-025 的那类静默退化）。
		# `strip_tree`：整棵美术树都不要才 true；要留容器给变体容器读 visible 就 false。
		"state_orders": state_orders, "default_vkey": default_vkey,
		"standalone": bool(u.get("standalone", false)),
		"strip_tree": bool(u.get("strip_tree", false)),
	}
	var f := FileAccess.open(out_dir.path_join("data.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	print("[merge] frames=%d parts=%d atlas=%dx%d" % [total, parts_out.size(), int(aw), int(ah)])
	print("[merge] states=%s" % str(states))
	print("[merge] state_orders sizes=%s" % str(_sizes(state_orders)))


func _sizes(d: Dictionary) -> Dictionary:
	var o := {}
	for k in d.keys():
		o[k] = (d[k] as Array).size()
	return o


func _load_pieces(dir_path: String) -> Dictionary:
	var out := {}
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var fn := dir.get_next()
	while fn != "":
		if fn.to_lower().ends_with(".png"):
			var im := Image.load_from_file(dir_path.path_join(fn))
			if im != null:
				out[fn.get_basename()] = im
		fn = dir.get_next()
	dir.list_dir_end()
	return out


func _pack(imgs: Dictionary) -> Dictionary:
	var keys: Array = imgs.keys()
	keys.sort_custom(func(a, b): return (imgs[a] as Image).get_height() > (imgs[b] as Image).get_height())
	const W := 2048
	const PAD := 2
	var px := 0
	var py := 0
	var row_h := 0
	var rects := {}
	for k in keys:
		var im: Image = imgs[k]
		var w := im.get_width()
		var h := im.get_height()
		if px + w + PAD > W and px > 0:
			px = 0
			py += row_h + PAD
			row_h = 0
		rects[k] = Rect2(px, py, w, h)
		px += w + PAD
		row_h = maxi(row_h, h)
	var atlas := Image.create_empty(W, py + row_h, false, Image.FORMAT_RGBA8)
	for k in keys:
		var im2: Image = imgs[k]
		var r2: Rect2 = rects[k]
		atlas.blit_rect(im2, Rect2i(0, 0, im2.get_width(), im2.get_height()),
			Vector2i(int(r2.position.x), int(r2.position.y)))
	return {"image": atlas, "rects": rects}


func _zero_row() -> Array:
	return [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
		1.0, 1.0, 1.0, 1.0]
