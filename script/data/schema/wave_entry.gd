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
## 属于第几波（0 起，对应关卡 JSON 外层 waves 的下标）。
## 运行时 waves 是摊平的，HUD / 旗帜靠它还原“总波次”。
@export var wave_index: int = 0
## 这只僵尸是否携带叶绿素（掉落来源由关卡数据精确指定，不按概率随机）。
@export var carries_plantfood: bool = false
