extends SceneTree
## 从 XFL 源数据烘焙 GPU 动画（不读 prefab，prefab 只做视觉对照）。
##
## 输入：XFL JSON（sprite/main_sprite 的 append/change timeline）
##      + 图集 JSON（resources[].ax/ay/aw/ah，中心原点）
##      + 源图集 PNG（直接当 GPU atlas，不重打）
## 输出：out_dir/data.json + atlas.png（格式兼容现有 GpuUnitAnim）
##
## 部件身份 = 「sprite 名 + 实例 index」，避免同名 sprite 串位。
## 坐标映射：GPU = XFL * ART_SCALE + OFFSET（实测拟合，见文档 §21.11）。

const FPS := 30.0
const ART_SCALE := 1.4
const OFFSET := Vector2(-2.0, -52.0)
var _dbg2 := false
var _skin_of := {}
var _pieces_dir := ""
var _canvas_w := 0.0
var _canvas_h := 0.0

const UNITS := [
	{
		"id": "sunflower",
		"xfl": "D:/PVZ/资源图片/动画/植物/向日葵/SUNFLOWER.XFL/SUNFLOWER.JSON",
		"atlas_json": "D:/PVZ/资源图片/动画/植物/向日葵/PlantSunflower_1536.json",
		"atlas_png": "D:/PVZ/资源图片/动画/植物/向日葵/images/PLANTSUNFLOWER_1536_00.PNG",
		"pieces_dir": "D:/PVZ/资源图片/动画/植物/向日葵/images/images/1536/initial/plant/sunflower",
		"out": "D:/godot/工程/pvz2同人gpu动画版/assets/anim/plant/sunflower/sunflower/gpu_xfl",
		"state_order": ["idle", "special", "plantfood_on", "plantfood", "plantfood_off", "water"],
		"state_len": {"idle": 60, "special": 60, "plantfood_on": 15, "plantfood": 15,
			"plantfood_off": 15, "water": 65},
		"loops": {"idle": true, "special": false, "plantfood_on": false,
			"plantfood": false, "plantfood_off": false, "water": false},
	},
]


func _to_int(v: Variant) -> int:
	if typeof(v) in [TYPE_INT, TYPE_FLOAT]:
		return int(v)
	return 0

func _to_float(v: Variant) -> float:
	if typeof(v) in [TYPE_INT, TYPE_FLOAT]:
		return float(v)
	return 0.0

func _to_str(v: Variant) -> String:
	if typeof(v) == TYPE_STRING:
		return v as String
	return ""

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var only := OS.get_environment("PVZ_UNIT")
	for raw in UNITS:
		var cfg: Dictionary = raw
		if not only.is_empty() and str(cfg["id"]) != only:
			continue
		await _bake(cfg)
	print("[xfl] done")
	quit(0)


func _bake(cfg: Dictionary) -> void:
	var id := str(cfg["id"])
	var out_dir := str(cfg["out"])
	DirAccess.make_dir_recursive_absolute(out_dir)
	var xfl := _read_json(str(cfg["xfl"]))
	var atlas_doc := _read_json(str(cfg["atlas_json"]))
	if xfl.is_empty() or atlas_doc.is_empty():
		push_error("[xfl] JSON 读取失败 " + id)
		return

	_canvas_w = _to_float(xfl.get("size", [390, 390])[0])
	_canvas_h = _to_float(xfl.get("size", [390, 390])[1])
	var atlas_img0 := Image.load_from_file(str(cfg["atlas_png"]))
	var aw0 := float(atlas_img0.get_width()) if atlas_img0 != null else 256.0
	var ah0 := float(atlas_img0.get_height()) if atlas_img0 != null else 512.0
	_pieces_dir = String(cfg["pieces_dir"])
	var packed := _pack_pieces(String(cfg["pieces_dir"]))
	if packed.is_empty():
		push_error("[xfl] 碎图打包失败")
		return
	var atlas_img: Image = packed["image"]
	var atlas_rects: Dictionary = packed["rects"]
	var rects := {}
	var images := _parse_images(xfl.get("image", []) as Array, atlas_rects)
	var sprites: Array = []
	for s in (xfl.get("sprite", []) as Array):
		if s is Dictionary:
			sprites.append(_parse_sprite(s as Dictionary))
	# 每个 sprite 的逐帧 timeline（只展开一层子 sprite，足够本样本）
	var sprite_tl: Array = []
	for sd in sprites:
		sprite_tl.append(_build_frames(sd as Dictionary, sprites, images))
	var main_frames: Array = (xfl.get("main_sprite", {}) as Dictionary).get("frame", []) as Array
	var total := main_frames.size()
	if total <= 0:
		push_error("[xfl] main_sprite 无帧")
		return

	print("[xfl] images[0..3]=", images.slice(0,4).map(func(x): return x["part"]))
	print("[xfl] sprite_tl[0][0]=", (sprite_tl[0][0] as Array).slice(0,2))
	for _i in [1,2,4,5]:
		print("[xfl] sprite_tl[", _i, "][0]=", (sprite_tl[_i][0] as Array).slice(0,2))
	# 逐帧 timeline：index -> ent（id 唯一）
	var root_xf := Transform2D(Vector2(1.0, 0.0), Vector2(0.0, 1.0),
		Vector2(-_to_float(_canvas_w) * 0.5, -_to_float(_canvas_h) * 0.5))
	var timelines: Array = []
	var _dbg_done := false
	var main_snaps: Array = _build_frames({"frames": main_frames}, sprites, images)
	for f in main_frames:
		var act: Array = main_snaps[timelines.size()] as Array
		if not _dbg_done:
			_dbg_done = true
			print("[xfl] main f0 act=", act.size(), " first3=", act.slice(0, 3))
		var flat: Array = []
		for e in act:
			_expand_instance(e as Dictionary, root_xf, sprites, images, sprite_tl, flat, 0, "")
		if timelines.is_empty():
			print("[xfl] flat f0 ids=", flat.map(func(x): return x["id"]).slice(0,6))
		if timelines.size() == 5:
			print("[xfl] f5 act0=", act[0], " flat ids=", flat.map(func(x): return x["id"]).slice(0,4))
		timelines.append(flat)

	# 部件身份全集（按首次出现顺序）
	var part_ids: Array = []
	var seen := {}
	for tl in timelines:
		for ent in (tl as Array):
			var eid := _to_str((ent as Dictionary)["id"])
			if not seen.has(eid):
				seen[eid] = true
				part_ids.append(eid)
				_skin_of[eid] = bool((ent as Dictionary).get("skin", false))
	# 绘制顺序 = XFL 实例 index 升序（父 index → 子 index）。
	# part_ids 现在按首次出现收集，跨状态会乱；这里按路径里的数字段重排。
	part_ids.sort_custom(func(a, b): return _path_less(String(a), String(b)))
	print("[xfl] %s frames=%d parts=%d" % [id, total, part_ids.size()])
	print("[xfl] timelines=", timelines.size(), " tl[5]=", (timelines[5] as Array).size(),
		" tl5_ids=", (timelines[5] as Array).slice(0,4).map(func(x): return x["id"]))

	# 组帧数据（stride=4，兼容现有 shader）
	var doc_parts: Array = []
	for pid in part_ids:
		var rows: Array = []
		for fi in total:
			var hit: Dictionary = {}
			for ent in (timelines[fi] as Array):
				if _to_str((ent as Dictionary)["id"]) == _to_str(pid):
					hit = ent
					break
			if hit.is_empty():
				rows.append(_zero_row())
			else:
				rows.append(_frame_row(hit, images))
		var pname := _to_str(pid).get_file()
		var img_idx := _image_index_of(pname, images)
		var base := Vector2.ONE
		var uv := [0.0, 0.0, 0.0, 0.0]
		if img_idx >= 0:
			var im: Dictionary = images[img_idx]
			# base_px 必须是「图集里那块的实际像素尺寸」，不能是 XFL 的逻辑 size：
			# shader 会再乘 uv_px/base_px，用逻辑尺寸会整体放大（碎图是逻辑的 1.28 倍）。
			var src_r: Rect2 = atlas_rects.get(pname, Rect2())
			if src_r.size.x > 0.0:
				base = src_r.size
			else:
				base = im["size"]
			var r: Rect2 = im["rect"]
			# 矩形是 PNG 像素坐标：归一化必须用 PNG 实际尺寸（不是 atlas 容器尺寸）
			var aw := float(atlas_img.get_width())
			var ah := float(atlas_img.get_height())
			uv = [r.position.x / aw, r.position.y / ah, r.end.x / aw, r.end.y / ah]
		# 把 UV 写进每个可见帧
		for row in rows:
			var rr: Array = row
			if float(rr[6]) >= 0.5:
				rr[7] = uv[0]; rr[8] = uv[1]; rr[9] = uv[2]; rr[10] = uv[3]
		# 皮肤/变体识别：源 XFL 里 custom_*/sunglasses_* 是可选皮肤，默认不显示。
		# 给它们挂 group，运行时按容器显隐选 mesh（和现有 GPU 数据同一机制）。
		var groups: Array = []
		if bool(_skin_of.get(pid, false)):
			groups.append("gate_skin_custom")
		doc_parts.append({
			"name": pid, "base_px": [base.x, base.y], "centered": false,
			"offset": [0, 0], "z": part_ids.find(pid), "frames": rows,
			"groups": groups,
		})

	# 状态（从 XFL label）
	var states := {}
	var labels_at := {}
	for i in main_frames.size():
		var lab := _to_str((main_frames[i] as Dictionary).get("label", ""))
		if not lab.is_empty() and not labels_at.has(lab):
			labels_at[lab] = i
	var lengths := {}
	var state_len: Dictionary = cfg["state_len"]
	var loops: Dictionary = cfg["loops"]
	for st in (cfg["state_order"] as Array):
		var s := _to_str(st)
		if not labels_at.has(s):
			continue
		states[s] = [_to_int(labels_at[s]), _to_int(state_len.get(s, 0))]
		lengths[s] = float(state_len.get(s, 0)) / FPS

	# atlas：碎图已在前面打包，这里只落盘
	atlas_img.save_png(out_dir.path_join("atlas.png"))
	var doc := {
		"id": id, "fps": FPS, "frames": total, "states": states,
		"atlas_size": [atlas_img.get_width(), atlas_img.get_height()],
		"stride": 4, "parts": doc_parts,
		"lengths": lengths, "loops": loops, "methods": {}, "ground": {},
		"state_orders": {},
	}
	var file := FileAccess.open(out_dir.path_join("data.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(doc))
	file.close()
	print("[xfl] %s 写入 %s states=%s" % [id, out_dir, str(states)])
	_bake_segments(cfg, timelines, atlas_rects, images, states, total)



## 把碎图目录打包成一张 atlas（shelf packing，按高度降序，2px padding 防串色）。
## 返回 {image: Image, rects: {part_name: Rect2}}
func _pack_pieces(dir_path: String) -> Dictionary:
	var names: Array[String] = []
	var files := DirAccess.open(dir_path)
	if files == null:
		push_error("[xfl] 碎图目录打不开 " + dir_path)
		return {}
	files.list_dir_begin()
	var fn := files.get_next()
	while fn != "":
		if fn.to_lower().ends_with(".png"):
			names.append(fn)
		fn = files.get_next()
	files.list_dir_end()
	if names.is_empty():
		return {}
	# 按高度降序，减少空洞
	var imgs := {}
	for n in names:
		var im := Image.load_from_file(dir_path.path_join(n))
		if im != null:
			imgs[n.get_basename()] = im
	var keys := imgs.keys()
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
		rects[String(k)] = Rect2(px, py, w, h)
		px += w + PAD
		row_h = maxi(row_h, h)
	var total_h := py + row_h
	var atlas := Image.create_empty(W, total_h, false, Image.FORMAT_RGBA8)
	for k in keys:
		var im: Image = imgs[k]
		var r: Rect2 = rects[String(k)]
		atlas.blit_rect(im, Rect2i(0, 0, im.get_width(), im.get_height()),
			Vector2i(int(r.position.x), int(r.position.y)))
	return {"image": atlas, "rects": rects}


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}


func _atlas_size_x(doc: Dictionary) -> int:
	for r0 in (doc.get("resources", []) as Array):
		if r0 is Dictionary and bool((r0 as Dictionary).get("atlas", false)):
			return _to_int((r0 as Dictionary).get("width", 0))
	return 256

func _atlas_size_y(doc: Dictionary) -> int:
	for r0 in (doc.get("resources", []) as Array):
		if r0 is Dictionary and bool((r0 as Dictionary).get("atlas", false)):
			return _to_int((r0 as Dictionary).get("height", 0))
	return 512


func _atlas_rects(doc: Dictionary, w: float = 0.0, h: float = 0.0) -> Dictionary:
	var out := {}
	var cx := w * 0.5 if w > 0.0 else float(_atlas_size_x(doc)) * 0.5
	var cy := h * 0.5 if h > 0.0 else float(_atlas_size_y(doc)) * 0.5
	for r0 in (doc.get("resources", []) as Array):
		if not (r0 is Dictionary):
			continue
		var r: Dictionary = r0
		if not (r.has("ax") and r.has("ay") and r.has("aw") and r.has("ah")):
			continue
		var x0 := cx + float(r["ax"]) - absf(float(r["aw"]))
		var y0 := cy + float(r["ay"]) - absf(float(r["ah"]))
		var x1 := cx + float(r["ax"])
		var y1 := cy + float(r["ay"])
		out[_to_str(r.get("id", ""))] = Rect2(x0, y0, x1 - x0, y1 - y0)
	return out


func _parse_images(images: Array, rects: Dictionary) -> Array:
	var out: Array = []
	for im0 in images:
		if not (im0 is Dictionary):
			continue
		var im: Dictionary = im0
		var name := _to_str(im.get("name", ""))
		var cut := name.rfind("|")
		var image_id := name.substr(cut + 1) if cut >= 0 else name
		var part := name.substr(0, maxi(cut, 0)).get_file()
		var sz: Array = im.get("size", [1, 1])
		var src_rect: Rect2 = rects.get(part, Rect2())
		if src_rect.size.x <= 0.0:
			src_rect = rects.get(image_id, Rect2())
		out.append({
			"id": image_id, "part": part,
			"size": Vector2(float(sz[0]), float(sz[1])),
			"local": _read_transform(im.get("transform", [])),
			"rect": src_rect,
		})
	return out


func _parse_sprite(d: Dictionary) -> Dictionary:
	var frames: Array = []
	for f0 in (d.get("frame", []) as Array):
		if not (f0 is Dictionary):
			continue
		var f: Dictionary = f0
		frames.append({
			"label": str(f.get("label", "")),
			"remove": _indices(f.get("remove", [])),
			"append": f.get("append", []),
			"change": f.get("change", []),
		})
	return {"name": _to_str(d.get("name", "")), "frames": frames}


func _indices(arr: Variant) -> Array:
	var out: Array = []
	if typeof(arr) != TYPE_ARRAY:
		return out
	for r in (arr as Array):
		if r is Dictionary:
			out.append(_to_int((r as Dictionary).get("index", 0)))
	return out


func _read_transform(a: Variant) -> Transform2D:
	if typeof(a) != TYPE_ARRAY:
		return Transform2D.IDENTITY
	var arr: Array = a
	if arr.size() >= 6:
		return Transform2D(Vector2(arr[0], arr[1]), Vector2(arr[2], arr[3]), Vector2(arr[4], arr[5]))
	if arr.size() >= 2:
		return Transform2D(Vector2(1.0, 0.0), Vector2(0.0, 1.0), Vector2(float(arr[0]), float(arr[1])))
	return Transform2D.IDENTITY


## XFL 是增量格式：append 只在部件首次出现时写一次，后续帧只有 change/remove。
## 必须跨帧维护 active，再输出每帧快照；单帧解析会把后续帧全部退化成 fallback。
func _build_frames(sd: Dictionary, sprites: Array, images: Array) -> Array:
	var active := {}
	var frames_out: Array = []
	for f0 in (sd.get("frames", []) as Array):
		var frame: Dictionary = f0
		for i in (frame.get("remove", []) as Array):
			active.erase(_to_int(i))
		for a0 in (frame.get("append", []) as Array):
			if not (a0 is Dictionary):
				continue
			var a: Dictionary = a0
			var idx := _to_int(a.get("index", 0))
			var is_spr := bool(a.get("sprite", false))
			var r := _to_int(a.get("resource", 0))
			var nm := ""
			if is_spr and r >= 0 and r < sprites.size():
				nm = _to_str((sprites[r] as Dictionary).get("name", ""))
			elif not is_spr and r >= 0 and r < images.size():
				nm = _to_str((images[r] as Dictionary).get("part", ""))
			active[idx] = {
				"is_sprite": is_spr, "res": r, "name": nm,
				"xform": Transform2D.IDENTITY, "anim_frame": 0,
				"color": Color.WHITE, "_idx": idx,
			}
		for c0 in (frame.get("change", []) as Array):
			if not (c0 is Dictionary):
				continue
			var c: Dictionary = c0
			var idx2 := _to_int(c.get("index", 0))
			if not active.has(idx2):
				# 转换器在这里直接报错：change 只能作用于已 append 的实例。
				# 造 resource-0 占位会凭空多出部件（显隐错误的来源），这里跳过。
				continue
			var e: Dictionary = active[idx2]
			e["xform"] = _read_transform(c.get("transform", []))
			e["anim_frame"] = _to_int(c.get("anim_frame_num", 0))
			var col: Variant = c.get("color", null)
			if typeof(col) == TYPE_ARRAY and (col as Array).size() >= 4:
				var ca: Array = col
				e["color"] = Color(_to_float(ca[0]), _to_float(ca[1]), _to_float(ca[2]), _to_float(ca[3]))
		# 绘制顺序 = XFL 实例 index 升序。Dictionary.keys() 不保证插入序，
		# 不排序会出现「脸盖住眼睛/嘴」这种层序错误。
		var keys: Array = active.keys()
		keys.sort()
		var snap: Array = []
		for k in keys:
			snap.append((active[k] as Dictionary).duplicate())
		frames_out.append(snap)
	return frames_out


func _expand_instance(ent: Dictionary, parent: Transform2D, sprites: Array,
		images: Array, sprite_tls: Array, out: Array, depth: int, path: String,
		skin: bool = false, parent_color: Color = Color.WHITE) -> void:
	if depth > 8:
		return
	var comp: Transform2D = parent * (ent["xform"] as Transform2D)
	# XFL 的 modulate 是父子逐级相乘（转换器 compose_color）
	var col: Color = parent_color * (ent["color"] as Color)
	var nm_self := _to_str(ent.get("name", ""))
	var is_skin := skin or nm_self.begins_with("custom_") or nm_self.begins_with("sunglasses_")
	if depth == 0 and path == "" and not _dbg2:
		_dbg2 = true
		print("[xfl] EXPAND entry is_sprite=", ent["is_sprite"], " type=", typeof(ent["is_sprite"]), " res=", ent["res"])
	if bool(ent["is_sprite"]):
		var res := _to_int(ent["res"])
		if res < 0 or res >= sprite_tls.size():
			return
		var tls: Array = sprite_tls[res]
		var af := _to_int(ent["anim_frame"])
		if tls.is_empty():
			return
		var child_frame: Array = tls[af % tls.size()] as Array
		for ch in child_frame:
			var cd: Dictionary = ch as Dictionary
			if not cd.has("is_sprite"):
				# sprite_tls 已展开成 image 部件：直接累积父变换
				out.append({
					"id": _to_str(cd.get("id", "")), "part": _to_str(cd.get("part", "")),
					"xform": comp * (cd.get("xform", Transform2D.IDENTITY) as Transform2D),
					"res": _to_int(cd.get("res", 0)), "color": col * (cd.get("color", Color.WHITE) as Color),
				})
			else:
				_expand_instance(cd, comp, sprites, images, sprite_tls,
					out, depth + 1, path + "/" + str(_to_int(ent.get("_idx", 0))), is_skin, col)
	else:
		var res2 := _to_int(ent["res"])
		if res2 < 0 or res2 >= images.size():
			return
		var im: Dictionary = images[res2]
		# id = 图集 image 的 part 名 + 实例 index；用 comp 的平移量化避免同名合并
		# 稳定身份 = 实例路径 + 图集图块名（不再用坐标，坐标每帧都在变）
		var key: String = "%s/%s" % [path, _to_str(im["part"])]
		out.append({
			"id": key, "part": _to_str(im["part"]),
			"xform": comp * (im["local"] as Transform2D),
			"res": res2, "color": col, "skin": is_skin,
		})


func _frame_row(ent: Dictionary, images: Array) -> Array:
	var xf: Transform2D = ent["xform"]
	var pos := xf.origin * ART_SCALE + OFFSET
	var c: Color = ent["color"]
	return [xf.x.x * ART_SCALE, xf.x.y * ART_SCALE,
		xf.y.x * ART_SCALE, xf.y.y * ART_SCALE,
		pos.x, pos.y, 1.0, 0.0, 0.0, 0.0, 0.0,
		c.r, c.g, c.b, c.a]


func _zero_row() -> Array:
	return [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
		0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0]


func _image_index_of(part: String, images: Array) -> int:
	# part 可能是 "sunflower_face" 或 "IMAGE_..._SUNFLOWER_FACE"
	for i in images.size():
		var p := _to_str((images[i] as Dictionary).get("part", ""))
		if p == part or p.to_upper() == part.to_upper():
			return i
	return -1


## 比较两个部件路径的绘制顺序：按 "/" 分隔的数字段逐段比较。
## 例：/0/x < /6/x < /123/4/x < /123/7/x < /142/x
func _path_less(a: String, b: String) -> bool:
	var ka := _path_key(a)
	var kb := _path_key(b)
	var n := mini(ka.size(), kb.size())
	for i in n:
		if int(ka[i]) != int(kb[i]):
			return int(ka[i]) < int(kb[i])
	return ka.size() < kb.size()


func _path_key(p: String) -> Array:
	var out: Array = []
	for part in p.split("/"):
		if part.is_empty():
			continue          # 路径以 "/" 开头，首段是空串，不能让它 break
		if part.is_valid_int():
			out.append(int(part))
		else:
			break
	return out


## 按动画段独立输出：<out>/<state>/{data.json, atlas.png}
## 每段只含该段用到的部件与图块，层序在段内独立，避免跨状态互相盖。
func _bake_segments(cfg: Dictionary, timelines: Array, atlas_rects: Dictionary,
		images: Array, states: Dictionary, total: int) -> void:
	var id := _to_str(cfg["id"])
	var base_out := _to_str(cfg["out"])
	for st in states.keys():
		var rv: Array = states[st] as Array
		var start := int(rv[0])
		var count := int(rv[1])
		if count <= 0:
			continue
		# 该段用到的部件（按路径 index 排序）与图块
		var ids: Array = []
		var seen := {}
		var texs := {}
		for k in count:
			for ent in (timelines[start + k] as Array):
				var e: Dictionary = ent
				var eid := _to_str(e["id"])
				if not seen.has(eid):
					seen[eid] = true
					ids.append(eid)
				texs[_to_str(e.get("part", ""))] = true
		ids.sort_custom(func(a, b): return _path_less(String(a), String(b)))
		# 段内图集（只打包本段图块）
		var seg_img := _pack_subset(atlas_rects, texs)
		if seg_img == null:
			continue
		var seg_dir := base_out.path_join(String(st))
		DirAccess.make_dir_recursive_absolute(seg_dir)
		seg_img.save_png(seg_dir.path_join("atlas.png"))
		var aw := float(seg_img.get_width())
		var ah := float(seg_img.get_height())
		var seg_rects := _last_subset_rects
		var parts_out: Array = []
		for pid in ids:
			var rows: Array = []
			for k in count:
				var hit: Dictionary = {}
				for ent in (timelines[start + k] as Array):
					if _to_str((ent as Dictionary)["id"]) == _to_str(pid):
						hit = ent
						break
				if hit.is_empty():
					rows.append(_zero_row())
				else:
					rows.append(_frame_row_seg(hit, images, seg_rects, aw, ah))
			var pname := _to_str(pid).get_file()
			var sr: Rect2 = seg_rects.get(pname, Rect2())
			var groups: Array = []
			if bool(_skin_of.get(pid, false)):
				groups.append("gate_skin_custom")
			parts_out.append({
				"name": pid, "base_px": [sr.size.x, sr.size.y], "centered": false,
				"offset": [0, 0], "z": ids.find(pid), "frames": rows, "groups": groups,
			})
		var doc := {
			"id": id, "fps": FPS, "frames": count, "states": {String(st): [0, count]},
			"atlas_size": [aw, ah], "stride": 4, "parts": parts_out,
			"lengths": {String(st): float(count) / FPS},
			"loops": {String(st): bool((cfg["loops"] as Dictionary).get(String(st), false))},
			"methods": {}, "ground": {}, "state_orders": {},
		}
		var f := FileAccess.open(seg_dir.path_join("data.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify(doc))
		f.close()
		print("[xfl] %s/%s → %s parts=%d texs=%d atlas=%dx%d" % [
			id, st, seg_dir, parts_out.size(), texs.size(), int(aw), int(ah)])


var _last_subset_rects: Dictionary = {}

## 只打包给定图块集合（用原始碎图），返回新 Image；rects 存到 _last_subset_rects。
func _pack_subset(src_rects: Dictionary, only: Dictionary) -> Image:
	var keys: Array = []
	for k in only.keys():
		if src_rects.has(k):
			keys.append(String(k))
	if keys.is_empty():
		return null
	keys.sort_custom(func(a, b): return (src_rects[a] as Rect2).size.y > (src_rects[b] as Rect2).size.y)
	const W := 2048
	const PAD := 2
	var px := 0
	var py := 0
	var row_h := 0
	var rects := {}
	for k in keys:
		var r: Rect2 = src_rects[k]
		var w := int(r.size.x)
		var h := int(r.size.y)
		if px + w + PAD > W and px > 0:
			px = 0
			py += row_h + PAD
			row_h = 0
		rects[k] = Rect2(px, py, w, h)
		px += w + PAD
		row_h = maxi(row_h, h)
	var atlas := Image.create_empty(W, py + row_h, false, Image.FORMAT_RGBA8)
	# 从原有打包结果里拷？原 atlas 已丢，改用碎图目录重新加载
	for k in keys:
		var r2: Rect2 = rects[k]
		var src := Image.load_from_file(_pieces_dir.path_join(String(k) + ".png"))
		if src == null:
			continue
		atlas.blit_rect(src, Rect2i(0, 0, src.get_width(), src.get_height()),
			Vector2i(int(r2.position.x), int(r2.position.y)))
	_last_subset_rects = rects
	return atlas


func _frame_row_seg(ent: Dictionary, images: Array, seg_rects: Dictionary,
		aw: float, ah: float) -> Array:
	var row := _frame_row(ent, images)
	var pname := _to_str(ent.get("part", ""))
	var r: Rect2 = seg_rects.get(pname, Rect2())
	if r.size.x > 0.0:
		row[7] = r.position.x / aw
		row[8] = r.position.y / ah
		row[9] = r.end.x / aw
		row[10] = r.end.y / ah
	return row
