class_name PlantDefinition
extends CharacterDefinition

## 植物**实体**条目：身份、预制体、**战斗数值**。
##
## 数值以这里为唯一来源 —— 预制体上的组件只保留"能力与结构"，不再写数值。
## 生成时由 `EntityFactory` 把这里的值灌进对应组件（见 _apply_plant_data）。
##
## 只对**存在对应组件**的植物生效：
##   没有 Fire 组件的植物，fire_* 字段就是死的（不报错、不使用）；
##   没有 Produce 组件的同理。
##
## **卡片属性不在这里**：花多少阳光、冷却多久、卡背、卡面图标属于
## `CardDefinition`（见 card_definition.gd）。二者按 id 关联。

@export_group("战斗")

## 最大生命值。**不加随机抖动**（确定值）。
@export var max_hp: float = 300.0

@export_group("开火（需要 Fire 组件）")

## 开火间隔（逻辑秒）。生成时通过 `EntityBase.rate` 抖动，避免同批植物齐射。
@export var fire_interval: float = 1.4
## 每轮开火间隔的**随机附加**（0~该值，逻辑秒）。对齐 Gardendless
## `ShootIntervalAdditional`：实际间隔 = `fire_interval + rand() * fire_interval_extra`。
@export var fire_interval_extra: float = 0.0
## 射程（格），0 = 整行。不加抖动。
@export var fire_range_cells: int = 0
## 发射的投射物 id（对应 DataPacks.PROJECTILES）。
## **伤害不在这里**：打多少由子弹数据（ProjectileDefinition.damage）决定。
@export var projectile_id: StringName = &"pea"

@export_group("发射方式（怎么飞，属于攻击方）")

## 这一发怎么飞：直线 / 抛物线。
##
## **轨迹参数属于植物（攻击方式），不属于子弹**：对照 pvz2逆向结论/文档/09
## （`NormalProjectileTimeOfFlight` / `NormalProjectileLobHeight` 都注册在
## PlantPropertySheet 上，发射时一次写进弹丸，飞行途中不改）。同一颗子弹
## 既能被直线打出去，也能被投手抛出去 —— 见 `ProjectileLaunch`。
@export var motion: ProjectileDefinition.Motion = ProjectileDefinition.Motion.STRAIGHT
## ARC：飞到前方几格落地（抛物线显示曲线，不参与命中）。
@export var arc_range_cells: float = 6.0
## ARC：肉眼可见的弧顶高度（像素）。原版是 `4t(1-t)` 的参数曲线，没有重力/初速度。
@export var arc_height: float = 160.0
## ARC：飞行时长（逻辑秒），落点在这一刻结算。
@export var arc_time: float = 1.1
## 命中是否限定本行。投手按行号 + x 打，默认 true。
@export var same_lane_only: bool = true
## ARC 专用：发射时按本行最靠前的僵尸算落点（投手预测）。
@export var predict_landing: bool = false

@export_group("产出（需要 Produce 组件）")

## 产出间隔（逻辑秒）。生成时会乘 0.95~1.05 的随机抖动，避免向日葵同步吐阳光。
@export var produce_interval: float = 9.0
## 每轮产出间隔的**随机附加**（0~该值，逻辑秒）。对齐 Gardendless
## `ProduceIntervalAdditional`（向日葵 1.5）。
@export var produce_interval_extra: float = 0.0
## 种下后**首次产出**的等待（逻辑秒）。对齐 Gardendless `ProduceCountdownStart`
## （向日葵 5 秒）；0 = 立刻产。取代原先「等满一个产出周期」的做法。
@export var produce_start_delay: float = 0.0
## 首次产出等待的**随机附加**（0~该值，逻辑秒）。对齐
## `ProduceCountdownStartAdditional`（向日葵 5 秒）。
@export var produce_start_delay_extra: float = 0.0
## 每个产出口一次的阳光价值。不加抖动。
@export var produce_amount: int = 50

@export_group("叶绿素大招（PvZ2 官方：计数爆发 / 时长火力，内联输出）")

## 一次大招内联输出几次。对齐 PvZ2 `PlantProps.PlantfoodPeaCount`（豌豆 = 60）：
## 射手/投手 = 发几颗，产出植物 = 产几次阳光。0 = 不支持大招（不消耗资源）。
@export var plantfood_count: int = 0
## 这些输出在多长时间内打完（逻辑秒）。对齐 `PlantfoodTime`（向日葵 = 3）。
## 单次间隔 = plantfood_time / ceil(plantfood_count / plantfood_per_shot)，
## 由 ctx 逻辑时钟推进（暂停冻结、倍速同步）。
@export var plantfood_time: float = 2.0

## 一次内联输出生成几个单位。默认 1（PvZ2 豌豆大招是一次一颗、2 秒内均匀撒完 60 颗）；
## `plantfood_count` 表示**总单位数**（豌豆 = 60 颗），不是组数。
@export var plantfood_per_shot: int = 1

## 直线射手：每颗的**纵向随机半幅**（格）。对应 Gardendless `_shoot` 的
## `heightOffset = 15 - 30*Math.random()`（±15px）。
## **单位是真的"格"**：本项目格宽 164px（`StageDefinition.cell_size.x`），
## ±15px 就是 15/164 ≈ 0.092 格。别按 68px 小格换算 —— 那会放大 2.4 倍。
## 产出植物用它临时放大阳光落点散布。0 = 不散。
@export var plantfood_spread_cells: float = 0.0

## 直线射手：每颗的**速度随机半幅**（比例）。0.19 = ±19%，
## 对应 Gardendless `speedOffset = 3*Math.random() - 1.5`（8 ± 1.5 px/帧）。
@export var plantfood_speed_jitter: float = 0.0

## 抛投：大招对**全场每个可打目标各投一颗**（发数由目标数决定，
## 忽略 plantfood_count）。对应 Gardendless `CabbagePult.foodLob()`：
## 遍历 ZombiePool / TombPool 的全局池。false = 按 plantfood_count 轮转。
@export var plantfood_all_targets: bool = false

## 大招专用子弹 id。空 = 沿用普通 projectile_id。
## 对应 Gardendless：普通卷心菜 40 伤害，大招 `cabbage_pf` = 300 伤害 + CabbageMega 美术。
@export var plantfood_projectile_id: StringName = &""

@export_group("近战（需要 Punch 组件）")

## 两拳之间的间隔（逻辑秒）。对齐 Gardendless `AttackInterval`（菜问 0.3）。
@export var punch_interval: float = 0.0

## 轻拳伤害（直拳）。
@export var punch_damage: float = 0.0

## 重拳伤害（上勾拳）。目标**剩余血（本体 + 防具）**低于这个值才换上勾拳收尾。
@export var punch_damage_heavy: float = 0.0

## 重拳击退距离（格）。0 = 不击退。
@export var punch_knockback_cells: float = 0.0

@export_group("大招：近战范围连打")

## 开大时**每一拳**对范围内每个目标的伤害（菜问 60）。
@export var plantfood_damage: float = 0.0

## 开大范围：本行上下各几行（1 = 上中下三行）。横向仍由 HitBox 的矩形决定。
@export var plantfood_rows: int = 1

@export_group("损伤阶段（会裂开的植物）")

## 损伤点阈值，**从高到低**（比例，1.0 = 完好），一个值 = 一个档位。
## [1.0, 0.75, 0.5, 0.25] → 4 个损伤点：
##   0 档 (100~75%) 完好 / 1 档 (75~50%) / 2 档 (50~25%) / 3 档 (25~0%)。
## **只写比例，不写动画名**的档位约定见 `damage_anims`；没有多档表现的植物保持 [1.0]。
## 判据是**本体**血量比例（装甲算另一条血条，走 `armors`）。
@export var damage_stages: Array[float] = [1.0]

## 1 档及以后每档播的动画名，与 `damage_stages` 的 1..N 档一一对应。
## 例：damage_stages 有 4 档 → damage_anims = ["damage", "damage2", "damage3"]。
@export var damage_anims: Array[StringName] = []

## 0 档（完好）待机时**随机轮流**播放的动画池。空 = 用状态机的 idle。
## 例：["idle", "idle2"] → 一次播完换另一个，看起来像"随机换姿势"。
@export var idle_anims: Array[StringName] = [&"idle"]

@export_group("装甲（防具层）")

## 这株植物可以挂的防具 id（见 `armors/armors_all.gd`），索引 0 = 最外层。
## 空 = 没有装甲。**填了也不会自动装上** —— 要不要开局就穿看 `armor_on_food`。
@export var armors: Array[StringName] = []

## 装甲由**叶绿素大招**装配（坚果：开大才戴上铁甲，之后常驻直到被打碎）。
## true = 出生不装（ArmorComponent 跳过自动 setup），大招开始时 grant 一次。
@export var armor_on_food: bool = false

@export_group("一次性爆炸（土豆地雷）")

## 埋下后到「出土、可被僵尸触发」的等待（逻辑秒）。0 = 立即武装。
## 对齐 Gardendless `PotatoMineProps.ChargeTime`（14）。
@export var arm_time: float = 0.0

## 接触爆炸对本行判定范围内每个僵尸造成的伤害。0 = 不爆炸。
## 范围本身在预制体 HitBox 的矩形里，不在这里存第二份。
## 对齐 Gardendless `PotatoMineProps.Damage`（1800）。
@export var blast_damage: float = 0.0

@export_group("音效")

## 普攻开火/投掷音效的注册表键名（sfx_all.gd）。空 = 不播。
## 资源 / 音量 / 冷却都在注册表；这里只说"用哪条"。
@export var fire_sfx: StringName = &""

## 叶绿素大招开始音效的注册表键名。空 = 不播。
@export var food_sfx: StringName = &""

## 近战**直拳**音效（菜问这类）的注册表键名。空 = 不播。
@export var punch_sfx: StringName = &""

## 近战**上勾拳 / 重拳**音效的注册表键名。空 = 不播。
@export var punch_sfx_heavy: StringName = &""
