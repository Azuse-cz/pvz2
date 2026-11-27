extends Node2D
## XFL 源烘焙动画的独立演示场景（开发用）。
##
## 每段动画独立数据与纹理：
##   assets/anim/plant/sunflower/sunflower/gpu_xml/<state>/{data.json, atlas.png}
## 由 tools/bake_xfl_states.gd 生成，不经过 prefab，也不影响正式 gpu/ 数据。
##
## 操作：1-6 切状态，空格暂停，R 重置；默认每段播完切下一段。
## 调试：PVZ_STATE=<状态> 指定起始；PVZ_FRAME=<段内帧> 定格；PVZ_SHOT=1 截图退出。

const BASE_DIR := "res://assets/anim/plant/sunflower/sunflower/gpu_xml/"
const STATES: Array[String] = ["idle", "special", "plantfood_on", "plantfood",
	"plantfood_off", "water"]

## PVZ_MERGED=1 时读合并件（BASE_DIR/data.json，多状态一份），
## 否则读分段件（BASE_DIR/<state>/data.json）。两者帧号逻辑一致。
var _merged := false

@onready var _label: Label = $HUD/StateLabel

var _loader: GpuUnitAnim = null
var _doc: Dictionary = {}
var _mm: MultiMesh = null
var _mi: MultiMeshInstance2D = null
var _state_i: int = 0
var _t: float = 0.0
var _paused: bool = false


func _ready() -> void:
	_loader = GpuUnitAnim.new()
	_merged = OS.has_environment("PVZ_MERGED")
	var want := OS.get_environment("PVZ_STATE")
	var idx := STATES.find(want)
	if idx >= 0:
		_state_i = idx
	_load_state()
	var want_frame := OS.get_environment("PVZ_FRAME")
	if not want_frame.is_empty():
		_t = float(int(want_frame)) / float(_fps())
		_paused = true
	_shoot_if_requested()


## 加载当前段：重建 MultiMeshInstance2D（每段有自己的 atlas / 部件表）。
func _load_state() -> void:
	var st := _current_state()
	if _merged:
		_doc = _loader._load(BASE_DIR + "data.json")
	else:
		_doc = _loader._load(BASE_DIR + st + "/data.json")
	if _doc.is_empty():
		_label.text = "加载失败：" + BASE_DIR + st
		return
	_clear_mesh()
	var groups: int = (_doc.get("groups", []) as Array).size()
	var vkey := "0".repeat(groups)   # 隐藏皮肤（custom_* / sunglasses_*）
	var state := st if _merged else String((_doc.get("states", {}) as Dictionary).keys()[0])
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_custom_data = true
	mm.mesh = _loader._mesh_for(_doc, vkey, state)
	mm.instance_count = 1
	mm.set_instance_transform_2d(0, Transform2D.IDENTITY)
	var mi := MultiMeshInstance2D.new()
	mi.name = "UnitMesh"
	mi.multimesh = mm
	mi.texture = _doc.get("atlas", null) as Texture2D
	mi.material = _doc.get("mat", null) as ShaderMaterial
	mi.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(mi)
	_mm = mm
	_mi = mi


func _clear_mesh() -> void:
	if _mi != null and is_instance_valid(_mi):
		_mi.queue_free()
	_mi = null
	_mm = null


func _process(delta: float) -> void:
	if _doc.is_empty() or _mm == null:
		return
	if not _paused:
		_t += delta
		var ln := _length()
		if ln > 0.0 and _t >= ln:
			_next_state()
			return
	_apply_frame()


func _apply_frame() -> void:
	if _mm == null:
		return
	var st := _current_state()
	var states: Dictionary = _doc.get("states", {}) as Dictionary
	if not states.has(st):
		return
	var rv: Array = states[st] as Array
	var start := int(rv[0])
	var count := maxi(int(rv[1]), 1)
	var local := int(_t * _fps()) % count
	# 合并件的帧数据是绝对帧（special 从 60 起），必须加段起点；
	# 分段件的 start=0，不受影响。
	_mm.set_instance_custom_data(0, Color(float(start + local), 1.0, 1.0, 1.0))
	_label.text = "%s  帧 %d/%d   (1-6 切状态 · 空格暂停 · R 重置)" % [st, local, count]


func _fps() -> float:
	return float(_doc.get("fps", 30.0))


func _length() -> float:
	var st := _current_state()
	return float((_doc.get("lengths", {}) as Dictionary).get(st, 0.0))


func _current_state() -> String:
	return STATES[_state_i]


func _next_state() -> void:
	_state_i = (_state_i + 1) % STATES.size()
	_t = 0.0
	_load_state()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k := (event as InputEventKey).keycode
	if k >= KEY_1 and k <= KEY_6:
		var want := int(k - KEY_1)
		if want != _state_i:
			_state_i = want
			_t = 0.0
			_load_state()
	elif k == KEY_SPACE:
		_paused = not _paused
	elif k == KEY_R:
		_t = 0.0


## 开发用截图：PVZ_SHOT=1 + PVZ_OUT=绝对路径。
func _shoot_if_requested() -> void:
	if not OS.has_environment("PVZ_SHOT"):
		return
	await get_tree().create_timer(1.2).timeout
	var out := OS.get_environment("PVZ_OUT")
	if out.is_empty():
		out = "user://xfl_demo.png"
	get_viewport().get_texture().get_image().save_png(out)
	get_tree().quit()
