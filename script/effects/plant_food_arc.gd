class_name PlantFoodArc
extends Node2D

## 叶绿素闪电特效（plant_food_universal）的播放规则。
##
## 转换器产物只有两段 0.7s 弧光：`animation` / `animation2`。
## 原场景的 autoplay 指向库里并不存在的 idle，这里接管：
## 每段播完随机接下一段，一直轮换到节点被移除。
##
## 只决定「放哪一段」，不改节点名 / 层级 / 动画名 / 轨道（转换器产物受保护）。
## 表现层按真实时间走：GameClock 只管战斗逻辑，动画 / UI 不随倍速缩放。

const CLIPS: Array[StringName] = [&"animation", &"animation2"]

## 允许连续抽到同一段（纯随机）；默认关 = 每次必换，观感是「轮换」。
@export var allow_repeat: bool = false

var _ap: AnimationPlayer = null
var _last: StringName = &""
## 调试 / 回归测试用：实际播过的顺序。
var _played: Array[StringName] = []


func _ready() -> void:
	_ap = get_node_or_null("AnimationPlayer") as AnimationPlayer
	if _ap == null:
		push_error("PlantFoodArc: 找不到 AnimationPlayer")
		return
	for c in CLIPS:
		if not _ap.has_animation(c):
			push_error("PlantFoodArc: 动画库缺少 %s" % c)
			return
	if not _ap.animation_finished.is_connected(_on_finished):
		_ap.animation_finished.connect(_on_finished)
	_play_next()


func _play_next() -> void:
	if _ap == null:
		return
	var candidates: Array[StringName] = []
	for c in CLIPS:
		if allow_repeat or c != _last:
			candidates.append(c)
	var pick: StringName = candidates[randi() % candidates.size()]
	_last = pick
	_played.append(pick)
	_ap.play(pick)


func _on_finished(_anim: StringName) -> void:
	_play_next()


func played_history() -> Array[StringName]:
	return _played.duplicate()
