class_name LevelModuleEntry
extends Resource

## 关卡对模块的一次启用（关卡局部记录，不单独进 Catalog）。
##
## 写在关卡 JSON 的 `modules` 数组里：
##   {"id": "sun_rain", "params": {...}}
##
## `module_id` 指向 `script/data/modules/modules_all.gd` 的条目；
## `params` 只覆盖该模块在定义里声明过的键（校验器守着，拼错不会静默忽略）。

@export var module_id: StringName = &""
@export var params: Dictionary = {}
