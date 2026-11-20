class_name WaveMeterFlag
extends Node2D

## 进度条上的一面旗（**编辑器里摆好的节点**：旗杆 + 旗面都是它的子节点，
## 位置、贴图、偏移、升起幅度全在场景里调，运行时不再拼装）。
##
## 运行时由 `WaveMeter` 决定：这一局用不用这面旗、什么时候升起来。
##   progress      这面旗在进度条上的位置（0 = 右端起点，1 = 左端终点）
##                 —— **运行时由 WaveMeter 按大波数重算并覆盖**，编辑器里只是预览值
##   down_y        没被碰到时停在哪（默认 66 = 沉在条下方）
##   raised_y      被僵尸头碰到后上浮到哪（默认 0 = 立在条上沿）
##   rise_time     上浮动画时长

## 没被碰到时的 y（沉在条下）。
@export var down_y: float = 66.0
## 被碰到后上浮到的 y（立在条上）。
@export var raised_y: float = 0.0

## 该旗在进度条上的位置（0..1）。默认 1 = 最左端（最后一波）。
@export_range(0.0, 1.0, 0.01) var progress: float = 1.0
## 升起动画时长（秒）。
@export var rise_time: float = 0.7

var _raised: bool = false


## 复位：未升起，回到 down_y（沉在条下）。每局开始 / 重开时由 WaveMeter 调。
func reset_flag() -> void:
	_raised = false
	position.y = down_y


## 把旗子纳入本局（先隐藏，等僵尸头走到 progress 再升）。
func arm_flag() -> void:
	reset_flag()


## 升起来：从 down_y 上浮到 raised_y（带回弹）。
func raise_flag() -> void:
	if _raised:
		return
	_raised = true
	position.y = down_y
	var tw := create_tween()
	tw.tween_property(self, "position:y", raised_y, rise_time) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func is_raised() -> bool:
	return _raised
