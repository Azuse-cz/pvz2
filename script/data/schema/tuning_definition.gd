class_name TuningDefinition
extends GameDefinition

## **全局调参表**：跨单位共享的玩法数值。
##
## 分工（这是"数值只在一处"的边界，别搞反）：
##   - **单位自己的**数值 → 各域的表：`plants_all`（血量/射速/产出）、
##     `zombies_all`（血量/速度/啃食）、`projectiles_all`（伤害/速度）、
##     `armors_all`（护甲血量/阶段）、`cards_all`（花费/冷却）、
##     `data/levels/<世界>/<关卡>.json`（初始阳光/波次）；
##   - **所有单位共用的**数值 → 本表（阳光经济、掉落碎片物理、场外规则…）。
##
## 这里**不放**：格位/相机/贴图尺寸（那是场景布局与美术）、动画时长（那是美术）、
## 手感/调试用的工程阈值（如物理帧热身、z 层窗口，那些是架构常量）。
##
## 读取：`GameData.tuning`（加载期只取一次；运行时可写，方便测试/调试覆盖）。

@export_group("阳光经济")

## 一颗小阳光的默认价值（PvZ2 同人的基数是 50）。
## 向日葵产出的价值另有 `plants_all` 的 `produce_amount`；天降**不传值**，由这里兜底。
@export var sun_value: int = 50
## 阳光落地后能待多久（逻辑秒）就过期。
@export var sun_lifetime: float = 8.0
## 过期淡出时长（逻辑秒）。
@export var sun_fade_time: float = 0.6
## 被点中后飞向 HUD 图标的时长（逻辑秒）。
@export var sun_fly_duration: float = 0.45

@export_group("天降阳光")

## 天降间隔（逻辑秒）。只有关卡 JSON 的 modules 启用 sun_rain 才有天降。
@export var sun_rain_interval: float = 9.0
## 下落速度（像素/逻辑秒）。起点在画面外（-840），太慢会飘半天。
@export var sun_rain_fall_speed: float = 400.0
## 出生高度（屏幕上方之外）。
@export var sun_rain_spawn_y: float = -840.0
## 落点距草坪左右边缘的内边距（像素）。
@export var sun_rain_margin: float = 60.0

@export_group("阳光演出")

## 从产出口弹到地面的弧顶高度（像素）。**不是数据字段**，是所有产出共用的手感。
@export var sun_pop_height: float = 130.0
## 弹出飞到落点的时长（逻辑秒）。
@export var sun_pop_duration: float = 0.7
## 落点相对产出口的左右散布（像素）。
@export var sun_scatter: float = 60.0

@export_group("掉落碎片（断臂/掉头/碎防具）")

@export var drop_gravity: float = 2600.0
@export var drop_bounce: float = 0.45
@export var drop_friction: float = 0.72
@export var drop_angular_damp: float = 0.9
## 落地竖直速度低于它就算落定（不再弹）。
@export var drop_min_bounce_speed: float = 100.0
@export var drop_fade_time: float = 0.35
@export var drop_lifetime: float = 6.0

## 横向初速 = max(base + per_damage × 这一击的伤害, min) × 击杀倍率 × (1 ± jitter)。
## **按伤害绝对值**而不是血量比例；上限已解除（爆炸/重击该崩多远就崩多远）。
@export var drop_vx_base: float = 90.0
@export var drop_vx_per_damage: float = 1.37
@export var drop_vx_min: float = 90.0
@export var drop_vx_jitter: float = 0.06
## 落点距离上限（px）。0 = 不限制（旧行为）。见 `DropPiece._apply_impulse()`。
@export var drop_dist_max_px: float = 700.0

## 灰烬 / 爆炸类击杀的掉落初速倍率（土豆地雷等）。
@export var drop_ash_mult: float = 1.5
## 灰烬爆炸的**纵向**倍率：等比抬高行顶天花板，碎片往上炸飞一点（比上勾拳克制）。
@export var drop_ash_vertical_mult: float = 1.5
## 菜问上勾拳击杀时，头部掉落的纵向空间倍率（飞得更高）。
@export var drop_uppercut_head_mult: float = 2.2

## 自转速度 = base_spin × clamp(伤害 × spin_per_damage, spin_min, spin_max)。
@export var drop_base_spin: float = 7.0
@export var drop_spin_per_damage: float = 0.005
@export var drop_spin_min: float = 0.4
@export var drop_spin_max: float = 3.0

## 碎片出生点相对部件锚点的偏移（僵尸朝左走，所以向右＝向后崩）。
@export var drop_launch_offset: Vector2 = Vector2(18.0, -4.0)

@export_group("临界（掉头）")

## 临界（掉头）僵尸的持续掉血速率：每秒流掉**最大血量**的比例（0.25 = 25%/秒）。
## 血量跌破掉头阈值后开始流血，直到死亡；啃咬同时不再造成伤害。
@export var crit_bleed_ratio: float = 0.25

@export_group("抛投落点")

## 抛投弹飞行中终点向锁定目标修正的**累计上限**（格）。
## 参考 PVZ-Godot dream 的 max_diff_x（200px ≈ 1.2 格）：目标从瞄准时刻起
## 累计移动超过这个距离，终点冻结不再修正 —— 落地时查不到活的 HurtBox
## 就空抛。0 = 永远修正（不设上限）。
@export var lob_track_max_diff_cells: float = 1.25

@export_group("小推车")

## 小推车行驶速度（格/逻辑秒）。数值只在这里 —— 实体/预制体不留默认值。
@export var mower_speed_cells: float = 2.0
## 越过草坪右缘这么多像素后回收。
@export var mower_despawn_pad_px: float = 120.0
## 碾压伤害（穿透护甲，实际效果 = 即死）。
@export var mower_smash_damage: float = 9999.0
## 入场动画：从待命位左侧滑入的距离（像素；0 = 关闭滑入）。
@export var mower_entry_slide_px: float = 100.0
## 入场滑入时长（逻辑秒）。
@export var mower_entry_time: float = 0.5
## 相邻两行的入场间隔（逻辑秒，倒序入场；0 = 同时入场）。
@export var mower_entry_stagger: float = 0.08

@export_group("场外规则")

## 僵尸在草坪外（还没进场）时的移动动画倍率。走上草坪立刻回 1.0。
@export var off_lawn_speed_boost: float = 2.0
## 没有配 ZombieSpawnPoint 时，出生点 = 草坪右缘 + 这个值（像素）。
@export var spawn_padding_x: float = 40.0
## 投射物允许飞出的距离：草坪右缘 / 最右出生点里更右的那个 + 这么多格。
@export var field_right_padding_cells: float = 1.0

@export_group("叶绿素库存（大招数值按植物配在 plants_all.gd）")

## 开局发几个叶绿素（图标暂用色块占位，后续换正式资源）。
@export var plantfood_start: int = 2
## 库存上限。对齐 PvZ2 同人 `PlantFoodCount.maxCount = 3`：满了掉落物不可收集，
## 防止无限囤积。`plantfood_start` 也会被夹到这个上限。
@export var plantfood_max: int = 3
## 大招"打几发 / 打多久"不再放全局表：按植物配在 PlantDefinition.plantfood_*，
## 对齐 PvZ2 官方 `PlantProps.PlantfoodPeaCount / PlantfoodTime` 的数据分层。

@export_group("植物大招特效序列")

## 叶绿素 on/off 起收招片段的播放倍率（<1 = 放慢、更有存在感）。正片倍率按片段长度/逻辑时长自动算。
@export var plantfood_transition_rate: float = 0.7
## on 段的**最短可感知时长**（逻辑秒）。0 = 关闭兜底（只用上面的倍率）。
## 为什么需要它：烘焙出来的 `plantfood_on` 片段可能只有几帧（菜问 7 帧 = 0.233 s），
## 0.7 倍速下也只有 0.33 s，玩家报的是"on 缺失、直接进正片"。
## 兜底只**放慢**（不会加速），并且仍然以"on 播完的回调"为唯一出口。
@export var plantfood_on_min_time: float = 0.45
## on 段的**最长**时长（逻辑秒）。0 = 不封顶。
## 有了 XFL 直烘之后 on 片段可能很长（菜问 30 帧 = 1.0 s），再按 0.7 倍速放慢会演成
## 1.44 s，起手比正片还拖。封顶后倍率可以 >1（把长片段压进 0.6 s），节奏按"总时长"控制。
@export var plantfood_on_max_time: float = 0.6
## 只有 plantfood 的植物（没有 plantfood_on/off）：大招特效 on 播多久后切到循环。
## 有 plantfood_on 的植物不用这个值，直接跟随植物 on 动画。
@export var plantfood_fx_on_time: float = 0.23
## 只有 plantfood 的植物：大招特效 off 的固定显示时长（逻辑秒）。
@export var plantfood_fx_off_time: float = 0.27

@export_group("叶绿素掉落物（随机游走）")

## 基础移动速度（像素 / 逻辑秒）；每次改向乘 0.75~1.30 的随机因子。
@export var plantfood_wander_speed: float = 90.0
## 平均多久换一次方向（逻辑秒）；实际每次乘 0.7~1.4 的随机因子。
@export var plantfood_wander_turn_time: float = 1.2
## 上下浮动幅度（像素）。只叠加在根节点位置，不改美术层 Point / anim。
@export var plantfood_wander_bob_height: float = 10.0
## 上下浮动的角频率（弧度 / 逻辑秒）。
@export var plantfood_wander_bob_speed: float = 2.4
## 活动范围相对草坪 / 预览矩形向内收的像素，避免贴边。
@export var plantfood_wander_edge_margin_px: float = 64.0

@export_group("叶绿素掉落物（收集）")

## 点击收集半径（世界像素）。掉落物本体只负责游走与特效，
## 点选距离判定由 PlantFoodField 读这个值；库存满时点它不收（原地保留）。
@export var plantfood_collect_radius: float = 90.0
## 叶绿素掉落物寿命（逻辑秒）。落地后这么久没被收集就淡出消失。
@export var plantfood_lifetime: float = 12.0
## 过期淡出时长（逻辑秒）。
@export var plantfood_fade_time: float = 0.6

@export_group("掉落物警示（阳光 / 叶绿素）")

## 剩余多少逻辑秒进入"快消失"警示（开始闪烁）。
@export var drop_warn_time: float = 3.0
## 刚进入警示时的闪烁频率（Hz）。
@export var drop_blink_hz_min: float = 3.0
## 即将消失时的闪烁频率（Hz）；剩余时间越少越接近它。
@export var drop_blink_hz_max: float = 8.0

@export_group("铲子（手持提示动效）")

## 每次「突突」向前推多远（像素）。
@export var shovel_hint_distance_px: float = 14.0
## 一个循环的长度（秒）；里面会均匀排 pulses 次推拉。
@export var shovel_hint_cycle_time: float = 1.3
## 每周期推拉几次（2 = 突突，3 = 突突突）。
@export var shovel_hint_pulses: int = 2
## 推拉方向（度）；180° = 朝铲头方向（左）。
@export var shovel_hint_dir_deg: float = 180.0
## 推到最远时铲子轻微摆动的角度（度），0 = 不摆。
@export var shovel_hint_tilt_deg: float = 5.0

@export_group("铲子（铲除弧线挥动）")

## 弧线扫过的角度 n°（本轮视觉待调；指令栏 `shovel <角度>` 可实时覆盖）。
@export var shovel_swing_arc_deg: float = 70.0
## 弧线半径（像素）。
@export var shovel_swing_radius_px: float = 96.0
## 一次挥动时长（秒）。
@export var shovel_swing_duration: float = 0.42
## 起始极角（度），决定弧线从哪个方向开始扫。
## 90° = 圆心落在点击点「正上方」，角度增大 → 铲子往左上扫（把植物铲起来）；
## -90° 圆心在正下方、角度增大 → 往右下压过去，看起来像「拍」（已弃用）。
@export var shovel_swing_start_deg: float = 90.0
## 一次挥铲里铲尖再转多少度（0 = 全程保持同一朝向；60 = 扎进去后挑起来）。
## 给负值 = 反向自转（「拖着铲」而不是「领着铲」）。
@export var shovel_swing_blade_spin_deg: float = 60.0

@export_group("铲子（铲尖朝向）")

## 铲尖朝向（度）。坐标：**铲尖朝上 = 0°，顺时针为正**
## （90 = 朝右、180 = 朝下、-90 = 朝左、-137 ≈ 朝左下）。
## 手持图标与挥铲演出共用这一个基准；觉得偏了直接改数，不跟网格联动。
@export var shovel_blade_deg: float = -137.0

@export_group("音频槽位（id 指向 audio 注册表）")

## 开场「好…准备…开始！」三段字幕各自的音效 id（按字幕 index 取）。
## 项目目前只有 SoundReady1 / SoundReady2 两个 ogg，所以「好」「准备」共用 `ready`
## 各触发一次；补了第三段资源后把这里换成三个不同 id 即可，不用改 `battle.gd`。
@export var intro_sfx: Array[StringName] = []
## 主菜单 / 选关地图的 BGM id；空 = 不播。
@export var menu_music: StringName = &""
@export var world_map_music: StringName = &""

## UI 音效槽位：只填 sfx_all.gd 的语义 id，空 = 不播。
## 这些键名集中在这里，UI 代码不再出现音频 id 字面量。
@export var start_game_sfx: StringName = &""
@export var speed_on_sfx: StringName = &""
@export var speed_off_sfx: StringName = &""
@export var shovel_pick_sfx: StringName = &""
@export var card_on_sfx: StringName = &""
@export var card_off_sfx: StringName = &""
@export var card_fail_sfx: StringName = &""
@export var sun_collect_sfx: StringName = &""
