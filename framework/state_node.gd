class_name StateNode
extends Node

## 状态机里的一个状态。挂在 StateChart 下面，是场景里的真实节点。
##
## 参考项目用 godot_state_charts 的 AtomicState + Transition 节点；
## 这里保留"状态是节点"这一点（可在编辑器里看到、可拖动、可加字段），
## 但把转移条件写成导出参数，而不是再加一层 Transition 节点 ——
## 绝大多数转移就是"停留 N 秒后去某状态"，一个 auto_after 就够了。

## 状态名。宿主的 state_enter / state_update / state_exit 用它分发。
@export var state_name: StringName = &""

@export_group("自动转移")
## 停留 auto_after 秒后自动切到 auto_to（留空表示不自动切）。
@export var auto_to: StringName = &""
@export var auto_after: float = 0.0

@export_group("动画")
## 进入该状态是否循环重播对应动画。行走/啃食 true，死亡 false（停在末帧）。
@export var loop: bool = true

@export_group("表现")
## 进入该状态时播放的动作名，交给 VisualComponent / 动画组件。
@export var anim: StringName = &""


func _to_string() -> String:
	return "State(%s)" % state_name
