class_name SeedBankModule
extends LevelModule

## 种子库：关卡启用本模块后，开局进入选卡阶段、战斗中有左侧种子栏。
##
## 本模块只提供**选卡规则**（上限 / 卡池白名单 / 黑名单）；
## 选卡面板、种子栏、开始按钮的结构和流程仍在 HUD / battle 里 ——
## 模块决定"这关有没有种子库、能选几张"，UI 不重复实现一遍。
##
## 关卡不写 `seed_bank` 模块 = 这关没有选卡：battle 直接开打，
## 种子栏与选卡面板隐藏（预置植物 / 关卡事件仍照常生效）。

## 最多可选几种植物（数据默认在 modules_all.gd，脚本 0 = 未配置）。
var max_pick: int = 0
## 卡池白名单（空 = 所有有 prefab 的植物都可用）。
var pool: Array[StringName] = []
## 卡池黑名单（优先级高于白名单）。
var blacklist: Array[StringName] = []


func _on_setup() -> void:
	max_pick = param_int(&"max_pick", 0)
	pool = param_stringname_array(&"pool")
	blacklist = param_stringname_array(&"blacklist")
	if max_pick <= 0:
		push_error("SeedBankModule: max_pick 未配置（检查 modules_all.gd 或关卡 modules 条目）")


## 这株植物能不能进本关卡池。
func allows(plant_id: StringName) -> bool:
	if blacklist.has(plant_id):
		return false
	return pool.is_empty() or pool.has(plant_id)
