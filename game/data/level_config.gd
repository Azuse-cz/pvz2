class_name LevelConfig
extends Resource

## 关卡配置。场景在 Inspector 里指定用哪一张，换关卡只换资源。
##
## 参考项目这块做得更全（TowerDefenseLevelConfig 里有地图、事件、掉落、对话、
## 传送门……），这里是骨架所需的最小集合，后续按需加字段即可。

@export var level_name: String = "前院 · 白天"
## 关卡用哪张地图（网格参数目前由场景里的 Lawn 节点决定，将来可以挪到这里）。
@export var map_id: StringName = &"front_yard_day"
## 开局阳光。
@export var initial_sun: int = 800
## 僵尸从右侧入场到判负的时间（秒），0 表示不限时。
@export var time_limit: float = 0.0
## 开局预置的植物（可空）。
@export var pre_plants: Array[PlantEntry] = []
## 入场顺序。
@export var waves: Array[WaveEntry] = []
