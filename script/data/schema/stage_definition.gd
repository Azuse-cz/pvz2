class_name StageDefinition
extends GameDefinition

## 世界舞台（地图）定义：**一关的"世界长什么样"全在这条数据里**。
##
## 和卡片同一个思路 —— 场景只留结构，外观和布局从表里来：
##   - 场景（`battle.tscn` 的 `Stage` 节点）只摆三个空壳：
##       Background（Sprite2D）/ LawnTiles（Sprite2D）/ Camera2D
##   - 贴图、偏移、取景、草坪网格全部由本定义灌进去；
##   - 加一个世界 = 在 `stages_all.gd` 的 ROWS 加一行（+ 贴图），不改代码、不新建场景。
##
## 为什么要连**网格参数**也放进数据：格子数字是从该世界的草坪贴图上量出来的
## （见 接手文档 §7.5：1476 = 9 × 164），换贴图就必然换这组数。它属于这个世界的
## 布局，不属于战斗场景。
##
## 世界独有的**玩法**不在这里：世界只负责“长什么样”（贴图 / 取景 / 网格）。
## 沙尘暴、墓碑雨这类可复用玩法写成独立事件，由关卡数据 `events` 调用
## （`LevelEventDefinition` / `LevelEventRunner`），同一事件能跨世界复用。

@export_group("外观")
## 背景大图（整张世界背景）。
@export var background: Texture2D = null
## 背景世界坐标偏移（居中锚点，0 就是贴图中心对齐世界原点）。
@export var background_offset: Vector2 = Vector2.ZERO
## 草坪贴图（只画棋盘那一片，不是整张背景）。
@export var tiles: Texture2D = null
## 草坪贴图的世界坐标（棋盘格线要能和它对齐）。
@export var tiles_offset: Vector2 = Vector2(-170, 130)

@export_group("取景")
## 唯一的取景相机（世界坐标由它定义，格子数字必须对齐它）。
@export var camera_position: Vector2 = Vector2(-296, 6)
## 相机缩放。**改这里 HUD 的卡片缩放会自动跟着算**（见 BattleHud.fit_to_camera_zoom）。
@export var camera_zoom: float = 0.5

@export_group("草坪网格")
## 列数 / 行数。
@export var columns: int = 9
@export var rows: int = 5
## 单格宽高（世界像素）。
@export var cell_size: Vector2 = Vector2(164, 191.4)
## 第 1 行第 1 列左上角的世界坐标。
@export var origin: Vector2 = Vector2(-909.5, -358)
## 角色脚底在行内的比例（0 = 行顶，1 = 行底）。僵尸与植物共用这个站立参考。
@export var stand_ratio: float = 0.8
## 判负线相对草坪左缘的偏移（格）。僵尸走到这里即失败。
@export var defeat_offset_cells: float = 1.83

@export_group("小推车")
## 本世界的小推车**皮肤**场景（可空 = 用小推车预制体 `Mower` 下预挂的那份）。
## 由数据表的 `mower_skin` **键**查注册表解析而来（`stages_all.MOWER_SKINS`），
## 所以换皮只需要改舞台那一行的键，不用碰这里。
## 换皮不换属性：皮肤是纯视觉（转换器产物，自带 idle/transition/attack 三段动画），
## 速度/触发/碾压范围全在小推车预制体 + 调参表里。
@export var mower_scene: PackedScene = null
## **第一行**小推车的待命位（世界坐标）。其余行由代码按行距
## （cell_size.y）递推，行数跟网格走 —— 加行/改 6 行只动数据不用摆场景。
## Vector2.ZERO = 未配置，回退"草坪左缘 + 站立线"的老算法。
@export var mower_pos: Vector2 = Vector2.ZERO

@export_group("生成点")
## **第一行**僵尸生成点（世界坐标）。其余行由代码按行距递推，同小推车。
## Vector2.ZERO = 未配置，回退场景 ZombieSpawnPoint/Marker* 的老算法。
@export var zombie_spawn_pos: Vector2 = Vector2.ZERO

@export_group("音频")
## 这张地图的默认 BGM id（指向 `music_all.gd` 的集中注册表）。
## 优先级：关卡 JSON 的 `music` > 这里 > `<map_id>_battle` 推导。
@export var music: StringName = &""

@export_group("原版舞台预留（暂无运行时消费方）")

## 原版 `LawnProps`：`music` / `is_at_night` / `default_zombie_pool` /
## `gravestone_type` / `mower_skin`。**预留，暂无运行时消费方**；
## `music` / `mower_skin` 与上面的 `music` / `mower_scene` 同义，仅作原版对照。
@export var lawn_props: Dictionary = {}
## 原版 `BoardGridMaps.Values`：5 行 × `columns` 列的可放置矩阵，
## `0` = 可种，`-1` = 阻挡。**预留，暂无运行时消费方**。
@export var board_grid_maps: Array = []
