@tool
extends Node2D
## GPU 动画编辑器预览器。
##
## 使用：在任意场景里加一个 Node2D，挂本脚本，在 Inspector 里选 `data_path`
## （assets/anim/**/gpu/data.json）。编辑器会按 `state` / `frame` / `variant_key`
## 画出该帧的 GPU 网格，逐帧核对烘焙数据，不用跑游戏。
##
## 只读取 GpuUnitAnim 的加载 / 建 mesh 能力，不参与运行时、不改业务逻辑。

const LABEL_PREFIX := "GpuAnimPreview: "

@export_file("*.json") var data_path: String = "":
	set(v):
		data_path = v
		_rebuild()

## 状态名（来自 data.json 的 states）。空 = 取第一个状态。
@export var state: String = "":
	set(v):
		state = v
		_rebuild()

## 状态内帧号（0 起）。开启 play 时由编辑器自动推进。
@export_range(0, 10000, 1) var frame: int = 0:
	set(v):
		frame = maxi(v, 0)
		_rebuild()

## 逐帧播放（编辑器里按帧率推进）
@export var play: bool = false:
	set(v):
		play = v
		set_process(Engine.is_editor_hint() and v)

@export var play_speed: float = 1.0

## 变体容器显隐（防具/皮肤），按 data.json 的 groups 顺序拼 1/0。
## 留空 = 全部可见；例如 "111111000101000000000"。
@export var variant_key: String = "":
	set(v):
		variant_key = v.strip_edges()
		_rebuild()

@export_range(0.1, 8.0, 0.1) var zoom: float = 1.0:
	set(v):
		zoom = clampf(v, 0.1, 8.0)
		if _mi != null and is_instance_valid(_mi):
			_mi.scale = Vector2(zoom, zoom)

@export var show_origin: bool = true:
	set(v):
		show_origin = v
		queue_redraw()

var _layer: GpuUnitAnim = null
var _doc: Dictionary = {}
var _mi: MultiMeshInstance2D = null
var _state_names: Array[String] = []
var _t: float = 0.0


func _ready() -> void:
	# 作为预制体子节点挂进正式场景时，运行时什么都不做（只在编辑器里预览）。
	if not Engine.is_editor_hint():
		set_process(false)
		visible = false
		return
	set_process(play)
	_rebuild()


func _enter_tree() -> void:
	# export setter 在节点还没进树时也会触发，靠 _ready / _rebuild 兜底
	pass


func _get_property_list() -> Array[Dictionary]:
	# 让 state 在 Inspector 里变成下拉菜单（列出 data.json 的状态）
	var list: Array[Dictionary] = []
	if not _state_names.is_empty():
		list.append({
			"name": "state", "type": TYPE_STRING,
			"usage": PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_SCRIPT_VARIABLE,
			"hint": PROPERTY_HINT_ENUM,
			"hint_string": ", ".join(_state_names),
		})
	return list


func _process(delta: float) -> void:
	if not Engine.is_editor_hint() or not play or _doc.is_empty():
		return
	var st := _state_name()
	var len_s := float((_doc.get("lengths", {}) as Dictionary).get(st, 0.0))
	if len_s <= 0.0:
		return
	_t += delta * play_speed
	if _t >= len_s:
		_t = fmod(_t, len_s)
	var fps := float(_doc.get("fps", 30.0))
	var f := int(_t * fps)
	if f != frame:
		frame = f
		_rebuild_frame()


func _rebuild() -> void:
	if not Engine.is_editor_hint():
		return
	if not is_inside_tree():
		return
	_clear_mesh()
	_doc = {}
	_layer = null
	if data_path.is_empty() or not FileAccess.file_exists(data_path):
		return
	_layer = GpuUnitAnim.new()
	_doc = _layer._load(data_path)
	if _doc.is_empty():
		push_warning(LABEL_PREFIX + "无法加载 " + data_path)
		return
	var states: Dictionary = _doc.get("states", {}) as Dictionary
	_state_names.clear()
	for k in states.keys():
		_state_names.append(String(k))
	_state_names.sort()
	notify_property_list_changed()
	var vkey := variant_key
	if vkey.is_empty():
		# 默认用烘焙数据记录的变体位（皮肤/防具按默认显隐）；
		# 老数据没有 default_vkey 时退回全 0（只显示无组部件）。
		vkey = String(_doc.get("default_vkey", ""))
		if vkey.is_empty():
			vkey = "0".repeat((_doc.get("groups", []) as Array).size())
	var mesh: Mesh = _layer._mesh_for(_doc, vkey, _state_name())
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = 1
	mm.set_instance_transform_2d(0, Transform2D.IDENTITY)
	_mm = mm
	var mi := MultiMeshInstance2D.new()
	mi.name = "PreviewMesh"
	mi.multimesh = mm
	mi.texture = _doc.get("atlas", null) as Texture2D
	mi.material = _doc.get("mat", null) as ShaderMaterial
	mi.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mi.scale = Vector2(zoom, zoom)
	mi.z_index = 10
	add_child(mi)
	_mi = mi
	_rebuild_frame()
	queue_redraw()


var _mm: MultiMesh = null


func _state_name() -> String:
	if not state.is_empty():
		return state
	if _state_names.is_empty():
		return ""
	return _state_names[0]


func _rebuild_frame() -> void:
	if _mm == null or _doc.is_empty():
		return
	var states: Dictionary = _doc.get("states", {}) as Dictionary
	var st := _state_name()
	if not states.has(st):
		return
	var rv: Array = states[st] as Array
	var start := int(rv[0])
	var count := maxi(int(rv[1]), 1)
	var f := start + (frame % count)
	# frame = f, tint = 白；与运行时 push 写入的 INSTANCE_CUSTOM 一致
	_mm.set_instance_custom_data(0, Color(float(f), 1.0, 1.0, 1.0))


func _clear_mesh() -> void:
	if _mi != null and is_instance_valid(_mi):
		_mi.queue_free()
	_mi = null
	_mm = null
	# 预览器自己 new 的图层实例不在场景树里，必须手动释放，否则编辑器退出会漏 RID。
	if _layer != null and is_instance_valid(_layer):
		_layer.free()
	_layer = null
	_doc = {}


func _exit_tree() -> void:
	_clear_mesh()


func _draw() -> void:
	if not show_origin or not Engine.is_editor_hint():
		return
	# 美术原点参考：prefab 的绘制以 Point/anim 为局部坐标，原点画个十字
	draw_line(Vector2(-8, 0) * zoom, Vector2(8, 0) * zoom, Color(1, 0.3, 0.3, 0.7), 1.0)
	draw_line(Vector2(0, -8) * zoom, Vector2(0, 8) * zoom, Color(0.3, 0.5, 1, 0.7), 1.0)
