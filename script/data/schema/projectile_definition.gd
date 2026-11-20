class_name ProjectileDefinition
extends GameDefinition

## 子弹**自身**的数据：伤害 / 速度 / 伤害类型 / 命中 / 表现。
##
## **不含"怎么飞"**。同一颗 `pea` 应该既能被豌豆射手直线打出去，也能被卷心菜抛出去；
## 把 motion 写进子弹数据，就逼出"投掷的豌豆"这种只为换轨迹而存在的重复条目。
##
## 直线还是抛物线属于"**这一发怎么发射**"，由发射方（组件 / 角色）通过
## `ProjectileLaunch` 决定，见 script/battle/projectile_launch.gd。

## 飞行方式枚举。枚举留在这里（它是子弹的飞行概念），但**不是数据字段**。
enum Motion {
	STRAIGHT = 0,   ## 直线（豌豆、寒冰）
	ARC = 1,        ## 抛物线 / 贝塞尔（卷心菜、玉米、西瓜）
}

@export var damage: float = 20.0
## 飞行速度（**格 / 逻辑秒**）。2.4 格/秒 ≈ 394px/s（164px 的格子）。
## 用格而不是像素：换分辨率 / 改 cell_size 时子弹不会突然变慢或变快。
@export var speed_cells: float = 2.4
@export var kind: GameEnums.DamageKind = GameEnums.DamageKind.NORMAL

@export_group("表现")

## 子弹场景（scenes/bullet/<id>.tscn）。
## 视觉与碰撞形状都在场景里摆（和角色一个模式：场景管美术与碰撞，数据管数值），
## 每种子弹一个场景、一个对象池。
@export var scene: PackedScene = null

## 自旋速度（**度 / 逻辑秒**）。0 = 不自旋（豌豆这类有明确朝向的弹）。
## **表现属性归子弹自己**：卷心菜不管被谁发射出去都该翻滚，与"怎么飞"
## （直线 / 抛物线，归发射方）无关。只旋转视觉（Sprite 子节点），
## 玩法锚点（根节点）与命中形状不动 —— 圆形命中盒转它没有意义。
@export var spin_speed: float = 0.0

## **相对子弹预制体原生尺寸的倍率**（1 = 原样）。子弹没有骨骼/命中分离：
## 同一个倍率同时写**视觉容器 `Art.scale`** 和 **`CircleShape2D.radius`**。
## 注意：不是缩放 HitBox 节点（Godot 不支持缩放碰撞形状）；HitBox 保持在根节点，
## 与 Art 同级，只改 shape 的实际半径。
## 例：巨卷心菜 1.7（原版碰撞 16.2 → 28，视觉同步放大）。
@export var visual_scale: float = 1.0

@export_group("命中")

## 是否穿透（命中后不消失）。
@export var pierce: bool = false

## 这一发能落到哪些防具槽（`GameEnums.ArmorFlag` 的 BODY / SHIELD / HELM 位）。
##
## 默认三槽全开 = 按 `armors` 顺序从最外层吃起（豌豆打铁门先打门）。
## **抛射物（投手）填 `GameEnums.ARMOR_SLOT_LOB`**：去掉 SHIELD 位，
## 越过手持盾（铁门 / 报纸 / 梯子）直接打头盔和本体 —— 这是"投手打不到铁门"
## 的唯一判据，写在子弹数据上（同 P01 的 `damageFlags`），**与防具材质无关**。
@export var armor_slots: int = GameEnums.ARMOR_SLOT_MASK

@export_group("音效")

## 命中音效。**直接在 projectiles_all.gd 的行里给 preload(...)**，
## create_entries 会包成 AudioDefinition。null = 不播。
@export var hit_sfx: AudioDefinition = null

## 破碎/消失音效。同样是行内 preload；命中销毁、超时回收时播。
## 子弹有破碎动画时，动画和这条音效一起触发。
@export var break_sfx: AudioDefinition = null

@export_group("存活")
## 最长飞行时长（逻辑秒），到点无条件回收（无论是否还在草坪内）。
## 以前是"飞出草坪右缘 + 1 格就消失"——测试时（比如用指令栏种一株豌豆、
## 场上还没有僵尸）子弹刚出草坪就没了，弹道看不全。改成时间制：
## 出草坪后继续飞，直到超时或命中，方便在编辑器/指令栏里直接量弹道。
@export var max_flight_time: float = 8.0

@export_group("冰冻（kind = ICE 时的附带效果）")

## 命中后给目标挂多久减速（逻辑秒）。0 = 不减速。
## 对齐 PvZ_HE：冰豌豆子弹的配置里就带着 Frozen/IceSpeedDown 的时长参数，
## 命中时挂 buff，而不是让子弹类自己实现减速逻辑。
@export var chill_time: float = 0.0
## 减速期间的表观速率倍率（0.5 = 半速）。动作整体变慢（动画/位移/啃咬一起）。
@export var chill_move_mult: float = 0.5
