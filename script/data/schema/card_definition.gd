class_name CardDefinition
extends GameDefinition

## 一张植物卡（UI 条目）。**只放"卡片"的属性**，与植物实体数据分开：
##   - 卡片：花多少阳光、冷却多久、用哪个世界的卡背、卡面图标
##   - 植物实体：身份 + 阵营 + prefab（血量/射速/伤害在预制体组件上）
##
## 为什么分开：
##   1. 同一株植物可以有不同卡（活动卡、加强卡、不同世界底图），而实体只有一份；
##   2. 混在一张表里改卡面会牵动植物本体，反之亦然；
##   3. 卡是 UI，植物是实体 —— 生命周期和消费方都不一样（卡只活在选择界面）。
##
## 一株植物默认只有一张卡（`plant_id` 唯一）。要出第二张卡时，给新卡起一个新 id、
## 指向同一 `plant_id` 即可，`GameData.get_card_for_plant()` 仍返回默认那张。

@export_group("关联")
## 指向哪株植物（PlantDefinition.id）。必须有对应的植物，否则校验报错。
@export var plant_id: StringName = &""

@export_group("卡片数值")
## 阳光花费 —— 属于卡，不属于植物。
@export var sun_cost: int = 100
## 冷却（秒）：种下去之后这张卡要等多久才能再用 —— 属于卡，不属于植物。
@export var recharge: float = 5.0
## **开始冷却**（秒）：本局开始时这张卡的初始冷却。
## 0 = 开局即可用；> 0 = 开局先转这么久。
## 与 `recharge` 区分：一个是"首次"，一个是"每次种完"。
@export var starting_cooldown: float = 0.0

@export_group("卡片外观")
## 卡背世界 id。**留空 = 跟随关卡世界**（`level.map_id`）；填了就固定用这个卡背。
## 贴图由 `CardArt` 注册表负责（卡背与图标一处登记）。
@export var world_id: StringName = &""
## 卡面图标。留空 = 查 `CardArt.ICONS`（按 plant_id）；两处都没有就不显示图标。
@export var icon: Texture2D = null
