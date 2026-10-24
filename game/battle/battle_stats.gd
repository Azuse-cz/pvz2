class_name BattleStats
extends RefCounted

## 战斗统计。纯数据，UI 直接读（pull），不订阅任何信号。

var zombies_spawned: int = 0
var zombies_killed: int = 0
var plants_planted: int = 0
var plants_lost: int = 0
var shots_fired: int = 0
var damage_dealt: float = 0.0
var damage_taken: float = 0.0


func reset() -> void:
	zombies_spawned = 0
	zombies_killed = 0
	plants_planted = 0
	plants_lost = 0
	shots_fired = 0
	damage_dealt = 0.0
	damage_taken = 0.0
