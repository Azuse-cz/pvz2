class_name WaveEntry
extends Resource

## 波次里的一个出场条目。就是"第几秒、哪一行、来什么"。
## 在 Inspector 里以数组形式编辑（LevelConfig.waves）。

## 出场时间（逻辑秒，从开局算）。
@export var at: float = 0.0
## 僵尸 id（对应 game/data/zombies 下的数据）。
@export var zombie_id: StringName = &"zombie_basic"
## 行号（1 起）。
@export_range(1, 9) var line: int = 3
