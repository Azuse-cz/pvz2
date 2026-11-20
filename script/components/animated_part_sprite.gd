@tool
extends Sprite2D

## 薄型显隐适配器：把"动画想不想画"和"游戏允不允许画"拆成两个状态，
## 由本脚本唯一地合成真实的 Sprite2D.visible。
##
##   visible = animation_visible AND part_enabled
##
## 归属：
##   - animation_visible：只由 AnimationPlayer 轨道写（转换器把原 `visible` 轨道迁到这里）
##   - part_enabled     ：只由游戏逻辑（Parts 控制器等）写
##   - visible          ：只由本脚本写，其他任何地方都不该直接写它
##
## 父级逻辑 Gate（皮肤/防具/砖块）仍用普通 CanvasItem.visible，不参与这里的计算。

@export var animation_visible: bool = true:
	set(value):
		if animation_visible == value:
			return
		animation_visible = value
		_apply()

@export var part_enabled: bool = true:
	set(value):
		if part_enabled == value:
			return
		part_enabled = value
		_apply()


func _ready() -> void:
	# 场景反序列化（含编辑器打开）后同步一次，避免默认值残留导致错误显示。
	_apply()


func _apply() -> void:
	var target := animation_visible and part_enabled
	if visible != target:
		visible = target
