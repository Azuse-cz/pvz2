class_name LevelModuleDefinition
extends GameDefinition

## 关卡模块定义（可复用）：一个模块 = 一段常驻逻辑 + 一份默认参数。
##
## **模块不绑定世界 / 地图**：天降阳光、种子库、小推车开关这类整局生效的系统
## 都写在这里，关卡通过 `LevelDefinition.modules` 按 id 启用、逐项覆盖参数。
##
## 与 `LevelEventDefinition` 的分工：
##   - 事件：时间轴上的一次性玩法（沙尘暴），到点实例化、结束回收；
##   - 模块：关卡加载时实例化一次、整局常驻、重开时 reset。
##
## 模块脚本必须继承 `LevelModule`（运行时由 `LevelModuleRunner` 实例化并注入 ctx）。
## 参数默认值写在 `script/data/modules/modules_all.gd` 的 ROWS 里，
## 模块脚本里只允许 0 / 空作为兜底 —— 数值不允许在两层各存一份。

## 模块实现脚本（`script/modules/*.gd`，根类必须继承 LevelModule）。
## 不叫 `script`：Resource 自带 `script` 属性，重名会冲突。
@export var module_script: GDScript = null

## 模块默认参数（关卡条目的同名字段会覆盖它）。
## `null` 表示"沿用全局调参表"，用于天降阳光这类手感值在 tuning_all.gd 的模块。
@export var params: Dictionary = {}
