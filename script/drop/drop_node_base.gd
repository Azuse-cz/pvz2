class_name DropNodeBase
extends Node2D

## 掉落物**节点**的公共接口：阳光（SunDrop）与叶绿素（PlantFoodWander）都继承它。
##
## 节点只接收系统算好的指令，不含规则（什么时候掉、活多久、飞去哪一律归 Field）。
## 有了这层统一接口，DropFieldBase 才能静态类型化地驱动两类节点，
## 不用 has_method / 字符串反射（AGENTS §3）。

## 把节点放到系统算好的世界坐标。
func place_at(pos: Vector2) -> void:
	global_position = pos


## 是否还能被点选（收集飞行中 / 淡出中由系统关掉）。子类覆写。
func set_interactive(_on: bool) -> void:
	pass


## 淡出 / 收集缩放用的透明度。默认直接改整节点，子类可覆写到具体美术层。
func set_alpha(a: float) -> void:
	modulate.a = clampf(a, 0.0, 1.0)


## 点选半径（世界像素）。子类用自己的点击面 / 收集半径覆写。
func collect_radius() -> float:
	return 0.0
