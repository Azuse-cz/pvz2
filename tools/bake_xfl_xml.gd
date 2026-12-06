extends SceneTree
## 从 XFL 的 XML 结构烘焙 GPU 动画（权威层序）。
##
## 为什么不用 JSON：XFL JSON 的 append/remove 是增量语义，旧实例不 remove 会一直累积，
## 后段（plantfood/water）会把前面所有段的实例都带上（实测 223 个可见部件、重影）。
## XML 是层/帧结构：每个 DOMLayer 每帧最多一个元素，层顺序就是绘制顺序。
##
## 输入：SUNFLOWER.XFL/{DOMDocument.xml, LIBRARY/*.xml}
##      + 碎图目录（images/images/1536/initial/plant/sunflower/*.png）
## 输出：<out>/<state>/{data.json, atlas.png}
##
## 不读 prefab；不搬转换器的逐帧 z_index（顺序只由 layer 顺序决定）。

const FPS := 30.0
const ART_SCALE := 1.4
const OFFSET := Vector2(-2.0, -52.0)

const UNITS := [
	{
		"id": "sunflower",
		"doc_xml": "D:/PVZ/资源图片/动画/植物/向日葵/SUNFLOWER.XFL/DOMDocument.xml",
		"lib_dir": "D:/PVZ/资源图片/动画/植物/向日葵/SUNFLOWER.XFL/LIBRARY",
		"pieces_dir": "D:/PVZ/资源图片/动画/植物/向日葵/images/images/1536/initial/plant/sunflower",
		"out": "D:/godot/工程/pvz2同人gpu动画版/assets/anim/plant/sunflower/sunflower/gpu_xml",
		"prefab": "res://scenes/character/plant/sunflower.tscn",
		"states": ["idle", "special", "plantfood_on", "plantfood", "plantfood_off", "water"],
	},
	{
		"id": "zombie_tutorial",
		"doc_xml": "D:/PVZ/资源图片/动画/僵尸/普通僵尸/zombie_tutorial.xfl/DOMDocument.xml",
		"lib_dir": "D:/PVZ/资源图片/动画/僵尸/普通僵尸/zombie_tutorial.xfl/LIBRARY",
		"pieces_dir": "D:/PVZ/资源图片/动画/僵尸/普通僵尸/images/images/1536/initial/zombie/zombie_tutorial",
		"out": "D:/godot/工程/pvz2同人gpu动画版/assets/anim/zombie/modern/zombie_tutorial/zombie_tutorial/gpu_xml",
		"prefab": "res://scenes/character/zombie/zombie_tutorial.tscn",
		# 用 tools/calibrate_offset.gd 对着 prefab 视觉基准量出来的平移量
		"offset": [-13.61, -23.52],
		"states": ["idle", "walk", "eat", "die"],
	},
	# 2026-12-06 菜问转 XFL：产物与分段源同目录（布局对齐向日葵）。
	# XFL 主轴 12 段标签与 animations.json 一一对应，所以只需段名与 offset。
	{
		"id": "bonkchoy",
		"doc_xml": "D:/PVZ/资源图片/动画/植物/菜问/BONKCHOY.XFL/DOMDocument.xml",
		"lib_dir": "D:/PVZ/资源图片/动画/植物/菜问/BONKCHOY.XFL/LIBRARY",
		"pieces_dir": "D:/PVZ/资源图片/动画/植物/菜问/images/images/1536/initial/plant/bonkchoy",
		"out": "D:/godot/工程/pvz2同人gpu动画版/assets/anim/plant/bonkchoy/bonkchoy/gpu_xml",
		"prefab": "res://scenes/character/plant/bonkchoy.tscn",
		# 标定结果：拿现 prefab 采样数据当基准，逐帧比较可见部件包围盒 ——
		# 缩放比恒为 1.000，平移差恒为 (507, 507)（idle 帧 0/10/20/29 全部一致）。
		# 所以这里只补平移，不改 ART_SCALE。
		"offset": [507.0, 507.0],
		"states": ["idle", "idle2", "idle3", "attack", "attack2", "attack3", "attack4",
			"attack5", "plantfood_on", "plantfood", "plantfood_off", "water"],
	},
]

var _symbols: Dictionary = {}   # name -> {name, kind, length, cells: Array}
var _canvas := Vector2(390, 390)
var _dbg_tag := 0
var _dbg2 := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var only := OS.get_environment("PVZ_UNIT")
	for raw in UNITS:
		var cfg: Dictionary = raw
		if not only.is_empty() and String(cfg["id"]) != only:
			continue
		_bake(cfg)
	print("[xml] done")
	quit(0)


var _scale := ART_SCALE
var _anim_pos := Vector2.ZERO
var _offset := Vector2.ZERO


func _bake(cfg: Dictionary) -> void:
	var id := String(cfg["id"])
	# 缩放/偏移是你手调 prefab 得到的值，不能写死也不能推算：
	# 直接读 prefab 的 Point.scale 与 anim.position，按原变换链复现。
	var px := _read_prefab_xform(String(cfg.get("prefab", "")))
	_scale = float(px.get("scale", ART_SCALE))
	_anim_pos = px.get("anim_pos", Vector2.ZERO) as Vector2
	var ofs: Array = cfg.get("offset", [0.0, 0.0])
	_offset = Vector2(float(ofs[0]), float(ofs[1]))
	var doc := _parse_symbol(String(cfg["doc_xml"]))
	if doc.is_empty():
		push_error("[xml] DOMDocument 解析失败")
		return
	# 解析 LIBRARY 下所有 symbol（先全读，递归展开时要用）
	var lib_dir := String(cfg["lib_dir"])
	var dir := DirAccess.open(lib_dir)
	if dir == null:
		push_error("[xml] LIBRARY 打不开 " + lib_dir)
		return
	dir.list_dir_begin()
	var fn := dir.get_next()
	while fn != "":
		if fn.ends_with(".xml"):
			var sym := _parse_symbol(lib_dir.path_join(fn))
			if not sym.is_empty():
				# libraryItemName 引用的是文件名（sprite_22 / image_5），
				# 而 XML 里的 name 属性是内部名（sunflower_face）。两个 key 都要有。
				_symbols[String(sym["file"])] = sym
				_symbols[String(sym["name"])] = sym
		fn = dir.get_next()
	dir.list_dir_end()
	print("[xml] symbols=%d" % _symbols.size())

	# 主时间轴：DOMDocument 的 sprite 层引用 main_sprite
	var main_name := _find_main_symbol(doc)
	if main_name.is_empty() or not _symbols.has(main_name):
		push_error("[xml] 找不到 main_sprite")
		return
	var main_sym: Dictionary = _symbols[main_name]
	var total := int(main_sym["length"])
	print("[xml] main=%s frames=%d layers=%d" % [main_name, total, (main_sym["cells"] as Array).size()])
	var _nonempty := 0
	for _lc0 in (main_sym["cells"] as Array):
		for _c0 in (_lc0 as Array):
			if _c0 != null and not ((_c0 as Dictionary)["el"] as Dictionary).is_empty():
				_nonempty += 1
	print("[xml] nonempty_cells=", _nonempty)
	for _f in [0, 1, 2]:
		var _n := 0
		for _lc1 in (main_sym["cells"] as Array):
			var _arr: Array = _lc1
			if _f < _arr.size() and _arr[_f] != null and not ((_arr[_f] as Dictionary)["el"] as Dictionary).is_empty():
				_n += 1
		print("[xml] frame", _f, " layers_with_el=", _n)

	# 逐帧展开成扁平绘制列表
	# XFL 坐标是 390×390 画布绝对坐标，GPU 局部空间以画布中心为原点
	var root_xf := Transform2D(Vector2(1.0, 0.0), Vector2(0.0, 1.0),
		Vector2(-_canvas.x * 0.5, -_canvas.y * 0.5))
	var frames: Array = []
	for f in total:
		var out: Array = []
		_render_symbol(main_name, f, root_xf, Color.WHITE, out, 0, false, "")
		frames.append(out)
	print("[xml] frame0 draws=%d" % (frames[0] as Array).size())

	# 状态区间：从 DOMDocument 的 label 层读
	var states := _state_ranges(doc)
	if states.is_empty():
		states = {"idle": [0, total]}
	print("[xml] states=%s" % str(states))

	# 打包 + 分段输出
	var rects := _pack_all(String(cfg["pieces_dir"]))
	if rects.is_empty():
		push_error("[xml] 碎图打包失败")
		return
	for st in (cfg["states"] as Array):
		var key := String(st)
		if not states.has(key):
			continue
		var rv: Array = states[key] as Array
		_write_state(cfg, String(cfg["out"]), key, frames, int(rv[0]), int(rv[1]), rects)


## 递归展开一个 symbol 的某帧，输出扁平 image 绘制项。
func _render_symbol(name: String, frame: int, parent: Transform2D, pcolor: Color,
		out: Array, depth: int, skin: bool, path: String) -> void:
	if depth > 12 or not _symbols.has(name):
		return
	var sym: Dictionary = _symbols[name]
	# 皮肤判定要用 symbol 的「内部名」（custom_halloween / sunglasses_01），
	# 不能用文件名（sprite_22）——那永远不匹配。
	var inner := String(sym.get("name", ""))
	var is_skin := skin or inner.begins_with("custom_") or inner.begins_with("sunglasses_")
	var layers_cells: Array = sym["cells"]
	if layers_cells.is_empty():
		return
	var local := frame % int(sym["length"])
	# layer name = 实例 index；参考项目节点顺序是 index 升序（1,7,13…）= 绘制顺序。
	# name 升序 == 层数组索引降序（索引 0 是 name 160）。
	for li in range(layers_cells.size() - 1, -1, -1):
		var cells: Array = layers_cells[li]
		if local >= cells.size():
			continue
		var cell: Variant = cells[local]
		if cell == null:
			continue
		var c: Dictionary = cell
		var el: Dictionary = c["el"]
		if el.is_empty():
			continue
		var comp: Transform2D = parent * (el["matrix"] as Transform2D)
		var col: Color = pcolor * (el["color"] as Color)
		var lib := String(el["lib"])
		if bool(el.get("is_image", false)):
			out.append({"part": lib, "xform": comp, "color": col,
				"skin": is_skin, "path": path})
			continue
		if not _symbols.has(lib):
			continue
		var child_len := int((_symbols[lib] as Dictionary).get("length", 1))
		if child_len <= 0:
			child_len = 1
		var elapsed := maxi(0, local - int(c["start"]))
		var child := _resolve_child_frame(el, elapsed, child_len)
		# 部件身份用「层的稳定索引」：同一层跨帧是同一个实例槽。
		# 不能带帧号，否则每帧都会变成新部件（曾炸到 1320 个）。
		_render_symbol(lib, child, comp, col, out, depth + 1, is_skin,
			path + "/" + str(li))


func _resolve_child_frame(el: Dictionary, elapsed: int, length: int) -> int:
	var first := int(el.get("first", 0))
	var mode := String(el.get("loop", "loop")).to_lower()
	if mode == "single frame" or mode == "singleframe":
		return first
	if mode == "play once" or mode == "playonce":
		return mini(first + elapsed, length - 1)
	return (first + elapsed) % length


func _find_main_symbol(doc: Dictionary) -> String:
	var cells: Array = doc.get("cells", []) as Array
	for layer in cells:
		for cell in (layer as Array):
			if cell == null:
				continue
			var c2: Dictionary = cell as Dictionary
			var el2: Dictionary = c2.get("el", {}) as Dictionary
			var lib := String(el2.get("lib", ""))
			if lib == "main_sprite":
				return lib
	return "main_sprite" if _symbols.has("main_sprite") else ""


func _state_ranges(doc: Dictionary) -> Dictionary:
	# DOMDocument 的 label 层：DOMFrame 带 name 的那一帧是状态起点
	var out := {}
	var total := int(doc.get("length", 0))
	var starts: Array = []
	for layer in (doc.get("frames_raw", []) as Array):
		var fr: Dictionary = layer
		var nm := String(fr.get("label", ""))
		if not nm.is_empty():
			starts.append([int(fr["index"]), nm])
	starts.sort_custom(func(a, b): return int(a[0]) < int(b[0]))
	for i in starts.size():
		var start := int((starts[i] as Array)[0])
		var nm2 := String((starts[i] as Array)[1])
		var end := total
		if i + 1 < starts.size():
			end = int((starts[i + 1] as Array)[0])
		out[nm2] = [start, maxi(1, end - start)]
	return out


# ------------------------------------------------------------------
# XML 解析
# ------------------------------------------------------------------

## 第二版：用「当前层内帧列表」收集，避免跨层混淆。
func _parse_symbol(path: String) -> Dictionary:
	var p := XMLParser.new()
	if p.open(path) != OK:
		return {}
	var sym_name := path.get_file().get_basename()
	var kind := "sprite"
	var layers: Array = []          # Array[Array[frame dict]]
	var cur_frames: Array = []
	var cur_frame: Dictionary = {}
	var cur_el: Dictionary = {}
	var in_symbol := false
	while p.read() == OK:
		var t := p.get_node_type()
		if t == XMLParser.NODE_ELEMENT:
			var tag := p.get_node_name()
			match tag:
				"DOMSymbolItem":
					in_symbol = true
					var nm := p.get_named_attribute_value_safe("name")
					if not nm.is_empty():
						sym_name = nm
				"DOMLayer":
					cur_frames = []
				"DOMFrame":
					cur_el = {}
					cur_frame = {
						"index": _attr_int(p, "index", 0),
						"duration": _attr_int(p, "duration", 1),
						"label": p.get_named_attribute_value_safe("name"),
						"el": {},
					}
					cur_frames.append(cur_frame)
				"DOMSymbolInstance", "DOMBitmapInstance":
					if tag == "DOMBitmapInstance":
						kind = "image"
					cur_el = {
						"lib": p.get_named_attribute_value_safe("libraryItemName"),
						"first": _attr_int(p, "firstFrame", 0),
						"loop": p.get_named_attribute_value_safe("loop"),
						"is_image": tag == "DOMBitmapInstance",
						"matrix": Transform2D.IDENTITY,
						"color": Color.WHITE,
					}
					if _dbg2 < 3 and path.ends_with("main_sprite.xml"):
						_dbg2 += 1
						print("[xml] syminst frame_empty=", cur_frame.is_empty(), " frames_n=", cur_frames.size(), " lib=", p.get_named_attribute_value_safe("libraryItemName"))
					if not cur_frame.is_empty():
						cur_frame["el"] = cur_el
				"Matrix":
					if not cur_el.is_empty():
						cur_el["matrix"] = Transform2D(
							Vector2(_attr_float(p, "a", 1.0), _attr_float(p, "b", 0.0)),
							Vector2(_attr_float(p, "c", 0.0), _attr_float(p, "d", 1.0)),
							Vector2(_attr_float(p, "tx", 0.0), _attr_float(p, "ty", 0.0)))
				"Color":
					if not cur_el.is_empty():
						cur_el["color"] = Color(_attr_float(p, "redMultiplier", 1.0),
							_attr_float(p, "greenMultiplier", 1.0),
							_attr_float(p, "blueMultiplier", 1.0),
							_attr_float(p, "alphaMultiplier", 1.0))
		elif t == XMLParser.NODE_ELEMENT_END and p.get_node_name() == "DOMLayer":
			layers.append(cur_frames)
	# 长度 = 所有层里最大 (index+duration)
	var length := 1
	for frames in layers:
		for fr in (frames as Array):
			length = maxi(length, int((fr as Dictionary)["index"]) + int((fr as Dictionary)["duration"]))
	# 逐层建 cell 数组（长度对齐），cell = {el, start}
	var cells_all: Array = []
	for frames in layers:
		var cells: Array = []
		cells.resize(length)
		for fr in (frames as Array):
			var d: Dictionary = fr
			var idx := int(d["index"])
			var dur := maxi(1, int(d["duration"]))
			for k in dur:
				if idx + k < length:
					cells[idx + k] = {"el": d["el"], "start": idx}
		cells_all.append(cells)
	return {
		"name": sym_name, "file": path.get_file().get_basename(),
		"kind": kind, "length": length,
		"cells": cells_all, "frames_raw": (layers[0] if not layers.is_empty() else []),
	}


func _attr_int(p: XMLParser, key: String, def: int) -> int:
	var v := p.get_named_attribute_value_safe(key)
	if v.is_empty():
		return def
	return int(v.to_float())


func _attr_float(p: XMLParser, key: String, def: float) -> float:
	var v := p.get_named_attribute_value_safe(key)
	if v.is_empty():
		return def
	return v.to_float()


# ------------------------------------------------------------------
# 打包与输出
# ------------------------------------------------------------------

func _pack_all(dir_path: String) -> Dictionary:
	var names: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return {}
	dir.list_dir_begin()
	var fn := dir.get_next()
	while fn != "":
		if fn.to_lower().ends_with(".png"):
			names.append(fn)
		fn = dir.get_next()
	dir.list_dir_end()
	var imgs := {}
	for n in names:
		var im := Image.load_from_file(dir_path.path_join(n))
		if im != null:
			imgs[n.get_basename()] = im
	return imgs


func _write_state(cfg: Dictionary, base_out: String, state: String, frames: Array,
		start: int, count: int, imgs: Dictionary) -> void:
	# 收集该段用到的图块 + 部件（按绘制顺序：帧内顺序 + 首次出现）
	var ids: Array = []
	var seen := {}
	var texs := {}
	for k in count:
		for d0 in (frames[start + k] as Array):
			var d: Dictionary = d0
			var eid := "%s/%s" % [String(d["path"]), String(d["part"])]
			if not seen.has(eid):
				seen[eid] = true
				ids.append(eid)
			texs[String(d["part"])] = true
	# 绘制顺序必须按「图层路径」排，不能按跨帧首次出现：
	# 首次出现顺序 ≠ 单帧绘制顺序，会让脸/眼睛的先后乱掉。
	ids.sort_custom(func(a, b): return _path_less(String(b), String(a)))
	# 段内图集
	var packed := _pack_subset(imgs, texs)
	if packed.is_empty():
		return
	var atlas: Image = packed["image"]
	var rects: Dictionary = packed["rects"]
	var seg_dir := base_out.path_join(state)
	DirAccess.make_dir_recursive_absolute(seg_dir)
	atlas.save_png(seg_dir.path_join("atlas.png"))
	var aw := float(atlas.get_width())
	var ah := float(atlas.get_height())
	# 每部件逐帧行
	var parts_out: Array = []
	for pid in ids:
		var rows: Array = []
		for k in count:
			var hit: Dictionary = {}
			for d0 in (frames[start + k] as Array):
				var d: Dictionary = d0
				if "%s/%s" % [String(d["path"]), String(d["part"])] == String(pid):
					hit = d
					break
			if hit.is_empty():
				rows.append(_zero_row())
			else:
				rows.append(_draw_row(hit, rects, aw, ah))
		var pname := String(pid).get_file()
		var sr: Rect2 = rects.get(pname, Rect2())
		var groups: Array = []
		if bool(_skin_of_id.get(pid, false)):
			groups.append("gate_skin_custom")
		parts_out.append({
			"name": pid, "base_px": [sr.size.x, sr.size.y], "centered": false,
			"offset": [0, 0], "z": ids.find(pid), "frames": rows, "groups": groups,
		})
	var doc := {
		"id": String(cfg["id"]), "fps": FPS, "frames": count,
		"states": {state: [0, count]}, "atlas_size": [aw, ah], "stride": 4,
		"parts": parts_out, "lengths": {state: float(count) / FPS},
		"loops": {state: state == "idle"}, "methods": {}, "ground": {},
		"state_orders": {},
	}
	var f := FileAccess.open(seg_dir.path_join("data.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	print("[xml] %s → %s parts=%d texs=%d atlas=%dx%d" % [
		state, seg_dir, parts_out.size(), texs.size(), int(aw), int(ah)])


var _skin_of_id: Dictionary = {}


func _draw_row(d: Dictionary, rects: Dictionary, aw: float, ah: float) -> Array:
	var xf: Transform2D = d["xform"]
	var pos: Vector2 = (xf.origin - _canvas * 0.5 + _anim_pos) * _scale + _offset
	var c: Color = d["color"]
	var pname := String(d["part"])
	if not _skin_of_id.has("%s/%s" % [String(d["path"]), pname]):
		_skin_of_id["%s/%s" % [String(d["path"]), pname]] = bool(d["skin"])
	var r: Rect2 = rects.get(pname, Rect2())
	var u0 := 0.0
	var v0 := 0.0
	var u1 := 0.0
	var v1 := 0.0
	if r.size.x > 0.0:
		u0 = r.position.x / aw
		v0 = r.position.y / ah
		u1 = r.end.x / aw
		v1 = r.end.y / ah
	return [xf.x.x * _scale, xf.x.y * _scale,
		xf.y.x * _scale, xf.y.y * _scale,
		pos.x, pos.y, 1.0, u0, v0, u1, v1,
		c.r, c.g, c.b, c.a]


func _zero_row() -> Array:
	return [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
		1.0, 1.0, 1.0, 1.0]


func _pack_subset(imgs: Dictionary, only: Dictionary) -> Dictionary:
	var keys: Array = []
	for k in only.keys():
		if imgs.has(k):
			keys.append(String(k))
	if keys.is_empty():
		return {}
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


## 按 "/" 分隔的数字段逐段比较（路径首段是该部件所属的层索引）。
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
			continue
		if part.is_valid_int():
			out.append(int(part))
		else:
			break
	return out


## 从 prefab 读 Point.scale 与 Point/anim.position（美术根的实际变换）。
## 不做任何推算：你调多少就是多少。
func _read_prefab_xform(prefab_path: String) -> Dictionary:
	var out := {"scale": ART_SCALE, "anim_pos": Vector2.ZERO}
	if prefab_path.is_empty() or not FileAccess.file_exists(prefab_path):
		return out
	var text := FileAccess.get_file_as_string(prefab_path)
	# Point 节点块里的 scale
	var i := text.find('[node name="Point"')
	if i >= 0:
		var block := text.substr(i, 400)
		var m := RegEx.create_from_string('scale = Vector2\\(([-0-9.e]+), ([-0-9.e]+)\\)')
		var r := m.search(block)
		if r != null:
			out["scale"] = float(r.get_string(1))
	# anim 节点块里的 position
	var j := text.find('[node name="anim"')
	if j >= 0:
		var block2 := text.substr(j, 400)
		var m2 := RegEx.create_from_string('position = Vector2\\(([-0-9.e]+), ([-0-9.e]+)\\)')
		var r2 := m2.search(block2)
		if r2 != null:
			out["anim_pos"] = Vector2(float(r2.get_string(1)), float(r2.get_string(2)))
	return out
