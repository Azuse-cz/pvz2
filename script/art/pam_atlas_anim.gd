class_name PamAtlasAnim
extends RefCounted

## PvZ2 PAM 图集动画（GDScript 版，行为对齐 gdx 的 `Animator.java`）。
##
## 数据来源与 gdx 完全一致，不做预切图：
##   - 动画：`*.PAM.json` / `*Anim.json`（keys: image / sprite / main_sprite / size / frame_rate）
##   - 图集：`*Atlas.json`（PvZ2 picture 格式，资源条目带 ax/ay/aw/ah）
##   - 贴图：图集 png（只用来取尺寸做 UV 归一化，以及最终绘制）
##
## 与 gdx 逐项对齐的约定（都来自实测 gdx 输出，不是照抄代码猜的）：
##   1. 绘制尺寸默认 = **图集矩形 aw/ah 的原像素**，和切图产物尺寸一致；
##      显示缩放交给节点 scale（与现有转换器产物同一条约定）。
##      `use_pam_size = true` 才改回 PAM 的 `size` —— 那是 gdx 的做法：它拿大 9/7 的
##      图集区域画进逻辑尺寸的四边形里，用这个差值把 1536 档的放大抵掉。
##      本项目不需要这个抵消（开着会让所有部件凭空大 28%），所以默认关闭。
##   2. 每帧实例按 `index` 升序绘制，顺序即图层顺序。
##   3. 动画是增量时间轴：frame 的 append / remove / change 依次作用在活动实例表上，
##      每帧快照一次；change 的 transform / color / anim_frame_num 会持续生效到下次 change。
##   4. sprite 实例是「子动画」：递归进它的时间轴，帧号取实例的 anim_frame_num。
##   5. 坐标系：画布中心为原点、+x 右、+y 下。gdx 内部是 y 向上并在根矩阵里翻转，
##      这里换算成 Godot 的 y 向下，等价于把 gdx 每个矩阵左乘 diag(1,-1)。
##   6. 帧号 = floor(state_time * fps) % 当前状态帧数；非循环时钳在最后一帧。
##   7. sprite 名字含 `custom` / `sunglasses` 的默认跳过（gdx 的皮肤变体过滤），
##      可用 `skip_skin_variants = false` 关掉。

const DEFAULT_CANVAS := Vector2(390.0, 390.0)
const SKIN_KEYWORD_A := "custom"
const SKIN_KEYWORD_B := "sunglasses"

## 画布逻辑尺寸（PAM 的 size）。
var canvas := DEFAULT_CANVAS
## 动画帧率（PAM 的 frame_rate，缺省 30）。
var fps := 30.0
## 主时间轴总帧数。
var frame_count := 0
## 状态名 -> Vector2i(起始帧, 帧数)。
var states: Dictionary = {}

## gdx 的皮肤变体过滤（sprite 名含 custom / sunglasses 时跳过）。
var skip_skin_variants := true
## 是否循环（影响帧号取模与 is_finished）。
var looping := true
## 播放速度倍率（1 = 原速）。
var speed := 1.0
## 美术缩放（对应 gdx 的 setScale）。
var art_scale := 1.0
## 四边形尺寸用 PAM 的 `size`（gdx 的抵消做法，只用于和 gdx 基准对拍）。
## 默认 false：按图集矩形原像素画，显示缩放交给节点 scale。
var use_pam_size := false
## 已播放时间（秒）。
var state_time := 0.0
## 当前状态名；为空表示直接播整条时间轴。
var state: StringName = &""

var _images: Array = []
var _sprites: Array = []
var _main_timeline: Array = []
var _main_commands: Array = []
var _hidden: Dictionary = {}
var _state_start := 0
var _state_count := 0
var _state_map_ready := false


# ============================== 解析 ==============================

## 从已解析的动画 json + 图集 json 构建。`atlas_size` 是**图集 png 的真实像素尺寸**
## （gdx 用它做 UV 归一化；和 png 不一致会导致 UV 位移）。
static func from_json(anim_json: Dictionary, atlas_json: Dictionary, atlas_size: Vector2i) -> PamAtlasAnim:
	var anim := new()
	anim._parse(anim_json, atlas_json, atlas_size)
	return anim


## 便捷入口：直接给三个文件路径。
static func from_files(anim_path: String, atlas_path: String, atlas_size: Vector2i) -> PamAtlasAnim:
	var anim_json: Dictionary = _read_json(anim_path)
	var atlas_json: Dictionary = _read_json(atlas_path)
	if anim_json.is_empty() or atlas_json.is_empty():
		return null
	return from_json(anim_json, atlas_json, atlas_size)


static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("PamAtlasAnim: 文件不存在 %s" % path)
		return {}
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("PamAtlasAnim: 不是 JSON 对象 %s" % path)
		return {}
	return parsed as Dictionary


func _parse(anim_json: Dictionary, atlas_json: Dictionary, atlas_size: Vector2i) -> void:
	var size_v: Variant = anim_json.get("size")
	if typeof(size_v) == TYPE_ARRAY and (size_v as Array).size() >= 2:
		var arr: Array = size_v
		canvas = Vector2(float(arr[0]), float(arr[1]))
	fps = _num(anim_json.get("frame_rate"), 30.0)

	var atlas_rects := _parse_atlas_rects(atlas_json, atlas_size)
	_parse_images(anim_json.get("image"), atlas_rects, atlas_size)
	_parse_sprites(anim_json.get("sprite"))
	var main_frames := _parse_frames(_get_dict(anim_json, "main_sprite"))
	_main_timeline = _build_timeline(main_frames)
	frame_count = _main_timeline.size()
	_main_commands.clear()
	for raw: Variant in main_frames:
		_main_commands.append((raw as Dictionary)["commands"])
	_build_state_map(main_frames)


## PvZ2 picture 图集：只认 type == "Image" 且带 ax/ay/aw/ah 的条目（同 gdx）。
func _parse_atlas_rects(atlas_json: Dictionary, atlas_size: Vector2i) -> Dictionary:
	var out: Dictionary = {}
	var res_v: Variant = atlas_json.get("resources")
	if typeof(res_v) != TYPE_ARRAY:
		return out
	for raw: Variant in res_v as Array:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var r: Dictionary = raw
		var type_s := str(r.get("type", ""))
		var id_s := str(r.get("id", ""))
		if type_s != "Image" or id_s.is_empty():
			continue
		if not (r.has("ax") and r.has("ay") and r.has("aw") and r.has("ah")):
			continue
		var rect := Rect2(
			float(r.get("ax", 0)), float(r.get("ay", 0)),
			float(r.get("aw", 0)), float(r.get("ah", 0))
		)
		if rect.size.x <= 0.0 or rect.size.y <= 0.0:
			continue
		if rect.position.x + rect.size.x > float(atlas_size.x) or rect.position.y + rect.size.y > float(atlas_size.y):
			push_warning("PamAtlasAnim: 图集矩形越界，已跳过 %s" % id_s)
			continue
		out[id_s] = rect
	return out


## image：名字形如 "部件名|图集ID"（PAM 约定，用最后一个 `|` 切）。
func _parse_images(images_v: Variant, atlas_rects: Dictionary, atlas_size: Vector2i) -> void:
	_images.clear()
	if typeof(images_v) != TYPE_ARRAY:
		return
	for raw: Variant in images_v as Array:
		if typeof(raw) != TYPE_DICTIONARY:
			_images.append(_empty_image())
			continue
		var im: Dictionary = raw
		var full := str(im.get("name", ""))
		var cut := full.rfind("|")
		var part := full if cut < 0 else full.substr(0, cut)
		var image_id := full if cut < 0 else full.substr(cut + 1)
		var draw := Vector2.ZERO
		var size_v: Variant = im.get("size")
		if typeof(size_v) == TYPE_ARRAY and (size_v as Array).size() >= 2:
			var arr: Array = size_v
			draw = Vector2(float(arr[0]), float(arr[1]))
		var src := Rect2()
		if atlas_rects.has(image_id):
			src = atlas_rects[image_id]
		_images.append({
			"name": part,
			"src": src,
			"draw": draw,
			"pixel": src.size,
			"local": _read_transform(im.get("transform")),
		})


func _empty_image() -> Dictionary:
	return {"name": "", "src": Rect2(), "draw": Vector2.ZERO, "pixel": Vector2.ZERO, "local": Transform2D.IDENTITY}


func _parse_sprites(sprites_v: Variant) -> void:
	_sprites.clear()
	if typeof(sprites_v) != TYPE_ARRAY:
		return
	for raw: Variant in sprites_v as Array:
		if typeof(raw) != TYPE_DICTIONARY:
			_sprites.append({"name": "", "timeline": []})
			continue
		var sp: Dictionary = raw
		_sprites.append({
			"name": str(sp.get("name", "")),
			"timeline": _build_timeline(_parse_frames(sp)),
		})


func _parse_frames(def: Dictionary) -> Array:
	var out: Array = []
	var frames_v: Variant = def.get("frame")
	if typeof(frames_v) != TYPE_ARRAY:
		return out
	for raw: Variant in frames_v as Array:
		if typeof(raw) != TYPE_DICTIONARY:
			out.append(_empty_frame())
			continue
		var fr: Dictionary = raw
		var frame := _empty_frame()
		frame["label"] = fr.get("label") if fr.get("label") != null else ""
		var append_v: Variant = fr.get("append")
		if typeof(append_v) == TYPE_ARRAY:
			for a_raw: Variant in append_v as Array:
				if typeof(a_raw) != TYPE_DICTIONARY:
					continue
				var a: Dictionary = a_raw
				(frame["append"] as Array).append({
					"index": int(_num(a.get("index"), 0.0)),
					"resource": int(_num(a.get("resource"), 0.0)),
					"sprite": bool(a.get("sprite", false)),
				})
		var remove_v: Variant = fr.get("remove")
		if typeof(remove_v) == TYPE_ARRAY:
			for r_raw: Variant in remove_v as Array:
				if typeof(r_raw) == TYPE_DICTIONARY:
					(frame["remove"] as Array).append(int(_num((r_raw as Dictionary).get("index"), 0.0)))
		var change_v: Variant = fr.get("change")
		if typeof(change_v) == TYPE_ARRAY:
			for c_raw: Variant in change_v as Array:
				if typeof(c_raw) != TYPE_DICTIONARY:
					continue
				var c: Dictionary = c_raw
				var change := {
					"index": int(_num(c.get("index"), 0.0)),
					"xform": _read_transform(c.get("transform")),
					"anim_frame": int(_num(c.get("anim_frame_num"), 0.0)),
					"color": Color(1, 1, 1, 1),
				}
				var color_v: Variant = c.get("color")
				if typeof(color_v) == TYPE_ARRAY and (color_v as Array).size() >= 4:
					var ca: Array = color_v
					change["color"] = Color(float(ca[0]), float(ca[1]), float(ca[2]), float(ca[3]))
				(frame["change"] as Array).append(change)
		_collect_commands(fr.get("command"), frame["commands"] as Array)
		out.append(frame)
	return out


func _empty_frame() -> Dictionary:
	return {"label": "", "append": [], "remove": [], "change": [], "commands": []}


## 帧命令兼容三种写法：字符串 / 字符串数组 / [{"command": ...}]（同 gdx）。
func _collect_commands(node: Variant, out: Array) -> void:
	if node == null:
		return
	if typeof(node) == TYPE_STRING:
		var s := str(node)
		if not s.is_empty() and not out.has(s):
			out.append(s)
		return
	if typeof(node) == TYPE_DICTIONARY:
		var d: Dictionary = node
		var direct: Variant = d.get("command")
		if typeof(direct) == TYPE_STRING:
			var s2 := str(direct)
			if not s2.is_empty() and not out.has(s2):
				out.append(s2)
		for k: Variant in d:
			_collect_commands(d[k], out)
		return
	if typeof(node) == TYPE_ARRAY:
		for raw: Variant in node as Array:
			_collect_commands(raw, out)


## 增量时间轴：append → change 作用在活动实例上，remove 先执行，逐帧快照。
func _build_timeline(frames: Array) -> Array:
	var out: Array = []
	var active: Dictionary = {}
	for fi in frames.size():
		var fr: Dictionary = frames[fi]
		for idx: Variant in fr["remove"] as Array:
			active.erase(int(idx))
		for a_raw: Variant in fr["append"] as Array:
			var a: Dictionary = a_raw
			var key_a := int(a["index"])
			active[key_a] = {
				"index": key_a,
				"resource": int(a["resource"]),
				"sprite": bool(a["sprite"]),
				"xform": Transform2D.IDENTITY,
				"anim_frame": 0,
				"color": Color(1, 1, 1, 1),
			}
		for c_raw: Variant in fr["change"] as Array:
			var c: Dictionary = c_raw
			var key_c := int(c["index"])
			var st: Dictionary = active.get(key_c, {})
			if st.is_empty():
				st = {
					"index": key_c, "resource": 0, "sprite": false,
					"xform": Transform2D.IDENTITY, "anim_frame": 0, "color": Color(1, 1, 1, 1),
				}
			st["xform"] = c["xform"]
			st["anim_frame"] = int(c["anim_frame"])
			st["color"] = c["color"]
			active[key_c] = st
		var snap: Array = []
		for k: Variant in active:
			var one: Dictionary = active[k]
			snap.append(one.duplicate(true))
		snap.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["index"]) < int(y["index"]))
		out.append(snap)
	return out


func _build_state_map(frames: Array) -> void:
	states.clear()
	var i := 0
	while i < frames.size():
		var label := str((frames[i] as Dictionary)["label"])
		if not label.is_empty():
			var start := i
			var count := 1
			i += 1
			while i < frames.size() and str((frames[i] as Dictionary)["label"]).is_empty():
				count += 1
				i += 1
			states[label] = Vector2i(start, count)
		else:
			i += 1
	if states.is_empty() and not frames.is_empty():
		states["idle"] = Vector2i(0, frames.size())


## 读 PAM 的 transform 数组：6 = 完整仿射；4 = 缩放+平移；3 = 等比+平移；2 = 纯平移。
## 判定阈值与 gdx 一致（4 元组缩放必须落在 0.01~100，否则当纯平移）。
func _read_transform(v: Variant) -> Transform2D:
	if typeof(v) != TYPE_ARRAY:
		return Transform2D.IDENTITY
	var arr: Array = v
	var n := arr.size()
	if n >= 6:
		return _affine(
			float(arr[0]), float(arr[1]), float(arr[2]),
			float(arr[3]), float(arr[4]), float(arr[5])
		)
	if n == 4:
		var sx := float(arr[0])
		var sy := float(arr[1])
		var tx4 := float(arr[2])
		var ty4 := float(arr[3])
		if sx > 0.01 and sx < 100.0 and sy > 0.01 and sy < 100.0:
			return _affine(sx, 0.0, 0.0, sy, tx4, ty4)
		return _affine(1.0, 0.0, 0.0, 1.0, tx4, ty4)
	if n == 3:
		var s := float(arr[0])
		var tx3 := float(arr[1])
		var ty3 := float(arr[2])
		if s > 0.1 and s < 10.0 and absf(tx3) < 5000.0 and absf(ty3) < 5000.0:
			return _affine(s, 0.0, 0.0, s, tx3, ty3)
		return _affine(1.0, 0.0, 0.0, 1.0, tx3, ty3)
	if n == 2:
		return _affine(1.0, 0.0, 0.0, 1.0, float(arr[0]), float(arr[1]))
	return Transform2D.IDENTITY


## gdx 矩阵 (a,b,c,d,tx,ty) → Transform2D 的「gdx 空间」表示（y 向上，跟 PAM 一致）。
## 注意：**不要**在这里翻转 y。y 翻转只能在整条矩阵链合成完之后做一次，
## 逐级翻转会多出一份 Ty 偏移（实测 x 对、y 差 2×Ty）。
## 翻转关系是 `flip(M1·M2) == flip(M1)·flip(M2)` **不成立**，成立的是 `flip(M) = F·M`。
func _affine(a: float, b: float, c: float, d: float, tx: float, ty: float) -> Transform2D:
	return Transform2D(Vector2(a, b), Vector2(c, d), Vector2(tx, ty))


## gdx 空间矩阵 → Godot 画布空间（左乘 diag(1,-1)：y 向下）。
func _to_godot(t: Transform2D) -> Transform2D:
	return Transform2D(
		Vector2(t.x.x, -t.x.y), Vector2(t.y.x, -t.y.y), Vector2(t.origin.x, -t.origin.y)
	)


# ============================== 播放 ==============================

func has_state(state_name: StringName) -> bool:
	return states.has(str(state_name))


func get_state_frame_range(state_name: StringName) -> Vector2i:
	var key := str(state_name)
	if states.has(key):
		return states[key]
	return Vector2i.ZERO


## 切状态（同 gdx：切完把播放时间归零）。
func set_state(state_name: StringName) -> bool:
	var key := str(state_name)
	if not states.has(key):
		return false
	state = state_name
	var r: Vector2i = states[key]
	_state_start = r.x
	_state_count = r.y
	state_time = 0.0
	_state_map_ready = true
	return true


## 直接播整条时间轴（不指定状态）。
func clear_state() -> void:
	state = &""
	_state_start = 0
	_state_count = 0
	_state_map_ready = false
	state_time = 0.0


func update(delta: float) -> void:
	state_time += delta * speed


func seek(time_sec: float) -> void:
	state_time = maxf(0.0, time_sec)


## 当前全局帧号（同 gdx getCurrentFrameIndex）。
func current_frame() -> int:
	if frame_count <= 0:
		return 0
	if _state_map_ready and _state_count > 0:
		var played := int(state_time * fps)
		if looping:
			return _state_start + played % _state_count
		if played >= _state_count:
			return _state_start + _state_count - 1
		return _state_start + played
	return int(state_time * fps) % frame_count


## 当前状态内的相对帧号（非循环时钳在最后一帧）。
func relative_frame() -> int:
	if _state_map_ready and _state_count > 0:
		var f := int(state_time * fps)
		if looping:
			return f % _state_count
		return mini(f, _state_count - 1)
	return int(state_time * fps)


func is_finished() -> bool:
	if looping or not _state_map_ready or _state_count <= 0:
		return false
	return state_time >= float(_state_count) / fps


func current_state_duration() -> float:
	if _state_map_ready and _state_count > 0:
		return float(_state_count) / fps
	return float(frame_count) / fps


# ============================== 采样 / 绘制 ==============================

## 根矩阵：画布中心到原点，y 向下（等价 gdx 的 renderX/renderY + 翻转）。
func root_matrix() -> Transform2D:
	var s := art_scale
	# gdx 的根矩阵：x 正、y 负（libgdx 屏幕 y 向上），原点在画布左上
	return Transform2D(
		Vector2(s, 0.0), Vector2(0.0, -s),
		Vector2(-s * canvas.x * 0.5, s * canvas.y * 0.5)
	)


## 采样一帧：返回按绘制顺序排好的四边形。
## 每项：{ name, src, draw, xform, color }
##   src   —— 图集矩形（像素，左上原点）
##   draw  —— 该部件的绘制尺寸（PAM 的 size，不是图集矩形）
##   xform —— 已含根矩阵/实例矩阵/部件本地矩阵
func sample(frame_index: int = -1) -> Array:
	var out: Array = []
	if _main_timeline.is_empty():
		return out
	var fi := current_frame() if frame_index < 0 else frame_index
	_render(_main_timeline, fi, root_matrix(), out, "")
	return out


func _render(timeline: Array, frame_index: int, parent: Transform2D, out: Array, sprite_name: String = "", inst_path: String = "") -> void:
	if timeline.is_empty():
		return
	var fi := frame_index % timeline.size()
	for raw: Variant in timeline[fi] as Array:
		var inst: Dictionary = raw
		var m := parent * (inst["xform"] as Transform2D)
		if bool(inst["sprite"]):
			var ri := int(inst["resource"])
			if ri < 0 or ri >= _sprites.size():
				continue
			var sd: Dictionary = _sprites[ri]
			var sname := str(sd["name"])
			if _should_skip(sname) or _hidden.has(sname):
				continue
			_render(sd["timeline"] as Array, int(inst["anim_frame"]), m, out, sname, inst_path + "/" + str(int(inst["index"])))
		else:
			var ii := int(inst["resource"])
			if ii < 0 or ii >= _images.size():
				continue
			var im: Dictionary = _images[ii]
			var src: Rect2 = im["src"]
			if src.size.x <= 0.0 or src.size.y <= 0.0:
				continue
			if _hidden.has(str(im["name"])):
				continue
			out.append({
				"name": im["name"],
				"sprite": sprite_name,
				"path": inst_path + "/" + str(int(inst["index"])),
				"src": src,
				"draw": _quad_size(im),
				"xform": _to_godot(m * (im["local"] as Transform2D)),
				"color": inst["color"],
			})


## 四边形尺寸：默认图集矩形原像素；`use_pam_size = true` 时用 PAM 的 size（gdx 复刻）。
func _quad_size(im: Dictionary) -> Vector2:
	var pam: Vector2 = im["draw"]
	if use_pam_size and pam.x > 0.0 and pam.y > 0.0:
		return pam
	return im["pixel"] as Vector2


func _should_skip(sprite_name: String) -> bool:
	if not skip_skin_variants:
		return false
	var n := sprite_name.to_lower()
	return n.contains(SKIN_KEYWORD_A) or n.contains(SKIN_KEYWORD_B)


## 把当前帧画到 CanvasItem 上（在 `_draw()` 里调用）。
func draw(ci: CanvasItem, tex: Texture2D, frame_index: int = -1) -> void:
	if tex == null:
		return
	for raw: Variant in sample(frame_index):
		var q: Dictionary = raw
		ci.draw_set_transform_matrix(q["xform"] as Transform2D)
		ci.draw_texture_rect_region(
			tex, Rect2(Vector2.ZERO, q["draw"] as Vector2), q["src"] as Rect2, q["color"] as Color
		)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


## 当前帧所有部件的合并包围盒（画布坐标，原点在画布中心、y 向下）。
func bounding_rect(frame_index: int = -1) -> Rect2:
	var pts: Array = []
	for raw: Variant in sample(frame_index):
		var q: Dictionary = raw
		var m: Transform2D = q["xform"]
		var w: float = (q["draw"] as Vector2).x
		var h: float = (q["draw"] as Vector2).y
		pts.append(m * Vector2.ZERO)
		pts.append(m * Vector2(0.0, h))
		pts.append(m * Vector2(w, h))
		pts.append(m * Vector2(w, 0.0))
	if pts.is_empty():
		return Rect2()
	var mn: Vector2 = pts[0]
	var mx: Vector2 = pts[0]
	for p: Variant in pts:
		var v: Vector2 = p
		mn = Vector2(minf(mn.x, v.x), minf(mn.y, v.y))
		mx = Vector2(maxf(mx.x, v.x), maxf(mx.y, v.y))
	return Rect2(mn, mx - mn)


# ============================== 部件查询 ==============================

func hide_part(part_name: String) -> void:
	_hidden[part_name] = true


func show_part(part_name: String) -> void:
	_hidden.erase(part_name)


func show_all_parts() -> void:
	_hidden.clear()


## 部件在指定帧的矩阵（找不到返回 Transform2D.IDENTITY）。
func part_matrix(part_name: String, frame_index: int = -1) -> Transform2D:
	for raw: Variant in sample(frame_index):
		var q: Dictionary = raw
		if str(q["name"]) == part_name:
			return q["xform"] as Transform2D
	return Transform2D.IDENTITY


## 部件锚点位置（矩阵原点），即 gdx 的 getPartWorldPosition。
func part_position(part_name: String, frame_index: int = -1) -> Vector2:
	return part_matrix(part_name, frame_index).origin


# ============================== 帧命令 ==============================

func frame_commands(frame_index: int) -> Array:
	if frame_index < 0 or frame_index >= _main_commands.size():
		return []
	return _main_commands[frame_index]


func frame_has_command(frame_index: int, command: String) -> bool:
	return frame_commands(frame_index).has(command)


## 某状态里第一条带该命令的帧（状态内相对帧号），没有则 -1。
func find_frame_with_command(state_name: StringName, command: String) -> int:
	var key := str(state_name)
	if not states.has(key):
		return -1
	var r: Vector2i = states[key]
	for f in r.y:
		var gi := r.x + f
		if gi >= _main_commands.size():
			break
		if (_main_commands[gi] as Array).has(command):
			return f
	return -1


func has_command(state_name: StringName, command: String) -> bool:
	return find_frame_with_command(state_name, command) >= 0


# ============================== 内部工具 ==============================

func _get_dict(d: Dictionary, key: String) -> Dictionary:
	var v: Variant = d.get(key)
	if typeof(v) == TYPE_DICTIONARY:
		return v
	return {}


static func _num(v: Variant, fallback: float) -> float:
	match typeof(v):
		TYPE_FLOAT, TYPE_INT:
			return float(v)
		_:
			return fallback


