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
	_elapsed += delta
	if _loading:
		_poll_inflight()
		_pump_queue()
		_maybe_finish()


# ------------------------------------------------------------------
# 加载驱动
# ------------------------------------------------------------------

func _start() -> void:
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
	_status.text = "正在编译动画数据"
	await get_tree().process_frame
	GpuUnitAnim.warm_up()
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
		_inflight[path] = {"label": job["label"], "order": job["order"], "progress": 0.0}
		if _current_label != String(job["label"]):
			_current_label = String(job["label"])
			_status.text = "正在装载 %s" % _current_label


func _poll_inflight() -> void:
	if _inflight.is_empty():
		return
	for path: String in _inflight.keys():
		var progress: Array = []
		var st: int = ResourceLoader.load_threaded_get_status(path, progress)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			var entry: Dictionary = _inflight[path]
			entry["progress"] = float(progress[0]) if not progress.is_empty() else 0.0
			continue
		if st == ResourceLoader.THREAD_LOAD_LOADED:
			ResourceLoader.load_threaded_get(path)
		else:
			push_warning("Boot: 资源预载失败：%s" % path)
		_inflight.erase(path)
		_completed += 1


func _maybe_finish() -> void:
	if _closing or _completed < _total or not _inflight.is_empty():
		return
	if _elapsed < MIN_SHOW:
		return
	_loading = false
	_closing = true
	print("[Boot] 预热 %d 个资源，耗时 %d ms，峰值并发 %d"
		% [_total, int(_elapsed * 1000.0), MAX_INFLIGHT])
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
	_append_block(jobs, seen, 0, "植物", _paths_of_plants())
	_append_block(jobs, seen, 1, "僵尸", _paths_of_zombies())
	_append_block(jobs, seen, 2, "投射物", _paths_of_projectiles())
	_append_block(jobs, seen, 3, "舞台", _paths_of_stages())
	_append_block(jobs, seen, 4, "音乐", _paths_of_audio(AudioDefinition.Kind.MUSIC))
	_append_block(jobs, seen, 5, "音效", _paths_of_audio(AudioDefinition.Kind.SFX))
	return jobs


func _append_block(jobs: Array[Dictionary], seen: Dictionary[String, bool],
		order: int, label: String, paths: Array[String]) -> void:
	for path in paths:
		if path.is_empty() or seen.has(path):
			continue
		seen[path] = true
		jobs.append({"path": path, "label": label, "order": order})


func _paths_of_plants() -> Array[String]:
	var out: Array[String] = []
	for def in GameData.get_all_plants():
		out.append(def.prefab_path)
	return out


func _paths_of_zombies() -> Array[String]:
	var out: Array[String] = []
	for def in GameData.get_all_zombies():
		out.append(def.prefab_path)
	return out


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
