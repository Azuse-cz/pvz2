extends Node
## GPU 动画演示钩子（开发期用，默认关闭）。
##
## 目的：在不改状态机、不改事件触发代码的前提下，让正式向日葵也能演示
## special / plantfood / water 这些平时不会自动播放的动画。
##
## 做法：只调用 VisualComponent 已有的 `play_action_loop()`，
## 不监听、不拦截、不修改 StateChart 的任何逻辑。
## 关掉 `enabled` 就完全等同原链路（连 _process 都不跑）。

## 打开后按 interval 秒轮播 actions；关闭则本节点完全不工作。
@export var enabled: bool = false

## 每个动作停留时长（秒）。
@export var interval: float = 4.0

## 轮播的动作名，顺序循环。空 = 不播。
@export var actions: Array[StringName] = [&"special", &"plantfood", &"water"]

## 播完最后一个是否回到 idle。
@export var return_to_idle: bool = true

var _t: float = 0.0
var _i: int = 0
var _visual: Node = null


func _ready() -> void:
	_visual = get_parent().get_node_or_null("Visual")
	set_process(enabled)
	if enabled and _visual == null:
		push_warning("GpuAnimDemoHook: 父节点下没有 Visual，钩子不生效")


func _process(delta: float) -> void:
	if _visual == null:
		return
	_t += delta
	if _t < interval:
		return
	_t = 0.0
	if actions.is_empty():
		return
	# 轮完一轮后回 idle（可选），再从头开始
	if _i >= actions.size():
		_i = 0
		if return_to_idle:
			_visual.play_action_loop(&"idle")
			return
	var action: StringName = actions[_i]
	_i += 1
	if _visual.has_method("play_action_loop"):
		_visual.play_action_loop(action)
