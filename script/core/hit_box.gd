class_name HitBox
extends Area2D

## 攻击/检测区域（命中盒）。挂在"发起命中"的一方：投射物、植物、僵尸。
##
## **形状归使用者**：植物索敌是前方线段、僵尸啃食是面前短线、投射物是圆——
## 各自在自己的预制体里摆 CollisionShape2D。脚本只负责：
##   1. owner_entity（谁在用这个盒子）；
##   2. collision_mask（去扫敌方哪一层）；
##   3. query_hurt_boxes() 统一查询入口。
##
## 唯一的例外是 `setup_circle()`：投射物半径来自 ProjectileData（数据驱动），
## 场景里没法预知，所以允许代码生成圆形。

## 这个盒子属于哪个实体。
var owner_entity: Node = null


## 常规用法：形状由场景配好，这里只设归属和要扫的层。
func setup_for(entity: Node, mask_layers: int) -> void:
	owner_entity = entity
	collision_layer = 0
	collision_mask = mask_layers
	monitoring = true
	monitorable = false


## 投射物专用：半径来自数据，代码生成圆（需要预制体里有一个 CollisionShape2D 占位）。
func setup_circle(entity: Node, radius: float, mask_layers: int, center: Vector2 = Vector2.ZERO) -> void:
	setup_for(entity, mask_layers)
	var cs := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if cs == null:
		return
	var c := cs.shape as CircleShape2D
	if c == null:
		c = CircleShape2D.new()
		cs.shape = c
	c.radius = radius
	cs.position = center


## 当前重叠的 HurtBox 列表（Area2D 的 overlap 至少需要一个物理帧才更新）。
func query_hurt_boxes() -> Array[HurtBox]:
	var out: Array[HurtBox] = []
	for a in get_overlapping_areas():
		if a is HurtBox:
			out.append(a)
	return out
