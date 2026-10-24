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

var _host: Node = null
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
		_call(&"state_exit", current)
	previous = current
	current = to
	time_in_state = 0.0
	enter_count += 1
	_call(&"state_enter", current)
	return true


## 由宿主在 tick 中调用。
func update(delta: float) -> void:
	if current == &"":
		return
	time_in_state += delta
	_call(&"state_update", current, delta)

	var s: StateNode = _states[current]
	if s.auto_to != &"" and s.auto_after > 0.0 and time_in_state >= s.auto_after:
		change(s.auto_to)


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
