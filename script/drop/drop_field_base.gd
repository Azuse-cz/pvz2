class_name DropFieldBase
extends Node

## 掉落物**规则系统**的公共基类：阳光（SunField）与叶绿素（PlantFoodField）都继承它。
##
## 两者同属掉落物，真正共用且必须一致的是**收集链**：
##   点选 → 飞向自己的 HUD 图标（缓出）→ 到达才加值 → 回收
## 这段只在基类写一份；子类填三个钩子：
##   _collect_target()  飞向哪个 HUD 图标（世界坐标）
##   _grant(e)          到达后加什么值 / 闪哪个 HUD
##   _tick_own(e, dt)   各自的入场 / 待机 / 过期规则
## 可选：_can_collect(e) 过滤"淡出中不可收"之类的情况。
##
## 入场方式（阳光下落 / 弹出，叶绿素随机游走）、是否过期淡出都是各自的规则，
## 不硬塞进基类 —— AGENTS §0.6「不为模式而模式、不做万能 Base」。
## 节点统一继承 DropNodeBase，所以这里可以直接调用，不做反射。

## 一条掉落物的公共运行记录。phase 的具体语义由子类自己定义。
class Entry:
	var node: DropNodeBase = null
	var motion: SunMotion = null
	var collecting: bool = false
	var phase: int = 0
	var timer: float = 0.0
	## 快消失闪烁的相位（进入警示窗口后按频率累加）。
	var blink_phase: float = 0.0

var ctx: BattleContext = null
## 收集飞行时长（秒，逻辑时间）。
var fly_duration: float = 0.45
## 点选半径（世界像素）；节点自己的 collect_radius() 可以把判定放宽。
var collect_radius: float = 90.0
## 快消失警示：剩余时间进入 warn_time 后闪烁，越接近 0 闪得越快。
var warn_time: float = 3.0
var blink_hz_min: float = 3.0
var blink_hz_max: float = 8.0
var _entries: Array[Entry] = []

## 闪烁时的最低透明度（最高为 1）。
const BLINK_ALPHA_MIN := 0.3


func setup(p_ctx: BattleContext) -> void:
	ctx = p_ctx


# ------------------------------------------------------------------
# 子类钩子
# ------------------------------------------------------------------

func _collect_target() -> Vector2:
	return ctx.sun_target_world if ctx != null else Vector2.ZERO


func _grant(_e: Entry) -> void:
	pass


func _tick_own(_e: Entry, _delta: float) -> void:
	pass


## 该条目现在能不能被点选 / 收集。子类可用阶段过滤（如淡出中不可收）。
func _can_collect(_e: Entry) -> bool:
	return true


## 快消失闪烁：剩余时间越少，频率从 blink_hz_min 线性升到 blink_hz_max。
## 警示窗口外恒返回 1（并复位相位）；窗口内做硬闪，方便一眼看出要消失了。
func blink_alpha(e: Entry, remain: float, delta: float) -> float:
	if warn_time <= 0.0 or remain >= warn_time:
		e.blink_phase = 0.0
		return 1.0
	var k := clampf(1.0 - remain / warn_time, 0.0, 1.0)
	var hz: float = lerpf(blink_hz_min, blink_hz_max, k)
	e.blink_phase += delta * hz * TAU
	return 1.0 if sin(e.blink_phase) >= 0.0 else BLINK_ALPHA_MIN


# ------------------------------------------------------------------
# 收集链：阳光 / 叶绿素共用，唯一实现
# ------------------------------------------------------------------

## 发起收集：进入飞行、关掉点选。到达后才由基类调 _grant()。
func begin_collect(e: Entry) -> void:
	if e == null or e.collecting or not is_instance_valid(e.node):
		return
	e.collecting = true
	# 可能正在做"快消失"闪烁：起飞前恢复不透明，避免一路半透明飞走。
	e.node.set_alpha(1.0)
	if e.motion == null:
		e.motion = SunMotion.new()
	e.motion.begin_fly(e.node.global_position, _collect_target(), fly_duration)
	e.node.set_interactive(false)


func tick(delta: float) -> void:
	for e in _entries.duplicate():
		if not is_instance_valid(e.node):
			_entries.erase(e)
			continue
		if e.collecting:
			_tick_collect(e, delta)
		else:
			_tick_own(e, delta)


func _tick_collect(e: Entry, delta: float) -> void:
	if e.motion == null:
		_grant(e)
		_remove(e)
		return
	# HUD 图标位置每帧都可能变（相机 / 布局），目标跟着走。
	e.motion.set_target(_collect_target())
	if e.motion.step(delta):
		_grant(e)
		_remove(e)
		return
	e.node.place_at(e.motion.position)


# ------------------------------------------------------------------
# 公共点选 / 查询 / 清理
# ------------------------------------------------------------------

## 返回点击半径内最近、且还没进入收集飞行的掉落物节点。
## radius > 0 时覆盖系统默认半径（阳光原来的 sun_at 会传自己的值）。
func drop_at(pos: Vector2, radius: float = 0.0) -> DropNodeBase:
	var base_r: float = radius if radius > 0.0 else collect_radius
	var best: DropNodeBase = null
	var best_d: float = base_r
	for i in range(_entries.size() - 1, -1, -1):
		var e: Entry = _entries[i]
		if not is_instance_valid(e.node) or e.collecting or not _can_collect(e):
			continue
		var r: float = maxf(base_r, e.node.collect_radius())
		var d: float = e.node.global_position.distance_to(pos)
		if d <= r and d <= best_d:
			best = e.node
			best_d = d
	return best


## 请求收集某个节点（等价于点它一下）。返回是否成功发起。
func request_collect(node: DropNodeBase) -> bool:
	if not is_instance_valid(node):
		return false
	for e in _entries:
		if e.node == node and not e.collecting and _can_collect(e):
			begin_collect(e)
			return true
	return false


func entries() -> Array[Entry]:
	return _entries


func count() -> int:
	return _entries.size()


func clear() -> void:
	for e in _entries:
		if is_instance_valid(e.node):
			e.node.queue_free()
	_entries.clear()


func _remove(e: Entry) -> void:
	_entries.erase(e)
	if is_instance_valid(e.node):
		e.node.queue_free()
