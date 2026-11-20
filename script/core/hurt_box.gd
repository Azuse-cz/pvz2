class_name HurtBox
extends Area2D

## 可被命中的区域（受击盒）。
##
## **形状归使用者**：每个植物/僵尸体型不同，CollisionShape2D 由它自己的预制体摆
## （胶囊/矩形/线段都行）。这个脚本只做三件事：
##   1. 记下自己属于哪个实体（owner_entity，供命中方反查）；
##   2. 设 collision_layer（自己阵营的受击层）；
##   3. 关掉主动检测（monitoring = false，只被扫，省一半物理开销）。
##
## 故意不提供"按尺寸生成矩形"的接口 —— 那会和场景里手摆的形状打架，
## 也会因为共享 sub_resource 把所有同款单位锁成同一尺寸。

## 这个盒子属于哪个实体（植物 / 僵尸）。
var owner_entity: Node = null


## 由 CharacterBase 在 spawn 时调用。只设归属与层，**不碰 shape / position**。
func setup_for(entity: Node, faction: int) -> void:
	owner_entity = entity
	collision_layer = GameEnums.hurt_layer_of(faction)
	collision_mask = 0
	monitoring = false
	monitorable = true


## 切"可被命中"状态。改 monitorable 不会立刻生效，需要翻转一次 monitoring
## 让物理服务器重新登记（参考 P02 的做法，必须 call_deferred）。
func set_hittable(v: bool) -> void:
	call_deferred("_apply_hittable", v)


func _apply_hittable(v: bool) -> void:
	monitorable = v
	monitoring = not monitoring
	monitoring = not monitoring
