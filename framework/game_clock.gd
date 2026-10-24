class_name GameClock
extends RefCounted

## 逻辑时钟：暂停 / 倍速的唯一开关。
##
## 参考项目用 Engine.time_scale 控制 2 倍速，用 get_tree().create_timer() 做延时。
## 问题：
##   1. Engine.time_scale 同时缩放物理、动画、UI 动画、粒子，改 UI 也要跟着变慢；
##   2. create_timer 的协程在 time_scale 变化时手感不可控，且无法统一暂停；
##   3. 暂停要靠 get_tree().paused + process_mode 到处标注，容易漏。
##
## 这里把“战斗逻辑时间”独立出来：只有显式读 clock 的系统会受影响。
## 表现层（动画/UI）仍然按真实时间走，将来接 AnimatedSprite 也可以自由选择。

## 累计逻辑时间（秒）。
var time: float = 0.0
## 倍速。
var speed: float = 1.0
## 暂停开关。
var paused: bool = false
## 逻辑帧计数。
var frame: int = 0


## 每帧把真实 delta 换算成逻辑 delta。
## 返回 0 表示本帧冻结（暂停中），调用方应直接 return。
func tick(real_delta: float) -> float:
	if paused:
		return 0.0
	var dt := real_delta * speed
	time += dt
	frame += 1
	return dt


func resume() -> void:
	paused = false


func pause() -> void:
	paused = true


func toggle_pause() -> bool:
	paused = not paused
	return paused


func set_speed(v: float) -> void:
	speed = maxf(0.0, v)


func reset() -> void:
	time = 0.0
	frame = 0
	paused = false
	speed = 1.0
