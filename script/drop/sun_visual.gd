class_name SunVisual
extends Node2D

## 阳光的**表现层**：只负责"看起来多大、亮不亮、淡出"。
##
## 挂在美术根（anim）上，不碰状态、不碰位置逻辑。
## 价值 → 尺寸：小阳光小一点，大阳光大一点（PvZ 的直觉）。
##
## 缩放时同步补偿 position，让**视觉中心保持不动**：
## 美术子部件相对 anim 的偏移是 (100,100)，anim 的基准位置是 (-100,-100)，
## 所以 anim.position = 基准 × k 时，内容中心仍在实体原点。

## 最小 / 最大视觉缩放（对应最小 / 最大价值）。
@export var min_scale: float = 0.62
@export var max_scale: float = 1.0
## 悬停时额外放大比例。
@export var hover_scale: float = 1.06
## 价值参照：达到这个值就是 max_scale（大阳光 50）。
@export var reference_value: float = 50.0
## 淡出时最低透明度（低于它就完全看不见了，交给逻辑回收）。
@export var min_alpha: float = 0.0

var _value_scale: float = 1.0
var _hover: bool = false
var _base_position: Vector2 = Vector2.ZERO


func _ready() -> void:
	_base_position = position


## 按价值设定尺寸。由 SunDrop 在 spawn 时调用一次。
func apply_value(value: int) -> void:
	var k: float = clampf(float(value) / maxf(reference_value, 1.0), 0.0, 1.0)
	_value_scale = lerpf(min_scale, max_scale, k)
	_apply()


## 鼠标悬停：轻微放大，给"可点"的反馈。
func set_hover(on: bool) -> void:
	if _hover == on:
		return
	_hover = on
	_apply()


## 淡出（过期用）。
func set_alpha(a: float) -> void:
	modulate.a = clampf(a, min_alpha, 1.0)


func _apply() -> void:
	var k: float = _value_scale
	if _hover:
		k *= hover_scale
	scale = Vector2(k, k)
	position = _base_position * k
