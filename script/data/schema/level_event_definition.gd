class_name LevelEventDefinition
extends GameDefinition

## 关卡事件定义（可复用）：一个事件 = 一个独立场景 + 一份默认参数。
##
## **事件不绑定世界 / 背景**：沙尘暴、墓碑雨、传送门这类玩法事件都写在这里，
## 关卡通过 `LevelDefinition.events` 按 id + 时间点调用；换世界只换舞台贴图，
## 事件本身一行不用改。
##
## 事件场景根节点脚本必须继承 `LevelEvent`（运行时由 `LevelEventRunner`
## 实例化并注入 ctx / 本次调用的参数）。
##
## `params` 是事件自己的参数表，键由具体事件解释；关卡条目里的同名字段会覆盖它。
## 参数默认值属于数据，必须写在 `script/data/events/events_all.gd` 的 ROWS 里，
## 事件脚本里只允许 0 / 空作为兜底。

## 事件实现场景（`scenes/events/*.tscn`）。根节点必须是 LevelEvent。
@export var scene: PackedScene = null

## 事件默认参数（关卡可逐项覆盖）。
@export var params: Dictionary = {}
