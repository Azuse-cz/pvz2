class_name PlantFoodCarrierAura
extends Node2D

## 僵尸携带叶绿素的绿色电弧：组合 plant_food_universal + PlantFoodArc。
##
## 为什么需要这一层：电弧动画用**负 z_index** 表示"绕到身体后面"（-4095 等）。
## 直接挂到角色子树会把可见部件的 z 范围拉到角色预算之外（重叠僵尸会交错，
## 部分弧光也会掉到背景后）。这里每帧把动画写出来的 z 归一化到本角色的局部预算：
##   负 z  → 0  （身体后面；角色部件从 2 开始）
##   非负 z → 42 （身体前面；角色部件最大 41，BattleGrid.Z_PART_SPAN = 48）
##
## 只改**实例**，不改转换器资源里的动画轨道 / 节点名 / 层级。

const EFFECT_SCENE := "res://scenes/effects/plant_food_universal.tscn"
const FRONT_Z := 42
const BACK_Z := 0

var _sprites: Array[Sprite2D] = []


func _ready() -> void:
	# 比 AnimationPlayer 晚执行：先让动画写 z，再归一化。
	process_priority = 100
	var scene := load(EFFECT_SCENE) as PackedScene
	if scene == null:
		push_warning("PlantFoodCarrierAura: 无法加载电弧场景 %s" % EFFECT_SCENE)
		return
	var fx := scene.instantiate() as Node2D
	if fx == null:
		return
	add_child(fx)
	for n in fx.find_children("*", "Sprite2D", true, false):
		var s := n as Sprite2D
		if s != null:
			_sprites.append(s)


func _process(_delta: float) -> void:
	for s in _sprites:
		if not is_instance_valid(s):
			continue
		s.z_index = FRONT_Z if s.z_index >= 0 else BACK_Z
