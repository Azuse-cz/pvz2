extends Control

## 启动初始化（init）：纯黑 + 中央一枚菊花，**从虚到实进、从实到虚出**。
##
## 视觉照 PvZ2 原版的启动画面：黑底中间一个小菊花（不是 logo、不带进度条）。
## 菊花本体复用切场景过场的那份（`scenes/ui/scene_loading.tscn`，转换器产物 +
## AnimationPlayer 自动播 `animation`），只调它的 `fade_in()` / `fade_out()`：
## 淡入淡出而不是弹性弹出 —— 弹性留给真正切场景的时候。
##
## 加载仍然真做：数据包只存 `prefab_path`，这里用**固定并发队列**把角色预制体
## 在线程里预热完（块内并发、块间串行，进度只写状态文字）。
## 清单从 GameData 的 Definition 派生，不另写路径表。

const MAIN_MENU_SCENE := "res://scenes/main_menu.tscn"
const FLOWER_SCENE := "res://scenes/ui/scene_loading.tscn"

## 同时在飞的请求数。
const MAX_INFLIGHT := 8
## 最短展示时长：资源很少时别让黑屏"闪一下"就过去。
const MIN_SHOW := 0.8
## 淡入结束后至少停留一点，避免"刚看清就退场"。
const HOLD_AFTER_FADE := 0.25
## init 里的菊花比切场景过场时更小：照 PvZ2 原版启动画面，只占屏高 ~13%。
const INIT_FLOWER_SCALE := 0.75

## 每帧留给"把已完成资源收进主线程"的时间预算（微秒）。
##
## `load_threaded_get()` 不是免费的：纹理上传、子资源定型都在调用它的那一帧发生。
## 原来每帧把 8 个在飞请求里所有已完成的都 `get` 一遍，一次收 8 份就是一次尖峰，
## 菊花跟着顿一下。按预算收，超了就留到下一帧 —— 总时长久一点没关系，画面别停。
const POLL_BUDGET_USEC := 3000

## 单帧超过这个值就算"肉眼能看出来的卡"（60Hz 一帧 16.7ms）。
const SPIKE_MS := 50.0

## 待加载队列：{ "path": String, "label": String(区块名) }
var _queue: Array[Dictionary] = []
## 在飞的请求：path -> { "label": String, "order": int, "progress": float }
var _inflight: Dictionary[String, Dictionary] = {}
var _completed: int = 0
var _total: int = 0
var _elapsed: float = 0.0
var _current_label: String = ""
var _loading: bool = false
var _closing: bool = false

## 帧间隔尖峰统计：验收看的是"最长单帧"，不是总耗时。
##
## **注意**：帧间隔会被环境噪音污染（后台窗口 vsync / 桌面合成 / 系统调度）。
## 2026-12-04 实测：同一台机器上"只跑菊花动画、什么都不加载"，180 帧里也有
## 27 帧超过 50ms、最长 79ms —— 所以帧间隔只能当参考，不能拿来判定"是不是加载卡的"。
## 真正能归因的是 `_max_work_ms`：**我们自己的加载代码每帧占了多少主线程**。
var _last_usec: int = 0
var _max_gap_ms: float = 0.0
var _max_gap_phase: String = ""
var _spike_frames: int = 0
## 当前阶段，只给尖峰归因用（哪个阶段贡献了最长帧）。
var _phase: String = "启动"
## 加载代码单帧最大占用（毫秒）：`_poll_inflight` + `_pump_queue` + `warm_up_step`。
var _max_work_ms: float = 0.0
var _max_work_phase: String = ""
var _max_work_total_ms: float = 0.0

var _flower: CanvasLayer = null

@onready var _status: Label = %Status


func _ready() -> void:
	var t: TuningDefinition = GameData.get_tuning()
	AudioManager.play_music(t.menu_music if t != null else &"")
	var packed := load(FLOWER_SCENE) as PackedScene
	if packed != null:
		_flower = packed.instantiate() as CanvasLayer
		add_child(_flower)
	# 先把画面画出来，再开始干活。
	await get_tree().process_frame
	await get_tree().process_frame
	_start()


func _process(delta: float) -> void:
	_record_frame_gap()
	_elapsed += delta
	if _loading:
		var w0 := Time.get_ticks_usec()
		_poll_inflight()
		_pump_queue()
		_note_work(Time.get_ticks_usec() - w0)
		_maybe_finish()


## 记一次"我们自己的加载代码"占主线程的时间。
func _note_work(usec: int) -> void:
	var ms := float(usec) / 1000.0
	_max_work_total_ms += ms
	if ms > _max_work_ms:
		_max_work_ms = ms
		_max_work_phase = _phase


## 记录主线程被占住的时间。用 `Time.get_ticks_usec()` 的差而不是 `delta`：
## `delta` 是引擎算的帧时长，被卡住的那一帧它不一定如实反映到下一帧。
func _record_frame_gap() -> void:
	var now := Time.get_ticks_usec()
	if _last_usec > 0:
		var gap_ms := float(now - _last_usec) / 1000.0
		if gap_ms > _max_gap_ms:
			_max_gap_ms = gap_ms
			_max_gap_phase = _phase
		if gap_ms > SPIKE_MS:
			_spike_frames += 1
	_last_usec = now


# ------------------------------------------------------------------
# 加载驱动
# ------------------------------------------------------------------

func _start() -> void:
	# 从这一刻开始统计卡顿：前面的引擎启动帧不算加载的账。
	_last_usec = Time.get_ticks_usec()
	_max_gap_ms = 0.0
	_max_gap_phase = ""
	_spike_frames = 0
	_max_work_ms = 0.0
	_max_work_phase = ""
	_max_work_total_ms = 0.0
	_phase = "淡入"
	# 虚 → 实
	if _flower != null:
		await _flower.call("fade_in", INIT_FLOWER_SCALE)
	await get_tree().create_timer(HOLD_AFTER_FADE).timeout
	if not GameData.is_loaded():
		push_error("Boot: GameData 没有就绪，无法预热资源")
		await _finish()
		return
	# GPU 逐帧动画的烘焙数据（data.json + atlas）在这里一次性解析完。
	# 它走的是**进程级缓存**（GpuUnitAnim._shared），所以只花这一次：
	# 之后重开战斗 / 切关卡都是字典命中（实测 0.5µs/次）。
	# 不预热的话，第一个巨人僵尸出场时会主线程卡 130ms 左右（逐帧数据解析 + 建图）。
	#
	# **必须分帧**：一次性 `warm_up()` 在 2026-12-04 实测吃掉主线程 800ms，
	# 那段时间 `AnimationPlayer` / `Tween` 一起停，菊花就是完全冻住的。
	# 这里改成「后台解析 + 每帧 3ms 提交」，解析本身完全不占主线程。
	_status.text = "正在编译动画数据"
	await get_tree().process_frame
	_phase = "动画数据"
	var warm: Dictionary = GpuUnitAnim.warm_up_begin()
	while true:
		var w0 := Time.get_ticks_usec()
		var warm_done := GpuUnitAnim.warm_up_step(warm)
		_note_work(Time.get_ticks_usec() - w0)
		if warm_done:
			break
		await get_tree().process_frame
	_phase = "资源装载"
	_queue = _collect_jobs()
	_total = _queue.size()
	_loading = true
	_pump_queue()
	_maybe_finish()


func _pump_queue() -> void:
	while _inflight.size() < MAX_INFLIGHT and not _queue.is_empty():
		var job: Dictionary = _queue.pop_front()
		var path: String = job["path"]
		var err: int = ResourceLoader.load_threaded_request(path, "", true)
		if err != OK and err != ERR_ALREADY_IN_USE:
			push_warning("Boot: 无法开始加载 %s（%s）" % [path, error_string(err)])
			_completed += 1
			continue
		_inflight[path] = {"label": job["label"], "order": job["order"],
			"progress": 0.0, "def": job.get("def")}
		if _current_label != String(job["label"]):
			_current_label = String(job["label"])
			_status.text = "正在装载 %s" % _current_label


func _poll_inflight() -> void:
	if _inflight.is_empty():
		return
	var deadline := Time.get_ticks_usec() + POLL_BUDGET_USEC
	for path: String in _inflight.keys():
		var progress: Array = []
		var st: int = ResourceLoader.load_threaded_get_status(path, progress)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			var entry: Dictionary = _inflight[path]
			entry["progress"] = float(progress[0]) if not progress.is_empty() else 0.0
			continue
		if st == ResourceLoader.THREAD_LOAD_LOADED:
			# 预算花完就留到下一帧再收：一次收多份会把纹理上传挤在同一帧。
			if Time.get_ticks_usec() >= deadline:
				break
			_bind_prefab(path, ResourceLoader.load_threaded_get(path))
		else:
			push_warning("Boot: 资源预载失败：%s" % path)
		_inflight.erase(path)
		_completed += 1


## 把刚读进来的资源绑到 Definition 上。
##
## `load_threaded_get()` 的返回值如果没人持有，引擎下一帧就从资源缓存里释放，
## 于是"预热过"的 prefab 第一次用时还要重新同步 `load()`（实测首次进关多付 230 ms）。
## 植物 / 僵尸的 Definition 常驻 GameData，让它拿住引用，缓存才留得住。
func _bind_prefab(path: String, res: Resource) -> void:
	var entry: Dictionary = _inflight.get(path, {})
	var d: Variant = entry.get("def")
	if d is CharacterDefinition and res is PackedScene:
		(d as CharacterDefinition).bind_prefab(res as PackedScene)


func _maybe_finish() -> void:
	if _closing or _completed < _total or not _inflight.is_empty():
		return
	if _elapsed < MIN_SHOW:
		return
	_loading = false
	_closing = true
	print("[Boot] 预热 %d 个资源，耗时 %d ms；加载代码单帧最大 %.1f ms（%s），累计 %.1f ms"
		% [_total, int(_elapsed * 1000.0), _max_work_ms, _max_work_phase, _max_work_total_ms])
	print("[Boot] 帧间隔参考（含环境抖动）：最长 %.1f ms（%s），超 %.0fms 的帧 %d"
		% [_max_gap_ms, _max_gap_phase, SPIKE_MS, _spike_frames])
	_finish()


## 实 → 虚，然后进主菜单（主菜单自己从透明淡入，黑场是连续的）。
func _finish() -> void:
	if _flower != null:
		_status.text = "进入游戏"
		await _flower.call("fade_out")
	print("[Boot] 进入主菜单")
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)


# ------------------------------------------------------------------
# 清单（顺序照参考工程：主体内容在前，音频收尾）
# ------------------------------------------------------------------

func _collect_jobs() -> Array[Dictionary]:
	var jobs: Array[Dictionary] = []
	var seen: Dictionary[String, bool] = {}
	_append_char_defs(jobs, seen, 0, "植物", GameData.get_all_plants())
	_append_char_defs(jobs, seen, 1, "僵尸", GameData.get_all_zombies())
	_append_block(jobs, seen, 2, "投射物", _paths_of_projectiles())
	_append_block(jobs, seen, 3, "舞台", _paths_of_stages())
	_append_block(jobs, seen, 4, "音乐", _paths_of_audio(AudioDefinition.Kind.MUSIC))
	_append_block(jobs, seen, 5, "音效", _paths_of_audio(AudioDefinition.Kind.SFX))
	return jobs


## 角色（植物 / 僵尸）：job 里带上 Definition，读完顺手 `bind_prefab`，
## 让首次进关时 `def.prefab` 直接命中（否则那里是 230+ ms 的同步 load）。
func _append_char_defs(jobs: Array[Dictionary], seen: Dictionary[String, bool],
		order: int, label: String, defs: Array) -> void:
	for d in defs:
		var def := d as CharacterDefinition
		if def == null:
			continue
		var path := def.prefab_path
		if path.is_empty() or seen.has(path):
			continue
		seen[path] = true
		jobs.append({"path": path, "label": label, "order": order, "def": def})


func _append_block(jobs: Array[Dictionary], seen: Dictionary[String, bool],
		order: int, label: String, paths: Array[String]) -> void:
	for path in paths:
		if path.is_empty() or seen.has(path):
			continue
		seen[path] = true
		jobs.append({"path": path, "label": label, "order": order})


func _paths_of_projectiles() -> Array[String]:
	var out: Array[String] = []
	for def in GameData.get_all_projectiles():
		if def.scene != null:
			out.append(def.scene.resource_path)
	return out


func _paths_of_stages() -> Array[String]:
	var out: Array[String] = []
	for def in GameData.get_all_stages():
		if def.background != null:
			out.append(def.background.resource_path)
		if def.tiles != null:
			out.append(def.tiles.resource_path)
		if def.mower_scene != null:
			out.append(def.mower_scene.resource_path)
	return out


func _paths_of_audio(kind: AudioDefinition.Kind) -> Array[String]:
	var out: Array[String] = []
	for def in GameData.get_all_audios():
		if def.kind != kind:
			continue
		if def.stream != null:
			out.append(def.stream.resource_path)
		for v in def.variants:
			if v != null:
				out.append(v.resource_path)
	return out
