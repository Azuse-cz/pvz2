# 数据目录规范（data_catalog_spec）

> 数据架构：**`DataPacks` 显式清单 → 数据（`.gd` 数据包 / 关卡 `.json`）→ Definition 数组 → `GameCatalog` 聚合 → `GameData` 统一访问**。
> 本文档说明最终数据结构、字段规范和新增数据的方法。
>
> ⚠️ **本文已于 2026-11-01 重写**：旧方案（`script/data/catalogs/*.tres` 里放嵌套子资源）
> 已全部废弃并删除。`data_catalog_audit.md` / `data_migration_report.md` 记录的是**上一代方案**，
> 只作历史参考，不要再按它们操作。

---

## 1. 目录结构

```
script/data/
├── packs.gd                          ★ DataPacks：静态数据的**唯一登记点**
├── plants/plants_all.gd              植物**实体**（名字 / prefab）
├── cards/cards_all.gd                卡片**UI**（花费 / 冷却 / 卡背世界 / 图标）
├── zombies/zombies_all.gd            僵尸（名字 / 防具 id 列表）
├── armors/armors_all.gd              防具（血量 / 材质 / 阶段部件）
├── projectiles/projectiles_all.gd    子弹（伤害 / 速度 / 伤害类型 / 冰冻附带效果 / 存活时长）
├── levels/level_loader.gd            关卡 JSON 解析器（数据文件不在这里）
├── modules/modules_all.gd           关卡模块（天降阳光 / 种子库 / 小推车开关）
├── stages/stages_all.gd              世界舞台（背景 / 草坪贴图 / 相机 / 网格）
├── schema/                       数据类（Definition / 局部记录 / GameCatalog）
│   ├── game_definition.gd        GameDefinition      基类：id + display_name
│   ├── character_definition.gd   CharacterDefinition 角色公共字段（faction / prefab）
│   ├── plant_definition.gd       PlantDefinition     实体条目
│   ├── card_definition.gd        CardDefinition      卡片条目（plant_id / 花费 / 冷却 / 卡背）
│   ├── zombie_definition.gd      ZombieDefinition
│   ├── armor_definition.gd       ArmorDefinition
│   ├── stage_definition.gd       StageDefinition
│   ├── projectile_definition.gd  ProjectileDefinition
│   ├── level_definition.gd       LevelDefinition（含 pre_plants / waves / modules）
│   ├── level_module_definition.gd LevelModuleDefinition（模块实现脚本 + 默认参数）
│   ├── plant_entry.gd            PlantEntry   关卡局部记录
│   ├── wave_entry.gd             WaveEntry    关卡局部记录
│   ├── level_event_entry.gd      LevelEventEntry 关卡局部记录
│   ├── level_module_entry.gd     LevelModuleEntry 关卡局部记录
│   └── game_catalog.gd           GameCatalog（内存聚合，不是资源）
└── validation/
    └── data_validator.gd         数据完整性检查

data/levels/<世界>/<关卡>.json    关卡纯数据：一关一个文件（初始阳光 / 预置植物 / 波次 / 事件）
script/autoload/game_data.gd      GameData Autoload
script/ui/card_art.gd             CardArt：卡背 + 植物图标注册表
```

## 植物 vs 卡片：为什么拆成两个域

| | `PlantDefinition`（实体） | `CardDefinition`（卡片） |
|---|---|---|
| 放什么 | id / 名字 / 阵营 / prefab | plant_id / 花费 / 冷却 / 卡背世界 / 图标 |
| 谁消费 | `EntityFactory`、战斗 | 选卡面板、卡槽、扣阳光 |
| 生命周期 | 整场战斗 | 只在选择界面 |
| 数值归属 | 血量/射速/伤害在**预制体组件**上 | 花费/冷却在**卡**上 |

拆开的理由：改卡面（换底图、调价格）不该碰到植物本体；同一株植物将来可以有
多张卡（活动卡 / 加强卡 / 不同世界底图），而实体只有一份。

**卡背与图标**不按"每张卡一个场景"，而是 `CardArt` 一张注册表：
`BACKS`（世界 id → 卡背贴图）、`ICONS`（plant_id → 卡面图标）、
`ALIASES`（地图 id → 卡背素材名）。
加一个世界的卡面或给一株植物配图标 = 加一行 `preload`，不新建卡片场景，
也不会和花费/冷却搅在一起。**没登记图标 = 卡上不显示图标**（不回退别图）。

**没有 `.tres` 数据文件。** 数据就是代码：一个域一个（或按世界拆多个）`.gd` 包。
`assets/` 下的动画、贴图、转换器 JSON **不属于**本体系。

为什么用 `.gd` 而不是 `.tres`：

| | `.gd` 数据包 | `.tres` 数组 |
|---|---|---|
| 路径写错 | 解析期就报错 | 可能只是"文件在但没人读"，静默失效 |
| 导出打包 | 在静态依赖链里，必然进包 | 需靠引用关系，易漏 |
| 差异对比 | git diff 可读 | 嵌套 sub_resource，diff 几乎不可读 |
| 编辑器可视化 | 无（改代码） | 有（Inspector） |

本项目选择前者：**宁可改代码，也不要静默失效**。

---

## 2. 数据包规范：**表里存数据，函数只做适配**

> **关卡例外**：关卡是纯 JSON（`data/levels/<世界>/<关卡>.json`，一关一个文件），
> 不写成 `.gd` 数据包；路径登记在 `DataPacks.LEVEL_FILES`，由 `LevelLoader` 解析并做结构校验。
> 下面的 `.gd` 包规范适用于其它域。

每个包文件的骨架是「一张 `ROWS` 表 + 一个查表函数 + 一个类型适配器」：

```gdscript
extends RefCounted
# 不要写 class_name（包只是清单里的一个条目，不需要全局类名）

## 一行一张卡，id 写在行里（唯一）
const ROWS := [
	{
		"id": &"sunflower",
		"plant_id": &"sunflower",
		"name": "向日葵",
		"sun_cost": 50,
		"recharge": 7.5,
		"world_id": &"egypt",
	},
	...
]


## 查表（工具 / 测试用；运行时统一走 GameData）
static func get_row(id: StringName) -> Dictionary:
	for row: Dictionary in ROWS:
		if row["id"] == id:
			return row
	return {}


## 数据包契约：把表转成类型化数组
static func create_entries() -> Array[CardDefinition]:
	var out: Array[CardDefinition] = []
	for row: Dictionary in ROWS:
		var c: CardDefinition = CardDefinition.new()
		c.id = row["id"]
		c.plant_id = row["plant_id"]
		...
		out.append(c)
	return out
```

职责分得很清楚：

| 部分 | 是什么 | 改动方式 |
|---|---|---|
| `ROWS`（表） | **全部数据**，一行一条，`id` 在行里 | 加内容 = 加一行 |
| `get_row(id)` | 查表函数 | 不改 |
| `create_entries()` | 类型适配器（表 → Definition 数组） | **加新字段时才动** |

**为什么 `create_entries()` 不能省**：`ROWS` 里全是 `Dictionary`，键是字符串、没有类型；
而 `GameData` / 校验器 / UI 用的是 `CardDefinition` 的**字段名和类型**（`c.sun_cost` 是 int，
`c.world_id` 是 StringName，写错就是解析错误）。适配器是**唯一**把"字符串键"变成
"有类型的字段"的地方 —— 没有它，所有消费方都得写 `row["sun_cost"]`，拼错键名不会报错、
编辑器也没有补全。它的成本是每个字段一行，且只在加字段时才需要碰。

约定：

1. `extends RefCounted`，**无 `class_name`**；
2. 文件里一张 `ROWS` 表（数组），一行一条，`id` 写在行里；
3. 提供 `get_row(id) -> Dictionary`；
4. 提供 `static func create_entries() -> Array[<XxxDefinition>]` 作为适配器；
5. **纯数据**：不读场景树、不查 GameData、不写行为；
6. 资源引用（`PackedScene` / `Texture2D`）用文件顶部 `const X := preload(...)`，路径写错即解析报错；
7. 一个域可以有多个包（按章节 / DLC 拆），在 `packs.gd` 的数组里按顺序登记；
8. `id` 的唯一性由**表**保证：`GameData` 建索引时发现重复会报错，校验器也会报。

## 3. 登记（packs.gd）

```gdscript
const PLANTS: Array[GDScript] = [
	preload("res://script/data/plants/plants_all.gd"),
]
```

- **新增内容包 = 在对应域数组里加一行 `preload`**，不扫目录；
- 某个域数组为空 → `GameCatalog.build()` 记一条 `build_errors`，校验器报错（不会静默空表）。

## 4. Definition 规范

所有 Definition 继承 `GameDefinition`：

```gdscript
class_name GameDefinition extends Resource
@export var id: StringName          # 稳定唯一标识（如 &"peashooter"）
@export var display_name: String    # 显示名
```

| Definition | 继承 | 关键字段 |
| --- | --- | --- |
| CharacterDefinition | GameDefinition | faction、prefab |
| PlantDefinition | CharacterDefinition | max_hp、fire_interval/**fire_interval_extra（每轮随机附加）**/fire_range_cells/projectile_id、**motion/arc_range_cells/arc_height/arc_time/same_lane_only/predict_landing（发射方式：怎么飞）**、produce_interval/**produce_interval_extra（每轮随机附加）**/**produce_start_delay/produce_start_delay_extra（首次产出延迟）**/produce_amount（**不含伤害**：伤害归子弹；**不含花费/冷却**：归卡片）、**fire_sfx/food_sfx/punch_sfx/punch_sfx_heavy（sfx_all.gd 的键名，空 = 不播）** |
| CardDefinition | GameDefinition | plant_id、sun_cost、starting_cooldown、recharge、world_id、icon |
| ZombieDefinition | CharacterDefinition | max_hp、move_speed_cells（格/秒）、attack_dps、attack_reach_cells（格）、armors、spawn_delay、visual_scale、**eat_sfx/die_sfx（音效 id）** |
| ArmorDefinition | GameDefinition | max_hp、damage_stages、stage_parts、hit_sfx |
| ProjectileDefinition | GameDefinition | damage、speed_cells（格/秒）、kind、**scene**、spin_speed、**visual_scale（视觉容器与 CircleShape 半径同倍率）**、pierce、**chill_time/chill_move_mult（ICE 命中的减速，归子弹的附带效果）**、**max_flight_time（时间制回收）**、**hit_sfx/break_sfx（sfx_all.gd 的键名，空 = 不播）**。Motion 枚举（STRAIGHT/ARC）在此定义但**不是数据字段**——怎么飞由发射方经 `ProjectileLaunch` 决定 |
| AudioDefinition | GameDefinition | kind（SFX / MUSIC）、stream（数据包 `preload` 的 AudioStream，可空）、volume_db、cooldown（SFX；-1 = 自动，0 = 不冷却）、loop（MUSIC）、bus |
| LevelDefinition | GameDefinition | level_name、map_id（→ StageDefinition）、**music（BGM id，空 = `<map_id>_battle`）**、initial_sun（默认 50）、time_limit、wave_count（最大波）、flag_wave_interval（每几波一旗）、pre_plants、waves（摊平时间轴）、events（从波次里收集）、**modules（本关启用的常驻系统）**、**loot_key/first_reward_type/dynamic_zombies（原版预留，暂无运行时消费方）** |
| LevelModuleDefinition | GameDefinition | module_script（必须继承 `LevelModule`）、params（默认参数；null = 沿用 tuning） |
| StageDefinition | GameDefinition | background/background_offset、tiles/tiles_offset、camera_position/camera_zoom、columns/rows/cell_size/origin（网格来自贴图量测）、stand_ratio/defeat_offset_cells（世界只放外观，玩法事件走 LevelEventDefinition）、**lawn_props/board_grid_maps（原版预留，暂无运行时消费方）** |

**音频注册表**：植物 / 子弹的音效在各自数据包行内直接 `preload`，不走中央注册表；
僵尸 / 防具仍写语义 id（`sfx_all.gd`），关卡的 `music` 写音乐 id（`music_all.gd`）。
注册表只负责**全局音效与音乐**的资源、基础音量、冷却、循环与总线。
未登记的 id 静默跳过；`stream` 为空也是合法状态（资源可以后补，不做文件名匹配）。

### 战斗数值的归属：谁拥有这份事实

一个数值只能有一个主人。按"**谁决定它**"划分，不按"谁用起来方便"：

| 数值 | 主人 | 理由 |
|---|---|---|
| 血量 `max_hp` | 实体（植物 / 僵尸数据） | 是这株植物自己的耐久 |
| 开火间隔 `fire_interval` | 开火方（植物数据） | 节奏属于"谁开火" |
| 索敌射程 `fire_range_cells` | 开火方（植物数据） | 谁能看到谁，是发射方的能力 |
| 用哪颗子弹 `projectile_id` | 开火方（植物数据） | 发射方决定打什么 |
| **伤害 `damage`** | **子弹数据** | 挨打的是子弹；同一颗 pea 谁打出去都一样疼 |
| 子弹速度 / 伤害类型 | 子弹数据 | 子弹自身属性 |
| 飞行方式 | **发射参数**（`ProjectileLaunch`） | 同一颗子弹可以被直射或抛出 |
| 花费 / 冷却 / 卡背 | **卡片数据** | 卡是 UI 条目，不是实体 |

**反面教材（已修掉）**：曾经 `PlantDefinition.fire_damage` 和 `FireComponent.damage`
各存了一份伤害，和 `ProjectileDefinition.damage` 三方打架。现在只有一个来源。

### 战斗数值进表，预制体只留结构

血量 / 开火间隔 / 伤害 / 移速 / 啃食 dps 等**只写在数据表里**，预制体的组件上不再重复。
生成时 `EntityFactory` 在 `add_child` 之前把这些值灌进组件
（必须早于 `_on_bind`，否则血量和首次冷却会用组件默认值）。

**随机抖动只加在"速率"上，不加在数值上**（血量、伤害、射程、dps 都是确定值）：

| 概念 | 位置 | 管什么 |
|---|---|---|
| 逻辑速率 `rate` | `EntityBase.rate` | 开火 / 产出这类**冷却推进**（周期 = interval / rate） |
| 演出速率 `time_scale` | `VisualComponent.time_scale` | **动画 + 地面驱动位移** |

**所有角色**（植物、僵尸）生成时都取**一个** 0.95~1.05 的随机值，同时写进这两个旋钮 ——
所以"这个单位整体快/慢一点"是自洽的，但两个旋钮仍然分开，将来可以单独调
（比如"走快了但射速不变"的 buff 只动 `time_scale`）。

两者必须分开：僵尸的位移是读动画逐帧位移算的，只改 `speed` 而不改动画会滑步；
而开火节奏又不需要和动画同步。各自 0.95~1.05，肉眼看不出来但会随时间自然错开。

> 调参口诀：想"走多快"改 `time_scale`；想"多久打一次"改 `rate`。
> 永远不要只改其中一个去凑位移。

### 卡片的两种冷却

- `starting_cooldown`：**本局开始**时的首次冷却（0 = 开局即可用）。
- `recharge`：每次种下去之后的冷却。

开局由 `SeedBank.fill()` 按 `starting_cooldown` 预转，二者互不影响。

### 子弹：数据只描述子弹，飞行方式由发射方决定

`投射物` 的数据里**没有** `motion` / `arc_*` / `same_lane_only`。原因：同一颗 `pea`
应该既能被豌豆射手直线打出去，也能被卷心菜抛出去；把这些写进子弹数据，就会逼出
"投掷的豌豆"这种只为换轨迹而存在的重复条目。

一次发射的飞行参数放在 `ProjectileLaunch`（`script/battle/projectile_launch.gd`）：

```gdscript
ctx.spawn_projectile(&"pea", self, 20.0, -1, marker_pos)                    # 直线（默认）
ctx.spawn_projectile(&"pea", self, 20.0, -1, marker_pos,
	ProjectileLaunch.lob(6.0, 160.0, 1.1))                                  # 抛出去
```

于是「攻击方式 / 轨迹」归组件，「子弹自身的数值」归数据表，两边不互相牵动。

字段规则：

1. **只存静态定义**：当前血量、冷却、动画进度等运行时状态不进 Definition；
2. `prefab` / `scene` 可以为空（未接入美术），消费方负责跳过并给一次警告；
3. `id` 依赖性为零——不依赖显示名、数组下标、文件路径；
4. 同一域内 `id` 必须唯一（GameData 加载时检查，冲突报错）。

## 4.5 关卡模块（常驻系统）

关卡 JSON 的 `modules` 决定这关启用哪些整局常驻系统（天降阳光 / 种子库 / 小推车开关）：

```json
"modules": [
  {"id": "sun_rain"},
  {"id": "seed_bank", "params": {"max_pick": 3, "pool": [], "blacklist": []}},
  {"id": "lawn_mowers"},
  {"id": "flag_zombie", "params": {"zombie_id": "zombie_flag", "double_chance": 0.5}}
]
```

- 模块定义在 `script/data/modules/modules_all.gd`：`id` / `name` / `module_script` / `params`；
- `module_script` 必须继承 `LevelModule`（`script/modules/level_module.gd`）；
- 关卡条目的 `params` 只能覆盖定义里声明过的键，拼错由 `data_validator` 报错；
- **缺省 = 不启用**。没有 `seed_bank` 的关卡跳过选卡直接开打；
- 启用哪些系统只看关卡数据，**不再看 `battle.tscn` 里挂了什么节点**；
- `flag_zombie`：每个旗帜波固定 1 只，行随机；只有最后一波按 `double_chance` 可能
  刷 2 只。`zombie_id` 由关卡自由装配（modern 用 `zombie_flag`，以后各世界可用自己的
  旗帜僵尸 id），规则本身不写死世界。

与 `events` 的区别：事件是按秒触发的一次性玩法（沙尘暴），模块是关卡加载时
实例化一次、整局 tick、重开 reset 的常驻系统。

## 5. 局部的记录（不进任何域）

- `PlantEntry`（plant_id + cell）：关卡预置植物；
- `WaveEntry`（at + zombie_id + line + wave_index）：摊平后的出场条目，`wave_index` 指回它属于第几波。
- `LevelEventEntry`（event_id + at + params + wave_index）：写在某个 `wave_N` 里的事件，`wave_index` 保留归属。
- `LevelModuleEntry`（module_id + params）：关卡启用的常驻模块，写在关卡 JSON 的 `modules` 数组里。
  
它们是**关卡局部记录**，没有跨关卡复用的 id，所以直接写在关卡 JSON 里
（`data/levels/<世界>/<关卡>.json`），不单独建表、不进 `DataPacks` 的域划分。

### 关卡 JSON 的分层（v2）

单个关卡文件按原版 `LevelDefinition.objdata` / `WaveManagerProperties` 组织：

| 区块 | 原版对应 | 内容 |
|---|---|---|
| 顶层 `id` / `name` | LevelDefinition | 唯一 id、HUD 显示名 |
| `stage_module` | StageModule | 指向 `stages_all.gd` 的舞台 id |
| `music_type` | MusicType | 可选 BGM id，空 = `<stage_module>_battle` |
| `modules` | Modules | 本关启用的常驻模块（id + params） |
| `initial_plants` | InitialPlantProperties | `[植物id, 列, 行, 是否开大]` |
| `waves` | WaveManagerProperties | `wave_count` / `flag_wave_interval` / `wave_1…N` |
| `waves.dynamic_zombies` | DynamicZombies | 难度曲线；**预留，暂无运行时消费方** |
| `waves.wave_N[].zombies` | SpawnZombiesJitteredWaveActionProps.Zombies | `[{type, row, plantfood?}]` |
| `waves.wave_N[].event` | 特殊波动作 | 事件 id + params |
| `loot` | Loot | 掉落表键；**预留，暂无运行时消费方** |
| `first_reward_type` | FirstRewardType | 首通奖励类型；**预留，暂无运行时消费方** |

世界层（`worlds_all.gd`）另有原版预留字段 `starting_levels` / `plants` / `epic_target`，
以及展示字段 `intro` / `description` / `difficulty`（选关界面用，暂无玩法消费方）。
舞台层（`stages_all.gd`）另有 `lawn_props` / `board_grid_maps`（5 行 × 9 列，`0` 可种、
`-1` 阻挡）。这几组字段**只做结构校验与原样保存，暂无运行时消费方**，
不要因为"没人读"就删掉，也不要让加载器把它们当未知字段拒绝。

`LevelLoader` 把 `waves` 摊平成战斗时间轴（`WaveEntry` / `LevelEventEntry`），
`wave_index` 按 `wave_N` 的 N−1 归属。完整字段与校验规则见
`script/data/levels/level_loader.gd` 顶部注释。

## 6. GameData（Autoload）

`script/autoload/game_data.gd`，`project.godot` 注册为 `GameData`。

职责：`GameCatalog.build()` → 遍历各域数组 → 建 ID 索引 → 冲突检查 → 提供查询。

```gdscript
GameData.get_plant(&"peashooter") -> PlantDefinition      # 缺失：push_error + null
GameData.get_card_for_plant(&"peashooter") -> CardDefinition   # 花费 / 冷却 / 卡背
GameData.get_card(&"peashooter") -> CardDefinition             # 按卡片 id 取
GameData.get_zombie(&"zombie_basic")
GameData.get_armor(&"cone")
GameData.get_projectile(&"pea")
GameData.get_level(&"level_1")

GameData.get_all_plants() -> Array[PlantDefinition]
GameData.plant_ids() -> Array[StringName]
GameData.has_plant(id) -> bool
GameData.validate() -> DataValidator.Report
```

约束：

- 权威数据是**各域的类型化数组**；Dictionary 只是运行时索引；
- 缺失 ID 有明确报错（`GameData: 未找到植物 id：xxx`），不静默返回错误数据；
- GameData 不包含任何玩法逻辑。

## 7. 数据完整性检查

`script/data/validation/data_validator.gd`，`GameData.validate()` 触发。

检查项：ID 非空且域内唯一、prefab/scene 引用有效、防具 `stage_parts` 与
`damage_stages` 数量一致、波次时间轴单调、僵尸 `armors` 引用的防具存在等。

当前结果：**0 错误、1 条预期警告**（`snow_pea` 缺 prefab，等美术接入）。

## 8. 新增数据的方法

**加一种植物**：
1. 在 `plants/plants_all.gd` 的 `PLANTS` 表里加一项（名字 + prefab）；
2. 在 `cards/cards_all.gd` 的 `CARDS` 表里加一项（`plant_id` 指向它，
   填 `sun_cost` / `recharge` / `world_id`）—— 没加卡就只能被关卡预置，进不了选卡界面。

**加一种僵尸**：
1. 在 `scenes/character/zombie/` 建场景（美术 + 组件，参照 `zombie_tutorial.tscn`）；
2. 在 `zombies/zombies_all.gd` 的 `ZOMBIES` 表里加一项（`name` / `armors`）。

**加一种防具**：`armors/armors_all.gd` 的 `ARMORS` 表里加一项；僵尸的 `armors` 数组填 id（索引 0 = 最外层，可叠加）。

**加一种投射物**：`projectiles/projectiles_all.gd` 的 `PROJECTILES` 表里加一项 + 在 `scenes/bullet/` 建同名场景。

**加一个关卡**：在 `data/levels/<世界>/` 新建一个 `.json`（复制同目录关卡，
改 `id` / `stage_module` / `waves`），再到 `packs.gd` 的 `LEVEL_FILES` 里登记，
把 `battle.tscn` 的 `level_id` 指过去。

全部**不需要改任何业务代码**。

## 9. 约束

1. 动画 / 贴图 / 转换器 JSON **不进**数据体系（那是资源，不是数据定义）；
2. 防具保持「数组 + 名称匹配」机制，`stage_parts` / `damage_stages` 语义不变；
3. 业务系统不出现 `res://script/data/...` 路径，也不扫数据目录
   （唯二例外：`DataPacks` 里的 `preload`、`battle.tscn` 的 `level_id`）；
4. 删除数据条目前先 `GameData.validate()` 确认没有波次 / 僵尸 / 关卡引用它；
5. **同一事实只维护一份**：不允许再出现"某个数据文件还在但没人读"的幽灵数据；
6. **卡背与图标只在 `CardArt`（`BACKS` / `ICONS`）登记**，卡场景只有
   `scenes/ui/card_base.tscn` 一个；不要为每张卡 / 每个世界新建卡片场景，
   也不要再用"拼路径 + exists()"去找卡面素材。
