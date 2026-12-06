class_name PlantEntry
extends Resource

## 关卡开局预置的一株植物（教学关的初始阵型）。

@export var plant_id: StringName = &"sunflower"
@export var cell: Vector2i = Vector2i(1, 3)
## 开局直接开一次叶绿素大招（参考 Gardendless 的 PlantfoodOnGameStart）。
@export var plantfood: bool = false
