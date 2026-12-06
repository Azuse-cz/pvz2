class_name WorldDefinition
extends GameDefinition

## 一个「世界」（摩登 / 埃及 …）：名称、舞台、关卡顺序、解锁前置。
##
## **关卡归属只写在这里**（`level_ids` 的顺序 = 世界内的关卡顺序），
## 关卡数据本身不写 `world_id` —— 同一事实只维护一份（AGENTS §4/§5）。
## 解锁规则：本世界内"前一关通关 → 下一关解锁"；
## 世界之间看 `unlock_after`（前置世界的**最后一关**通关后解锁本世界）。

## 该世界用哪张舞台（`StageDefinition.id`）：背景/取景/网格/推车皮肤全从舞台数据来。
@export var stage_id: StringName = &""
## 关卡 id 顺序（索引 0 = 世界第 1 关）。
@export var level_ids: Array[StringName] = []
## 选关地图上的关卡节点位置（归一化 0..1，键 = 关卡 id）。
## 这属于世界地图布局，不属于关卡本身；关卡 JSON 不再写坐标。
@export var level_map_pos: Dictionary[StringName, Vector2] = {}
## 解锁前置世界（空 = 默认解锁）。
@export var unlock_after: StringName = &""
## 世界列表排序（小的在前）。
@export var order: int = 0

## 原版 `STARTINGLEVELS`：本世界的起始关 id 列表。
## **预留，暂无运行时消费方**；加载/校验只保存，不影响解锁流程。
@export var starting_levels: Array[StringName] = []
## 原版 `PLANTS`：本世界解锁的植物 id 列表。
## **预留，暂无运行时消费方**；植物是否可选用仍由 `cards_all.gd` 的 `world_id` 决定。
@export var plants: Array[StringName] = []
## 原版 `EPIC_TARGET`：本世界的终局关卡 id。
## **预留，暂无运行时消费方**；选关界面用它判断 Boss 关。
@export var epic_target: StringName = &""

## 原版 `INTRO`：世界简介（选关界面展示）。
## **展示用，暂无玩法消费方**。
@export var intro: String = ""
## 选关界面的世界描述（比 intro 长）。
## **展示用，暂无玩法消费方**。
@export var description: String = ""
## 原版 `DIFFICULTY`：展示用难度（1 最易）。
## **展示用，暂无玩法消费方**。
@export var difficulty: int = 0

@export_group("选关界面主题色（纯表现，不参与玩法）")

## 天空 / 世界横幅背景主色。选关界面的色块由这三个颜色生成，不引用任何贴图。
@export var theme_sky: Color = Color(0.45, 0.7, 0.9)
## 地面 / 横幅底边色。
@export var theme_ground: Color = Color(0.36, 0.55, 0.28)
## 强调色：关卡节点、路径圆点、进度标记。
@export var theme_accent: Color = Color(1.0, 0.84, 0.36)
## 选关地图**底图**（PvZ2 的世界全景图）。留空 = 退回按上面的主题色程序化画一张"纸质地图"。
## 有图时节点/路径的位置仍然只来自 `level_map_pos`，底图不参与布局。
@export var map_background: Texture2D = null
