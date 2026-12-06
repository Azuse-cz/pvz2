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
## 槽位：每个 (烘焙数据, z, 变体位) 一个 MultiMeshInstance2D，**不含动画状态**。
## 同一槽内前后关系 = 实例顺序 = 到达顺序（与普通僵尸一致）；需要逐状态绘制顺序的类型
## （`state_orders`）把顺序合并成一条带帧区间的顶点序列（`_merge_state_orders`），
## 用一个 mesh 同时满足所有状态，而不是按状态拆槽（拆槽会让巨人在切态时换槽跳动）。
##
## 本层只管画。什么时候用 GPU、什么时候回退旧 Sprite 树，由 `VisualComponent` 决定。

const SHADER := "res://assets/shaders/gpu_unit_anim.gdshader"
const LAYER_NAME := "GpuUnitAnim"
const MANIFEST := "res://assets/gpu_anim/manifest.json"

## G61 开发期 A/B 开关：`true` = 复用调用方算好的帧号；`false` = 在 push 里重新按时间换算。
## 生产默认 true；只用于同一份代码内对照"多做一次 int(time×fps)"的价格。
static var use_frame_hint: bool = true

## 姿态插值总开关（排错 / A/B 用，生产默认 true）。
##
## `false` 时所有单位只写**整数帧**：`push()` 忽略 `pose_blend`，
## `ZombieVisualBatch` 的 `_advance` / `write_interpolated` 把浮点帧取整。
## 用途：出问题时一键切换，判断"画面异常是不是插值引入的"，不用改代码再回滚。
static var pose_blend_enabled: bool = true

## T30 实验开关（默认全关）：帧区间改成 UnitRef 上的强类型字段，不再走无类型 `Array`。
static var use_typed_frames: bool = false
## T30 实验开关：UnitRef 直接挂在 `VisualComponent.gpu_ref` 上，push 不再查字典。
## 失效点：`detach()` 清空、`attach()` 重写；`_units` 仍是唯一映射真相。
static var use_direct_ref: bool = false

## 诊断计数（默认关闭；只在开发探针里打开，正常路径多一次 static bool 读）。
static var count_writes: bool = false
static var stat_xf_writes: int = 0
static var stat_custom_writes: int = 0
static var stat_frame_calcs: int = 0
## 诊断：hint 与"按时间重算"在同一瞬间不一致的次数（G61 等价性，正常必须为 0）。
static var stat_hint_mismatch: int = 0

static func reset_stats() -> void:
	stat_xf_writes = 0
	stat_custom_writes = 0
	stat_frame_calcs = 0
	stat_hint_mismatch = 0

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

## 单位 -> 它的注册记录（槽引用 / 实例索引 / 动画元数据）。
##
## 原来这些拆在 10 个 `Dictionary` 里，push 每帧要按单位做 7~8 次字典查找 +
## 2 次 `String(anim)` 分配。合成一条记录后，push 只查一次，其余全是字段读：
## 槽引用（免去字符串 key 二次查表）、索引、z、类型数据、当前动画 / 区间 / 循环标记 /
## 绘制顺序状态、上次写入的帧号与 tint、部件容器。
##
## **所有权**：`_units` 与 `_slots[].units` 由本层共同持有，注册 / 注销只走
## `attach` / `detach` / 换槽；索引合法由这三处保证，热路径不再重复校验。
class UnitRef:
	var slot_key: String = ""
	var slot: Dictionary = {}
	## 槽位 MultiMesh 的**强类型直接引用**：由 `_attach_slot()` 写入、`_detach_slot()` 清空。
	## `null` 就代表"当前没有附着在槽位上"，所以热路径不必再查 `slot["mm"]` / `slot.is_empty()`。
	var mm: MultiMesh = null
	var idx: int = -1
	var z: int = 0
	var t: Dictionary = {}
	var anim: StringName = &""
	var frames: Array = []         # [起始帧, 帧数, fps]（向后兼容；use_typed_frames 关时仍写）
	## T30：帧区间的强类型副本。`use_typed_frames = true` 时 push 只读这三个字段，
	## 避免每单位每 tick 对无类型 `Array` 做 3 次装箱/拆箱。
	var start: int = 0
	var count: int = 0
	var fps: float = 30.0
	var vkey: String = ""
	var state: String = ""
	var frame: float = -1.0        # -1 = 还没 push 过
	var tint: Color = Color.WHITE
	## 预览虚影的 alpha，走 MultiMesh instance color（shader 里乘进 COLOR）。
	## -1 = 本槽位还没写过，换槽 / 扩容后必须重写。
	var alpha: float = -1.0
	## 只有预览槽位开 instance color；普通单位不付这份开销。
	var use_colors: bool = false
	var groups: Array = []         # 部件容器节点（按数据 groups 顺序）
	var loop: bool = true
	## 已登记进 `_pose_units`（渲染帧姿态插值名单）。见 `push()` 的 `pose_blend`。
	var pose_registered: bool = false
	## 上一次真正写进实例的变换（位置 + 缩放）。
	## 静止单位（植物、啃食中的僵尸）每 tick 的变换是同一个值，再写一次只是白花一次
	## `Transform2D` 组装 + 一次引擎调用；`_attach_slot()` 换槽时必须失效（新实例没写过）。
	var last_pos: Vector2 = Vector2.INF
	var last_scale: float = -1.0

var _units: Dictionary = {}
## 预览实例名单（选卡展示 / 手持虚影 / "即将来袭"）。
##
## 预览**不 tick**（不注册、不 spawn），所以没有人的 `tick()` 会推进它们的动画时钟 ——
## 原来只 push 一帧静态 idle，看着就是一张定格图。这里由本层的 `_process`（渲染帧）
## 逐帧推进：每个预览只多一次 `preview_advance()`，数量是个位数（选卡最多 4 只僵尸
## + 2 株植物），1000 单位压测档里这个名单是空的。
var _preview_units: Array = []
## 本地坐标系（`ensure_local()` 建的图层）：实例变换写成 `to_local(宿主全局位置)`。
## 选卡面板的预览在 HUD 画布里，不在 `entity_root` 的世界坐标里 —— 直接喂世界坐标会画飞。
var local_coords: bool = false
## 需要**渲染帧**姿态插值的单位名单（M9 扩展）。
##
## 僵尸批（`ZombieVisualBatch`）自己在 `write_interpolated()` 里插值，本名单与它互斥：
## 进批的单位在 `push()` 里判 `batch_driver != null` 就不会登记。名单里主要是
## **不进批**的单位 —— 植物（`standalone=false`，由 AnimationPlayer 推时钟）与
## 巨人僵尸这类带方法轨 / 非循环状态的大单位。
##
## 为什么必须是另一条通道：这些单位的帧号在 `push()` 里按 `anim_time × fps` 算，
## 30 Hz 逻辑下每 33 ms 才前进一帧，高刷屏上同一帧被重复 2–5 次 —— 与 M9 修掉的是
## 同一个问题，只是它们不走僵尸批的 SoA 路径。
var _pose_units: Array = []
## 失效对象清扫节流（每 N 次 detach 扫一遍）
var _dead_check_counter: int = 0

var _ctx: BattleContext = null


## 取（必要时创建）本场战斗的 GPU 动画层。挂在 entity_root 下，z 与实体同坐标系。
static func ensure(ctx: BattleContext) -> GpuUnitAnim:
	# 排错开关：启动时带环境变量 `GPU_NO_POSE=1` 就全局关掉姿态插值（写整数帧），
	# 用来在不改代码的前提下判断"画面异常是不是插值引入的"。
	if OS.has_environment("GPU_NO_POSE"):
		pose_blend_enabled = false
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


## 建一个**预览专用**图层：挂在调用方给的节点下，坐标按该节点的局部空间算。
##
## 用在选卡面板这类"美术在 HUD 画布里、没有战斗世界坐标"的地方：图层的实例变换写成
## `to_local(宿主全局位置)`，所以预览跟着面板一起移动/缩放/下沉，而不需要把 HUD 坐标
## 反算成世界坐标（相机一 zoom 就会算错）。
##
## 与 `ensure()` 的区别只有两点：不要求 `ctx`，且不挂在 `entity_root` 下。
static func ensure_local(parent: Node, layer_name: String = LAYER_NAME) -> GpuUnitAnim:
	if parent == null or not is_instance_valid(parent):
		return null
	var existing: Node = parent.get_node_or_null(layer_name)
	if existing is GpuUnitAnim:
		return existing
	var layer := GpuUnitAnim.new()
	layer.name = layer_name
	layer.local_coords = true
	parent.add_child(layer)
	return layer


## 预览登记：由 `VisualComponent.bind_for_preview()` 在第一次 push 之后调。
func register_preview(visual: VisualComponent) -> void:
	if visual == null or not is_instance_valid(visual):
		return
	if _preview_units.has(visual):
		return
	_preview_units.append(visual)


## 预览注销（预览被回收 / 摘槽 / 重新显示前）。
func unregister_preview(visual: VisualComponent) -> void:
	if visual == null:
		return
	var k := _preview_units.find(visual)
	if k < 0:
		return
	var last := _preview_units.size() - 1
	_preview_units[k] = _preview_units[last]
	_preview_units.resize(last)


## ---- 诊断（GPU_DBG=1 时每 2 秒往 user://gpu_dbg.txt 写一次槽位快照）----
var _dbg_accum := 0.0
var _dbg_file: FileAccess = null


func _process(delta: float) -> void:
	# 预览推进：预览不 tick，动画全靠这里按**渲染帧**往前走（选卡待机要一直动）。
	if not _preview_units.is_empty():
		_preview_step(delta)
	if not OS.has_environment("GPU_DBG"):
		return
	_dbg_accum += delta
	if _dbg_accum < 2.0:
		return
	_dbg_accum = 0.0
	_dbg_dump()


## 逐个推进预览实例。遍历时可删元素（预览被回收时引用失效）。
func _preview_step(delta: float) -> void:
	var i := 0
	while i < _preview_units.size():
		var v: Variant = _preview_units[i]
		if v is VisualComponent and is_instance_valid(v):
			var vis := v as VisualComponent
			if vis.preview_advance(delta):
				i += 1
				continue
			# 已摘槽 / 组件停用：留着没意义，摘掉（重新显示时 bind 会重新登记）。
		var last := _preview_units.size() - 1
		_preview_units[i] = _preview_units[last]
		_preview_units.resize(last)


func _dbg_dump() -> void:
	if _dbg_file == null:
		_dbg_file = FileAccess.open("user://gpu_dbg.txt", FileAccess.WRITE)
	if _dbg_file == null:
		return
	_dbg_file.store_line("=== t=%.1f slots=%d units=%d ===" % [
		Time.get_ticks_msec() / 1000.0, _slots.size(), _units.size()])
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
			var u := _units.get(vis2) as UnitRef
			if u == null or u.frames.is_empty() or u.frame < 0.0:
				bad += 1
			else:
				# 排错用：把每个单位的动画名与"状态内局部帧"一起记下来。
				# 排查"部件消失/错位"时先看这里——帧号落在哪个状态的哪一帧，
				# 再回 `data.json` 对 `parts[i].frames[全局帧][6]`（visible）即可判定
				# 是"数据要求隐藏"还是"渲染写错帧"。
				_dbg_file.store_line("    [%d] %s/%s local=%d/%d pose=%.1f blend=%s" % [
					i, String(vis2.current_anim_name), u.state,
					int(floorf(u.frame)) - u.start, u.count,
					vis2._pose_cur_f, str(pose_blend_enabled)])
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
	if _units.has(visual):
		return true
	var t: Dictionary = _load(visual.gpu_data)
	if t.is_empty():
		return false
	var u := UnitRef.new()
	u.t = t
	u.groups = _group_nodes(visual, t)
	_units[visual] = u
	visual.gpu_ref = u
	_attach_slot(visual, u, visual.host.z_index, _variant_key(visual, u), _state_key(t, anim),
		visual.host.is_preview())
	return true


## 从槽位移除（单位被回收 / 切回旧 Sprite 路径）。
func detach(visual: VisualComponent) -> void:
	if visual == null or not is_instance_valid(visual):
		return
	var u := _units.get(visual) as UnitRef
	if u == null:
		return
	_detach_slot(visual, u)
	_unregister_pose(visual, u)
	if visual.gpu_ref == u:
		visual.gpu_ref = null
	_units.erase(visual)
	# 失效对象只会在这里遇到（正常删除走 _exit_tree 的先手 detach），顺手清一次。
	if _dead_check_counter <= 0:
		_dead_check_counter = 64
		_sweep_dead()
	else:
		_dead_check_counter -= 1


## 写入某单位当前帧。`anim_time` 是它在当前动画里的播放位置（秒）。
##
## `frame_hint`：调用方**已经算过**的绝对帧号（G61）。standalone 路径的 `_sa_tick`
## 本来就要按 `int(time × fps)` 算一次帧来做事件/地面采样，这里直接复用，避免同一 tick
## 用同一份时间再算一遍。传 -1 = 没算过，按 `anim_time` 现算（非 standalone / 预览）。
## `pose_blend`：`true` 时按 `anim_time × fps` 的**浮点**结果写帧位置（小数 = 到下一帧
## 的插值权重），由 shader 的 `floor`/`fract` 拆开做姿态插值（M9）。`false` 时保持原来的
## 整数帧语义（逐位不变，`_perf_m2_equiv` 守着）。
##
## 只有**不进僵尸批**的调用方传 `true`：`VisualComponent._tick_gpu()` 的主推送。
## 僵尸批走 `ZombieVisualBatch._advance()` 自己写 custom，不经本函数。
func push(visual: VisualComponent, anim: StringName, anim_time: float, tint: Color,
		refresh_variant: bool = false, frame_hint: int = -1, pose_blend: bool = false) -> void:
	# 总开关关掉时退回整数帧语义（见 `pose_blend_enabled` 的注释）。
	if pose_blend and not pose_blend_enabled:
		pose_blend = false
	PerfProbe.begin(&"gpu push 合计")
	var t_all := 0
	if StageProbe.enabled:
		t_all = Time.get_ticks_usec()
	if visual == null or not is_instance_valid(visual) or visual.host == null:
		PerfProbe.end()
		return
	# ---- 段 1：UnitRef 获取（T30：可选直接引用，绕过字典）----
	var t_seg := 0
	if StageProbe.enabled:
		t_seg = Time.get_ticks_usec()
	var u: UnitRef = null
	if use_direct_ref:
		u = visual.gpu_ref as UnitRef
	if u == null:
		u = _units.get(visual) as UnitRef
	if StageProbe.enabled:
		StageProbe.add(StageProbe.P_LOOKUP, Time.get_ticks_usec() - t_seg)
	if u == null:
		PerfProbe.end()
		return
	# ---- 段 2：入口守卫（z / 变体 key / 状态 / 换槽判定）----
	if StageProbe.enabled:
		t_seg = Time.get_ticks_usec()
	var z: int = visual.host.z_index
	# 变体 key（容器显隐组合）默认复用缓存：只有组件显式通知变了才重算，
	# 否则每帧给上千个单位拼字符串就是白白烧 CPU。
	var vkey: String = u.vkey
	if refresh_variant:
		vkey = _variant_key(visual, u)
	# 动画切换才重算区间 / 循环标记 / 绘制顺序状态；每帧只读缓存。
	var state := u.state
	if anim != u.anim:
		var states: Dictionary = u.t.get("states", {}) as Dictionary
		if not states.has(String(anim)):
			PerfProbe.end()
			return
		var rv: Array = states[String(anim)] as Array
		u.start = int(rv[0])
		u.count = int(rv[1])
		u.fps = float(u.t.get("fps", 30.0))
		if not use_typed_frames:
			u.frames = [u.start, u.count, u.fps]
		u.loop = bool((u.t.get("loops", {}) as Dictionary).get(String(anim), false))
		u.anim = anim
		state = _state_key(u.t, anim)
	# 组件自己的循环语义（独立模式的 `_sa_loop` / `play_action_loop()` 请求的循环，
	# 典型是"大招动画要比逻辑活得更久"）：数据里 `plantfood=False`，运行期却必须循环播。
	# 只看 `loops` 会让 push 把帧夹在末帧，画面就是"大招演一遍然后定格"。
	# 一次字段比较，只在需要时才升级（不回退：取消循环请求必然伴随换动画）。
	if not u.loop and visual.anim_loops_now(anim):
		u.loop = true
	# z / 变体 / 绘制顺序状态变了 → O(1) 换槽。
	if state != u.state or z != u.z or vkey != u.vkey:
		_detach_slot(visual, u)
		_attach_slot(visual, u, z, vkey, state, visual.host.is_preview())
	if StageProbe.enabled:
		StageProbe.add(StageProbe.P_GATE, Time.get_ticks_usec() - t_seg)
	# ---- 段 3：帧区间与帧号换算 ----
	if StageProbe.enabled:
		t_seg = Time.get_ticks_usec()
	var fps: float = 30.0
	var count: int = 0
	var fbase: int = 0
	if use_typed_frames:
		fps = u.fps
		count = u.count
		fbase = u.start
	else:
		var rng: Array = u.frames
		if rng.is_empty():
			if StageProbe.enabled:
				StageProbe.add(StageProbe.P_FRAME, Time.get_ticks_usec() - t_seg)
			PerfProbe.end()
			return
		fps = float(rng[2])
		count = int(rng[1])
		fbase = int(rng[0])
	if count <= 0:
		if StageProbe.enabled:
			StageProbe.add(StageProbe.P_FRAME, Time.get_ticks_usec() - t_seg)
		PerfProbe.end()
		return
	# 循环是「状态内」语义（动画资源本身不循环）：idle/walk/eat 取模，
	# 攻击/植物food/die 这类只播一次的状态要夹住，否则会反复重播。
	#
	# 帧位置有两条路：
	#   - `pose_blend = false`：整数帧（原来唯一的路，逐位不变）；
	#   - `pose_blend = true`：**浮点**帧位置，小数部分交给 shader 当 blend（M9）。
	var posf_f: float
	if pose_blend:
		posf_f = anim_time * fps
	elif frame_hint >= 0 and use_frame_hint:
		posf_f = float(frame_hint)
	else:
		posf_f = float(int(anim_time * fps))
	if count_writes:
		if frame_hint < 0 or not use_frame_hint:
			stat_frame_calcs += 1
		elif int(anim_time * fps) != frame_hint:
			stat_hint_mismatch += 1
	var cnt_f := float(count)
	var local_f: float
	if u.loop:
		local_f = fmod(posf_f, cnt_f)
		if local_f < 0.0:
			local_f += cnt_f
	else:
		# 非循环状态夹在末帧。**片段会正好铺满状态**：调用方（`VisualComponent._play_rate()`）
		# 已经让一次性动作按原速播放，而烘焙数据里 `lengths[s] == count / fps`、
		# 状态机的 `auto_after` 也是同一长度 —— 三者对齐后，接缝处不会再有
		# "末帧定格等超时"或"尾巴被切掉"（2026-12-04 修，见 `_play_rate` 的注释）。
		local_f = minf(posf_f, cnt_f - 1.0)
	# **浮点帧必须夹到"本状态最后一帧"**：shader 的下一帧是 `floor(ff) + 1`，而帧表是
	# 跨状态连续的一张纹理（`fbase` + 各状态 `count`），末帧若留小数会 mix 到**下一个
	# 状态的第 0 帧矩阵** —— 循环接缝处会闪一下别的姿势。宁可末帧少半步 blend。
	if pose_blend:
		local_f = minf(local_f, cnt_f - 1.0)
	if local_f < 0.0:
		local_f = 0.0
	var frame := float(fbase) + local_f
	if StageProbe.enabled:
		StageProbe.add(StageProbe.P_FRAME, Time.get_ticks_usec() - t_seg)
	# ---- 段 4：绑定取用 ----
	if StageProbe.enabled:
		t_seg = Time.get_ticks_usec()
	var mm: MultiMesh = u.mm
	if mm == null:
		PerfProbe.end()
		return
	var idx: int = u.idx
	var vs: float = visual.visual_scale
	var pos: Vector2 = visual.host.global_position
	# 本地图层（选卡面板）：世界/HUD 坐标 -> 图层局部坐标，实例才会跟着面板走。
	if local_coords:
		pos = to_local(pos)
	if StageProbe.enabled:
		StageProbe.add(StageProbe.P_BIND, Time.get_ticks_usec() - t_seg)
	# ---- 段 5：Transform 组装 + 写入 ----
	if StageProbe.enabled:
		t_seg = Time.get_ticks_usec()
	# 变换没变就不写：植物与啃食中的僵尸每 tick 的位置/缩放完全相同，
	# 而 `set_instance_transform_2d` 要付一次 Transform2D 组装 + 一次引擎调用。
	if vs != u.last_scale or pos != u.last_pos:
		var xf := Transform2D(Vector2(vs, 0.0), Vector2(0.0, vs), pos)
		if StageProbe.enabled:
			StageProbe.add(StageProbe.P_XF, Time.get_ticks_usec() - t_seg)
			t_seg = Time.get_ticks_usec()
		mm.set_instance_transform_2d(idx, xf)
		u.last_pos = pos
		u.last_scale = vs
		if StageProbe.enabled:
			StageProbe.add(StageProbe.P_SET_XF, Time.get_ticks_usec() - t_seg)
		if count_writes:
			stat_xf_writes += 1
	# ---- 段 5b：预览虚影 alpha（MultiMesh instance color）----
	# 普通槽位不开 use_colors，这里一次字段判断就跳过；预览槽位每帧最多一次比较，
	# alpha 不变就不写 GPU 缓冲。INSTANCE_CUSTOM 四路已被帧号 + tint 占满，
	# 半透明只能走这条独立的 per-instance 通道（shader 里乘进 COLOR）。
	if u.use_colors:
		var a := visual.preview_alpha
		if a != u.alpha:
			mm.set_instance_color(idx, Color(1, 1, 1, a))
			u.alpha = a
	# ---- 段 6：帧号/tint 比较，变了才写 custom ----
	if StageProbe.enabled:
		t_seg = Time.get_ticks_usec()
	var need := u.frame != frame or u.tint != tint
	if StageProbe.enabled:
		StageProbe.add(StageProbe.P_CUSTOM_DIFF, Time.get_ticks_usec() - t_seg)
	if need:
		if StageProbe.enabled:
			t_seg = Time.get_ticks_usec()
		mm.set_instance_custom_data(idx, Color(frame, tint.r, tint.g, tint.b))
		u.frame = frame
		u.tint = tint
		if StageProbe.enabled:
			StageProbe.add(StageProbe.P_SET_CUSTOM, Time.get_ticks_usec() - t_seg)
		if count_writes:
			stat_custom_writes += 1
	# 姿态插值登记：只有传了 `pose_blend` 的调用方需要渲染帧补间。
	# 已进僵尸批的单位不登记（它们在 `push()` 前提里就被批次接管，不走本函数）。
	#
	# **预览实例不登记**：它们由本层的 `_preview_step()` 每个渲染帧自己推时针
	# （`preview_advance()` 直接写浮点帧），再进这张名单会和 `pose_interpolate()`
	# 抢同一个实例（它按物理 tick 的双缓冲写，帧号是旧的）。
	if pose_blend and not u.pose_registered and not visual.host.is_preview():
		u.pose_registered = true
		_pose_units.append(visual)
	if StageProbe.enabled:
		StageProbe.add(StageProbe.P_TOTAL, Time.get_ticks_usec() - t_all)
	PerfProbe.end()


## 加入槽位（无则建槽）。索引 / 槽引用写到记录上，热路径不再拼字符串查表。
func _attach_slot(visual: VisualComponent, u: UnitRef, z: int, vkey: String, state: String = "",
		use_colors: bool = false) -> void:
	var suffix := "|" + state if state != "" else ""
	var slot_key := "%s|%d|%s%s" % [visual.gpu_data, z, vkey, suffix]
	var slot: Dictionary = _slots.get(slot_key, {})
	if slot.is_empty():
		slot = _make_slot(u.t, z, vkey, state, use_colors)
		slot["z"] = z
		slot["vkey"] = vkey
		_slots[slot_key] = slot
	var units: Array = slot["units"]
	# **先来在前**：新单位插到槽的最底部（实例下标 0 最先绘制 → 被后到的盖住）。
	# 同一 x 分带内 z 相同，谁在前只由实例顺序决定（见 `BattleContext.refresh_zombie_depth`）。
	units.push_front(visual)
	var mm: MultiMesh = slot["mm"]
	# 扩容必须**先于**搬移：容量满时下标 n-1 会越界（multiMesh 报 index out of bounds）。
	# 扩容路径会自己按数组顺序整槽重画，含新单位，所以不用再搬。
	var grew: bool = units.size() > mm.instance_count
	_ensure_capacity(slot)
	if not grew:
		for i in range(units.size() - 1, 0, -1):
			var mv := units[i] as VisualComponent
			if mv == null or not is_instance_valid(mv):
				continue
			var mu := _units.get(mv) as UnitRef
			if mu == null:
				continue
			mu.idx = i
			_rewrite_instance(slot, mu, mv, i)
	# 新实例的数据要等 push 才有；先压成零尺寸，避免"原点闪一个黑块"。
	mm.set_instance_transform_2d(0, Transform2D(Vector2.ZERO, Vector2.ZERO, Vector2.ZERO))
	u.slot_key = slot_key
	u.slot = slot
	u.mm = mm
	u.idx = 0
	# 新实例刚被压成零尺寸，必须让下一次 push 无条件写一次变换。
	u.last_pos = Vector2.INF
	u.last_scale = -1.0
	u.z = z
	u.vkey = vkey
	u.state = state
	u.use_colors = use_colors
	u.alpha = -1.0   # 新槽位的实例缓冲是空的，下一次 push / rewrite 必须写 alpha


## 离开槽位（尾交换）。**换槽后必须重写 custom**，所以把 frame 置 -1 让下一次 push 重写。
func _detach_slot(visual: VisualComponent, u: UnitRef) -> void:
	var slot: Dictionary = u.slot
	var idx: int = u.idx
	u.slot = {}
	u.mm = null
	u.idx = -1
	u.frame = -1.0
	if slot.is_empty() or idx < 0:
		return
	var units: Array = slot["units"]
	if idx >= units.size() or units[idx] != visual:
		return
	var last := units.size() - 1
	if idx != last:
		# 被尾交换到 idx 的单位要**当场把 transform + custom 全写回**。
		# 只写 transform、把 custom 留到"下一帧再写"是错的：同一帧渲染时 idx 处仍是
		# 旧单位的帧号/染色（常见是 0 帧 + 黑 tint），画面上就是僵尸突然消失只剩影子。
		var moved := units[last] as VisualComponent
		units[idx] = moved
		if moved != null and is_instance_valid(moved):
			var mu := _units.get(moved) as UnitRef
			if mu != null:
				mu.idx = idx
				_rewrite_instance(slot, mu, moved, idx)
	units.remove_at(last)
	_set_count(slot)


## 把某条记录当前的状态写进指定实例下标（尾交换 / 扩容后用）。
func _rewrite_instance(slot: Dictionary, u: UnitRef, visual: VisualComponent, idx: int) -> void:
	var mm: MultiMesh = slot["mm"]
	var vs: float = visual.visual_scale
	var pos: Vector2 = visual.host.global_position
	if local_coords:
		pos = to_local(pos)
	var xf := Transform2D(Vector2(vs, 0.0), Vector2(0.0, vs), pos)
	mm.set_instance_transform_2d(idx, xf)
	if u.use_colors:
		# 尾交换 / 扩容后实例缓冲里的颜色属于别的单位，必须当场写回。
		u.alpha = visual.preview_alpha
		mm.set_instance_color(idx, Color(1, 1, 1, u.alpha))
	if u.frame < 0.0:
		# 自身还没 push 过：不要压成零尺寸（那样会永久隐形，只剩影子）。
		# 用它自己的动画区间起点先画出第 0 帧，下一帧 push 会覆盖成正确帧。
		var rng: Array = u.frames
		var f0: float = float(u.start) if (use_typed_frames or rng.size() < 2) else float(rng[0])
		mm.set_instance_custom_data(idx, Color(f0, 1.0, 1.0, 1.0))
	else:
		var c: Color = u.tint
		mm.set_instance_custom_data(idx, Color(u.frame, c.r, c.g, c.b))


## 部件容器的可见性组合 -> 变体 key（"1010"）。防具三档、断臂掉头、皮肤就看这些节点。
func _variant_key(visual: VisualComponent, u: UnitRef) -> String:
	var nodes: Array = u.groups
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
		var tt: Dictionary = u.t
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
##
## **合并序列类型（`merged_seq` 非空）恒返回空**：这类数据的 mesh 已经包含所有状态的
## 绘制顺序，槽 key 不能带状态 —— 否则"巨人 vs 巨人"的前后关系又变回槽的创建顺序，
## 切状态时还会换槽跳动（正是 2026-12-05 要修的问题）。
func _state_key(t: Dictionary, anim: StringName) -> String:
	if not (t.get("merged_seq", []) as Array).is_empty():
		return ""
	var orders: Dictionary = t.get("state_orders", {}) as Dictionary
	return String(anim) if not orders.is_empty() else ""


## 该单位所有部件容器节点（bake 时按相对 Point/anim 的路径记录）。
func _group_nodes(visual: VisualComponent, t: Dictionary) -> Array:
	var names: Array = t.get("groups", []) as Array
	var nodes: Array = []
	for g in names:
		nodes.append(visual.host.get_node_or_null("Point/anim/" + String(g)))
	return nodes


func _sweep_dead() -> void:
	for k in _units.keys():
		if not is_instance_valid(k):
			_units.erase(k)
	# 姿态插值名单同样扫一遍：存活单位的登记由 `detach()` 摘除，这里只兜底失效引用。
	var i := 0
	while i < _pose_units.size():
		var v: Variant = _pose_units[i]
		if v is VisualComponent and is_instance_valid(v):
			i += 1
			continue
		_pose_units[i] = _pose_units[_pose_units.size() - 1]
		_pose_units.resize(_pose_units.size() - 1)


# ------------------------------------------------------------------
# 渲染帧姿态插值（M9 扩展：覆盖不进僵尸批的单位）
# ------------------------------------------------------------------

## 登记进 `_pose_units`（swap-remove 摘除，顺序无意义）。
func _unregister_pose(visual: VisualComponent, u: UnitRef) -> void:
	if u == null or not u.pose_registered:
		return
	u.pose_registered = false
	# 出名单即复位双缓冲：重登时会从"当前值"重新开始，不会拿旧值插值（见 `write_pose_interpolated`）。
	visual.reset_pose_interpolation()
	var k := _pose_units.find(visual)
	if k < 0:
		return
	var last := _pose_units.size() - 1
	_pose_units[k] = _pose_units[last]
	_pose_units.resize(last)


## 把单位从渲染帧姿态补间名单里摘掉（对外入口）。
##
## **死亡时必须调**（`VisualComponent.play_death()`）：死后宿主不再 tick，动画改由
## tween 的 `_sa_death_step()` 逐帧 `push()`；如果它还留在名单里，渲染帧的
## `pose_interpolate()` 会拿**死前最后一帧的局部帧号**去写同一个实例 ——
## 而那个帧号此时已经被解释成"新状态（die）的帧"，被夹到 `count-1`：
## 实测（2026-12-05 开窗口探针）die 55 帧的单位被写死在 `start+54`，
## 画面就是"一死直接躺平"，且和 tween 逐帧写互相抢同一个实例（表现为高频闪烁）。
func forget_pose(visual: VisualComponent) -> void:
	if visual == null or not is_instance_valid(visual):
		return
	var u := _units.get(visual) as UnitRef
	if u == null:
		return
	_unregister_pose(visual, u)


## 渲染帧调用（`BattleContext._process`）：把不在僵尸批里的单位的动画姿态
## 按物理插值相位在相邻两帧之间补间。
##
## 开销：名单里只有植物 + 大单位（实战几十个），每单位一次 `set_instance_custom_data`
## （71 ns 量级）；进僵尸批的单位在这里被一次字段读跳过，所以 1000 单位压测档
## 不会因为多这一趟循环掉帧。
func write_pose_interpolated(alpha: float) -> void:
	if _pose_units.is_empty():
		return
	var t: float = clampf(alpha, 0.0, 1.0)
	# **遍历时必须能删元素**：被僵尸批接管的单位在这里摘掉，否则 1000 单位压测档
	# 每渲染帧都要空跑 1000 次 `batch_driver` 判断（实测 205 µs/帧，占 60 fps 预算 1.2%）。
	# 摘掉时把 `pose_registered` 复位 —— 它下一次掉出批（换 z / 闪白 / 换动画）时
	# `push()` 会重新登记，形成自愈循环，不需要批次侧知道这个名单。
	var i := 0
	while i < _pose_units.size():
		var v: VisualComponent = _pose_units[i] as VisualComponent
		if v != null and is_instance_valid(v) and v.batch_driver == null:
			v.pose_interpolate(t)
			i += 1
			continue
		if v != null and is_instance_valid(v):
			var u := v.gpu_ref as GpuUnitAnim.UnitRef
			if u != null:
				u.pose_registered = false
			# **出名单必须复位双缓冲**（不复位就是"僵尸被打一下抽一下"的真因，2026-12-04）：
			# 名单是"进批即摘、掉批重登"的自愈名单，而受击闪白 / 换 z / 换变体 / 走进画面
			# 都会让单位在**同一场战斗里进出名单很多次**。摘除时若留着上一次的
			# `_pose_prev_f / _pose_cur_f / _pose_prev_pos / _pose_cur_pos`，重登后的第一帧
			# 会拿"上一次掉批时"的帧位置与位置去和当前值插值。
			# 实测（开窗口探针，2026-12-04）：偏差最大 **10.4 帧姿态**、**20.7 px 位置** ——
			# 画面上就是僵尸被击中时"抽一帧怪姿势 / 身体飘出去再弹回来"。
			v.reset_pose_interpolation()
		var last := _pose_units.size() - 1
		_pose_units[i] = _pose_units[last]
		_pose_units.resize(last)


## 动画时间（秒）-> 烘焙数据里的绝对帧号（不在数据里返回 -1）。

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
		var v: Variant = units[i]
		if v is VisualComponent and is_instance_valid(v) and (v as VisualComponent).host != null:
			var vis := v as VisualComponent
			var e := _units.get(vis) as UnitRef
			if e != null:
				_rewrite_instance(slot, e, vis, i)


func _make_slot(t: Dictionary, z: int, vkey: String, state: String = "", use_colors: bool = false) -> Dictionary:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_custom_data = true
	mm.use_colors = use_colors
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
## **同步版，只给工具 / 测试用**。启动画面走 `warm_up_begin()` + `warm_up_step()`
## 的分帧版本 —— 一次性解析 12 份在主线程实测 800ms（2026-12-04 debug），
## 会把这期间正在转的加载菊花整个冻住。
##
## **不要放在战斗里按需调用**：那样等于把卡顿挪回战斗中途，只是换了个位置。
static func warm_up(paths: Array = []) -> int:
	var list := _warm_paths(paths)
	var t0 := Time.get_ticks_usec()
	var n := 0
	for p in list:
		if not type_shared(String(p)).is_empty():
			n += 1
	if n > 0:
		print("[GpuAnim] 预热 %d 份烘焙数据，耗时 %d ms（进程级缓存，重开战斗不再解析）" % [
			n, int((Time.get_ticks_usec() - t0) / 1000)])
	return n


## 分帧预热的句柄。`Boot` 每帧调一次 `warm_up_step()`，直到它返回 true。
##
## 为什么要拆（Godot 官方 "Background loading" + `WorkerThreadPool` 的用法）：
##   - **纯 CPU 的活**（读 JSON、把逐帧部件表填进 `Image`，单份 ~40ms）放
##     `WorkerThreadPool`，完全不占主线程；
##   - **必须主线程的活**（`Texture2D` 取回、`ImageTexture` 上传、`ShaderMaterial`
##     创建，单份 ~1~3ms）留在 `warm_up_step()`，按时间预算提交。
## 这样加载菊花每一帧都还有余量跑 `AnimationPlayer` / `Tween`，不会被冻住。
static func warm_up_begin(paths: Array = []) -> Dictionary:
	var h := {
		"jobs": [] as Array,
		"done": 0,
		"total": 0,
		"shader": load(SHADER) as Shader,
		"t0": Time.get_ticks_usec(),
	}
	for p in _warm_paths(paths):
		var path := String(p)
		if _shared.has(path):
			h["done"] = int(h["done"]) + 1
			continue
		var atlas := path.get_base_dir().path_join("atlas.png")
		if not FileAccess.file_exists(path) or not FileAccess.file_exists(atlas):
			continue
		# 图集先排进引擎的后台加载队列：`Texture2D` 的取回必须在主线程，
		# 但读盘 / 解码可以现在就开始，免得提交时再同步 `load()` 卡一下。
		ResourceLoader.load_threaded_request(atlas, "Texture2D")
		# `WorkerThreadPool.wait_for_task_completion()` 在 4.7 返回的是 `Error`，
		# **不返回任务 Callable 的返回值**（实测 type=int, 0）。所以结果走一个
		# 主线程先建好、后台独占写的槽字典；`wait` 之后单读，不存在并发写。
		var slot: Dictionary = {}
		var task := WorkerThreadPool.add_task(
			_cpu_parse_into.bind(slot, path), false, "GpuAnim warm_up %s" % path.get_file())
		(h["jobs"] as Array).append(
			{"path": path, "atlas": atlas, "task": task, "slot": slot, "waits": 0})
		h["total"] = int(h["total"]) + 1
	return h


## 推进一帧。返回 true = 全部提交完毕。
## `budget_usec` 是**主线程**预算：超了就留到下一帧 —— 宁可总时长久一点，也别冻画面。
static func warm_up_step(h: Dictionary, budget_usec: int = 3000) -> bool:
	if h.is_empty():
		return true
	var jobs: Array = h["jobs"] as Array
	var shader: Shader = h["shader"] as Shader
	var deadline := Time.get_ticks_usec() + budget_usec
	var i := 0
	while i < jobs.size():
		var job: Dictionary = jobs[i]
		var task := int(job["task"])
		if task < 0 or not WorkerThreadPool.is_task_completed(task):
			i += 1
			continue
		# `wait_for_task_completion()` 的静态返回类型是 `Error`（GDScript 侧），
		# 实际传回来的是任务 Callable 的返回值，所以先接 Variant 再判类型。
		# 参数是 `Error`（0 = OK），任务返回值不从这里出；结果在 `job["slot"]` 里。
		var err := int(WorkerThreadPool.wait_for_task_completion(task))
		var built: Dictionary = job["slot"] as Dictionary
		job["task"] = -1
		if err != OK and not built.has("img"):
			push_warning("GpuUnitAnim: 后台任务异常 %s（%s）"
				% [String(job["path"]), error_string(err)])
			jobs.remove_at(i)
			continue
		if not built.has("img"):
			var why := String(built.get("error", "未知错误"))
			push_warning("GpuUnitAnim: 烘焙数据解析失败 %s（%s）" % [String(job["path"]), why])
			jobs.remove_at(i)
			continue
		var atlas_path := String(job["atlas"])
		var st := ResourceLoader.load_threaded_get_status(atlas_path)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			# 正常情况下后台读几百 KB 图集只要一两帧；卡太久就退回同步 load，
			# 宁可这一次慢一帧，也不能让整段预热永远等在这里。
			job["waits"] = int(job["waits"]) + 1
			if int(job["waits"]) < _ATLAS_WAIT_FRAMES:
				i += 1
				continue
			st = ResourceLoader.THREAD_LOAD_INVALID_RESOURCE
		var atlas: Texture2D = null
		if st == ResourceLoader.THREAD_LOAD_LOADED:
			atlas = ResourceLoader.load_threaded_get(atlas_path) as Texture2D
		else:
			atlas = load(atlas_path) as Texture2D
		if atlas == null:
			push_warning("GpuUnitAnim: 缺少图集 %s" % String(job["path"]))
			jobs.remove_at(i)
			continue
		var path := String(job["path"])
		_shared[path] = _assemble(built, atlas, shader)
		# 只记后台解析耗时：这才是"这份数据有多贵"的实际口径。
		_shared_cost[path] = int(built.get("elapsed_usec", 0))
		h["done"] = int(h["done"]) + 1
		jobs.remove_at(i)
		if Time.get_ticks_usec() >= deadline:
			break
	if jobs.is_empty():
		print("[GpuAnim] 分帧预热 %d 份烘焙数据，总耗时 %d ms（进程级缓存，重开战斗不再解析）" % [
			int(h["done"]), int((Time.get_ticks_usec() - int(h["t0"])) / 1000)])
		return true
	return false


## 后台图集最多等几帧（60Hz 下约 1 秒），超了就退回同步 load。
const _ATLAS_WAIT_FRAMES := 60


static func _warm_paths(paths: Array) -> Array:
	var list: Array = []
	if paths.is_empty():
		var m := manifest()
		for k in m.keys():
			list.append(String(m[k]))
	else:
		for p in paths:
			list.append(String(p))
	return list


## `WorkerThreadPool` 的入口：把结果写进主线程事先建好的槽字典。
## 单写者（后台）→ 单读者（主线程 `wait` 之后），不需要锁。
static func _cpu_parse_into(out: Dictionary, data_path: String) -> void:
	var built := _cpu_parse(data_path)
	for k in built.keys():
		out[k] = built[k]


## **纯 CPU**：读文件 + 解析 JSON + 逐帧填 `Image`。不碰 `SceneTree`、不碰 GPU，
## 所以可以安全地跑在 `WorkerThreadPool` 上。
##
## `Image` 是只含像素的 `Resource`，跨线程传递由调用方保证所有权：
## 后台线程建好后就再也不碰，主线程 `create_from_image()` 之后也不再回写。
## 返回 `{"error": "..."}` 而不是空字典，好让主线程报出具体原因。
static func _cpu_parse(data_path: String) -> Dictionary:
	if not FileAccess.file_exists(data_path):
		return {"error": "文件不存在"}
	var t0 := Time.get_ticks_usec()
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(data_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"error": "不是 JSON 对象"}
	var doc: Dictionary = parsed as Dictionary
	var parts: Array = doc.get("parts", []) as Array
	if parts.is_empty():
		return {"error": "parts 为空"}
	var frames := int(doc.get("frames", 0))
	var stride := int(doc.get("stride", 3))
	return {
		"doc": doc,
		"parts": parts,
		"frames": frames,
		"stride": stride,
		"atlas_path": data_path.get_base_dir().path_join("atlas.png"),
		"img": _anim_image(parts, frames, stride),
		# 合并"每状态绘制顺序"（纯 CPU，放在后台线程：主线程做要十几毫秒）。
		"merged_seq": _merge_state_orders(doc, parts),
		"elapsed_usec": int(Time.get_ticks_usec() - t0),
	}


## 主线程组装：`Image` -> `ImageTexture`（上传 GPU）+ 材质 + 变体表。
## 输入全部来自 `_cpu_parse()`，这里只做必须发生在主线程的部分。
static func _assemble(built: Dictionary, atlas: Texture2D, shader: Shader) -> Dictionary:
	var doc: Dictionary = built["doc"] as Dictionary
	var parts: Array = built["parts"] as Array
	var stride := int(built["stride"])
	var anim_tex := ImageTexture.create_from_image(built["img"] as Image)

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
	mat.shader = shader
	mat.set_shader_parameter("anim_tex", anim_tex)
	mat.set_shader_parameter("tex_size", Vector2(atlas.get_width(), atlas.get_height()))
	mat.set_shader_parameter("stride", stride)
	return {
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
		"ground_packed": _pack_ground(doc.get("ground", {}) as Dictionary),
		"state_orders": doc.get("state_orders", {}) as Dictionary,
		"merged_seq": built.get("merged_seq", []) as Array,
		"default_vkey": String(doc.get("default_vkey", "")),
	}


## 把"每状态一条绘制顺序"合并成一条带**适用帧区间**的顶点序列。
##
## 要同时满足两条互相冲突的要求：
##   1. **巨人之间**的前后 = 到达顺序（与普通僵尸同一语义）→ 所有状态必须共用一个槽 /
##      一个 mesh（mesh 的顶点顺序就是绘制顺序，按状态分槽就做不到）。
##   2. **每个状态内部**的部件前后关系不同（电线杆 / 袖子 / 骑手会翻转）→ 不能只用一条
##      固定顺序（实测合并成单条会让 eat / smash 里约 4% 的重叠面积画错，含"电线杆盖住大臂"）。
##
## 做法：允许同一部件在序列里出现多次，每次带一个"只在某段帧区间生效"的副本 —— 用
## 贪心合并（每次优先发出"在最多状态里排在下一个"的部件）把 8 条顺序合并成一条，
## 并行状态按帧表里的连续区间切段。shader 用 `INSTANCE_CUSTOM.x`（绝对帧号）把当前
## 帧不适用的副本压成零面积，所以**每个状态都按自己的顺序绘制**，且共用一次 draw call。
##
## 没有 `state_orders` 的类型返回空数组（走原来"一条固定顺序"的路径）。
## 只对"整段动画都不可见"的部件做裁剪 —— 每状态的可见性差异已经由帧区间表达。
##
## **跑在 `_cpu_parse` 的 WorkerThreadPool 线程里**（纯数据，不碰场景树 / GPU）：
## 合并 8 条 108 部件的顺序在主线程上要十几毫秒，会卡住启动画面。
static func _merge_state_orders(doc: Dictionary, parts: Array) -> Array:
	var orders: Dictionary = doc.get("state_orders", {}) as Dictionary
	if orders.is_empty():
		return []
	var spans: Dictionary = doc.get("states", {}) as Dictionary
	var names: Array = []
	for k in orders.keys():
		names.append(String(k))
	names.sort()
	# 每个状态里"至少出现过一次"的部件：不可见的部件不参与顺序约束。
	var red: Dictionary = {}
	for nm in names:
		var rv: Array = spans.get(nm, []) as Array
		if rv.size() < 2:
			red[nm] = []
			continue
		var a := int(rv[0])
		var c := int(rv[1])
		var seen := {}
		for pi in parts.size():
			var frs: Array = (parts[pi] as Dictionary).get("frames", []) as Array
			var last: int = mini(a + c, frs.size()) - 1
			for f in range(a, last + 1):
				if float((frs[f] as Array)[6]) >= 0.5:
					seen[pi] = true
					break
		var rl: Array = []
		for pi in (orders[nm] as Array):
			var p := int(pi)
			if seen.has(p):
				rl.append(p)
		red[nm] = rl
	# 每个状态的游标 + "有多少状态正等着这个部件"的计数（增量维护，避免每步全表扫）。
	var ptr: Dictionary = {}
	var cnt := PackedInt32Array()
	cnt.resize(parts.size())
	for nm in names:
		ptr[nm] = 0
		var rl: Array = red[nm] as Array
		if not rl.is_empty():
			cnt[int(rl[0])] += 1
	var out: Array = []
	while true:
		var best := -1
		var best_n := 0
		for pi in cnt.size():
			if cnt[pi] > best_n:
				best_n = cnt[pi]
				best = pi
		if best < 0:
			break
		var hits: Array = []
		for nm in names:
			var rl: Array = red[nm] as Array
			var i := int(ptr[nm])
			if i < rl.size() and int(rl[i]) == best:
				hits.append(nm)
				ptr[nm] = i + 1
				if i + 1 < rl.size():
					cnt[int(rl[i + 1])] += 1
		cnt[best] = 0
		# 命中状态按**帧起点**排序后切成连续区间（并行状态合成一段）。
		hits.sort_custom(func(x: Variant, y: Variant) -> bool:
			return int((spans[String(x)] as Array)[0]) < int((spans[String(y)] as Array)[0]))
		var runs: Array = []
		for nm in hits:
			var rv: Array = spans.get(String(nm), []) as Array
			var a := int(rv[0])
			var b := a + int(rv[1])
			if not runs.is_empty() and int((runs[runs.size() - 1] as Vector2i).y) == a:
				var r: Vector2i = runs[runs.size() - 1]
				runs[runs.size() - 1] = Vector2i(r.x, b)
			else:
				runs.append(Vector2i(a, b))
		for r in runs:
			out.append([best, (r as Vector2i).x, (r as Vector2i).y])
	return out


## 取（必要时解析）某个类型的数据。**热路径**：命中缓存时只是一次字典查找。
##
## 这里是**同步**路径（战斗里第一次遇到某类型时才会走到，正常启动已被投递加载覆盖）。
static func type_shared(data_path: String) -> Dictionary:
	if data_path.is_empty():
		return {}
	var hit: Variant = _shared.get(data_path)
	if hit != null:
		return hit as Dictionary
	var t_start := Time.get_ticks_usec()
	var built := _cpu_parse(data_path)
	if not built.has("img"):
		if built.has("error"):
			push_warning("GpuUnitAnim: 数据解析失败 %s（%s）"
				% [data_path, String(built["error"])])
		return {}
	var atlas: Texture2D = load(String(built["atlas_path"])) as Texture2D
	if atlas == null:
		push_warning("GpuUnitAnim: 缺少图集 %s" % data_path)
		return {}
	var out := _assemble(built, atlas, load(SHADER) as Shader)
	_shared[data_path] = out
	_shared_cost[data_path] = int(Time.get_ticks_usec() - t_start)
	return out


## `ground` 样本（每动画一份 `[[x, y], ...]`）预编译成 `PackedVector2Array`。
##
## 为什么：独立 GPU 模式下 `_sa_tick` **每单位每 tick** 都要按帧号取一条样本写进
## `GpuRootMotion.position`。原来那一句是"外层 Array 取元素 → `as Array` → 两次
## `float()` → 构造 Vector2"，在 1000 单位下就是每 tick 几千次 Variant 拆包。
## 预编译后只剩一次 packed 数组下标 + 一次赋值。
##
## 归**类型级共享**：同类型单位共用同一份只读数组，不按单位复制。
## 数值等价：两边最终都落到 `Vector2`（float32）——旧路径的
## `Vector2(float(x), float(y))` 与新路径预编译时的同一表达式逐位一致。
static func _pack_ground(src: Dictionary) -> Dictionary:
	var out := {}
	for k in src.keys():
		var arr: Array = src[k] as Array
		var n := arr.size()
		var pts := PackedVector2Array()
		pts.resize(n)
		for i in n:
			var p: Array = arr[i] as Array
			pts[i] = Vector2(float(p[0]), float(p[1]))
		out[String(k)] = pts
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
				# **隐藏帧必须把 visible 位写成 0**（`t0.w = 0`），不能只写零尺寸矩阵。
				# 理由（2026-11-29 姿态插值踩到的真 bug）：shader 现在会在相邻两帧之间
				# `mix` 部件矩阵。原来隐藏帧写成 `(0,0,0,1)`（w=1 + 零尺寸），看起来也能
				# 隐藏（顶点被压到原点），但一旦参与插值，mix 就把**真实矩阵和零点矩阵**
				# 混成"缩小并滑向单位原点"的中间态 —— 表现是手臂/脚/眼睛/绳子在显隐边界
				# 那一两帧里快速飞走或消失。写成 w=0 后 shader 能识别"这一帧不可见"，
				# 在两帧可见性不同时**硬切**到当前帧，不再混。
				img.set_pixel(i * stride + 0, f, Color(0, 0, 0, 0))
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
	var merged: Array = t.get("merged_seq", []) as Array
	# 合并序列与状态无关：一个 (类型, 变体) 只有一个 mesh → 一个槽 / 一个 draw call。
	var cache_key := vkey if not merged.is_empty() else vkey + "|" + state
	if meshes.has(cache_key):
		return meshes[cache_key] as Mesh
	var parts: Array = t["parts"] as Array
	var part_groups: Array = t["part_groups"] as Array
	if vkey.is_empty():
		vkey = "0".repeat((t["groups"] as Array).size())
	# 同一个部件在不同动画里 z_index 会翻转；烘焙给出每状态的绘制顺序。
	# 顶点写入顺序 = 该状态的绘制顺序，CUSTOM0 仍指向全局部件索引（动画纹理不变）。
	#
	# `merged_seq` 非空时（`state_orders` 类型）：顺序是**所有状态合并出来的一条**，
	# 同一部件可能出现多次、每次带一个"适用帧区间"（CUSTOM2 = 起止绝对帧号，0/0 = 全帧）。
	# shader 用 `INSTANCE_CUSTOM.x`（绝对帧号）把不适用的副本压成零面积 —— 这样
	# 巨人之间仍共享一个槽（实例顺序 = 到达顺序），而每个状态依然按自己的部件顺序画。
	var order: Array = []
	var orders: Dictionary = t.get("state_orders", {}) as Dictionary
	if not merged.is_empty():
		order = merged
	elif orders.has(state):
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
		var pi := -1
		var f0 := 0
		var f1 := 0
		if merged.is_empty():
			pi = int(i)
		else:
			var it: Array = i as Array
			pi = int(it[0])
			f0 = int(it[1])
			f1 = int(it[2])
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
			# shader 只取 incoming COLOR.a（预览 alpha 靠 instance color 传）。
			# 显式写白顶点色，保证未提供 COLOR 数组时这份 alpha 也不会取到 0。
			st.set_color(Color.WHITE)
			st.set_custom(0, Color(float(pi), 0, 0, 1))
			# CUSTOM1 = (基准像素宽, 高, 适用起始帧, 适用结束帧)。canvas_item 只有
			# CUSTOM0/1 两个自定义通道，帧区间只能塞进 .zw；(0,0) = 全帧有效。
			st.set_custom(1, Color(d.x, d.y, float(f0), float(f1)))
			st.set_uv(uvs[c])
			st.add_vertex(Vector3((corners[c] as Vector2).x + off.x, (corners[c] as Vector2).y + off.y, 0))
		for idx in [0, 1, 2, 0, 2, 3]:
			st.add_index(vbase + idx)
		vbase += 4
	var mesh := st.commit()
	meshes[cache_key] = mesh
	return mesh
