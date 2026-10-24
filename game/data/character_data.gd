class_name CharacterData
extends Resource

## 角色元信息。
##
## **数值不在这里** —— 血量、射速、护甲这些都在预制体的组件导出参数里
## （选中 HealthComponent 就能改 max_hp）。只有一份真相，不会出现
## "配置表写 300、场景里写 200、到底以哪个为准"的问题。
##
## 这里放的是"商店 / 图鉴 / 关卡需要用到的条目信息"：
## id、显示名、阵营、价格、冷却、指向哪个预制体。
##
## 参考项目的 TowerDefenseCharacterConfig 是"什么都往里塞"的大 Resource：
## 血量、护甲、动画剪辑、掉落部位、召唤事件、音效、贴图过滤全在一起，
## 结果 90% 的植物只用得上其中 5 个字段。

## 唯一 id，生成/查表用。
@export var id: StringName = &""
## 显示名（HUD、图鉴）。
@export var display_name: String = ""
@export var faction: GameEnums.Faction = GameEnums.Faction.PLANT
## 指向的预制体。加新角色时，这里拖一个 .tscn 就完事。
@export var prefab: PackedScene = null
