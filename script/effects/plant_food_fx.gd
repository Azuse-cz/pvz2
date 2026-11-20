class_name PlantFoodFx
extends Node2D

## 植物大招特效（plant_food_fx）的播放控制。
##
## 预制体放在植物场景里，默认隐藏；PlantBase 在开大招时 show_fx()。
## 序列：plantfood_on → plantfood（循环）→ plantfood_off。
## 何时切换由 **PlantBase** 决定：
##   - 有 plantfood_on / plantfood_off 的植物：对齐植物自己的 on / off；
##   - 只有 plantfood 的植物：用调参表里的固定 on / off 时长。
##
## 动画用 ±4096 的 z_index 表示"绕到植物后面 / 前面"。
## 这里每帧统一压到植物局部 z 的最底层（-1），保证特效永远在植物所有纹理之下；
## 植物自己的部件从 0/1 开始，-1 仍在本格 z 带内，不会掉到上一格。
## 只改实例，不改转换器资源里的动画轨道 / 节点名 / 层级。

## 特效统一 z：比植物所有纹理都低一层。
const FX_Z := -1

var _ap: AnimationPlayer = null
var _sprites: Array[Sprite2D] = []
var _loop_anim: StringName = &""
var _hide_tw: Tween = null


func _ready() -> void:
	# 比 AnimationPlayer 晚执行：先让动画写 z，再归一化。
	process_priority = 100
	_ap = get_node_or_null("AnimationPlayer") as AnimationPlayer
	if _ap == null:
		push_error("PlantFoodFx: 找不到 AnimationPlayer")
		return
	if not _ap.animation_finished.is_connected(_on_anim_finished):
		_ap.animation_finished.connect(_on_anim_finished)
	for n in find_children("*", "Sprite2D", true, false):
		var s := n as Sprite2D
		if s != null:
			_sprites.append(s)


## 显示特效，并按植物的视觉倍率缩放（跟随 VisualComponent.visual_scale）。
func show_fx(plant_scale: float) -> void:
	_kill_hide_tw()
	scale = Vector2.ONE * maxf(plant_scale, 0.01)
	visible = true


func play_on() -> void:
	if _ap == null:
		return
	_loop_anim = &""
	_kill_hide_tw()
	visible = true
	_ap.play(&"plantfood_on")


## 主循环段：plantfood 播完自动重播，直到 play_off / hide_fx。
func play_food() -> void:
	if _ap == null:
		return
	_kill_hide_tw()
	visible = true
	_loop_anim = &"plantfood"
	_ap.play(&"plantfood")


## 播 off，并在 duration 秒后隐藏。duration 由 PlantBase 给：
##   - 有 plantfood_off 的植物：植物 off 动画长度（对齐）；
##   - 只有 plantfood 的植物：调参表的固定时间。
func play_off(duration: float) -> void:
	if _ap == null:
		return
	_loop_anim = &""
	_kill_hide_tw()
	visible = true
	_ap.play(&"plantfood_off")
	_hide_tw = create_tween()
	_hide_tw.tween_interval(maxf(duration, 0.01))
	_hide_tw.tween_callback(hide_fx)


## 立即结束（植物死亡 / 被铲 / 强制收尾）。
func hide_fx() -> void:
	_kill_hide_tw()
	_loop_anim = &""
	if _ap != null:
		_ap.stop()
	visible = false


func _on_anim_finished(name: StringName) -> void:
	if _loop_anim != &"" and name == _loop_anim and _ap != null:
		_ap.play(name)


func _kill_hide_tw() -> void:
	if _hide_tw != null and _hide_tw.is_valid():
		_hide_tw.kill()
	_hide_tw = null


func _process(_delta: float) -> void:
	if not visible:
		return
	for s in _sprites:
		if not is_instance_valid(s):
			continue
		s.z_index = FX_Z
