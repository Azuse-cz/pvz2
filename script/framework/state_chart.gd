class_name StateChart
extends Node

## 状态机 —— **场景里的节点树**，不是代码里 new 出来的对象。
##
## 预制体里长这样（和参考项目的 StateChart/CompoundState 一个形态）：
##
##   StateChart                <- 本脚本，initial_state = "idle"
##   ├── Idle                  <- StateNode  state_name = idle
##   ├── Attack                <- StateNode  state_name = attack, auto_to = idle, auto_after = 0.35
##   └── Die                   <- StateNode  state_name = die
##
## "有哪些状态"在编辑器里一眼可见，加减状态是拖节点，不用改代码；
## 状态名拼错会在启动时被 push_error 报出来。
##
## 与参考项目的差异：它给每个状态连 3 条信号（state_entered / state_exited /
## state_physics_processing，82 条连线散在 53 个 .tscn 里）。这里压缩成宿主上的
## **三个固定方法**，状态名当参数传进去：
##
##   func state_enter(state: StringName) -> void
##   func state_update(state: StringName, delta: float) -> void
##   func state_exit(state: StringName) -> void
##
## 于是"一个角色的全部状态逻辑"就是一屏 match，能从头读到尾；
## 场景里也不用维护信号连线（改状态名不会悄悄断掉回调）。

## 初始状态名。留空则取第一个 StateNode。
@export var initial_state: StringName = &""

## 当前状态名。
var current: StringName = &""
var previous: StringName = &""
var time_in_state: float = 0.0
var enter_count: int = 0

## 当前状态的 `StateNode` 直接引用（`change()` 时刷新）。
##
## 为什么要有它：`update()` 每 tick 每单位都要问一次"当前状态有没有 auto_to / auto_after"，
## 而 `_states[current]` 是一次 `Dictionary[StringName]` 查找（1000 单位实测 ≈0.9ms/tick）。
## 状态名只在 `change()` 里变，所以这里缓存引用是安全的；`null` 只可能出现在
## `change()` 之前（那时 `current` 还是空，`update()` 会早退）。
var _node: StateNode = null

var _host: Node = null
## 强类型宿主缓存：每帧都会走状态回调，避免 `has_method` + `call(name)` 的双重动态查表。
var _host_entity: EntityBase = null
var _states: Dictionary[StringName, StateNode] = {}
var _inited: bool = false


func _init() -> void:
	# 和实体/组件一样：不接受引擎自动 tick，由宿主统一驱动。
	set_process(false)
	set_physics_process(false)


func _ready() -> void:
	_ensure_initialized()


## 惰性初始化。不能只依赖 _ready：工厂可能在父节点 ready 之前就调用 start()
## （例如在 SceneTree 脚本里建测试场景）。_ensure 保证两种时机都正确。
func _ensure_initialized() -> void:
	if _inited:
		return
	_inited = true
	_host = get_parent()
	if _host is EntityBase:
		_host_entity = _host as EntityBase
	for child in get_children():
		if child is StateNode:
			var s := child as StateNode
			if s.state_name == &"":
				push_error("状态节点 %s 没有填 state_name" % s.name)
				continue
			_states[s.state_name] = s
	if initial_state == &"" and not _states.is_empty():
		initial_state = _states.keys()[0]


## 由宿主在 spawn 时调用。
func start() -> bool:
	_ensure_initialized()
	return change(initial_state, true)


func change(to: StringName, force: bool = false) -> bool:
	_ensure_initialized()
	if not _states.has(to):
		push_error("状态机里没有状态 %s（检查 StateChart 的子节点）" % to)
		return false
	if to == current and not force:
		return false

	if current != &"":
		if _host_entity != null:
			_host_entity.state_exit(current)
		else:
			_call(&"state_exit", current)
	previous = current
	current = to
	_node = _states[to]
	time_in_state = 0.0
	enter_count += 1
	if _host_entity != null:
		_host_entity.state_enter(current)
	else:
		_call(&"state_enter", current)
	# 状态声明了动画（StateNode.anim）就通知宿主播放 —— 数据驱动，子类不用手写。
	var node: StateNode = _node
	if node != null and node.anim != &"":
		if _host_entity != null:
			_host_entity.on_state_anim(node.anim)
		elif _host != null and _host.has_method(&"on_state_anim"):
			_host.call(&"on_state_anim", node.anim)
	return true


## 由宿主在 tick 中调用。
##
## **状态计时器跟着"演出速率"走**（`time_in_state += delta × state_time_scale()`）：
## `StateNode.auto_after` 填的是**原动画的时长**（豌豆 attack = 1.05s、向日葵
## produce = 2.0s 对应 1.97s 的 special），动画被减速拉长之后，如果超时还按真实
## 逻辑时间算，就会"动作播到一半被强行切回 idle" —— 表现就是豌豆减速后刚一开炮
## 画面猛跳一下（动画被中途掐断、再从头播 idle）。
##
## 注意只缩放 `time_in_state`；传给宿主的 `state_update(delta)` 仍是原逻辑时间
## （否则僵尸啃咬 DPS 之类会在组件里再被缩一次）。
##
## **M6：只有"会到时自动转移"的状态才推进状态时钟。**
## `time_in_state` 的唯一消费者是下面的 `auto_after` 比较；walk / eat 这类靠事件
## 转移的状态没有 `auto_to`，推进它没有任何作用 —— 而 `state_time_scale()` 每次都要
## 问一次 `motion_rate()`（→ `buffs.move_multiplier()`），1000 单位实测 0.9 ms/tick。
## `time_in_state` 全仓库只在 `StateChart` 内部读写（`change()` 清零、本函数推进、
## 下面的比较读取），没有外部消费者，所以条件化不改变任何可观察行为。
func update(delta: float) -> void:
	if current == &"":
		return
	var s: StateNode = _node
	if s == null:
		s = _states[current]
		_node = s
	var timed: bool = s != null and s.auto_to != &""
	if timed:
		time_in_state += delta * state_time_scale()
	# T42 组件/状态机级剖析：三段各自计时（开发期开关，默认关闭）。
	# 关闭时只多一次 `static bool` 读；打开后计时器开销按空组件下限扣除。
	var prof: bool = PerfProbe.comp_profiling
	if prof:
		PerfProbe.begin(&"chart 时间倍率")
	# （计时起点在推进之后，与改动前一致：`chart 时间倍率` 覆盖的就是那一句。）
	if prof:
		PerfProbe.end()
		PerfProbe.begin(&"chart 宿主回调")
	if _host_entity != null:
		_host_entity.state_update(current, delta)
	else:
		_call(&"state_update", current, delta)
	if prof:
		PerfProbe.end()
		PerfProbe.begin(&"chart 转移检查")
	var auto_to: StringName = &""
	if timed and s.auto_after > 0.0 and time_in_state >= s.auto_after:
		auto_to = s.auto_to
	if prof:
		PerfProbe.end()
	# 状态切换本身（state_exit/state_enter/播动画）不并在"转移检查"里，
	# 它低频且会改变后续组件的观察结果，单独看更清楚。
	if auto_to != &"":
		change(auto_to)


## 状态时钟的倍率：问宿主要（`EntityBase.motion_rate()`）。
## 减速 → 状态停留时间同比变长，和动画长度保持一致；冻结 → 状态定格不再超时。
func state_time_scale() -> float:
	if _host_entity != null:
		return maxf(0.0, _host_entity.motion_rate())
	if _host == null or not is_instance_valid(_host):
		return 1.0
	if not _host.has_method(&"motion_rate"):
		return 1.0
	return maxf(0.0, float(_host.call(&"motion_rate")))


func is_in(state: StringName) -> bool:
	return current == state


func has_state(state: StringName) -> bool:
	return _states.has(state)


func state_node(state: StringName) -> StateNode:
	return _states.get(state)


func _call(method: StringName, a: StringName, b: float = NAN) -> void:
	if _host == null or not is_instance_valid(_host):
		return
	if not _host.has_method(method):
		push_error("宿主 %s 缺少状态回调 %s()" % [_host.name, method])
		return
	if is_nan(b):
		_host.call(method, a)
	else:
		_host.call(method, a, b)
