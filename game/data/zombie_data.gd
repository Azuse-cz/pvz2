class_name ZombieData
extends CharacterData

## 僵尸条目：出场相关，行为与数值在预制体里（Move / Attack 组件的导出参数）。

@export_group("布阵")
## 从右侧入场时的额外延迟，用于做波次错峰。
@export var spawn_delay: float = 0.0
