extends Node

## R6 · T46 `PlantFoodUniversal` 结构与时间轴审计（开发期，headless 可跑）。
##
## 以**实物资产**为准（不按"160 轨"这个数字猜实现）：
##   1. 完整节点树（类型 / 路径 / CanvasItem 数量 / z 分布 / 纹理与材质集合）
##   2. 所有动画（名 / 时长 / 循环 / autoplay / speed_scale）
##   3. 逐轨分类（type / 目标路径 / 关键帧数 / 插值 / 所属动画），写 JSON
##   4. 哪些轨道带语义副作用（method track）
##
## 运行：--headless --path . res://tools/_perf_r6_fx_audit.tscn
## 输出：docs/reports/PLANT_FOOD_FX_TRACKS_R6.json + 控制台摘要

const FX_SCENE := "res://scenes/effects/plant_food_universal.tscn"

## Godot 4 只有这些轨道类型；**2D 的 position/rotation/scale/modulate 都是 `TYPE_VALUE`**，
## 靠属性路径后缀区分（下面 `_value_kind`）。
var TRACK_NAMES: Dictionary = {
	Animation.TYPE_VALUE: "value",
	Animation.TYPE_POSITION_3D: "position_3d",
	Animation.TYPE_ROTATION_3D: "rotation_3d",
	Animation.TYPE_SCALE_3D: "scale_3d",
	Animation.TYPE_BLEND_SHAPE: "blend_shape",
	Animation.TYPE_METHOD: "method",
	Animation.TYPE_BEZIER: "bezier",
	Animation.TYPE_AUDIO: "audio",
	Animation.TYPE_ANIMATION: "animation",
}

var _fx: Node = null
var _records: Array = []
var _summary: Dictionary = {}


func _ready() -> void:
	print("== R6 T46 PlantFoodUniversal 审计 %s ==" % Time.get_datetime_string_from_system())
	var packed: PackedScene = load(FX_SCENE) as PackedScene
	if packed == null:
		print("!! 载入失败 %s" % FX_SCENE)
		get_tree().quit(1)
		return
	_fx = packed.instantiate()
	add_child(_fx)
	await get_tree().process_frame

	_audit_tree()
	_audit_animations()
	_write_json()
	_print_summary()
	print("\n== done ==")
	get_tree().quit(0)


func _audit_tree() -> void:
	var nodes: Array = []
	var sprites := 0
	var canvas_items := 0
	var zs: Dictionary = {}
	var textures: Dictionary = {}
	var materials: Dictionary = {}
	var types: Dictionary = {}
	var stack: Array = [_fx]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var t := n.get_class()
		types[t] = int(types.get(t, 0)) + 1
		if n is CanvasItem:
			canvas_items += 1
			var ci := n as CanvasItem
			zs[ci.z_index] = int(zs.get(ci.z_index, 0)) + 1
			if ci.material != null:
				materials[String(ci.material.resource_path)] = true
		if n is Sprite2D:
			sprites += 1
			var s := n as Sprite2D
			if s.texture != null:
				textures[String(s.texture.resource_path)] = int(textures.get(String(s.texture.resource_path), 0)) + 1
		nodes.append({
			"path": String(_fx.get_path_to(n)) if n != _fx else ".",
			"class": t,
			"z_index": (n as CanvasItem).z_index if n is CanvasItem else null,
			"visible": (n as CanvasItem).visible if n is CanvasItem else null,
			"texture": String((n as Sprite2D).texture.resource_path) if n is Sprite2D and (n as Sprite2D).texture != null else "",
		})
		for c in n.get_children():
			stack.push_back(c)
	_summary["node_count"] = nodes.size()
	_summary["canvas_items"] = canvas_items
	_summary["sprite2d_count"] = sprites
	_summary["class_histogram"] = types
	_summary["z_index_histogram"] = zs
	_summary["textures"] = textures
	_summary["materials"] = materials.keys()
	_summary["nodes"] = nodes


func _audit_animations() -> void:
	var aps: Array = []
	var stack: Array = [_fx]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is AnimationPlayer:
			aps.append(n)
		for c in n.get_children():
			stack.push_back(c)
	_summary["animation_player_count"] = aps.size()
	var anims: Array = []
	var type_hist: Dictionary = {}
	for api in aps.size():
		var ap := aps[api] as AnimationPlayer
		for lib_name in ap.get_animation_library_list():
			var lib: AnimationLibrary = ap.get_animation_library(lib_name)
			if lib == null:
				continue
			for an in lib.get_animation_list():
				var a: Animation = lib.get_animation(an)
				if a == null:
					continue
				anims.append({
					"ap": String(_fx.get_path_to(ap)),
					"library": String(lib_name),
					"name": String(an),
					"length": a.length,
					"loop_mode": a.loop_mode,
					"step": a.step,
				})
				for ti in a.get_track_count():
					var tt := int(a.track_get_type(ti))
					var tname: String = String(TRACK_NAMES.get(tt, str(tt)))
					if tt == Animation.TYPE_VALUE:
						tname = _value_kind(String(a.track_get_path(ti)))
					type_hist[tname] = int(type_hist.get(tname, 0)) + 1
					var keys := 0
					if tt != Animation.TYPE_METHOD:
						keys = a.track_get_key_count(ti)
					_records.append({
						"anim": String(an),
						"track": ti,
						"type": tname,
						"path": String(a.track_get_path(ti)),
						"keys": keys,
						"interp": a.track_get_interpolation_type(ti) if tt != Animation.TYPE_METHOD else -1,
						"loop": a.track_get_interpolation_loop_wrap(ti) if tt != Animation.TYPE_METHOD else false,
					})
	_summary["animations"] = anims
	_summary["track_type_histogram"] = type_hist
	_summary["track_total"] = _records.size()
	var method_tracks: Array = []
	for r in _records:
		if String(r["type"]) == "method":
			method_tracks.append(r)
	_summary["method_tracks"] = method_tracks


## `TYPE_VALUE` 轨道按属性后缀再分类（Godot 4 的 2D 变换就是 value 轨）。
func _value_kind(path: String) -> String:
	for suffix in [":position", ":rotation", ":scale", ":skew", ":modulate",
			":self_modulate", ":visible", ":texture", ":frame", ":region_rect",
			":offset", ":flip_h", ":flip_v", ":z_index", ":centered"]:
		if path.ends_with(String(suffix)):
			return "value" + String(suffix)
	return "value:other"


func _write_json() -> void:
	var payload := {"summary": _summary, "tracks": _records}
	var f := FileAccess.open("res://docs/reports/PLANT_FOOD_FX_TRACKS_R6.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(payload, "  "))
		f.close()
		print("   写 JSON：res://docs/reports/PLANT_FOOD_FX_TRACKS_R6.json（%d 轨）" % _records.size())


func _print_summary() -> void:
	print("   节点=%d  CanvasItem=%d  Sprite2D=%d  AnimationPlayer=%d  动画=%d  轨道=%d" % [
		int(_summary["node_count"]), int(_summary["canvas_items"]), int(_summary["sprite2d_count"]),
		int(_summary["animation_player_count"]), (_summary["animations"] as Array).size(),
		int(_summary["track_total"])])
	print("   类直方图：%s" % JSON.stringify(_summary["class_histogram"]))
	print("   轨道类型：%s" % JSON.stringify(_summary["track_type_histogram"]))
	print("   纹理数=%d 材质数=%d z 桶=%s" % [
		(_summary["textures"] as Dictionary).size(), (_summary["materials"] as Array).size(),
		JSON.stringify(_summary["z_index_histogram"])])
	print("   method 轨=%d" % (_summary["method_tracks"] as Array).size())
	for a in _summary["animations"]:
		print("     动画 %-28s len=%.3f loop=%d step=%.3f  ap=%s" % [
			String(a["name"]), float(a["length"]), int(a["loop_mode"]), float(a["step"]), String(a["ap"])])
