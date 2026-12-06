class_name ZombieVisualBatch
extends RefCounted

## 僵尸视觉批量推进。
##
## 要解决的问题（实测依据见 `docs/reports/PERF_TASKPACK_ROUND3_20261129.md` 与
## `docs/reports/PERF_TASKPACK_ROUND4_20261129.md`）：
## 1000 单位时 `visual` 组件每单位每 tick 实测 **21.1 µs**（占 tick 的 54%），
## 而它真正做的事只有"推进动画时钟 → 算帧号 → 采样根运动 → 写一个实例"。
## 21µs 里绝大部分不是数学，而是**逐单位的守卫链**：
## `tick()` → `_sa`/`_gpu_can_skip_ap()` → `_tick_gpu()`（gpu_anim / 数据解析 / 层指针 /
## 状态缓存 / `_set_art_hidden` / standalone 分支）→ `push()`（字典查 UnitRef / 读 z /
## 变体 key 比较 / `frames` 数组拆包）→ 三次 `PerfProbe` 开关。
##
## 两种执行模式（`mode`）：
##
## - `MODE_SOA`（生产默认）：**每个字段摊进一个数组**，整个 tick 只有三段循环 ——
##   准入（判可批 + 填数组）、推进（纯数组算术 + 两次 MultiMesh 写）、回写。
##   这是 WOC「实体状态拆结构体 + 按阶段遍历所有实体」在 GDScript 里的等价物：
##   代价是**字段级耦合**（本类直接读写 `VisualComponent` 的 `_sa_*` 字段和
##   `GpuUnitAnim.UnitRef` 的 `mm/idx`），换掉的是每单位十几次方法调用与字典查找。
##   用户已明确"以可读换性能"，这条耦合是显式决策，不是失手。
## - `MODE_CALL`：逐单位 `tick_batched()`（M2 之前的实现，保留作 A/B 对照）。
##
## 分工：`VisualComponent` 回答"这个单位的视觉怎么推进"，本类回答"一批单位怎么一起推进"。
## 两者独立开关，可以单独 A/B。
##
## 所有权与安全边界（**没变**）：
## - 玩法状态仍在 `VisualComponent` 自己的字段里（`_sa_time` / `_sa_frame` / `_last_tint`）；
##   SoA 数组只是这些字段的**临时影像**，每 tick 准入时从组件读、推进时写回组件，
##   所以"同一 tick 内两侧读到的是同一个值"，不存在两份可写真相。
## - 任何一条前提不满足（换动画、受击闪白、有方法事件、非循环、变体脏、已脱槽、
##   z 变了需要换槽）就**当帧退回** `VisualComponent.tick()` 原路径，行为与改动前一致。
## - 关闭时（`set_enabled(false)`）会把所有驱动标记清空，保证 `tick()` 不会被永久挡住。

const MODE_CALL := 0
## 生产默认：SoA 数组批。
const MODE_SOA := 1

## 生产默认值（改这一处即可整体回退到逐单位调用）。
const DEFAULT_ENABLED := true
const DEFAULT_MODE := MODE_SOA

## 是否启用（调试 / 压测工具可临时切换）。
var enabled: bool = DEFAULT_ENABLED

static var mode: int = DEFAULT_MODE

## T31 实验开关：`false` = 按名单顺序遍历；`true` = 按 GPU 槽位（MultiMesh）连续遍历。
## 只改访问顺序，不改任何写入语义。**只对 `MODE_CALL` 生效**（SoA 恒按名单顺序）。
static var slot_major: bool = false

var _ctx: BattleContext = null
var _roster: ZombieRoster = null

## 诊断：上一 tick 真正走批量路径的单位数 / 退回原路径的单位数。
var batched_last: int = 0
var fallback_last: int = 0
## 上一 tick 真正挪动了位置的僵尸数（含接管行走的单位）。
##
## 用途：`refresh_zombie_depth()` 只在这批单位**一个都没动**且名单长度没变时整段跳过 ——
## 站位没变，行内 x 次序就不可能变，排名/z 都不用重算。
## 500 只全部啃食时这是每 tick 0.6 ms、1000 只时 1.2 ms 的纯浪费。
var moved_last: int = 0
## 本 tick 是否做"全量视觉校验"（见 `_verify` 里的说明：每 2 tick 一次）。
var full_verify: bool = true

# ------------------------------------------------------------------
# SoA 数组（按"本 tick 可批单位"紧凑排列，下标 0.._n-1）
# ------------------------------------------------------------------
#
# 分组原则：**常量 vs 每 tick 变**。
# 常量组在准入时填一次（本 tick 内不变），推进循环只读；
# 每 tick 变的只有 `_time`（时钟）、`_custom`（上次写进 GPU 的帧号+tint）。
var _n: int = 0
## 组件引用（回写字段 / 读 tint / 读 motion_scale 用）。
## **这些数组一律不定成 TypedArray**（`Array[VisualComponent]` / `Array[MultiMesh]` /
## `Array[Node2D]` …）。原因：它们长期持有实体的子节点引用，而实体被
## `queue_free()` 之后引用会失效。TypedArray 在赋值时做继承校验 ——
## debug 构建只警告，**release 构建直接拒绝赋值**
## （`Attempted to set an object of type 'Object' into a TypedArray, which does not
## inherit from 'Node2D'`），于是 `_drop()` 的尾交换被静默跳过、数组错位，
## 1000 单位档直接在 `_setup()` 阶段中断。
## 无类型 `Array` 允许存/取失效引用；正确性由 `_verify()` 的 `is_instance_valid`
## 与 `release_all()` 的清空保证。
var _vis: Array = []
## 槽的 MultiMesh 与实例下标（由 `GpuUnitAnim.UnitRef` 在准入时取出）。
var _mm: Array = []
var _idx: PackedInt32Array = PackedInt32Array()
## 准入时的宿主 z（判定"这一 tick 有没有换槽"）。
var _z: PackedInt32Array = PackedInt32Array()
## 动画时钟（秒；与 `VisualComponent._sa_time` 逐 tick 同步）。
##
## **必须是 64 位**：`_sa_time` 是 GDScript 的 64 位 float，逐 tick 累加；用
## `PackedFloat32Array` 会在每次存取时截断到 32 位，120 tick 后与单个 double 的
## 累积结果差到 1e-7 量级（实测：`1.09466570815` vs `1.09466564921`），
## 在帧边界上会偶尔差一帧。逐位对拍由 `tools/_perf_m2_equiv.tscn` 守着。
var _time: PackedFloat64Array = PackedFloat64Array()
## 动画循环长度（秒）。
var _flen: PackedFloat64Array = PackedFloat64Array()
## 动画帧率。同样是 64 位：`fps` 参与 `int(t × fps)`，32 位会在边界上偏一帧。
var _fps: PackedFloat64Array = PackedFloat64Array()
## 槽内帧区间起点与帧数（来自 `UnitRef.start/count`）。
var _fbase: PackedInt32Array = PackedInt32Array()
var _fcount: PackedInt32Array = PackedInt32Array()
## 实例缩放（`visual.visual_scale`）。
var _scale: PackedFloat32Array = PackedFloat32Array()
## 根运动节点与它当前动画的逐帧位移样本。
var _gnode: Array = []
var _gpts: Array = []
var _gn: PackedInt32Array = PackedInt32Array()
## 上一次写进 GPU 的 custom（帧号 + tint），用来跳过无变化的写入。
var _custom: PackedColorArray = PackedColorArray()
## `visual.time_scale × visual.speed_boost`（M6）。
##
## 推进循环里每单位要算 `motion_scale() = time_scale × speed_boost × host.motion_rate()`。
## 前两项是"半常量"：`time_scale` 出生时定死（工厂的 0.95~1.05 抖动），`speed_boost`
## 只在跨草坪线那一次变。把它们摊进数组后，循环里只剩 `host.motion_rate()` 一次调用
## ＋两次数组读。`speed_boost` 的变化由 `_verify` 检测（变了就 drop，下一 tick 重填）。
var _tsb: PackedFloat64Array = PackedFloat64Array()
var _boost_seen: PackedFloat64Array = PackedFloat64Array()
## 该单位的 `BuffComponent`（准入时从 `z.buffs` 取，**不经 `host` 强转**）。
##
## 作用：判定"这个单位现在有没有活跃 buff"。`BuffComponent` 空表时会把
## `enabled` 置 false（`buff_component.gd` 的 `tick()` 末尾），所以
## `enabled == false` ⟺ 无 buff ⟺ `motion_rate() == 1.0`。
##
## 有了这一条，推进循环里就不用每单位调 `host.motion_rate() → buffs.move_multiplier()`：
## 无 buff 单位的 `ms` 直接等于 `_tsb[i]`（已含 `time_scale × speed_boost`）。
## 有 buff 的单位交给原路径（它们本来就会走 `tick_batched` 的完整语义）。
var _buffs: Array = []
## 当前帧号与"当前实际 tint"（含冰冻染色）。
##
## **推进循环不再写回组件字段**：原来每 tick 每单位要写 `_sa_time` / `_gpu_time` /
## `_sa_frame` / `_last_tint` 四个字段（4 × 118 ns），而它们只在"这个单位退出批次"
## 或"别人要读"时才有意义。现在只更新数组，`_drop()` 时一次性回写 ——
## 这样 `_advance` 里就只剩数组运算和两次 MultiMesh 写，为搬到 C# 做准备。
var _frame: PackedInt32Array = PackedInt32Array()
var _tint_cur: PackedColorArray = PackedColorArray()
## 槽记录引用：写 custom 时要同步 `UnitRef.frame/tint`（它是"上次写进 GPU 的值"，
## `GpuUnitAnim._rewrite_instance()` 在尾交换/扩容时读它把旧单位重画一遍）。
## **不维护它就会失步**：SoA 路径不调 `push()`，而 `push()` 是唯一更新这两个字段的地方。
var _uref: Array = []
## 准入时该单位正在播的动画名（校验"有没有换动画"用，StringName 比较不分配）。
var _anim: Array[StringName] = []
## 当前动画是不是**循环**（1 = 循环）。
##
## 一次性动作（巨人 eat / smash_left / fire、读报两段式）与循环动画走同一个推进循环，
## 只有三处不同：时间到末帧后**夹住而不是取模**、推进速率**不乘 `walk_scale`**
## （= `_play_rate` 的规则，见 `VisualComponent._play_rate`）、
## 以及播到末帧当 tick 交还原路径补 `_sa_done` / `auto_to` 结束回调。
var _loop: PackedByteArray = PackedByteArray()
## 当前动画的方法事件表（烘焙 `methods[anim]`，与组件共用同一份只读数组）。
## `_evi` 是事件游标：推进到事件帧就调 `VisualComponent._fire_event`，
## 与 `_sa_tick` 同一判据（`int(ev[0]) > 局部帧号` 即未到）。
var _ev: Array = []
var _evi: PackedInt32Array = PackedInt32Array()
## 本状态是不是"可整只接管"的一次性动作（1 = 是）。
##
## 一次性动作（巨人的 eat→smash_left→fire→cannon_fire）**结束时刻由动画长度决定**
## （`auto_after` 已按烘焙长度校准），而批次在末帧就会调 `_on_art_anim_finished` 推进
## 状态机 —— 这时再让实体自己 tick 一遍没有任何新语义，只剩 `chart.update` 的重复计时
## 与几个空转组件。实测：500 只巨人卡在 eat/smash 时，这部分是每只 7µs、整档 3.5 ms。
##
## **准入前提**（`_fill` 里判，不满足就当没这回事、照旧让实体 tick）：
## 非循环 + 有 `auto_to` + `auto_after` 与烘焙长度一致（误差 < 0.02s，和
## `_on_art_anim_finished` 里那条判定同一个阈值）。
##
## 例外（照旧 tick）：`_hasmove` / `_haseat` 已经接管了行走与持续啃食；循环状态（walk/idle）
## 不在这里 —— 它们的状态推进要靠 `chart.update`。
var _oneshot: PackedByteArray = PackedByteArray()

# ------------------------------------------------------------------
# 行走接管（walk takeover）
# ------------------------------------------------------------------
#
# 背景：1000 只僵尸时，"推进一只行走中的僵尸"要跨三处调用链：
#   `ZombieVisualBatch.tick`（视觉）→ `EntityBase.tick`（组件循环）→
#   `MoveComponent.tick`（位移）+ `StateChart.update` → `ZombieBase.state_update`（索敌）。
# 每处都要重新做一次 `host` / `visual` / `chart` 的字段读取与虚调用，debug 构建下
# 单只合计 ≈ 20 µs，而真正需要的算术只有"动画时间 +1 帧、位置 +dx、每 3 tick 扫一次格"。
#
# 这里把这三段并进**同一个循环**：数组里的字段直接算，算完直接写回组件的公开字段。
# 语义逐句对应原路径（注释里给了对应关系），任何一条前提不成立就 `_drop`，
# 字段原样交还 `MoveComponent`，下一 tick 走回原来那套 —— 不存在"两套可写真相"。
#
# 谁被接管（`_hasmove[i] == 1`）：walk 状态、地面驱动、未被击退、无 buff、
# 速度 > 0、动画可批。啃食 / 死亡 / 减速 / 击退 / 特殊单位全部走原路径。
var _zobj: Array = []
var _move: Array = []
var _spr: Array = []
var _hasmove: PackedByteArray = PackedByteArray()
## 本 tick 的 x（权威副本，每 tick 写回 `z.position.x`）。
var _x: PackedFloat64Array = PackedFloat64Array()
var _y: PackedFloat32Array = PackedFloat32Array()
## 上一 tick 的地面轨道 x（根运动差分用；`MoveComponent._ground_prev` 的等价物）。
var _gprev: PackedFloat32Array = PackedFloat32Array()
## `MoveComponent` 的常量（准入时取一次）：跳跃阈值 / 映射系数 / 美术缩放 / 方向 / 数据速度。
var _gthr: PackedFloat32Array = PackedFloat32Array()
var _gms: PackedFloat32Array = PackedFloat32Array()
var _art: PackedFloat32Array = PackedFloat32Array()
var _dir: PackedFloat32Array = PackedFloat32Array()
var _spd: PackedFloat32Array = PackedFloat32Array()
## `MoveComponent._walk_scale`（步幅标定当前值）。推进循环里每 tick 要用，缓存成数组。
var _ws: PackedFloat64Array = PackedFloat64Array()
## 步幅标定累计（`MoveComponent._cal_dx` / `_cal_anim_time` 的等价物）。
var _caldx: PackedFloat64Array = PackedFloat64Array()
var _calt: PackedFloat64Array = PackedFloat64Array()
var _alim: PackedFloat64Array = PackedFloat64Array()
## `actual_speed_px`（指数平滑）。
var _aspd: PackedFloat32Array = PackedFloat32Array()
## 接管时的状态版本号（`ZombieBase._state_rev`）：变了就交还。
var _rev: PackedInt32Array = PackedInt32Array()
## `MoveComponent._move_rev`：moving / 击退 / 地面参考变了就交还。
var _mrev: PackedInt32Array = PackedInt32Array()
## 当前格 x / 行 / 索敌倒计时 / 攻击距离。
var _cell: PackedInt32Array = PackedInt32Array()
var _row: PackedInt32Array = PackedInt32Array()
var _scanw: PackedFloat64Array = PackedFloat64Array()
var _reach: PackedFloat32Array = PackedFloat32Array()
## 棋盘常量（`BattleContext.setup()` 之后不变，见 `MoveComponent.refresh_board_cache`）。
## 视野裁剪（只影响"要不要把这一帧写进 MultiMesh"，不改任何玩法字段）。
##
## 1000 只排队时 90% 以上在屏幕外：它们仍然要走位（根运动 → x 必须推进），
## 但**不需要**每 tick 写实例变换 / custom / 位置双缓冲 —— 那些是纯绘制开销。
## 进视野那一 tick 无条件写一次，所以画面不会看到"停住的僵尸"。
## 边界留 1.5 屏余量，镜头摇动也不会露馅。
var _onscreen: PackedByteArray = PackedByteArray()
## 行走单位的节点位置同步（见 `_advance` 的"位置提交"段）。
##
## 为什么不能每 tick 都写：`z.position = x` 会让这个 Node2D 的变换变脏，下一帧
## 传播到它下面**两个 Area2D（HurtBox / HitBox）**，每个都要把新变换提交给物理服务器。
## 1000 只一起走 = 每 tick 2000 次 Area2D 变换提交，实测 24 ms/帧 —— 这是行走档
## 真正的天花板，比脚本本身贵一个数量级。
##
## 做法：位置权威仍在 `_x`（逻辑/渲染都用它），节点位置**分 4 相错开提交**
## （每 tick 只有 1/4 的单位真正写 Node2D），且"远离战场"的单位干脆不提交，
## 等它走近再补。逻辑位置没有任何延迟，只有物理代理最多晚 3 tick（≈2 px @ 45 px/s）。
var _pos_dirty: PackedByteArray = PackedByteArray()
var _far_right: float = 1e9
## 上一次真正写进实例的位置（渲染帧插值用；相同就跳过变换写入）。
var _wpx: PackedFloat64Array = PackedFloat64Array()
var _wpy: PackedFloat64Array = PackedFloat64Array()
## 逐 tick 把 `_sa_time` / `_gpu_time` / `_sa_frame` 写回组件（默认关）。
##
## 生产不需要：玩法侧没有读者，只有退出批次时才要把"接着算的起点"交还。
## 打开它是给逐位对拍工具（`tools/_perf_m2_equiv.tscn`）用的 —— 那个工具逐 tick
## 读组件字段，所以必须先切到"每 tick 同步"模式。
static var sync_each_tick: bool = false
var _tick_no: int = 0

# ---- 啃食接管（eat takeover）----
#
# 1000 只僵尸挤在植物身上时，每 tick 的 `state_update(eat)` 只做三件事：
# 确认目标还在、确认自己没掉头、把 `dps × delta` 记到目标头上。三件事都可以在
# 这个循环里用字段读完成，不必走 `StateChart.update → ZombieBase.state_update` 的调用链。
#
# 前提与行走同一套：状态没换（`_state_rev`）、目标没变、无 buff、没掉头。
# 掉头会由 `ZombieBase.on_damaged` 给 `_state_rev` +1 → 下一次校验立刻交还。
var _haseat: PackedByteArray = PackedByteArray()
var _eat_target: Array = []
var _eat_dps: PackedFloat32Array = PackedFloat32Array()
var _vis_left: float = -1e9
var _vis_right: float = 1e9

var _cell_ox: float = 0.0
var _cell_w: float = 1.0
var _lawn_right: float = 1e9
var _defeat_x: float = -1e9

## 位置插值（M8）：**这是"30 Hz 逻辑 + 高刷渲染"手感怪的主因**。
##
## 逻辑跑 30 Hz，位置每 33 ms 才更新一次；渲染跑 60–144 fps，中间那些帧拿到的是
## **同一个位置**。所以僵尸看起来是"每 2–5 帧跳一格"，不是连续移动。
##
## Godot 4 有内置的 `physics_interpolation`，但它只插值 `Node2D.transform`。
## 本项目的僵尸在 GPU 层直接写 `MultiMesh` 实例变换，完全绕过 Node2D ——
## 内置插值管不到。所以这里自己存两次物理 tick 的位置，
## 由渲染帧按 `Engine.get_physics_interpolation_fraction()` 插值后写回实例。
##
## 代价：每渲染帧 500 单位 × 1 次 `set_instance_transform_2d`（71 ns）≈ **0.036 ms**。
var _ppx: PackedFloat64Array = PackedFloat64Array()
var _ppy: PackedFloat64Array = PackedFloat64Array()
var _pcx: PackedFloat64Array = PackedFloat64Array()
var _pcy: PackedFloat64Array = PackedFloat64Array()
## 最近一次"动画帧推进"带来的位移（像素，带方向）。渲染帧用它把位置**按动画帧比例**
## 铺开，而不是按物理 tick 铺开 —— 见 `write_interpolated()` 的注释。
## 0 = 这一帧没有位移（站定 / 动画帧没变），此时退回 tick 插值。
var _dstep: PackedFloat64Array = PackedFloat64Array()
## 动画时钟的双缓冲（M9）：渲染帧在 `_tp[i]` 与 `_time[i]` 之间插值，
## 让 shader 的帧内 blend 真正连续（而不是每 33 ms 跳一次 blend 值）。
var _tp: PackedFloat64Array = PackedFloat64Array()

## `host.position` 是否可以直接当世界坐标用（= `entity_root` 的全局变换恒等）。
## 在 `setup()` 判定一次；与 `tools/_perf_m1_check.tscn` 的断言同源。
var _pos_is_local: bool = false


func setup(ctx: BattleContext, roster: ZombieRoster) -> void:
	_ctx = ctx
	_roster = roster
	_pos_is_local = ctx != null and ctx.entity_root != null \
		and ctx.entity_root.global_transform.is_equal_approx(Transform2D.IDENTITY)
	if ctx != null and ctx.grid != null:
		_cell_ox = ctx.grid.origin.x
		_cell_w = maxf(ctx.grid.cell_size.x, 0.001)
		_lawn_right = ctx.grid.lawn_right()
		_defeat_x = ctx.grid.defeat_x()


func set_enabled(value: bool) -> void:
	if enabled == value:
		return
	enabled = value
	if not enabled:
		release_all()


## 清空所有"本 tick 由批次推进"的标记（关闭 / 场景重建时必须调）。
##
## **必须把对象引用数组也清掉**（`release 构建才暴露的缺陷`）：
## `_gnode` / `_vis` / `_mm` / `_buffs` / `_uref` 是 `Array[Node2D]` 这类 TypedArray，
## 里面存的是实体子节点的引用。实体被 `queue_free` 之后这些引用失效，
## 但数组里仍留着"已释放的 Object"。
##
## debug 构建对此只警告，release 构建会直接拒绝赋值
## （`Attempted to set an object of type 'Object' into a TypedArray, which does not
## inherit from 'Node2D'`），于是下一次 `_drop()` 的尾交换被静默跳过 → 数组错位。
##
## 所以清场必须清干净，不能只把 `_n` 置 0。
func release_all() -> void:
	_n = 0
	_gnode.clear()
	_vis.clear()
	_mm.clear()
	_uref.clear()
	_buffs.clear()
	_gpts.clear()
	_zobj.clear()
	_move.clear()
	_spr.clear()
	if _roster == null:
		batched_last = 0
		fallback_last = 0
		return
	var units := _roster.entities()
	for i in _roster.count:
		var z: ZombieBase = units[i]
		if z != null and z.visual != null:
			z.visual.batch_driver = null
	batched_last = 0
	fallback_last = 0


## 本 tick 的批量推进。必须在僵尸的 `EntityBase.tick()` **之前**调用：
## 它先给合格单位打上标记，`tick()` 里的 `visual` 就会直接返回。
## 分段诊断（默认关；关闭时热路径只多一次 static bool 读）。
## 用来回答"准入贵还是推进贵"——WOC §6 的做法：每个阶段单独计时，否则调不动。
static var prof: bool = false
static var stat_admit_usec: int = 0
static var stat_advance_usec: int = 0
static var stat_drops: int = 0
static var stat_reason: Dictionary = {}
static var _drop_reason: StringName = &"?"
static var stat_appends: int = 0

static func reset_prof() -> void:
	stat_admit_usec = 0
	stat_advance_usec = 0
	stat_drops = 0
	stat_appends = 0


func tick(delta: float) -> void:
	if not enabled or _roster == null or _ctx == null:
		return
	if mode == MODE_CALL:
		if slot_major:
			_tick_slot_major(delta)
		else:
			_tick_call(delta)
		return
	var base: float = maxf(0.1, _ctx.clock.speed)
	if prof:
		var t0 := Time.get_ticks_usec()
		_admit(delta, base)
		stat_admit_usec += Time.get_ticks_usec() - t0
		t0 = Time.get_ticks_usec()
		_advance(delta, base)
		stat_advance_usec += Time.get_ticks_usec() - t0
		return
	_admit(delta, base)
	_advance(delta, base)


# ------------------------------------------------------------------
# MODE_CALL：逐单位调用（M2 之前的实现，保留作 A/B 对照）
# ------------------------------------------------------------------

func _tick_call(delta: float) -> void:
	var base: float = maxf(0.1, _ctx.clock.speed)
	var units := _roster.entities()
	var n: int = _roster.count
	var batched := 0
	var fallback := 0
	for i in n:
		var z: ZombieBase = units[i]
		if z == null or not z.alive or z.is_removed:
			continue
		var v: VisualComponent = z.visual
		if v == null or not v.enabled:
			continue
		if v.batch_ready():
			v.batch_driver = self
			v.tick_batched(delta, base)
			batched += 1
		else:
			# 退回原路径：标记必须清掉，否则 `tick()` 会一直早退、单位冻住。
			v.batch_driver = null
			fallback += 1
	batched_last = batched
	fallback_last = fallback


## T31：按槽位连续遍历（同一 MultiMesh 的单位相邻处理）。
##
## 目的：验证"访问顺序"本身有没有价值 —— 1000 个单位分散在 155 个 MultiMesh 里，
## 按名单顺序写实例会让 `set_instance_transform_2d` 在不同 buffer 之间来回跳。
##
## 语义与名单顺序完全一致：每个单位仍然每 tick 只被推进一次，不合格的照样退回原路径。
## 额外代价：要遍历槽位字典并对每个元素做 `as VisualComponent` 与 `kind_tag` 判断。
func _tick_slot_major(delta: float) -> void:
	var base: float = maxf(0.1, _ctx.clock.speed)
	var layer := _ctx.entity_root.get_node_or_null(GpuUnitAnim.LAYER_NAME) as GpuUnitAnim
	if layer == null:
		batched_last = 0
		fallback_last = 0
		return
	var slots: Dictionary = layer._slots
	var batched := 0
	var fallback := 0
	for key in slots:
		var slot: Dictionary = slots[key]
		var units: Array = slot["units"]
		var n: int = units.size()
		for i in n:
			# **结构性风险（T31 实测到的问题）**：`tick_batched → push` 在同一 tick 内
			# 可能因为 z_index 变化而 `_detach_slot / _attach_slot`，也就是**正在遍历的
			# 这个 units 数组会被改写**（尾交换 + remove_at）。所以这里必须每轮重读长度。
			# 正确做法应当是把换槽延迟到遍历之后 —— 那要多一层待处理队列，而实测没有收益
			# （见 R4 报告 §T31），因此本路径判定 NO-GO，只保留为对照实验。
			if i >= units.size():
				break
			var v := units[i] as VisualComponent
			if v == null or not is_instance_valid(v) or v.host == null:
				continue
			if v.host.kind_tag != GameEnums.KIND_ZOMBIE or not v.host.alive:
				continue
			if not v.enabled:
				continue
			if v.batch_ready():
				v.batch_driver = self
				v.tick_batched(delta, base)
				batched += 1
			else:
				v.batch_driver = null
				fallback += 1
	batched_last = batched
	fallback_last = fallback


# ------------------------------------------------------------------
# MODE_SOA：准入 → 推进
# ------------------------------------------------------------------

## 阶段 1：维护"本 tick 可批单位"的数组。
##
## 拆成两半，因为两半的**频率完全不同**：
##
## - `_verify`：已经在数组里的单位。稳态下它们什么都不变，所以只做 4 次廉价读
##   （`enabled` / `_sa_time` / `u.mm` / `_state_anim`）与数组比对；
##   任何一项不符就 `_drop` 掉（swap-remove），交给原路径。**这是省 CPU 的关键**：
##   全量重填一次要写 13 个数组元素（实测 4.1ms/1000 单位），校验只要 0.4ms。
## - `_append`：还没进数组的单位。先看 `batch_driver == self`（一次读）跳过，
##   剩下的走完整判定（`batch_ready()`）并填数组。稳态下这个集合是空的。
##
## **z 变化必须退回**：槽位 key 里带 z，换 z 意味着换槽，而换槽只在 `push()` 里做。
## SoA 路径不调 `push()`，所以 `u.z != host.z_index` 时必须交回原路径，
## 否则单位会永远停在旧 z 槽上（层次错乱）。
## 消融开关（默认 false）：跳过逐单位校验，用来量 `_verify` 在 tick 里占多少。
## 打开后批次不再淘汰不合格单位 —— 只用于压测剖析，不要在生产里开。
static var skip_verify_probe: bool = false


func _admit(_delta: float, _base: float) -> void:
	# 视野边界每 tick 取一次（镜头不动时是常量）。`_visible_world_right()` 会查
	# viewport 的 canvas transform，一次 ≈1 µs，摊到 1000 单位可忽略。
	if _ctx != null and _ctx.grid != null:
		_vis_left = _ctx.grid.lawn_left() - 600.0
		_vis_right = _ctx._visible_world_right() + 600.0
		# 比"可能被打到的边界"再远 400 px：这里的单位既看不见也够不着，
		# 节点位置不必每 tick 提交（`_x` 仍逐 tick 精确推进）。
		_far_right = _ctx.field_right() + 400.0
	if not skip_verify_probe:
		_verify()
	# 稳态下"批内数量 == 名单数量"⟹ 名单里每一只都已在数组里，`_append` 的全量扫描
	# 一定全部命中 `batch_driver == self`（1000 次属性读，实测 0.3–0.5 ms/tick）。
	# 只在有人被 `_drop`（数量变少）或有新僵尸出生（数量变多）时才需要补。
	if _n != _roster.count:
		_append()


## 校验数组里现存的单位；不成立的当场 swap-remove。
func _verify() -> void:
	var i := 0
	while i < _n:
		var v: VisualComponent = _vis[i]
		if v == null or not v.enabled:
			_drop_reason = &"disabled"
			_drop(i)
			continue
		# 时钟被别的路径推进过（退回原路径那一帧 / 死亡 tween）→ 本 tick 不接管。
		# 只有"每 tick 同步"模式下这个字段才和数组一致；默认模式下它停在准入时的值。
		if sync_each_tick and v._sa_time != _time[i]:
			v.batch_driver = null
			_drop_reason = &"disabled"
			_drop(i)
			continue
		var u: GpuUnitAnim.UnitRef = _uref[i]
		if u.mm != _mm[i]:
			# 换槽了（z / 变体 / 状态变化）→ 索引彻底失效，退回重新判定。
			v.batch_driver = null
			_drop_reason = &"disabled"
			_drop(i)
			continue
		if u.idx != _idx[i]:
			# 同槽内被搬动（尾交换 / 新单位按"先来在前"插到最底）。实例数据已由
			# GPU 层当场重画，直接跟随新下标即可 —— 丢掉重排会让整槽每 tick 抖一次。
			_idx[i] = u.idx
		# **换动画每 tick 都判**（一次 StringName 比较）：换态是"新状态的首帧 / 死亡 tween
		# 已经开始推同一个实例"的强同步点，晚一 tick 就会在渲染帧把旧动画的插值值写回去
		# （就是"衔接时卡一帧 / 一死先抖一下"那一类）。一次性动作现在也进批，
		# 这条不能只放在 2 tick 节流里。
		if v.current_anim_name != _anim[i] or not v._state_ok:
			v.batch_driver = null
			_drop_reason = &"visual"
			_drop(i)
			continue
		# **画面外的单位不做这组"视觉是否仍然可批"的检查**：它们的实例这一帧根本
		# 不写（见 `_advance` 的视野裁剪），闪白/变体脏都不可见；走进画面的
		# 那一 tick 会被强制 `_drop` 重新准入（`_advance` 里的 0→1 分支），
		# 届时这些检查一条不少地重跑。省下的是每单位 3 次属性读 ——
		# 1000 只排队时这是 admit 里最大的一块。
		# 视觉类校验（闪白 / 变体脏 / 脱槽 / 加速倍率）**每 2 tick 全判一次**：
		# 它们的变化都是"下一次绘制才看得见"的表现层事件，晚 16 ms 生效肉眼无感；
		# 1000 只时这几次属性读就是每 tick 1 ms。**死亡/禁用仍然每 tick 判**（上面那条），
		# 所以不会出现"死了还画一帧"以上的延迟。
		if _onscreen[i] != 0 and full_verify:
			if v._flash_time > 0.0 or v._gpu_variant_dirty or not v._gpu_attached:
				v.batch_driver = null
				_drop_reason = &"visual"
				_drop(i)
				continue
		# `speed_boost` 会在跨草坪线那一 tick 变（`MoveComponent._apply_boost`）。
		# **这一条不能放进"仅在画面内才检查"的分支**：画面外排队时 boost 可能是 2×，
		# 走进草坪没被检测到就会一直按 2× 播动画（对拍工具实测 2.5× 偏差）。
		# 就地更新 `_tsb`（而不是 drop 重排）：只多一次 float 读，稳态下不会命中。
		if v.speed_boost != _boost_seen[i]:
			_boost_seen[i] = v.speed_boost
			_tsb[i] = v.time_scale * v.speed_boost
		# 有活跃 buff → `motion_rate()` 会随到期变化，交回慢路径（`tick_batched`）。
		# 零 buff 单位占绝大多数，它们的 `motion_rate()` 恒为 1.0，推进循环里不必再问。
		var b: BuffComponent = _buffs[i]
		if b != null and b.enabled:
			v.batch_driver = null
			_drop_reason = &"visual"
			_drop(i)
			continue
		# 行走接管的前提：状态没换、还在走、没被击退、地面参考还在。
		# 任何一条不成立都把字段交还 `MoveComponent`，下一 tick 走原路径。
		if _hasmove[i] != 0:
			var z: ZombieBase = _zobj[i]
			if z == null or not z.alive or z.is_removed or z._state_rev != _rev[i]:
				v.batch_driver = null
				_drop_reason = &"move"
				_drop(i)
				continue
			if _move[i]._move_rev != _mrev[i]:
				v.batch_driver = null
				_drop_reason = &"move"
				_drop(i)
				continue
			# 换动画 = 换动作（walk→eat / 播放受击）→ 地面轨道换了，接管的前提没了。
			# 这一条对**画面外的行走单位**也必须查：它们不写实例，但位移仍由这里算，
			# 用旧动画的地面样本推新动画的位移会让单位原地冻住。
			if v.current_anim_name != _anim[i]:
				v.batch_driver = null
				_drop_reason = &"move"
				_drop(i)
				continue
		elif _haseat[i] != 0:
			# **必须先按 Variant 取、判 `is_instance_valid` 再转类型**：
			# 目标植物可能在上一 tick 结束到本 tick 之间被 `queue_free`（死亡表现播完 /
			# 铲除 / 清场），此时 `_eat_target[i]` 是"已释放实例"。
			# 直接 `var te: CharacterBase = _eat_target[i]` 会抛
			# "Trying to assign invalid previously freed instance" 并中断整个校验。
			var te_any: Variant = _eat_target[i]
			var ze: ZombieBase = _zobj[i]
			# 目标没了 / 不能打了 / 换了目标 → 交还，由 `state_update` 走正常转移。
			if te_any == null or not is_instance_valid(te_any) \
					or ze == null or not ze.alive or ze.is_removed or ze._state_rev != _rev[i] \
					or ze.attack == null or ze.attack.target != te_any:
				v.batch_driver = null
				_drop_reason = &"eat"
				_drop(i)
				continue
			var te: CharacterBase = te_any
			if not te.alive or te.is_removed or te._dying \
					or te.health == null or te.health.dead:
				v.batch_driver = null
				_drop_reason = &"eat"
				_drop(i)
				continue
		i += 1


## 把还没进数组的合格单位补进来。
func _append() -> void:
	var units := _roster.entities()
	var n_units: int = _roster.count
	var k := _n
	var fallback := 0
	for i in n_units:
		var z: ZombieBase = units[i]
		if z == null or not z.alive or z.is_removed:
			continue
		var v: VisualComponent = z.visual
		if v == null:
			continue
		if v.batch_driver == self:
			continue  # 已在数组里（上面刚校验过）
		if not v.enabled:
			continue
		if not v.batch_ready():
			fallback += 1
			continue
		stat_appends += 1
		var u := v.gpu_ref as GpuUnitAnim.UnitRef
		if u == null or u.mm == null or u.idx < 0 or u.count <= 0:
			fallback += 1
			continue
		var z_now: int = z.z_index
		if u.z != z_now:
			# 换 z = 换槽：交回原路径（`push()` 会 `_detach_slot` + `_attach_slot`）。
			fallback += 1
			continue
		_ensure_capacity(k + 1)
		_fill(k, z, v, u, z_now)
		_buffs[k] = z.buffs
		v.batch_driver = self
		# **进批即复位姿态插值双缓冲**：进批后渲染帧不再给这个单位补间
		# （`write_pose_interpolated` 会把它摘出名单），它下一次掉批（闪白 / 换 z /
		# 换动画）重新登记时必须从"当前值"开始，不能拿进批之前的旧帧插值。
		# 摘名单那一侧也复位一次（`GpuUnitAnim._unregister_pose`），两条路径互为兜底：
		# 渲染帧被关掉（测试 / 暂停）时只有这一处会生效。
		v.reset_pose_interpolation()
		k += 1
	_n = k
	fallback_last = fallback


## 把一只单位的一切"本 tick 不变"的量摊进数组。
func _fill(k: int, z: ZombieBase, v: VisualComponent, u: GpuUnitAnim.UnitRef, z_now: int) -> void:
	_vis[k] = v
	_mm[k] = u.mm
	_idx[k] = u.idx
	_z[k] = z_now
	_time[k] = v._sa_time
	_flen[k] = v._sa_len
	_frame[k] = v._sa_frame
	_tint_cur[k] = v._last_tint
	_fps[k] = v._sa_fps
	_fbase[k] = u.start
	_fcount[k] = u.count
	_scale[k] = v.visual_scale
	# 位置双缓冲初始化：准入时两端都取当前值，这样第一次插值不会从原点跳过来。
	var p0: Vector2 = v.host.position if _pos_is_local else v.host.global_position
	_ppx[k] = p0.x
	_ppy[k] = p0.y
	_pcx[k] = p0.x
	_pcy[k] = p0.y
	_dstep[k] = 0.0
	_tp[k] = 0.0
	# `motion_scale()` 的前两项（`time_scale` × `speed_boost`）摊进数组，
	# 推进循环里只留 `host.motion_rate()` 一次调用。见 `_tsb` 的声明注释。
	_tsb[k] = v.time_scale * v.speed_boost
	_boost_seen[k] = v.speed_boost
	_anim[k] = v.current_anim_name
	_loop[k] = 1 if v._sa_loop else 0
	_ev[k] = v._sa_events
	_evi[k] = v._sa_event_i
	# 必须先清零：`can_move` 分支（walk）不会再写这一格，留着上一个状态的 1 会让
	# 行走单位也被当成"一次性动作"而跳过 `chart.update`（walk 就再也切不到 eat）。
	_oneshot[k] = 0
	var gm: Node2D = v._ground_motion
	if gm != null and is_instance_valid(gm):
		_gnode[k] = gm
		var gp: PackedVector2Array = v._sa_ground
		_gpts[k] = gp
		_gn[k] = gp.size()
	else:
		_gnode[k] = null
		_gpts[k] = null
		_gn[k] = 0
	# `_gn` 的三态：
	#   > 0  = 有烘焙地面样本（standalone，AP 已删）→ 按帧号查 `_sa_ground`；
	#   == 0 = 没有地面参考 → 不接管位移；
	#   < 0  = AP 还在跑、地面节点由它逐帧驱动 → 直接读节点位移差
	#          （与 `MoveComponent` 现行做法逐字相同，所以接管前后位移完全一致）。
	if _gn[k] == 0 and _gnode[k] != null:
		_gn[k] = -1
	# 上次写进 GPU 的 custom：帧号未写过（<0）时放一个不可能出现的哨兵，逼首写。
	_custom[k] = Color(u.frame if u.frame >= 0.0 else -1.0, u.tint.r, u.tint.g, u.tint.b)
	_uref[k] = u
	# ---- 行走接管的常量：准入时取一次，推进循环只读数组 ----
	_zobj[k] = z
	_spr[k] = v.sprite
	_rev[k] = z._state_rev
	_scanw[k] = z._scan_wait
	_mrev[k] = z.move._move_rev if z.move != null else 0
	_row[k] = z.grid_pos.y
	_cell[k] = z.grid_pos.x
	_x[k] = p0.x
	_y[k] = p0.y
	_hasmove[k] = 0
	_haseat[k] = 0
	_eat_target[k] = null
	_eat_dps[k] = 0.0
	_pos_dirty[k] = 1       # 准入时先强制提交一次节点位置
	_onscreen[k] = 1        # 新准入单位先当可见：保证首帧一定写一次实例
	_wpx[k] = p0.x - 1.0    # 与真实位置错开，保证第一次一定写
	_wpy[k] = p0.y - 1.0
	var mv: MoveComponent = z.move
	_move[k] = mv
	# "临界流血"（`_tick_critical_bleed`）只在掉头阶段生效；进入该阶段时
	# `ZombieBase.on_damaged` 会给 `_state_rev` +1，批次下一次校验就会把单位交还，
	# 所以这里不需要额外排除 `_bleeds` 单位（它们健康时那里只是一次早退）。
	var can_move: bool = mv != null and mv.moving and mv._ground_node != null \
		and mv.speed > 0.0 and mv._knock_left <= 0.0 and _gn[k] != 0 \
		and z.chart != null and z.chart.current == &"walk"
	if can_move:
		_hasmove[k] = 1
		_gthr[k] = mv.ground_jump_threshold
		_gms[k] = mv.ground_motion_scale
		_art[k] = maxf(v.art_scale(), 0.01)
		_dir[k] = mv.direction
		_spd[k] = mv.speed
		_ws[k] = mv._walk_scale
		_caldx[k] = mv._cal_dx
		_calt[k] = mv._cal_anim_time
		_alim[k] = v.current_animation_length()
		_aspd[k] = mv.actual_speed_px
		_reach[k] = z.attack.reach if z.attack != null else 0.0
		# 当前帧对应的地面 x：与 `_advance` 里 `min(f, gn-1)` 的取法一致，
		# 保证接管后第一 tick 的差分不会跳一大步（第一帧差分为 0，与 `move.start()` 同）。
		if _gn[k] > 0:
			var gi0: int = _frame[k] if _frame[k] < _gn[k] else _gn[k] - 1
			_gprev[k] = (_gpts[k] as PackedVector2Array)[gi0].x
		else:
			_gprev[k] = (_gnode[k] as Node2D).position.x
	else:
		_ws[k] = v.walk_scale
		# 啃食接管：站定、有目标、不是掉头状态。
		# **只接管循环 eat**（普通僵尸）：接管意味着整只单位本 tick 的 `tick()` 被跳过，
		# 而一次性 eat（巨人砸击的前半段）要靠 `chart.update` 的 `auto_after` 推进到
		# smash_left —— 接管它就再也切不走了（会永远停在抬手动作上）。
		# **目标判定必须与 `_verify` 的啃食分支一致**（要"仍可打"，不能只判实例有效）：
		# 植物被啃死进入死亡表现后，`_verify` 会把单位丢掉；若这里仍按"有效实例"
		# 把它收回来，`_advance` 又会置 `_swarm_owned`，实体自己的 tick 永远轮不到，
		# 状态机卡死在 eat —— 实测 1000 单位 = 每 tick 1000 次 drop + 1000 次 append。
		if _loop[k] != 0 and z.chart != null and z.chart.current == &"eat" \
				and z.attack != null and not z.is_critical():
			var tgt: CharacterBase = z.attack.target
			if tgt != null and is_instance_valid(tgt) and tgt.is_targetable():
				_haseat[k] = 1
				_eat_target[k] = tgt
				_eat_dps[k] = z.attack.dps
		# 一次性动作整只接管（见 `_oneshot` 的声明注释）：前提是"结束由动画长度驱动"。
		if _loop[k] == 0 and z.chart != null:
			var node: StateNode = z.chart.state_node(z.chart.current)
			if node != null and node.auto_to != &"":
				var ln: float = v._sa_len
				if ln > 0.0 and absf(node.auto_after - ln) < 0.02:
					_oneshot[k] = 1


## 从数组中移除第 i 项（swap-remove：把末项搬过来，顺序无关）。
func _drop(i: int) -> void:
	stat_drops += 1
	if prof:
		stat_reason[_drop_reason] = int(stat_reason.get(_drop_reason, 0)) + 1
	# 行走接管中的单位：先把字段原样交还 `MoveComponent`，再摘数组。
	# 顺序不能反 —— `_release_move` 要读本槽的 x / 标定累计 / 地面参考。
	# 把本 tick 的动画时钟交还给组件（推进循环默认不写，见 `sync_each_tick`）。
	#
	# **动画已经换了就不能写回**：数组里的 `_time` 属于准入时那段动画（通常是 walk）。
	# 批次在 `_advance` 里索敌成功后立刻 `chart.change(&"eat")`，`_sa_start` 已把新动画
	# 时钟置 0；这里再拿 walk 的相位覆盖它，eat 会从 walk 的中途开始 —— 相位大时直接
	# 越过 `_sa_len`，下一 tick 就"播完"，表现是**首次攻击没有完整动画、极其仓促**
	# （实测：walk 时钟 2.0s 时 eat 在一 tick 内被跳过，第二次起才正常）。
	var vd: VisualComponent = _vis[i]
	if vd != null and vd.current_anim_name == _anim[i]:
		vd._sa_time = _time[i]
		vd._gpu_time = _time[i]
		vd._sa_frame = _frame[i]
		# 事件游标必须交还：批量循环按帧号触发过的方法事件不能回到慢路径再放一次
		# （巨人的 `smash_cell` 会重复结算一次砸击伤害）。
		vd._sa_event_i = _evi[i]
	if _hasmove[i] != 0:
		_release_move(i)
	var last: int = _n - 1
	if i != last:
		_vis[i] = _vis[last]
		_mm[i] = _mm[last]
		_uref[i] = _uref[last]
		_buffs[i] = _buffs[last]
		_anim[i] = _anim[last]
		_loop[i] = _loop[last]
		_ev[i] = _ev[last]
		_evi[i] = _evi[last]
		_oneshot[i] = _oneshot[last]
		_idx[i] = _idx[last]
		_z[i] = _z[last]
		_time[i] = _time[last]
		_flen[i] = _flen[last]
		_fps[i] = _fps[last]
		_fbase[i] = _fbase[last]
		_fcount[i] = _fcount[last]
		_scale[i] = _scale[last]
		_ppx[i] = _ppx[last]
		_ppy[i] = _ppy[last]
		_pcx[i] = _pcx[last]
		_pcy[i] = _pcy[last]
		_dstep[i] = _dstep[last]
		_tp[i] = _tp[last]
		_frame[i] = _frame[last]
		_tint_cur[i] = _tint_cur[last]
		_gnode[i] = _gnode[last]
		_gpts[i] = _gpts[last]
		_gn[i] = _gn[last]
		_custom[i] = _custom[last]
		_tsb[i] = _tsb[last]
		_boost_seen[i] = _boost_seen[last]
		_zobj[i] = _zobj[last]
		_move[i] = _move[last]
		_spr[i] = _spr[last]
		_hasmove[i] = _hasmove[last]
		_x[i] = _x[last]
		_y[i] = _y[last]
		_gprev[i] = _gprev[last]
		_gthr[i] = _gthr[last]
		_gms[i] = _gms[last]
		_art[i] = _art[last]
		_dir[i] = _dir[last]
		_spd[i] = _spd[last]
		_ws[i] = _ws[last]
		_caldx[i] = _caldx[last]
		_calt[i] = _calt[last]
		_alim[i] = _alim[last]
		_aspd[i] = _aspd[last]
		_rev[i] = _rev[last]
		_mrev[i] = _mrev[last]
		_haseat[i] = _haseat[last]
		_eat_target[i] = _eat_target[last]
		_eat_dps[i] = _eat_dps[last]
		_cell[i] = _cell[last]
		_row[i] = _row[last]
		_scanw[i] = _scanw[last]
		_reach[i] = _reach[last]
		_onscreen[i] = _onscreen[last]
		_pos_dirty[i] = _pos_dirty[last]
		_wpx[i] = _wpx[last]
		_wpy[i] = _wpy[last]
	_n = last


## 阶段 2：一个紧凑循环推进所有可批单位。
##
## 逐句对应 `VisualComponent.tick_batched()`：
##   1. `_sa_time += delta × clock_base × motion_scale() × walk_scale`
##   2. 循环回跳 `fmod`
##   3. `frame = int(_sa_time × fps)`
##   4. 根运动：`_ground_motion.position = _sa_ground[min(frame, n-1)]`
##   5. tint：`tint` / `CHILL_TINT × tint`，写 `sprite.modulate` 与 `_last_tint`
##   6. 写 MultiMesh：custom = (起始帧 + frame % 帧数, tint.rgb)、transform = 缩放 + 位置
##
## 唯一不逐位等价的地方是"位置读 `position` 而不是 `global_position`"，
## 前提由 `_pos_is_local`（`setup()` 现场判定全局变换恒等）保证。
func _advance(delta: float, base: float) -> void:
	var i := 0
	# 公开时钟每 4 tick 同步一次（默认）。`sync_each_tick` 时每 tick 同步（逐位对拍用）。
	# 4 tick ≈ 67 ms：调试指令栏 / 测试采样看得出在走，又不至于每 tick 写 1000 个对象。
	_tick_no += 1
	moved_last = 0
	var sync_field: bool = sync_each_tick or (_tick_no & 3) == 0
	# 循环内常量提到循环外（每单位少两次 static / 成员读）。
	if not skip_verify_probe:
		full_verify = (_tick_no & 1) == 0
	var scan_interval: float = ZombieBase.ATTACK_SCAN_INTERVAL
	var inv_cell_w: float = 1.0 / _cell_w
	while i < _n:
		var v: VisualComponent = _vis[i]
		# **运算顺序必须与 `VisualComponent._current_speed()` 完全一致**：
		# 那边是 `delta * (base × motion_scale × walk_scale)`，这里就先算括号再乘 delta。
		# 写成 `(delta × base) × ms × ws` 看似等价，浮点上会差 1ulp；逐实例对拍时
		# 会在帧边界上偶尔差一帧，所以这里刻意保持同序。
		# **运算顺序必须与 `VisualComponent.motion_scale()` 逐字一致**：
		# 那是 `maxf(0.0, time_scale * speed_boost * unit)`（左结合），
		# 所以这里也得先 `(_tsb × unit)` 再 maxf。
		var ms: float = _tsb[i]
		# 一次性动作按**原速**推进（= `_play_rate`：不乘 `walk_scale`）。
		# 套上步幅标定会让砸击 / 投掷按 2–4 倍速放完，和状态机的 `auto_after` 对不上。
		var looping: bool = _loop[i] != 0
		var spd: float = base * ms * (_ws[i] if looping else 1.0)
		var t: float = _time[i] + delta * spd
		var ln: float = _flen[i]
		if looping:
			if t > ln:
				t = fmod(t, ln)
				_evi[i] = 0
		elif t > ln:
			t = ln
		_tp[i] = _time[i]
		_time[i] = t
		# **不在推进循环里写回组件字段**：`_sa_time` / `_gpu_time` / `_sa_frame`
		# 是 `VisualComponent` 的公开状态，但玩法侧没有读者 —— 只有"退出批次"那一条
		# 路径（`_drop`）需要它接着往下算。1000 只单位每 tick 3 次跨对象写，
		# 分散在 1000 个对象上，是这一步里最贵的一类访问（cache miss）。
		# 退出时统一写回，逐值等价。逐 tick 对拍需要时把 `sync_each_tick` 打开。
		if sync_field:
			v._sa_time = t
			v._gpu_time = t
		var ff: float = t * _fps[i]
		var f: int = int(ff)
		var f_prev: int = _frame[i]
		if not looping:
			# 一次性动作的末帧夹取（与 `push()` 的非循环分支同口径）：
			# `t == ln` 时 `int(t × fps) == count`，越过末帧就会取到下一状态的帧。
			f = mini(f, _fcount[i] - 1)
		if sync_field:
			v._sa_frame = f
		_frame[i] = f
		# 方法事件（巨人 `smash_cell` / `emit_at`、植物 produce 那一类）：
		# 与 `_sa_tick` 同一判据（事件帧号 ≤ 当前局部帧号），只差"在哪段循环里算"。
		var evs: Array = _ev[i]
		if not evs.is_empty():
			var ei: int = _evi[i]
			while ei < evs.size():
				var ev: Array = evs[ei] as Array
				if int(ev[0]) > f:
					break
				v._fire_event(ev)
				ei += 1
			_evi[i] = ei
		var gn: int = _gn[i]
		var gx: float = 0.0
		if gn > 0:
			var gi: int = f if f < gn else gn - 1
			var gpos: Vector2 = (_gpts[i] as PackedVector2Array)[gi]
			# 接管中的单位**不写地面节点**：位移已由 `_x` 从数组直接算出，
			# 而 `ground_swatch` 是纯 Node2D（standalone 的美术树已删），没有别的读者。
			# 一次性动作（`_oneshot`）同理：实体 tick 被跳过、`MoveComponent` 不跑，
			# 地面节点在这段里没人读；交还时 `_fill`/`_release_move` 会按样本重新对齐。
			# 1000 单位 × 每 tick 一次 Node2D 写入 + 子节点变换传播，是行走档最贵的一项。
			if _hasmove[i] == 0 and _haseat[i] == 0 and _oneshot[i] == 0:
				_gnode[i].position = gpos
			gx = gpos.x
		elif gn < 0:
			gx = (_gnode[i] as Node2D).position.x

		var pos: Vector2
		if _hasmove[i] != 0:
			# ============ 行走接管（语义 = MoveComponent.tick + walk 分支）============
			var z: ZombieBase = _zobj[i]
			var dx: float = gx - _gprev[i]
			_gprev[i] = gx
			if absf(dx) > _gthr[i]:
				dx = 0.0                       # 动画循环回跳那一帧，丢弃（与 move 同）
			var art: float = _art[i]
			if delta > 0.0:
				# 步幅标定累计（= `MoveComponent._cal_accumulate`）。
				# 窗口按整动画周期平均；满窗后重算 walk_scale 并 clamp 到 [0.2, 5.0]。
				_caldx[i] += dx
				_calt[i] += ms * _ws[i] * delta
				var window: float = _alim[i]
				if window <= 0.0:
					window = 3.0
				if _calt[i] >= window:
					var natural_move: float = (_caldx[i] / _calt[i]) * _gms[i] * art
					if natural_move > 0.5 and _spd[i] > 0.0:
						var ws2: float = clampf(_spd[i] / natural_move, 0.2, 5.0)
						_ws[i] = ws2
						v.walk_scale = ws2
					_caldx[i] = 0.0
					_calt[i] = 0.0
			var step: float = _dir[i] * dx * _gms[i] * art
			# 只有"动画帧推进"那一 tick 才更新帧步长：`_dstep` 表示"本帧要走的整格位移"，
			# 渲染帧按 `local_ff - 帧号` 把它铺满整个动画帧（见 `write_interpolated`）。
			# 帧没推进的 tick 保持上一次的值 —— 那正是"这一帧的后半段"要用的量。
			if f != f_prev:
				_dstep[i] = step
			var x: float = _x[i] + step
			if step != 0.0:
				moved_last += 1
			_x[i] = x
			pos = Vector2(x, _y[i])
			# ---- 节点位置提交（分相 + 远区不提交，见 `_pos_dirty` 的注释）----
			# 逻辑坐标已经在 `_x`，这里只是把"物理代理"的位置跟上，允许落后几 tick。
			if x <= _far_right:
				if _pos_dirty[i] != 0 or ((_tick_no + i) & 3) == 0:
					z.position = pos
					_pos_dirty[i] = 0
			else:
				_pos_dirty[i] = 1
			# 跨草坪线：草坪外 2× 的加速必须当 tick 收回，否则会一直快走（见 `_apply_boost`）。
			if x <= _lawn_right and _boost_seen[i] > 1.0:
				v.speed_boost = 1.0
				_boost_seen[i] = 1.0
				_tsb[i] = v.time_scale
				(_move[i] as MoveComponent)._boost_sent = 1.0
			# 格位同步（只动 x；跨格才写 grid_pos，写一次会刷新 z）。
			var cx: int = int(floorf((x - _cell_ox) * inv_cell_w)) + 1
			if cx != _cell[i]:
				_cell[i] = cx
				z.set_grid_pos(Vector2i(cx, _row[i]))
			# `actual_speed_px` 没有任何玩法读取点（只有轨迹探针读），接管期间
			# 不逐 tick 做指数平滑，交还时按当前速率给一个瞬时值即可。
			# 索敌节流：与 `ZombieBase.state_update` 的 walk 分支同一节拍（0.05 s）。
			# 先用 O(1) 的格子索引做粗筛（本格 + 左邻格），真有植物才走完整 `scan()`，
			# 语义与 `BattleQueries.find_blocking_target` 覆盖的格子完全一致。
			var sw: float = _scanw[i] + delta
			if sw >= scan_interval:
				sw = 0.0
				var row: int = _row[i]
				if _ctx.board.plant_at(Vector2i(_cell[i], row)) != null \
						or _ctx.board.plant_at(Vector2i(_cell[i] - 1, row)) != null:
					# `scan()` 内部按 `global_position` 反推格位，而节点位置是分相提交的
					# （最多落后 3 tick）。索敌是低频事件，这里先补准再扫，避免边界上判错格。
					z.position = Vector2(x, _y[i])
					_pos_dirty[i] = 0
					if z.attack != null and z.attack.scan():
						# 状态换了 → 本 tick 起交给原路径（move.stop / 播 eat 已在 change 里做完）。
						# `batch_driver` 必须清：`visual.tick()` 靠它判断"本 tick 已被接管"，
						# 不清就会一直早退、单位冻在换态前那一帧。
						v.batch_driver = null
						z.chart.change(&"eat")
						_drop_reason = &"move"
						_drop(i)
						continue
			_scanw[i] = sw
			if x <= _defeat_x:
				# 失败线兜底（= `MoveComponent.tick` 末尾，先比较再求值）。
				if _ctx.on_zombie_reached_home(z):
					(_move[i] as MoveComponent)._home_reported = true
			# 本 tick 的位移 / 步态 / 索敌都由这里做完了 → 实体自己的 tick 整段跳过。
			z._swarm_owned = true
		elif _haseat[i] != 0:
			# ============ 啃食接管（语义 = `ZombieBase.state_update` 的 eat 分支）============
			# `_verify` 已保证目标仍可打；这里只做"本 tick 的 dps × delta"并记账，
			# 结算由 ctx 在僵尸全部 tick 完之后统一做一次（见 `queue_melee_damage`）。
			var ze: ZombieBase = _zobj[i]
			var te_any: Variant = _eat_target[i]
			if te_any == null or not is_instance_valid(te_any):
				# 本 tick 内目标被释放（极少见）：当帧退出接管，下一 tick 走原路径。
				v.batch_driver = null
				_drop_reason = &"eat"
				_drop(i)
				continue
			var te: CharacterBase = te_any
			# 内联 `BattleContext.queue_melee_damage`：每 tick 每只一次方法调用
			# （≈0.8 µs）在这里就是 0.8 ms。语义完全相同（累加 + 首次入队）。
			te._melee_pending += _eat_dps[i] * delta
			if not te._melee_queued:
				te._melee_queued = true
				te._melee_source = ze
				_ctx._melee_queue.append(te)
			ze._swarm_owned = true
			pos = ze.position
			# 不在行走接管里 → 没有"逐帧根运动"，帧步长归零（否则啃食中会按上一段的
			# 步长继续往前飘）。
			_dstep[i] = 0.0
		else:
			pos = v.host.position if _pos_is_local else v.host.global_position
			_dstep[i] = 0.0
			# 一次性动作：本 tick 的动画推进与结束时的状态转移都由这里负责，
			# 实体自己那一遍 tick（空的组件 + `chart.update` 重复计时）整段跳过。
			if _oneshot[i] != 0:
				var z1: ZombieBase = _zobj[i]
				if z1 != null:
					z1._swarm_owned = true

		# ---- 视野裁剪：屏幕外的单位只推进时间 / 位置，不写实例（纯绘制开销） ----
		var on: bool = pos.x >= _vis_left and pos.x <= _vis_right
		if not on and _onscreen[i] == 0:
			i += 1
			continue
		if on and _onscreen[i] == 0:
			# 刚走进画面：交还原路径重新准入一次（那里会把闪白 / 变体 / 换动画
			# 全部重判一遍）。这一 tick 由 `visual.tick()` 正常画，不会出现旧帧。
			v.batch_driver = null
			_drop_reason = &"enter_screen"
			_drop(i)
			continue
		_onscreen[i] = 1 if on else 0

		var c: Color = v.tint
		_tint_cur[i] = c
		var spr: CanvasItem = _spr[i]
		if spr != null:
			if spr.modulate != c:
				spr.modulate = c
			v._last_tint = c
		var cnt: int = _fcount[i]
		# M9 姿态插值：`custom.x` 传**浮点帧位置**（`fbase + 循环内帧号 + 小数权重`）。
		# shader 用 `floor` 取当前帧、`fract` 取 blend，在 t0/t1 两帧之间线性插值。
		var local_ff: float = ff
		if cnt > 0:
			# 循环取模；一次性动作夹到末帧（`t == ln` 时 `ff == cnt`）。
			local_ff = fmod(ff, float(cnt)) if looping else minf(ff, float(cnt - 1))
			# **夹到本状态最后一帧**：shader 的下一帧是 `floor(ff)+1`，而帧表是跨状态
			# 连续的一张纹理。末帧留小数会 mix 到**下一个状态第 0 帧的矩阵**。
			if local_ff > float(cnt - 1):
				local_ff = float(cnt - 1)
			if not GpuUnitAnim.pose_blend_enabled:
				local_ff = floorf(local_ff)
		var cust := Color(float(_fbase[i]) + local_ff, c.r, c.g, c.b)
		var mm: MultiMesh = _mm[i]
		var idx: int = _idx[i]
		if cust != _custom[i]:
			mm.set_instance_custom_data(idx, cust)
			_custom[i] = cust
			# 与 `push()` 同步维护 `UnitRef` 的"上次写入值"：尾交换 / 扩容时
			# `_rewrite_instance()` 会用它把被搬动的单位重画一遍，失步会跳一帧。
			var u: GpuUnitAnim.UnitRef = _uref[i]
			u.frame = cust.r
			u.tint = Color(cust.g, cust.b, cust.a)
		var vs: float = _scale[i]
		# 位置双缓冲：上一次物理 tick 的终点 = 本 tick 插值的起点。
		var moved: bool = pos.x != _pcx[i] or pos.y != _pcy[i]
		_ppx[i] = _pcx[i]
		_ppy[i] = _pcy[i]
		_pcx[i] = pos.x
		_pcy[i] = pos.y
		# 物理 tick 里也写一次：headless / 无渲染帧的环境下这是唯一的位置来源。
		# 站定单位（啃食中的僵尸）位置没变就不重写实例变换 —— 多写一次要付一次
		# `Transform2D` 组装 + 引擎调用，1000 只一起啃时这是纯浪费。
		if moved or _custom[i].r < 0.0:
			mm.set_instance_transform_2d(idx, Transform2D(Vector2(vs, 0.0), Vector2(0.0, vs), pos))
		# 一次性动作播到末帧 → **在本循环内**补结束回调（与 `_sa_tick` 的 done 分支同一动作；
		# 顺序也与慢路径一致：视觉组件先于实体 `_on_tick` 的 `chart.update`）。
		if not looping and t >= ln:
			var before: StringName = v.current_anim_name
			v._sa_done = true
			v._on_art_anim_finished(before)
			if v.current_anim_name != before:
				# 状态已在同 tick 切走（eat→smash_left→walk）：**就地重填这一格，不退出批次**。
				# 退出批次的代价是"1–2 tick 慢路径（≈22µs/次）+ 每 tick 全名单 `_append` 扫描"，
				# 500 只巨人轮流切态时实测每 tick 0.5–1 ms —— 这正是 mixed 比纯普通高 ~1.3ms 的主因。
				# `_sa_start` 已经把新状态第 0 帧推进 GPU，所以本 tick 跳过绘制是安全的。
				v._state_anim = v.current_anim_name
				v._state_ok = true
				var zr: ZombieBase = _zobj[i]
				var ur: GpuUnitAnim.UnitRef = _uref[i]
				if zr != null and ur != null:
					_fill(i, zr, v, ur, zr.z_index)
					v.batch_driver = self
					v.reset_pose_interpolation()
				continue
		i += 1
	batched_last = _n


## 把行走接管的字段原样交还 `MoveComponent`（`_drop` 的第一步）。
##
## 交还的是"此刻的连续量"：地面参考取节点当前值（下一 tick 差分为 0，不会因为
## 接管了 N 帧而补出一大段位移），标定累计 / walk_scale / actual_speed 都按最后
## 一次推进的结果写回，所以两条路径可以逐 tick 来回切换而不产生跳变。
func _release_move(i: int) -> void:
	var mv: MoveComponent = _move[i]
	var v: VisualComponent = _vis[i]
	if v != null:
		v.walk_scale = _ws[i]
	var z: ZombieBase = _zobj[i]
	if z != null:
		z._scan_wait = _scanw[i]
		z._swarm_owned = false
	if mv == null:
		return
	# 节点位置可能落后 ≤3 tick（分相提交），交还前补准：`MoveComponent` 的
	# `_local_pos` 写法直接读写 `host.position`，差 2 px 会让它下一 tick 的差分偏差。
	if mv.host != null and _hasmove[i] != 0:
		mv.host.position = Vector2(_x[i], _y[i])
		_pos_dirty[i] = 0
	if mv._ground_node != null and is_instance_valid(mv._ground_node):
		# 接管期间没写过地面节点（见 `_advance`），交还前先补上最后用过的位置，
		# 否则下一 tick 的差分 = 新帧 - 旧位置，会被当成"循环回跳"整段丢掉。
		if _gn[i] > 0:
			mv._ground_node.position = Vector2(_gprev[i], mv._ground_node.position.y)
		mv._ground_prev = mv._ground_node.position
	mv._cal_dx = _caldx[i]
	mv._cal_anim_time = _calt[i]
	mv._walk_scale = _ws[i]
	mv.actual_speed_px = _aspd[i]
	mv._last_anim = _anim[i]

## 渲染帧调用：把位置按 `Engine.get_physics_interpolation_fraction()` 插值后写进实例。
##
## 物理 tick 已经把位置直接写过了（兜底），这里覆盖成插值结果。
## 60 fps 下每帧 500 单位 ≈ 0.036 ms，可忽略。
func write_interpolated(alpha: float) -> void:
	var n := _n
	if n == 0:
		return
	var t: float = clampf(alpha, 0.0, 1.0)
	for i in n:
		if _onscreen[i] == 0:
			continue
		var x: float = _ppx[i] + (_pcx[i] - _ppx[i]) * t
		var y: float = _ppy[i] + (_pcy[i] - _ppy[i]) * t
		var vs: float = _scale[i]
		var mm: MultiMesh = _mm[i]
		# 下标取**当前**槽记录的值：同 tick 内可能有新单位按"先来在前"插到槽底，
		# `_idx` 要下一 tick 的 `_verify` 才刷新，渲染帧直接用会写到别人的实例上。
		var idx: int = (_uref[i] as GpuUnitAnim.UnitRef).idx
		# 动画时钟同样插值：`_time` 每个物理 tick 才前进一次，不插值的话
		# shader 拿到的 blend 会每 33 ms 跳一次，画面仍是"离散"的。
		# **循环回绕时不能插值**（`_time` 被 `fmod` 拉回起点，插值会反向播放一帧），
		# 这种 tick 直接取当前值。
		var t0: float = _tp[i]
		var t1: float = _time[i]
		var ta: float = t1 if t1 < t0 else t0 + (t1 - t0) * t
		var ff: float = ta * _fps[i]
		var cnt: int = _fcount[i]
		var local_ff: float = ff
		if cnt > 0:
			# 与 `_advance()` 同一分支：循环取模，一次性动作夹末帧
			# （`ff == cnt` 时取模会得到 0，末帧会闪回第 0 帧）。
			local_ff = fmod(ff, float(cnt)) if _loop[i] != 0 else minf(ff, float(cnt - 1))
			# 与 `_advance()` 同一条夹取：末帧不能 blend 到下一个状态的第 0 帧。
			if local_ff > float(cnt - 1):
				local_ff = float(cnt - 1)
			# 姿态插值总开关关掉时退回整数帧（排错 / A/B 用）。
			if not GpuUnitAnim.pose_blend_enabled:
				local_ff = floorf(local_ff)
		# ---- 位置：按**动画帧**铺开，而不是按物理 tick 铺开 ----
		#
		# 根运动是逐**动画帧**推进的（30 fps 烘焙数据 = 每 2 个 60 Hz tick 才走一格），
		# 而 `_ppx → _pcx` 只在"这一 tick 走了一格"时才有差值。于是按 tick 插值的结果是：
		# 一帧走满一格（2× 速度），下一帧原地不动 —— 实测就是"走一下、停一下"的 30 Hz 顿感
		# （旧实现还叠加了插值相位反向，见 `BattleContext._interp_alpha()`）。
		#
		# 这里改成：位置 = 当前帧位置 + 帧步长 × (插值帧号 − 当前帧号)，即把这一格的
		# 位移铺满整个动画帧（2 tick）。帧推进那一 tick 括号里是 [-1, 0]（从上一帧走到
		# 本帧），没推进那一 tick 是 [0, 1]（用上一次步长往后铺）—— 两种情况连续。
		# 姿态用的是同一个 `local_ff`，所以**身体和姿势严格同步**，既不会顿，也不会打滑。
		var dstep: float = _dstep[i]
		if dstep != 0.0:
			x = _pcx[i] + dstep * (local_ff - float(_frame[i]))
			y = _pcy[i]
		# 站定单位（x/y 两帧相同）不必每渲染帧重写变换 —— 120 fps 下这是
		# 1000 次 `Transform2D` 组装 + 1000 次引擎调用。custom 仍要写（帧号在走）。
		if x != _wpx[i] or y != _wpy[i]:
			_wpx[i] = x
			_wpy[i] = y
			mm.set_instance_transform_2d(idx,
				Transform2D(Vector2(vs, 0.0), Vector2(0.0, vs), Vector2(x, y)))
		var cust := Color(float(_fbase[i]) + local_ff, _tint_cur[i].r, _tint_cur[i].g, _tint_cur[i].b)
		mm.set_instance_custom_data(idx, cust)


## 把各数组扩到至少 `need` 个槽（只增不减，跨 tick 复用）。
##
## 容量判定必须看 `_vis`（对象数组）：`release_all()` 会把对象数组 `clear()` 成 0，
## 但 Packed 数组保留了旧长度。原来按 `_idx.size()` 判容量会提前返回，
## 于是 `_fill` 往空 `_vis` 写下标 0 直接报 "Invalid assignment of index 0"
## （2026-12-05 关卡流程回归里实测到）。两者永远在下面一起 resize，用哪个判都行。
func _ensure_capacity(need: int) -> void:
	if _vis.size() >= need:
		return
	var cap: int = maxi(need, 64)
	while cap < need:
		cap *= 2
	_idx.resize(cap)
	_z.resize(cap)
	_time.resize(cap)
	_flen.resize(cap)
	_fps.resize(cap)
	_fbase.resize(cap)
	_fcount.resize(cap)
	_scale.resize(cap)
	_frame.resize(cap)
	_tint_cur.resize(cap)
	_ppx.resize(cap)
	_dstep.resize(cap)
	_ppy.resize(cap)
	_pcx.resize(cap)
	_pcy.resize(cap)
	_tp.resize(cap)
	_gn.resize(cap)
	_custom.resize(cap)
	_tsb.resize(cap)
	_boost_seen.resize(cap)
	_vis.resize(cap)
	_mm.resize(cap)
	_uref.resize(cap)
	_buffs.resize(cap)
	_anim.resize(cap)
	_loop.resize(cap)
	_ev.resize(cap)
	_evi.resize(cap)
	_oneshot.resize(cap)
	_gnode.resize(cap)
	_gpts.resize(cap)
	_zobj.resize(cap)
	_move.resize(cap)
	_spr.resize(cap)
	_hasmove.resize(cap)
	_x.resize(cap)
	_y.resize(cap)
	_gprev.resize(cap)
	_gthr.resize(cap)
	_gms.resize(cap)
	_art.resize(cap)
	_dir.resize(cap)
	_spd.resize(cap)
	_ws.resize(cap)
	_caldx.resize(cap)
	_calt.resize(cap)
	_alim.resize(cap)
	_aspd.resize(cap)
	_rev.resize(cap)
	_cell.resize(cap)
	_row.resize(cap)
	_scanw.resize(cap)
	_reach.resize(cap)
	_onscreen.resize(cap)
	_pos_dirty.resize(cap)
	_wpx.resize(cap)
	_wpy.resize(cap)
	_mrev.resize(cap)
	_haseat.resize(cap)
	_eat_target.resize(cap)
	_eat_dps.resize(cap)
