class_name ZombieDefinition
extends CharacterDefinition

## 僵尸条目：身份、预制体、防具、**战斗数值**。
##
## 数值以这里为唯一来源 —— 预制体上的组件只保留"能力与结构"，不再写数值。
## 生成时由 `EntityFactory` 把这里的值灌进对应组件（见 _apply_zombie_data）。

@export_group("战斗")

## 最大生命值（本体，不含防具）。**不加随机抖动**。
@export var max_hp: float = 200.0
## 移动速度（**格 / 逻辑秒**）。生成时会乘 0.95~1.05 的随机抖动，
## 避免同一波僵尸完全同步前进。有 Ground 地面层时以动画位移为准，这个只作兜底
## （僵尸现在都走地面驱动，这个值是"动画没配 Ground 时"的速度）。
@export var move_speed_cells: float = 0.27
## 啃食每秒伤害。不加抖动。
@export var attack_dps: float = 100.0
## 啃食距离（**格**）。0.48 格 ≈ 79px（164px 的格子）。
## 换算在生成时做一次（`BattleGrid.cells_to_px`），HitBox 的线段也按它重建。
@export var attack_reach_cells: float = 0.48

@export_group("狂暴（报纸 / 特殊状态）")

## 进入狂暴后的伤害倍率（参考原版 `EnragedDamageScale`）。
## 1.0 = 不变；读报僵尸报纸破碎后由 NewspaperZombie 乘进 Attack.dps。
@export var frenzy_attack_bonus: float = 1.0
## 进入狂暴后的移动速度倍率（参考原版 `EnragedSpeedScale`）。
@export var frenzy_speed_bonus: float = 1.0

## 碎纸过渡（`paper_break`）期间的无敌阈值：
## 无敌帧内累计被挡下的伤害超过这个值 → 无敌帧提前失效，后续伤害照常结算。
@export var paper_break_iframe_cap: float = 1000.0
## 碎纸无敌帧持续时间（秒）。从报纸破碎瞬间开始计时，和动画长度无关。
@export var paper_break_iframe_time: float = 0.25

@export_group("防具")

## 防具 ID 列表。**索引 0 = 最外层**（先挨打），后面的依次往里叠。
## 空数组 = 没有防具；ID 对应 DataPacks.ARMORS 里的防具条目。
@export var armors: Array[StringName] = []

## 砸击伤害（一次性）。0 = 不会砸击。
## 巨人用：动画 method 轨道在 `smash_left` 里调 `Attack.smash_cell()`，
## 值从这张表灌进 AttackComponent，**不在动画资源里写魔数**。
@export var smash_damage: float = 0.0

@export_group("投掷")

## 投掷 / 召唤出来的僵尸 id（**空 = 这个僵尸不会投掷**）。
##
## 巨人用它表达"扔小鬼"：目前没有小鬼美术与数据，所以填普通僵尸。
## **这里只管"扔什么"，不管"什么时候扔"** —— 时机归状态机 + 动画帧
## （`fire` 抬手 / `cannon_fire` 后半段），不写进数据。
## 校验：非空必须指向真实存在的僵尸（`data_validator`）。
@export var throw_zombie_id: StringName = &""

## 被扔出的僵尸落点（列，1 起）。参考原版固定扔到第 3 列。
## 0 = 未配置（ThrowComponent 的兜底值）。
@export var throw_target_column: int = 0

## 投掷血线：本体血量降到这个比例（0~1）时自动投掷一次；0 = 不自动投掷。
## 巨人 = 0.5（原版半血扔小鬼）。
@export var throw_bloodline: float = 0.0

## 只有走到这一列及更左侧才允许自动投掷（参考原版 `col > 4`）。
## 0 = 不限；巨人 = 5。
@export var throw_min_column: int = 0

## 被扔出的僵尸飞行时长（逻辑秒）与抛物线高度（格）。
@export var throw_flight_time: float = 0.5
@export var throw_arc_height_cells: float = 1.0

@export_group("身体阶段（断臂 / 掉头）")
## 进入本阶段时隐藏的部件 / 掉下一片。按 threshold **从高到低**配置。
## 例：0.66 断臂、0.33 掉头。部件名是美术树里的节点名。
@export var body_stages: Array[BodyStage] = []

## 掉头（最后一段身体阶段）后是否进入**临界流血**直到死亡。
## 原版普通僵尸会流血到死；巨人不会（半血只扔小鬼），所以巨人填 false。
@export var bleeds: bool = true

@export_group("布阵")

## 从右侧入场时的额外延迟，用于波次错峰。
@export var spawn_delay: float = 0.0

@export_group("音效")

## 开始啃食音效 id。对应参考实现 `Zombie.playEat()` 的咀嚼音（原版按口节流）。
## 空 = 不播。资源放 `res://assets/audio/sfx/<id>.wav|ogg|mp3`。
@export var eat_sfx: StringName = &""

## 死亡音效 id。空 = 不播。
@export var die_sfx: StringName = &""
