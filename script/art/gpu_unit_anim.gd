class_name GpuUnitAnim
extends Node2D

## GPU 逐帧单位动画层：一个单位 = 一个 MultiMesh 实例。
##
## 部件的矩阵 / UV / 显隐 / modulate 逐帧烘进一张 RGBA32F 纹理，顶点着色器按
## (part, frame) 采样并组合四边形；CPU 每帧只写「帧号 + 实例变换 + tint」。
##
## 数据是 prefab 的烘焙产物（`data.json` + `atlas.png`），跟源 prefab 放在同一目录的
## `gpu/` 下 —— 数据来源和视觉基准永远绑在一起，改了 prefab 就重跑烘焙。
##
## 槽位：每个 (类型, 行, 列奇偶) 一个 MultiMeshInstance2D。植物的 z 按
## `BattleGrid.z_plant()` 分两条带，同带单位相隔两列、不会互相遮挡，所以能合进一个
## MultiMesh；不同行 / 不同带各一个实例，z 与旧 Sprite 路径完全一致。
##
## 本层只管画。什么时候用 GPU、什么时候回退旧 Sprite 树，由 `VisualComponent` 决定。

const SHADER := "res://assets/shaders/gpu_unit_anim.gdshader"
const LAYER_NAME := "GpuUnitAnim"
const MANIFEST := "res://assets/gpu_anim/manifest.json"

## prefab 场景路径 -> 烘焙数据。烘焙脚本每次写数据时更新；运行时按场景路径自动启用 GPU。
static var _manifest: Dictionary = {}
static var _manifest_loaded := false

static func manifest() -> Dictionary:
	if not _manifest_loaded:
		_manifest_loaded = true
		if FileAccess.file_exists(MANIFEST):
			var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
			if typeof(v) == TYPE_DICTIONARY:
				_manifest = v as Dictionary
	return _manifest

## 类型数据：**进程级共享**（见文件下方 `_shared` / `type_shared()`）。
## 这里不再挂实例缓存 —— 一场战斗一个实例，挂在这儿等于每次重开都重解析一遍。

## 槽位：key -> {mm, mi, units: Array[VisualComponent]}
var _slots: Dictionary = {}

## 单位 -> 槽位 key / 实例索引
var _unit_slot: Dictionary = {}
var _unit_index: Dictionary = {}
## 单位 -> 上次写进实例的 {frame, tint}，没变就不重写 custom data
var _unit_written: Dictionary = {}
## 热路径缓存：单位 -> 槽 z / 类型数据 / 当前动画区间（避免每帧拼字符串、查表）
var _unit_z: Dictionary = {}
var _unit_t: Dictionary = {}
var _unit_anim: Dictionary = {}
var _unit_range: Dictionary = {}
## 单位 -> 它的部件容器节点（防具三档 / 断肢靠容器显隐表达，变体 mesh 由这些节点决定）
var _unit_groups: Dictionary = {}
var _unit_vkey: Dictionary = {}
## 单位当前用的绘制顺序状态（数据带 state_orders 时按状态分 mesh / 分槽）
var _unit_state: Dictionary = {}
## 失效对象清扫节流（每 N 次 detach 扫一遍）
var _dead_check_counter: int = 0

var _ctx: BattleContext = null


## 取（必要时创建）本场战斗的 GPU 动画层。挂在 entity_root 下，z 与实体同坐标系。
static func ensure(ctx: BattleContext) -> GpuUnitAnim:
	if ctx == null or ctx.entity_root == null:
		return null
	var existing: Node = ctx.entity_root.get_node_or_null(LAYER_NAME)
	if existing is GpuUnitAnim:
		return existing
	var layer := GpuUnitAnim.new()
	layer.name = LAYER_NAME
	layer._ctx = ctx
	ctx.entity_root.add_child(layer)
	return layer


## ---- 诊断（GPU_DBG=1 时每 2 秒往 user://gpu_dbg.txt 写一次槽位快照）----
var _dbg_accum := 0.0
var _dbg_file: FileAccess = null


func _process(delta: float) -> void:
	if not OS.has_environment("GPU_DBG"):
		return
	_dbg_accum += delta
	if _dbg_accum < 2.0:
		return
	_dbg_accum = 0.0
	_dbg_dump()


func _dbg_dump() -> void:
	if _dbg_file == null:
		_dbg_file = FileAccess.open("user://gpu_dbg.txt", FileAccess.WRITE)
	if _dbg_file == null:
		return
	_dbg_file.store_line("=== t=%.1f slots=%d units=%d ===" % [
		Time.get_ticks_msec() / 1000.0, _slots.size(), _unit_slot.size()])
	for key in _slots.keys():
		var slot: Dictionary = _slots[key]
		var units: Array = slot["units"]
		var mm: MultiMesh = slot["mm"]
		var bad := 0
		for i in units.size():
			var v: Variant = units[i]
			if not (v is VisualComponent) or not is_instance_valid(v):
				bad += 1
				continue
			var vis2 := v as VisualComponent
			if _unit_range.get(vis2, []).is_empty() or _unit_written.get(vis2, {}).is_empty():
				bad += 1
		_dbg_file.store_line("  slot=%s units=%d cap=%d vis_count=%d bad=%d" % [
			String(key), units.size(), mm.instance_count, mm.visible_instance_count, bad])
	_dbg_file.flush()


## 取某类型的烘焙元数据（含 standalone/lengths/loops/methods/ground）。
func type_info(data_path: String) -> Dictionary:
	return _load(data_path)


## 烘焙数据里有没有这个动画状态。
func has_state(data_path: String, anim: StringName) -> bool:
	var t: Dictionary = _load(data_path)
	if t.is_empty():
		return false
	var states: Dictionary = t.get("states", {}) as Dictionary
	return states.has(String(anim))


## 把单位挂进槽位（幂等）。数据缺失返回 false，调用方应回退旧 Sprite 路径。
## 槽位 = (烘焙数据, 宿主 z, 变体)：植物 z 静态，僵尸 z 随行内 rank 变；
## 变体由「部件容器显隐」决定（防具三档 / 断臂掉头 / 皮肤），见 _variant_key()。
func attach(visual: VisualComponent, anim: StringName = &"") -> bool:
	if visual == null or not is_instance_valid(visual) or visual.host == null:
		return false
	if _unit_slot.has(visual):
		return true
	var t: Dictionary = _load(visual.gpu_data)
	if t.is_empty():
		return false
	# 先记类型数据：`_variant_key` 要用它读 groups / default_vkey。
	_unit_t[visual] = t
	_bind_groups(visual, t)
	_add_to_slot(visual, t, visual.host.z_index, _variant_key(visual), _state_key(t, anim))
	return true


## 从槽位移除（单位被回收 / 切回旧 Sprite 路径）。
func detach(visual: VisualComponent) -> void:
	if visual == null or not is_instance_valid(visual):
		return
	if not _unit_slot.has(visual):
		return
	_remove_from_slot(visual)
	# 失效对象只会在这里遇到（正常删除走 _exit_tree 的先手 detach），顺手清一次。
	if _dead_check_counter <= 0:
		_dead_check_counter = 64
		_sweep_dead()
	else:
		_dead_check_counter -= 1


## 写入某单位当前帧。`anim_time` 是它在当前动画里的播放位置（秒）。
func push(visual: VisualComponent, anim: StringName, anim_time: float, tint: Color, refresh_variant: bool = false) -> void:
	PerfProbe.begin(&"gpu push 合计")
	if visual == null or not is_instance_valid(visual) or visual.host == null:
		PerfProbe.end()
		return
	var t: Dictionary = _unit_t.get(visual, {}) as Dictionary
	if t.is_empty():
		PerfProbe.end()
		return
	var z: int = visual.host.z_index
	# 变体 key（容器显隐组合）默认复用缓存：只有组件显式通知变了才重算，
	# 否则每帧给上千个单位拼字符串就是白白烧 CPU。
	# **比较必须用重算前的旧值**：先覆盖缓存再拿它跟自己比永远相等，
	# 变体就永远不换 mesh —— 表现为静态单位（选卡预览 / 植物）换防具不生效。
	var old_vkey: String = String(_unit_vkey.get(visual, ""))
	var vkey: String = old_vkey
	if refresh_variant or not _unit_vkey.has(visual):
		vkey = _variant_key(visual)
		_unit_vkey[visual] = vkey
	# 烘焙数据带每状态绘制顺序时，mesh 按状态不同 → 换动画也要换槽。
	var state := _state_key(t, anim)
	var state_changed := String(_unit_state.get(visual, state)) != state
	# z / 变体 / 状态变了 → O(1) 换槽。
	if state_changed or int(_unit_z.get(visual, z)) != z or old_vkey != vkey:
		_remove_from_slot(visual)
		_add_to_slot(visual, t, z, vkey, state)
	var idx: int = int(_unit_index.get(visual, -1))
	if idx < 0:
		PerfProbe.end()
		return
	# 动画区间按 (单位, 动画) 缓存：切状态才重算。
	if StringName(_unit_anim.get(visual, &"")) != anim:
		var states: Dictionary = t.get("states", {}) as Dictionary
		if not states.has(String(anim)):
			PerfProbe.end()
			return
		var rv: Array = states[String(anim)] as Array
		_unit_range[visual] = [int(rv[0]), int(rv[1]), float(t.get("fps", 30.0))]
		_unit_anim[visual] = anim
	var range_v: Array = _unit_range.get(visual, []) as Array
	if range_v.is_empty():
		PerfProbe.end()
		return
	var fps: float = float(range_v[2])
	var count: int = int(range_v[1])
	# 循环是「状态内」语义（动画资源本身不循环）：idle/walk/eat 取模，
	# 攻击/植物food/die 这类只播一次的状态要夹住，否则会反复重播。
	var looping := true
	var loops: Dictionary = t.get("loops", {}) as Dictionary
	if loops.has(String(anim)):
		looping = bool(loops[String(anim)])
	var posf: int = int(anim_time * fps)
	var local: int = (posf % maxi(count, 1)) if looping else mini(posf, count - 1)
	var frame := float(int(range_v[0]) + local)
	var slot_key: String = String(_unit_slot.get(visual, ""))
	var slot: Dictionary = _slots.get(slot_key, {})
	if slot.is_empty():
		PerfProbe.end()
		return
	var mm: MultiMesh = slot["mm"]
	var vs: float = visual.visual_scale
	var pos: Vector2 = visual.host.global_position
	mm.set_instance_transform_2d(idx, Transform2D(Vector2(vs, 0.0), Vector2(0.0, vs), pos))
	# 帧号和 tint 没变就不用重写（静止单位 / 30fps 动画在 60fps 下省一半写）。
	var last: Dictionary = _unit_written.get(visual, {}) as Dictionary
	if last.is_empty() or last.get("frame") != frame or last.get("tint") != tint:
		mm.set_instance_custom_data(idx, Color(frame, tint.r, tint.g, tint.b))
		_unit_written[visual] = {"frame": frame, "tint": tint}
	PerfProbe.end()


func _add_to_slot(visual: VisualComponent, t: Dictionary, z: int, vkey: String, state: String = "") -> void:
	var suffix := "|" + state if state != "" else ""
	var slot_key := "%s|%d|%s%s" % [visual.gpu_data, z, vkey, suffix]
	var slot: Dictionary = _slots.get(slot_key, {})
	if slot.is_empty():
		slot = _make_slot(t, z, vkey, state)
		slot["z"] = z
		slot["vkey"] = vkey
		_slots[slot_key] = slot
	var units: Array = slot["units"]
	units.append(visual)
	_ensure_capacity(slot)
	# 新实例的数据要等 push 才有；先压成零尺寸，避免"原点闪一个黑块"。
	var mm: MultiMesh = slot["mm"]
	mm.set_instance_transform_2d(units.size() - 1,
		Transform2D(Vector2.ZERO, Vector2.ZERO, Vector2.ZERO))
	_unit_slot[visual] = slot_key
	_unit_index[visual] = units.size() - 1
	_unit_z[visual] = z
	_unit_vkey[visual] = vkey
	_unit_state[visual] = state
	_unit_t[visual] = t
	_unit_anim.erase(visual)
	_unit_range.erase(visual)
	_unit_written.erase(visual)


## 部件容器的可见性组合 -> 变体 key（"1010"）。防具三档、断臂掉头、皮肤就看这些节点。
func _variant_key(visual: VisualComponent) -> String:
	var nodes: Array = _unit_groups.get(visual, []) as Array
	var valid := 0
	for n in nodes:
		if n != null and is_instance_valid(n):
			valid += 1
	if valid == 0:
		# 找不到容器（独立模式删过美术树 / 预制体整棵 Point 已删除）：优先用视觉层
		# 按 **data.json 的 groups 名**维护的覆盖（防具三档 / 断臂掉头 / 黄油墨水）；
		# 没有覆盖时退回烘焙默认变体位。
		var data_key := visual.group_variant_key()
		if not data_key.is_empty():
			return data_key
		var tt: Dictionary = _unit_t.get(visual, {}) as Dictionary
		var dv := String(tt.get("default_vkey", ""))
		if not dv.is_empty():
			return dv
		var gcount: int = (tt.get("groups", []) as Array).size()
		return "0".repeat(gcount) if gcount > 0 else ""
	var key := ""
	for n in nodes:
		# 独立模式会删掉整棵美术树：容器可能已经释放，先判有效再取属性。
		if n == null or not is_instance_valid(n):
			key += "0"
			continue
		key += "1" if (n as CanvasItem).visible else "0"
	return key


## 数据烘了每状态绘制顺序时，用动画名区分 mesh / 槽位；没有则全部状态共用一套，
## 保持老数据的 draw call 不变。
func _state_key(t: Dictionary, anim: StringName) -> String:
	var orders: Dictionary = t.get("state_orders", {}) as Dictionary
	return String(anim) if not orders.is_empty() else ""


## 缓存该单位所有部件容器节点（bake 时按相对 Point/anim 的路径记录）。
func _bind_groups(visual: VisualComponent, t: Dictionary) -> void:
	var names: Array = t.get("groups", []) as Array
	var nodes: Array = []
	for g in names:
		nodes.append(visual.host.get_node_or_null("Point/anim/" + String(g)))
	_unit_groups[visual] = nodes
	_unit_vkey.erase(visual)


func _remove_from_slot(visual: VisualComponent) -> void:
	var slot_key: String = String(_unit_slot.get(visual, ""))
	if slot_key.is_empty():
		return
	var slot: Dictionary = _slots.get(slot_key, {})
	var idx: int = int(_unit_index.get(visual, -1))
	_unit_slot.erase(visual)
	_unit_index.erase(visual)
	_unit_z.erase(visual)
	_unit_t.erase(visual)
	_unit_anim.erase(visual)
	_unit_range.erase(visual)
	_unit_written.erase(visual)
	_unit_groups.erase(visual)
	_unit_vkey.erase(visual)
	_unit_state.erase(visual)
	if slot.is_empty() or idx < 0:
		return
	var units: Array = slot["units"]
	if idx >= units.size() or units[idx] != visual:
		return
	var last := units.size() - 1
	var moved_vis: VisualComponent = null
	if idx != last:
		var moved: Variant = units[last]
		units[idx] = moved
		if moved is VisualComponent and is_instance_valid(moved):
			moved_vis = moved as VisualComponent
			_unit_index[moved_vis] = idx
	units.remove_at(last)
	_set_count(slot)
	# 被尾交换到 idx 的单位要**当场把 transform + custom 全写回**。
	# 只写 transform、把 custom 标记成"下一帧再写"是错的：同一帧渲染时
	# idx 处仍是旧单位的帧号/染色（常见是 0 帧 + 黑 tint），画面上就是僵尸
	# 突然消失只剩影子。行内排名每帧变化时这条路径高频触发。
	if moved_vis != null and is_instance_valid(moved_vis) and moved_vis.host != null:
		var mm: MultiMesh = slot["mm"]
		var vs: float = moved_vis.visual_scale
		mm.set_instance_transform_2d(idx, Transform2D(Vector2(vs, 0.0), Vector2(0.0, vs),
			moved_vis.host.global_position))
		var last_written: Dictionary = _unit_written.get(moved_vis, {}) as Dictionary
		if last_written.is_empty():
			# 自身还没 push 过：不要压成零尺寸（那样会永久隐形，只剩影子）。
			# 用它自己的动画区间起点先画出第 0 帧，下一帧 push 会覆盖成正确帧。
			var rng: Array = _unit_range.get(moved_vis, []) as Array
			var f0 := float(rng[0]) if rng.size() >= 2 else 0.0
			mm.set_instance_custom_data(idx, Color(f0, 1.0, 1.0, 1.0))
			mm.set_instance_transform_2d(idx, Transform2D(Vector2(vs, 0.0), Vector2(0.0, vs),
				moved_vis.host.global_position))
		else:
			var c: Color = last_written.get("tint", Color.WHITE)
			mm.set_instance_custom_data(idx, Color(float(last_written.get("frame", 0.0)),
				c.r, c.g, c.b))


func _sweep_dead() -> void:
	for k in _unit_slot.keys():
		if not is_instance_valid(k):
			_unit_slot.erase(k)
	for k in _unit_index.keys():
		if not is_instance_valid(k):
			_unit_index.erase(k)
	for k in _unit_written.keys():
		if not is_instance_valid(k):
			_unit_written.erase(k)
	for k in _unit_groups.keys():
		if not is_instance_valid(k):
			_unit_groups.erase(k)
	for k in _unit_vkey.keys():
		if not is_instance_valid(k):
			_unit_vkey.erase(k)
	for k in _unit_state.keys():
		if not is_instance_valid(k):
			_unit_state.erase(k)


## 动画时间（秒）-> 烘焙数据里的绝对帧号（不在数据里返回 -1）。
func frame_of(data_path: String, anim: StringName, anim_time: float) -> int:
	var t: Dictionary = _load(data_path)
	var states: Dictionary = t.get("states", {}) as Dictionary
	if not states.has(String(anim)):
		return -1
	var range_v: Array = states[String(anim)] as Array
	var fps: float = float(t.get("fps", 30.0))
	var count: int = int(range_v[1])
	return int(range_v[0]) + int(anim_time * fps) % maxi(count, 1)


# ------------------------------------------------------------------
# 内部
# ------------------------------------------------------------------

## 只改 visible_instance_count。**绝不能反复改 instance_count**：改它会清空整个实例缓冲
## （实测位置变 (0,0)、custom 变 (0,0,0,1)），custom=0 就是黑色 tint + 第 0 帧，
## 结果是原点闪一次黑影、同槽其他单位一帧全消失。
const SLOT_CAP_START := 128

func _set_count(slot: Dictionary) -> void:
	var mm: MultiMesh = slot["mm"]
	mm.visible_instance_count = (slot["units"] as Array).size()


## 容量不够时才扩（扩容会清空缓冲，立刻整槽重写）。扩一次翻倍，摊还 O(1)。
func _ensure_capacity(slot: Dictionary) -> void:
	var mm: MultiMesh = slot["mm"]
	var units: Array = slot["units"]
	if units.size() <= mm.instance_count:
		mm.visible_instance_count = units.size()
		return
	var cap := mm.instance_count
	if cap <= 0:
		cap = SLOT_CAP_START
	while cap < units.size():
		cap *= 2
	mm.instance_count = cap
	mm.visible_instance_count = units.size()
	for i in units.size():
		var u: Variant = units[i]
		if u is VisualComponent and is_instance_valid(u) and (u as VisualComponent).host != null:
			var vis := u as VisualComponent
			var vs: float = vis.visual_scale
			mm.set_instance_transform_2d(i, Transform2D(Vector2(vs, 0.0), Vector2(0.0, vs),
				vis.host.global_position))
			var w: Dictionary = _unit_written.get(vis, {}) as Dictionary
			if not w.is_empty():
				var c: Color = w.get("tint", Color.WHITE)
				mm.set_instance_custom_data(i, Color(float(w.get("frame", 0.0)), c.r, c.g, c.b))


func _make_slot(t: Dictionary, z: int, vkey: String, state: String = "") -> Dictionary:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_custom_data = true
	mm.mesh = _mesh_for(t, vkey, state) as Mesh
	mm.instance_count = SLOT_CAP_START
	mm.visible_instance_count = 0
	var mi := MultiMeshInstance2D.new()
	mi.multimesh = mm
	mi.texture = t["atlas"] as Texture2D
	mi.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mi.material = t["mat"] as ShaderMaterial
	mi.z_index = z
	add_child(mi)
	return {"mm": mm, "mi": mi, "units": []}


func _load(data_path: String) -> Dictionary:
	return type_shared(data_path)


## **进程级共享**的烘焙产物：data_path -> {图集 / 动画纹理 / mesh / 材质 / 状态表}。
##
## 为什么必须是静态的：`_types` 原来挂在 GpuUnitAnim 实例上，而这个实例是"一场战斗一个"
## （`ensure(ctx)` 建在 entity_root 下）。于是**每次重开 / 换关都要把所有类型重解析一遍**：
## 12 个类型冷启动实测 ~860ms（单个巨人 133ms、向日葵 100ms），全部落在主线程，
## 表现就是"开战/出大僵尸时卡一下"。参考实现的 `Animator.SHARED_CACHE` 就是干这件事：
## 按「动画文件 + 图集 + png」做键，一份数据全局只解析一次。
##
## 键只用数据路径（同一份 data.json 必然配同一个 atlas.png）；
## 烘焙产物变了要重开游戏，或显式 `clear_cache()`（编辑器工具用）。
static var _shared: Dictionary = {}
## 数据路径 -> 解析耗时（微秒），给启动日志 / 压测看，不参与逻辑。
static var _shared_cost: Dictionary = {}


## 丢掉进程级缓存。**只在编辑器工具 / 测试里用**：数据烘焙改过之后重新读。
static func clear_cache() -> void:
	_shared.clear()
	_shared_cost.clear()


## 预热：把烘焙数据全部解析好（含图集 / 动画纹理 / 材质），避免战斗中途第一次遇到
## 某个类型时卡一下。传空数组 = manifest 里的全部类型。
##
## 放在启动画面的加载阶段调用（`boot.gd`）。**不要放在战斗里按需调用**：
## 那样等于把卡顿挪回战斗中途，只是换了个位置。
static func warm_up(paths: Array = []) -> int:
	var list: Array = []
	if paths.is_empty():
		var m := manifest()
		for k in m.keys():
			list.append(String(m[k]))
	else:
		for p in paths:
			list.append(String(p))
	var t0 := Time.get_ticks_usec()
	var n := 0
	for p in list:
		if not type_shared(p).is_empty():
			n += 1
	if n > 0:
		print("[GpuAnim] 预热 %d 份烘焙数据，耗时 %d ms（进程级缓存，重开战斗不再解析）" % [
			n, int((Time.get_ticks_usec() - t0) / 1000)])
	return n


## 取（必要时解析）某个类型的数据。**热路径**：命中缓存时只是一次字典查找。
static func type_shared(data_path: String) -> Dictionary:
	if data_path.is_empty():
		return {}
	var hit: Variant = _shared.get(data_path)
	if hit != null:
		return hit as Dictionary
	if not FileAccess.file_exists(data_path):
		return {}
	var t_start := Time.get_ticks_usec()
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(data_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("GpuUnitAnim: 数据不是 JSON 对象 %s" % data_path)
		return {}
	var doc: Dictionary = parsed as Dictionary
	var parts: Array = doc.get("parts", []) as Array
	if parts.is_empty():
		return {}
	var frames := int(doc.get("frames", 0))
	var stride := int(doc.get("stride", 3))
	var atlas: Texture2D = load(data_path.get_base_dir().path_join("atlas.png")) as Texture2D
	if atlas == null:
		push_warning("GpuUnitAnim: 缺少图集 %s" % data_path)
		return {}
	var anim_tex := ImageTexture.create_from_image(_anim_image(parts, frames, stride))

	# 部件容器 -> 变体维度：把每个部件的祖先容器路径收成一张总表，
	# 运行时按这些节点当前的 visible 组合选 mesh（防具三档 / 断臂掉头 / 皮肤）。
	var groups: Array = []
	var part_groups: Array = []
	for i in parts.size():
		var p2: Dictionary = parts[i]
		var gs: Array = p2.get("groups", []) as Array
		var idxs: Array = []
		for g in gs:
			var key := String(g)
			var at := groups.find(key)
			if at < 0:
				at = groups.size()
				groups.append(key)
			idxs.append(at)
		part_groups.append(idxs)
	var mat := ShaderMaterial.new()
	mat.shader = load(SHADER) as Shader
	mat.set_shader_parameter("anim_tex", anim_tex)
	mat.set_shader_parameter("tex_size", Vector2(atlas.get_width(), atlas.get_height()))
	mat.set_shader_parameter("stride", stride)
	var out := {
		"doc": doc,
		"atlas": atlas,
		"parts": parts,
		"groups": groups,
		"part_groups": part_groups,
		"meshes": {},
		"mat": mat,
		"anim_tex": anim_tex,
		"states": doc.get("states", {}) as Dictionary,
		"fps": float(doc.get("fps", 30.0)),
		"standalone": bool(doc.get("standalone", false)),
		"strip_tree": bool(doc.get("strip_tree", false)),
		"lengths": doc.get("lengths", {}) as Dictionary,
		"loops": doc.get("loops", {}) as Dictionary,
		"methods": doc.get("methods", {}) as Dictionary,
		"ground": doc.get("ground", {}) as Dictionary,
		"state_orders": doc.get("state_orders", {}) as Dictionary,
		"default_vkey": String(doc.get("default_vkey", "")),
	}
	_shared[data_path] = out
	_shared_cost[data_path] = int(Time.get_ticks_usec() - t_start)
	return out


## 逐帧部件表 -> 动画纹理。
##
## 像元布局见 `assets/shaders/gpu_unit_anim.gdshader`：
##   t0=(m11,m21,tx,visible)  t1=(m12,m22,ty,0)  t2=(u0,v0,u1,v1)  t3=(r,g,b,a)
##
## **用 `set_pixel` 逐像元写，不要改成"整块 float 数组 + create_from_data"**：
## 后者看着更"底层"，实测反而慢（向日葵 237 部件 × 230 帧：set_pixel 37ms，
## 整块 PackedFloat32Array 写 50ms）—— 慢的是 GDScript 里几十万次 PackedFloat
## 下标写入，`set_pixel` 那点 C++ 转换远没有它贵。两条路产物逐像素一致（已校验）。
static func _anim_image(parts: Array, frames: int, stride: int) -> Image:
	var img := Image.create_empty(parts.size() * stride, frames, false, Image.FORMAT_RGBAF)
	for i in parts.size():
		var p: Dictionary = parts[i]
		for f in frames:
			var fr: Array = (p["frames"] as Array)[f]
			if float(fr[6]) < 0.5:
				img.set_pixel(i * stride + 0, f, Color(0, 0, 0, 1))
				img.set_pixel(i * stride + 1, f, Color(0, 0, 0, 0))
				img.set_pixel(i * stride + 2, f, Color(0, 0, 0, 0))
			else:
				img.set_pixel(i * stride + 0, f, Color(float(fr[0]), float(fr[1]), float(fr[4]), 1.0))
				img.set_pixel(i * stride + 1, f, Color(float(fr[2]), float(fr[3]), float(fr[5]), 0.0))
				img.set_pixel(i * stride + 2, f, Color(float(fr[7]), float(fr[8]), float(fr[9]), float(fr[10])))
			if stride >= 4:
				if fr.size() >= 15:
					img.set_pixel(i * stride + 3, f, Color(float(fr[11]), float(fr[12]), float(fr[13]), float(fr[14])))
				else:
					img.set_pixel(i * stride + 3, f, Color(1, 1, 1, 1))
	return img


## 变体 key（每个容器一位，"1" 可见）-> 只含可见部件的 mesh。按 key 缓存。
func _mesh_for(t: Dictionary, vkey: String, state: String = "") -> Mesh:
	var meshes: Dictionary = t["meshes"] as Dictionary
	var cache_key := vkey + "|" + state
	if meshes.has(cache_key):
		return meshes[cache_key] as Mesh
	var parts: Array = t["parts"] as Array
	var part_groups: Array = t["part_groups"] as Array
	if vkey.is_empty():
		vkey = "0".repeat((t["groups"] as Array).size())
	# 同一个部件在不同动画里 z_index 会翻转；烘焙给出每状态的绘制顺序。
	# 顶点写入顺序 = 该状态的绘制顺序，CUSTOM0 仍指向全局部件索引（动画纹理不变）。
	var order: Array = []
	var orders: Dictionary = t.get("state_orders", {}) as Dictionary
	if orders.has(state):
		order = orders[state] as Array
	else:
		for i in parts.size():
			order.append(i)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
	st.set_custom_format(1, SurfaceTool.CUSTOM_RGBA_FLOAT)
	var vbase := 0
	for i in order:
		var pi := int(i)
		if pi < 0 or pi >= parts.size():
			continue
		var idxs: Array = part_groups[pi] as Array
		var show := true
		for at in idxs:
			var ai := int(at)
			var bit := "1"
			if ai >= 0 and ai < vkey.length():
				bit = vkey[ai]
			if bit == "0":
				show = false
				break
		if not show:
			continue
		var p2: Dictionary = parts[pi]
		var d := Vector2(float(p2["base_px"][0]), float(p2["base_px"][1]))
		var off := Vector2(float(p2["offset"][0]), float(p2["offset"][1]))
		var x0 := -d.x * 0.5 if bool(p2["centered"]) else 0.0
		var y0 := -d.y * 0.5 if bool(p2["centered"]) else 0.0
		var corners := [Vector2(x0, y0), Vector2(x0 + d.x, y0),
			Vector2(x0 + d.x, y0 + d.y), Vector2(x0, y0 + d.y)]
		var uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
		for c in 4:
			st.set_custom(0, Color(float(pi), 0, 0, 1))
			st.set_custom(1, Color(d.x, d.y, 0, 1))
			st.set_uv(uvs[c])
			st.add_vertex(Vector3((corners[c] as Vector2).x + off.x, (corners[c] as Vector2).y + off.y, 0))
		for idx in [0, 1, 2, 0, 2, 3]:
			st.add_index(vbase + idx)
		vbase += 4
	var mesh := st.commit()
	meshes[cache_key] = mesh
	return mesh















