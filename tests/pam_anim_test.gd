extends Node

## PAM 图集动画（GD 版）对拍测试（headless，场景模式）：
##   godot --headless --path <项目> res://tests/pam_anim_test.tscn
##
## 基准怎么来的：**用 gdx 自己的 `Animator.java` 跑出来的**（libgdx 1.12.1 + 只替换
## Texture/SpriteBatch/Gdx 三个垫片，源码未改），把每一帧交给 SpriteBatch 的 20 个顶点
## 原样录下来，存在 `tests/fixtures/pam_anim/<样本>/golden.json`。
## 所以这里的断言守的是「GD 版与 gdx 行为一致」，不是「GD 版和自己一致」。
##
## 基准里的顶点是 libgdx 屏幕坐标（y 向上，原点在画布中心）；GD 用画布中心原点 + y 向下，
## 换算关系只有一条：`gd = (x, -y)`。
##
## 注意尺寸口径有两档：
##   - `use_pam_size = true` → 复刻 gdx：四边形用 PAM 的 `size`（把 1536 档 9/7 抵掉），
##     对拍基准走这一档；
##   - 默认（false）→ 四边形用图集矩形原像素，跟切图产物同尺寸，显示缩放交给节点 scale。
##   两档只差四边形尺寸，位置/顺序/UV 完全一样，所以基准仍然可用。

const FIXTURE_ROOT := "res://tests/fixtures/pam_anim/"
const FIXTURES: Array[String] = ["pepper", "gravestone"]

const TOL_PX := 0.02
const TOL_UV := 0.0002
const TOL_COLOR := 0.01

var _pass: Array[String] = []
var _fail: Array[String] = []


func _ready() -> void:
	for fixture in FIXTURES:
		_check_fixture(fixture)
	_check_default_pixel_size()
	_check_rules()
	_finish()


# ============================== 基准对拍 ==============================

func _check_fixture(fixture: String) -> void:
	var base := FIXTURE_ROOT + fixture + "/"
	var anim := _read_json(base + "anim.json")
	var atlas := _read_json(base + "atlas.json")
	var golden := _read_json(base + "golden.json")
	if anim.is_empty() or atlas.is_empty() or golden.is_empty():
		_check(false, "%s 基准/输入缺失" % fixture)
		return

	var size_arr: Array = golden["png_size"]
	var atlas_size := Vector2i(int(size_arr[0]), int(size_arr[1]))
	var an := PamAtlasAnim.from_json(anim, atlas, atlas_size)
	_check(an != null, "%s 能解析" % fixture)
	if an == null:
		return

	var canvas_arr: Array = golden["canvas"]
	_check(
		is_equal_approx(an.canvas.x, float(canvas_arr[0])) and is_equal_approx(an.canvas.y, float(canvas_arr[1])),
		"%s 画布尺寸 = PAM size（%s）" % [fixture, str(an.canvas)]
	)
	_check(is_equal_approx(an.fps, float(golden["fps"])), "%s 帧率 = PAM frame_rate（%s）" % [fixture, an.fps])

	# 状态表：gdx 的 buildStateMap 规则（有 label 的帧开启状态，直到下一个 label）
	var golden_states: Dictionary = golden["states"]
	_check(an.states.size() == golden_states.size(), "%s 状态数 = %d" % [fixture, golden_states.size()])
	for key: Variant in golden_states:
		var want: Array = golden_states[key]
		var got := an.get_state_frame_range(StringName(str(key)))
		_check(
			got.x == int(want[0]) and got.y == int(want[1]),
			"%s 状态 %s = [%d, %d]" % [fixture, str(key), int(want[0]), int(want[1])]
		)

	# 逐帧对拍走「复刻 gdx」这一档：四边形尺寸用 PAM 的 size
	an.use_pam_size = true

	# 逐帧对拍：帧号 / 四边形顺序 / 顶点 / UV / 颜色
	var samples: Array = golden["samples"]
	var frame_bad := 0
	var first_diff := ""
	for raw: Variant in samples:
		var s: Dictionary = raw
		var state := str(s["state"])
		var rel := int(s["rel"])
		if not an.set_state(StringName(state)):
			_check(false, "%s 缺少状态 %s" % [fixture, state])
			continue
		# 取帧内中点，避开 t=k/fps 的浮点边界（边界行为单独断言）
		an.seek((float(rel) + 0.5) / an.fps)
		if an.current_frame() != int(s["global"]):
			frame_bad += 1
			if first_diff.is_empty():
				first_diff = "%s[%d] 帧号 %d ≠ %d" % [state, rel, an.current_frame(), int(s["global"])]
			continue
		var diff := _diff_quads(s["quads"] as Array, an.sample(), atlas_size)
		if not diff.is_empty():
			frame_bad += 1
			if first_diff.is_empty():
				first_diff = "%s[%d] %s" % [state, rel, diff]
	_check(frame_bad == 0, "%s 逐帧几何/UV/颜色一致（%d 帧）%s" % [
		fixture, samples.size(), "" if frame_bad == 0 else "｜首个差异：" + first_diff
	])

	# 特性：绘制尺寸来自 PAM 的 size，而不是图集矩形 aw/ah
	_check(_draw_size_rule_hits(anim, atlas), "%s 部分件绘制尺寸 ≠ 图集矩形（证明用的是 PAM size）" % fixture)


## 逐个四边形比对：顺序、四个顶点、UV、颜色。
func _diff_quads(expected: Array, got: Array, atlas_size: Vector2i) -> String:
	if expected.size() != got.size():
		return "四边形数 %d ≠ %d" % [got.size(), expected.size()]
	for i in expected.size():
		var e: Array = expected[i]
		var g: Dictionary = got[i]
		var m: Transform2D = g["xform"]
		var w: float = (g["draw"] as Vector2).x
		var h: float = (g["draw"] as Vector2).y
		var corners: Array[Vector2] = [
			m * Vector2(0.0, 0.0), m * Vector2(0.0, h), m * Vector2(w, h), m * Vector2(w, 0.0)
		]
		var src: Rect2 = g["src"]
		var u0 := src.position.x / float(atlas_size.x)
		var u1 := (src.position.x + src.size.x) / float(atlas_size.x)
		var v0 := src.position.y / float(atlas_size.y)
		var v1 := (src.position.y + src.size.y) / float(atlas_size.y)
		var want_uv: Array[Vector2] = [
			Vector2(u0, v0), Vector2(u0, v1), Vector2(u1, v1), Vector2(u1, v0)
		]
		for c in 4:
			var gx: float = corners[c].x
			var gy: float = -corners[c].y  # GD(y 向下) → gdx(y 向上)
			var ex := float(e[c * 5 + 0])
			var ey := float(e[c * 5 + 1])
			if absf(gx - ex) > TOL_PX or absf(gy - ey) > TOL_PX:
				return "第%d件第%d角 (%.3f, %.3f) ≠ (%.3f, %.3f) [%s]" % [
					i, c, gx, gy, ex, ey, str(g["name"])
				]
			var eu := float(e[c * 5 + 3])
			var ev := float(e[c * 5 + 4])
			if absf(want_uv[c].x - eu) > TOL_UV or absf(want_uv[c].y - ev) > TOL_UV:
				return "第%d件第%d角 UV (%.5f, %.5f) ≠ (%.5f, %.5f)" % [
					i, c, want_uv[c].x, want_uv[c].y, eu, ev
				]
		var want_color := _bits_to_color(float(e[2]))
		var got_color: Color = g["color"]
		if (
			absf(want_color.r - got_color.r) > TOL_COLOR
			or absf(want_color.g - got_color.g) > TOL_COLOR
			or absf(want_color.b - got_color.b) > TOL_COLOR
			or absf(want_color.a - got_color.a) > TOL_COLOR
		):
			return "第%d件颜色 %s ≠ %s" % [i, str(got_color), str(want_color)]
	return ""


## 至少有一个部件满足：PAM size 与图集矩形不成同一比例（1536 档约 1.2857）。
func _draw_size_rule_hits(anim: Dictionary, atlas: Dictionary) -> bool:
	var rects: Dictionary = {}
	for raw: Variant in atlas["resources"] as Array:
		var r: Dictionary = raw
		if r.get("type") == "Image" and r.has("aw"):
			rects[str(r["id"])] = Vector2(float(r["aw"]), float(r["ah"]))
	for raw: Variant in anim["image"] as Array:
		var im: Dictionary = raw
		var full := str(im["name"])
		var cut := full.rfind("|")
		if cut < 0:
			continue
		var id := full.substr(cut + 1)
		if not rects.has(id):
			continue
		var size_arr: Array = im["size"]
		var draw := Vector2(float(size_arr[0]), float(size_arr[1]))
		var rect: Vector2 = rects[id]
		if draw.x > 0.0 and absf(rect.x / draw.x - 1.0) > 0.01:
			return true
	return false


# ============================== 规则断言（内存小样本，不依赖基准） ==============================

## 默认口径：四边形尺寸 = 图集矩形原像素（不是 PAM 的逻辑尺寸）。
func _check_default_pixel_size() -> void:
	var base := FIXTURE_ROOT + "pepper/"
	var anim := _read_json(base + "anim.json")
	var atlas := _read_json(base + "atlas.json")
	var golden := _read_json(base + "golden.json")
	if anim.is_empty() or atlas.is_empty() or golden.is_empty():
		return
	var sa: Array = golden["png_size"]
	var an := PamAtlasAnim.from_json(anim, atlas, Vector2i(int(sa[0]), int(sa[1])))
	if an == null:
		return
	an.set_state(&"animation")
	var quads := an.sample(0)
	_check(not quads.is_empty(), "默认口径：能采到四边形")
	var all_pixel := true
	var differs_from_pam := false
	for raw: Variant in quads:
		var q: Dictionary = raw
		var draw: Vector2 = q["draw"]
		var src: Rect2 = q["src"]
		if not (is_equal_approx(draw.x, src.size.x) and is_equal_approx(draw.y, src.size.y)):
			all_pixel = false
	# 同一帧再用复刻档比一次：尺寸应当更大（1536 档约 1.2857）
	an.use_pam_size = true
	for raw: Variant in an.sample(0):
		var q2: Dictionary = raw
		var d2: Vector2 = q2["draw"]
		var s2: Rect2 = q2["src"]
		if d2.x > 0.0 and absf(d2.x / s2.size.x - 1.0) > 0.01:
			differs_from_pam = true
	_check(all_pixel, "默认口径：四边形尺寸 = 图集矩形原像素（不缩）")
	_check(differs_from_pam, "复刻档：PAM size 与图集矩形确实不同（默认口径已经不用它）")


func _check_rules() -> void:
	# 1) 非循环：越过时长钳在最后一帧
	var nonloop := _mini_anim(4, false)
	nonloop.looping = false
	nonloop.set_state(&"idle")
	nonloop.seek(10.0)
	_check(nonloop.current_frame() == 3, "非循环：超出时长钳在最后一帧")
	_check(nonloop.is_finished(), "非循环：is_finished() = true")

	# 2) 循环：按 fps 取模
	var looped := _mini_anim(4, true)
	looped.set_state(&"idle")
	looped.seek(5.0 / looped.fps)
	_check(looped.current_frame() == 1, "循环：帧号 = floor(t*fps) % 帧数")
	looped.seek(3.999 / looped.fps)
	_check(looped.current_frame() == 3, "循环：t 未到下一帧边界时不进位")

	# 3) 皮肤变体过滤：sprite 名含 custom / sunglasses 默认不画
	var skin := _skin_anim("custom_01")
	_check(skin.sample(0).is_empty(), "默认跳过 custom 皮肤变体")
	skin.skip_skin_variants = false
	_check(skin.sample(0).size() == 1, "关掉过滤后 custom 变体照画")
	var glasses := _skin_anim("sunglasses")
	_check(glasses.sample(0).is_empty(), "默认跳过 sunglasses 变体")

	# 4) 帧命令：三种写法都要收进同一状态
	var cmd := _command_anim()
	_check(cmd.has_command(&"animation", "use_action"), "命令：字符串写法")
	_check(cmd.has_command(&"animation", "shoot"), "命令：字符串数组写法")
	_check(cmd.has_command(&"animation", "sound"), "命令：{command:...} 对象写法")
	_check(cmd.find_frame_with_command(&"animation", "shoot") == 1, "命令：定位到第 1 帧")


# ============================== 构造小样本 ==============================

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("pam_anim_test: 缺文件 %s" % path)
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed as Dictionary


func _bits_to_color(bits_float: float) -> Color:
	var bytes := PackedFloat32Array([bits_float]).to_byte_array()
	var bits := int(bytes[0]) | (int(bytes[1]) << 8) | (int(bytes[2]) << 16) | (int(bytes[3]) << 24)
	return Color(
		float((bits >> 24) & 0xFF) / 255.0,
		float((bits >> 16) & 0xFF) / 255.0,
		float((bits >> 8) & 0xFF) / 255.0,
		float(bits & 0xFF) / 255.0
	)


func _mini_anim(frame_count: int, with_frames: bool) -> PamAtlasAnim:
	var frames: Array = []
	for i in frame_count:
		frames.append({
			"label": "idle" if i == 0 else null,
			"append": [] if with_frames else [],
			"remove": [],
			"change": [],
			"command": [],
		})
	var anim := {
		"size": [100.0, 100.0],
		"frame_rate": 30.0,
		"image": [],
		"sprite": [],
		"main_sprite": {"name": "main", "frame": frames},
	}
	return PamAtlasAnim.from_json(anim, {"resources": []}, Vector2i(64, 64))


## 主时间轴里挂一个 sprite 部件（名字可定制），它再引一张图。
func _skin_anim(sprite_name: String) -> PamAtlasAnim:
	var child_frames: Array = [{
		"label": null, "remove": [],
		"append": [{"index": 0, "resource": 0, "sprite": false}],
		"change": [{"index": 0, "transform": [1.0, 1.0, 0.0, 0.0], "anim_frame_num": 0}],
		"command": [],
	}]
	var main_frames: Array = [{
		"label": "idle", "remove": [],
		"append": [{"index": 0, "resource": 0, "sprite": true}],
		"change": [{"index": 0, "transform": [1.0, 1.0, 0.0, 0.0], "anim_frame_num": 0}],
		"command": [],
	}]
	var anim := {
		"size": [100.0, 100.0],
		"frame_rate": 30.0,
		"image": [{"name": "body|IMG", "size": [10.0, 10.0], "transform": [1.0, 1.0, 0.0, 0.0]}],
		"sprite": [{"name": sprite_name, "frame": child_frames}],
		"main_sprite": {"name": "main", "frame": main_frames},
	}
	var atlas := {"resources": [
		{"type": "Image", "id": "IMG", "ax": 0, "ay": 0, "aw": 10, "ah": 10},
	]}
	return PamAtlasAnim.from_json(anim, atlas, Vector2i(64, 64))


func _command_anim() -> PamAtlasAnim:
	var frames: Array = [
		{"label": "animation", "append": [], "remove": [], "change": [], "command": "use_action"},
		{"label": null, "append": [], "remove": [], "change": [], "command": ["shoot"]},
		{"label": null, "append": [], "remove": [], "change": [], "command": [{"command": "sound", "parameter": ""}]},
	]
	var anim := {
		"size": [100.0, 100.0], "frame_rate": 30.0, "image": [], "sprite": [],
		"main_sprite": {"name": "main", "frame": frames},
	}
	return PamAtlasAnim.from_json(anim, {"resources": []}, Vector2i(64, 64))


# ============================== 汇总 ==============================

func _check(ok: bool, label: String) -> void:
	if ok:
		_pass.append(label)
	else:
		_fail.append(label)


func _finish() -> void:
	set_process(false)
	print("=== PAM 图集动画（GD）对拍 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	get_tree().quit(0 if _fail.is_empty() else 1)
