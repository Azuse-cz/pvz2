class_name VisualComponent
extends ComponentBase

## 视觉组件：只负责"把美术演出来"。
##
## 没有美术的实体**什么都不显示** —— 不在代码里画占位方块、不画名字、不画血条。
## 占位色块是脚手架，美术就位后已全部移除；缺美术的条目先保持空白（数据里
## prefab 留空即可，工厂会静默跳过）。
##
## 美术接法（与豌豆 / 普通僵尸一致）：
##   - 美术场景根节点（含 AnimationPlayer）作为实体的子节点（如 Art）；
##   - 把该节点路径填进 art_path（或直接拖进 sprite 槽位）；
##   - play_action 驱动真实动画；flash 用 modulate 提亮；play_death 淡出。
##
## 动画事件（"出膛"帧）不在这层检测：美术的 attack 动画自带 Godot 原生
## method 轨道，**直接调能力组件的方法**（`Fire.launch` / `Produce.emit`）——
## 与参考项目 PvZ_HE 的 AnimeEvent("fire") 同机制，但省掉了宿主的转发层。

## 几何尺寸：命中判定 / 索敌用的身体宽高（**逻辑用**，不参与绘制）。
## 它是"原生大小"下的值，实际尺寸 = 这个 × `visual_scale`（见 `_apply_art_scale`）。
@export var body_size: Vector2 = Vector2(64, 76)

## 美术变换层：预制体里承载"美术缩放 + 对齐偏移"的那个节点，约定叫 `Point`。
##
## **根节点必须留在原点**：实体坐标 = 玩法锚点（脚底），缩放只发生在这一层，
## 所以"角色变大变小"永远不会把它的逻辑位置带跑，碰撞盒/索敌/掉落也不用跟着改。
@export var art_root_path: NodePath = NodePath("Point")

## **相对预制体原生大小的倍率**（由数据表灌入；1 = 原样）。
## 注意：预制体里 `Point.scale` 是 1.37 / 1.4 也好，数据里都算 1 —— 那是"这套美术的 1 倍基准"。
## 导出是为了在编辑器里也能看到/调这份镜像值（配合根节点的 debug_use_editor_values）。
@export var visual_scale: float = 1.0

## 预制体**原生美术缩放**（Point.scale）。只在 Point 被删掉后需要显式填：
## 掉落物尺寸、地面位移换算都按"原生 × visual_scale"来，没有 Point 就无从读取。
## 0 = 自动从 Point 读（还有 Point 的单位保持原行为，不用填）。
@export var native_art_scale: float = 0.0

var _art_root: Node2D = null
## 预制体原生的美术缩放（绑定时记一次，之后都用它乘倍率，避免二次缩放叠乘）。
var _art_native_scale: Vector2 = Vector2.ONE
var _art_native_body: Vector2 = Vector2.ZERO
var _art_applied: bool = false

## 美术场景根节点（拖进来）。
@export var sprite: CanvasItem = null
## 备选：相对 host 的节点路径（.tscn 里 @export 节点引用不被解析，NodePath 可靠）。
@export var art_path: NodePath = NodePath()

## 实体动作名 -> 美术动画名。只映射动作/动画不同名的素材；同名的可以不写。
const ART_ANIMS := {&"attack": &"attack", &"plantfood": &"plantfood"}
const ART_IDLE := &"idle"

## 受击提亮强度（0 = 不闪；1 = 最亮白）。植物可以调低，避免过曝。
@export var flash_strength: float = 0.8

## GPU 逐帧动画开关（逐单位 A/B）。开启后，只要当前动画在烘焙数据里，就把 `Point`
## 下的旧美术隐藏、改由 `GpuUnitAnim` 画；数据里没有的动画（大招 / 浇水等）自动回退
## 到旧 Sprite 树，动画播放器和事件轨照常跑，所以逻辑不受影响。
@export var gpu_anim: bool = true

## 烘焙数据路径（`data.json`，与源 prefab 同目录的 `gpu/`），空 = 不用 GPU。
@export var gpu_data: String = ""

var _gpu_layer: GpuUnitAnim = null
var _gpu_data_resolved := false
## 烘焙类型数据的**引用缓存**（进程级共享字典，不复制）：gpu_data 解析一次后就一直用它。
## `_sa_tick` / `_sa_start` / `action_length` / `natural_ground_speed` 不再每 tick 查表。
var _type_data: Dictionary = {}
## 部件容器显隐变了（防具三档 / 断臂掉头），需要重算变体 mesh
var _gpu_variant_dirty := true
## 数据组（data.json 的 groups）运行时显隐覆盖：`part_arm_outer` / `gate_effect_ink` 这类名字。
## 预制体删掉 Point 后没有容器节点可改，防具/断肢/效果统一走这里选 GPU 变体 mesh。
var _group_override: Dictionary[StringName, bool] = {}
## ---- 独立 GPU 模式：这个单位不需要 AnimationPlayer / Sprite2D 树 ----
## 数据里 standalone=true 时，组件自己就是状态机：时钟、循环、结束回调、事件帧、
## 地面位移全部来自烘焙数据；播放器和美术节点在 bind 时被删除。
var _sa := false
var _sa_checked := false
var _sa_time := 0.0
## `_sa_tick` 本 tick 算出的绝对帧号（G61）：同一 tick 里 push 直接复用，不再按时间重算。
var _sa_frame: int = 0
var _sa_len := 0.0
var _sa_loop := false
var _sa_fps := 30.0
var _sa_done := false
var _sa_events: Array = []
var _sa_event_i := 0
var _sa_ground: PackedVector2Array = PackedVector2Array()
var _sa_loops_override: Dictionary = {}
var _sa_methods_cache: Dictionary = {}

## T30 实验：本单位在 `GpuUnitAnim` 里的记录直接引用（`use_direct_ref` 时 push 用它
## 代替字典查找）。生命周期：`attach()` 写入、`detach()` 清空 —— 与 `_gpu_attached`
## 同生共死，失效条件只有一个（脱槽），所以不会出现"指着已回收槽位"的悬空写入。
var gpu_ref: Object = null

## T23 实验：非 null 表示"本 tick 已由批量驱动推进"，`tick()` 直接返回。
## 由 `ZombieVisualBatch` 在**校验通过后**写入，并在下一次 `tick()` 结束时自然失效
## （批次每 tick 重新决定）。默认 null = 原路径。
var batch_driver: Object = null

var _gpu_attached: bool = false
var _last_tint: Color = Color.WHITE
## 当前动画能否跳过 AnimationPlayer（缓存，按动画名失效）
var _gpu_skip_anim: StringName = &""
var _gpu_skip_ok: bool = false
## 当前动画是否在烘焙数据里（缓存，按动画名失效）
var _state_anim: StringName = &""
var _state_ok: bool = false
## 当前动画不在数据里时的兜底状态（缓存，按**类型**失效而不是按动画名）。
## 兜底只在 `idle` / `walk` / 二者皆无 三种结果里选一个，而这三个答案只取决于该类型的
## 状态表（进程级不可变，与 gpu_data 一一对应），所以确定一次就够。
## 取值：0 = 未确定，1 = idle，2 = walk，3 = 无兜底。
const FB_UNSET := 0
const FB_IDLE := 1
const FB_WALK := 2
const FB_NONE := 3
var _fallback_state: int = FB_UNSET
## GPU 模式自己的动画时钟（跳过 AP 时用它推帧号和回退时的姿态）
var _gpu_time: float = 0.0
## 渲染帧姿态插值的双缓冲（M9 扩展，覆盖**不进僵尸批**的单位：植物 / 巨人僵尸）。
##
## 僵尸批在 `ZombieVisualBatch.write_interpolated()` 里自己插值；这两组字段是给
## `_tick_gpu()` 主推送这条路的。取值都是**状态内局部帧位置**（不含 `fbase`），
## 由 `push()` 写进 `UnitRef.frame` 后减 `start` 得到 —— 见 `_record_pose_frame()`。
## `_pose_cur_f < 0` = 还没推过，`pose_interpolate()` 直接返回。
var _pose_prev_f: float = -1.0
var _pose_cur_f: float = -1.0
var _pose_tint: Color = Color.WHITE
## 最近一次"动画帧推进"带来的 x 位移（像素）。只有根运动单位非 0。
## 渲染帧用它把这一格的位移**铺满整个动画帧**，见 `pose_pos_at()`。
var _pose_step: float = 0.0
## 上一次记录姿态时真正推送的动画名。换动画就是换了帧区间基准，必须当作"重新开始"。
var _pose_anim: StringName = &""
## `_play_rate()` 的单槽缓存（动画名 -> 是否循环）。动画名不变时零查找。
var _rate_anim: StringName = &"__none__"
var _rate_is_loop: bool = true
## 位置双缓冲：只有真的在动（巨人僵尸 walk）才在渲染帧重写实例变换；
## 植物静止，`prev == cur` 时一次比较就跳过。
var _pose_prev_pos: Vector2 = Vector2.ZERO
var _pose_cur_pos: Vector2 = Vector2.ZERO
var _gpu_anim: StringName = &""
## 跳过 AP 时手动采样的 Ground 位移轨道（僵尸的走位靠它，不采就不动）
var _gpu_ground_anim: StringName = &""
var _gpu_ground_track: int = -1
var _gpu_ground_is_transform: bool = false
## 当前动画的地面轨道是不是**整条不动**（站桩单位那种全 0 轨道）。
## 是的话连 `_gpu_ground_step()` 都不必调 —— 采出来也是同一个值。
var _gpu_ground_static: bool = false
## `gpu_data|动画名 -> 地面轨道是否会动`（进程级缓存：1000 只僵尸出生时每只都会问一次）
static var _ground_moves_cache: Dictionary = {}

## 常驻底色：由玩法状态设置（例：叶绿素携带者整体染绿）。
## 冰冻蓝优先于它；受击闪白叠加在最终底色上。
## 和 CHILL_TINT 同一条通路：美术是 Sprite2D 集合，直接用 modulate 染色。
var tint: Color = Color.WHITE

## 预览虚影的 alpha（1 = 不透明）。只给手持 / 吸附这类不进 tick 的预览用：
## GPU 画出来的单位不读宿主节点 `modulate`，半透明必须经 `GpuUnitAnim` 的
## MultiMesh instance color 传到 shader（INSTANCE_CUSTOM 四路已被帧号 + tint 占满）。
## 普通单位保持 1，热路径只多一次字段读。
var preview_alpha: float = 1.0

## 预览专用 GPU 图层（`GpuUnitAnim.ensure_local()` 建的本地坐标系图层）。
##
## 只有"美术画在 HUD 画布里"的预览需要它（选卡面板的展示台）：那些位置是 UI 坐标，
## 不能挂到 `ctx.entity_root` 的世界图层上（会画到草坪上、且随相机 zoom 漂）。
## null = 走战斗图层（世界坐标，手持 / 吸附虚影 / "即将来袭"）。
## **必须在 `bind_for_preview()` 之前设**，第一次 push 就是用它建槽。
var preview_layer: GpuUnitAnim = null

## **演出速率**：动画播放速度的倍率（1 = 标准）。
##
## 生成时给僵尸随机取 0.95~1.05，让同一波僵尸不并排走、不重叠。
## 它**同时决定地面驱动位移**（僵尸的位移是读动画逐帧位移算的），
## 所以"动画多快 = 走多快"，永远不会滑步。
##
## 与 `EntityBase.rate` / `EntityBase.motion_rate()` 的分工：
##   time_scale → 个体差异（生成时 0.95~1.05），是 table 里配的底数
##   motion_rate() → 增益（减速/冰冻），由 BuffComponent 提供
##   两者和 speed_boost 一起在 `motion_scale()` 里相乘，位移也从那里取
## 改"走多快"用 motion_rate（buff）或 speed_boost（区域）；改"多久打一次"用 action_rate。
## **不要只改其中一个去凑位移** —— 只改位移不改动画就是滑步。
var time_scale: float = 1.0

## **额外**播放倍率（默认 1）。由移动组件在"草坪外加速"时临时抬高，
## 为了让动画跟上；逻辑冷却（开火/产出）不受它影响。
## 它和 `time_scale`、buff 的位移倍率是**相乘**关系，三者各管一件事：
##   time_scale  生成时的个体差异（0.95~1.05）
##   speed_boost 区域 / 临时加成（草坪外加速）
##   buff        BuffComponent.move_multiplier()（减速 / 冰冻 / 加速）
var speed_boost: float = 1.0

## **步幅标定倍率**（默认 1）：由 MoveComponent 按"数据速度 ÷ 动画自然轨道速度"
## 算出来，乘进动画总倍率。含义：数据表的速度是**权威**（Gardendless 的 WalkSPS），
## 位移仍读地面轨道（根运动、不滑步），速度通过它去改"推进速率"。
## 见 pvz2逆向结论/文档/07_僵尸移动与根运动.md。
var walk_scale: float = 1.0

var _flash_time: float = 0.0
var _art_ap: AnimationPlayer = null
## 手动推进：战斗实体（有 ctx）不让引擎每帧采样，改由本组件隔帧 `advance`。
## 烘焙动画是 30fps、关键帧离散（update=1）：隔帧推进 2 帧时间得到的关键帧序列
## 与 60Hz 逐帧采样完全一致，采样次数减半。预览实例没有 ctx，仍走引擎 idle。
##
## **例外：带方法轨（TYPE_METHOD）的动画必须逐帧推进。**
## `advance()` 内部按轨道顺序应用：方法轨可能在产出口/发射口 transform 轨之前触发，
## 隔帧时标记点只有上一帧/初始姿态 → 阳光与投掷物生成在错误位置（脚底/头顶乱飞）。
var _manual_advance: bool = false
var _advance_accum: float = 0.0
var _advance_flip: bool = false
## 动画是否含方法轨（按 Animation 资源缓存；同款单位共享）。
var _method_anim_cache: Dictionary[int, bool] = {}
## 常量轨待写动画（见 `_play_ap`）：延迟到帧末再写，与 AnimationPlayer 的采样时机一致。
var _pending_const_anim: StringName = &""
var _pending_const_queued: bool = false
## 当前动画名缓存（由 `_play_ap` 维护）。移动组件每帧要比对动画是否切了，
## 直接读这个字段，省掉一次 `AnimationPlayer.current_animation` 属性调用。
var current_anim_name: StringName = &""
## 当前需要循环重播的动作（空 = 不循环）。给"动作比逻辑时长短"的演出用：
## 叶绿素大招的 plantfood 动画可能 1 秒播完，但大招逻辑要持续 2~3 秒。
var _loop_action: StringName = &""
## 一次性动作（plantfood_on / plantfood_off）：播完只回调一次，不自动回 idle。
## 回调由 PlantBase 传入，用于把 on → food、off → 收尾串起来。
var _once_action: StringName = &""
var _once_cb: Callable = Callable()

## 地面层（美术里的 Ground 容器）：默认隐藏，只作为坐标/位移参考。
var _ground_root: Node2D = null
## Ground 下真正带位移轨道的节点（转换器叫 ground_swatch）：
## walk 动画里它逐帧前进，位移量就是角色的前进距离（PvZ_HE GroundMoveComponent 同机制）。
var _ground_motion: Node2D = null


func _init() -> void:
	component_id = &"visual"


func _on_bind() -> void:
	if sprite == null and art_path != NodePath():
		var art_node := host.get_node_or_null(art_path) as CanvasItem
		if art_node != null:
			sprite = art_node

	if sprite == null:
		return

	sprite.visible = true
	_resolve_art_root()
	_setup_shadow()
	var art := sprite.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if art != null:
		_art_ap = art
		# 幂等：预览（bind_for_preview）与 add_child 时的 _on_bind 可能都走这里，
		# 重复 connect 会报 "Signal already connected"。
		if not _art_ap.animation_finished.is_connected(_on_art_anim_finished):
			_art_ap.animation_finished.connect(_on_art_anim_finished)
		_art_ap.speed_scale = _current_speed()
		# 常量轨只扫一次（按动画资源共享）：关掉逐帧采样，播放时再把常量值补回节点。
		AnimationTrackPruner.prepare(_art_ap)
	_setup_ground()
	_apply_art_scale()

	# spawn 即进入 idle：由动画轨道接管部件显隐（转换器导出的场景里，
	# 所有皮肤变体 / 备用部件初始都是可见的，不播动画会"一排部件"站出来）。
	if _try_standalone():
		return
	_play_art_anim(ART_IDLE)


## 取本单位的 GPU 图层：预览可以指定本地图层（选卡面板），其余走战斗图层。
## 两者都不可用时返回 null（调用方回退旧 Sprite 路径 / 什么都不画）。
func _resolve_gpu_layer() -> GpuUnitAnim:
	if preview_layer != null and is_instance_valid(preview_layer):
		return preview_layer
	if host == null or host.ctx == null:
		return null
	return GpuUnitAnim.ensure(host.ctx)


## 选卡阶段的"僵尸预览"用：不经过 spawn、不注册 tick，只把美术绑定并播 idle。
## 只做 _on_bind 的事（解析美术根 / 播 idle），不动任何玩法状态。
func bind_for_preview() -> void:
	_on_bind()
	# 预览即使没有战斗 ctx（选卡面板自己建的预览图层）也能走独立 GPU：
	# 删掉播放器/精灵后立刻 push 一帧，之后由图层的 `_preview_step()` 逐帧推进待机。
	if _try_standalone(true):
		_tick_gpu(0.0, true, false)
	else:
		# 非独立模式的数据（standalone=false）也要给预览画一帧，
		# 否则美术纹理被清空后预览就是一片空白。
		_tick_gpu(0.0, false, false)
	if _gpu_attached and _gpu_layer != null:
		_gpu_layer.register_preview(self)


## 这个动画当前该不该按"循环"解释（给 `GpuUnitAnim.push()` 决定帧号是取模还是夹末帧）。
##
## 两条来源：
##   - 独立模式：`_sa_loop`（数据 `loops` + `play_action_loop()` 请求 + `force_no_loop()` 覆盖）；
##   - AP 模式：调用方通过 `play_action_loop()` 请求的循环（叶绿素大招）。
## 逐帧播放的时钟另有其主（`_sa_tick` / AnimationPlayer），这里只回答"显示要不要回绕"。
func anim_loops_now(anim: StringName) -> bool:
	if _sa:
		return _sa_loop
	return _loop_action != &"" and _loop_action == anim


## 预览的逐渲染帧推进（由 `GpuUnitAnim._preview_step()` 调）。
##
## 预览不 tick，所以没有 `delta` 从 `EntityBase` 那里来；时钟在这里自己走：
## 循环状态按数据循环（`push()` 里 fmod），单次片段播完从头再来 —— 预览要的
## 就是"一直站那儿呼吸"，不是演完一遍定格。
##
## 返回 true = 这一帧还该留在预览名单里。
func preview_advance(delta: float) -> bool:
	if not enabled or not _gpu_attached or _gpu_layer == null:
		return false
	if host == null or not is_instance_valid(host):
		return false
	var anim: StringName = current_anim_name
	if anim == &"":
		return false
	_gpu_time += delta * _play_rate(anim)
	var ln := baked_length(anim)
	if ln > 0.0 and _gpu_time >= ln:
		_gpu_time = fmod(_gpu_time, ln)
	if _sa:
		_sa_time = _gpu_time
		_sa_frame = int(_gpu_time * _sa_fps)
	# `pose_blend = true`：预览写浮点帧位置，30 fps 的烘焙数据在高刷屏上也不会一顿一顿。
	# 预览不进 `_pose_units`（见 `push()` 的登记条件），所以这里就是唯一写入者。
	_gpu_layer.push(self, anim, _gpu_time, _last_tint, _gpu_variant_dirty, -1, true)
	_gpu_variant_dirty = false
	return true


## 战斗实体第一次 tick 时接管动画推进：bind 发生在 `add_child`，那时 ctx 还没注入
## （EntityFactory 的顺序是 instantiate → add_child → spawn(ctx)），所以只能懒切换。
func _ensure_manual_advance() -> void:
	if _sa:
		return
	if _manual_advance or _art_ap == null or host == null or host.ctx == null:
		return
	if host.is_preview():
		return
	# 当前动画带方法轨时保持引擎逐帧采样（见 `_sync_process_mode`）
	if current_anim_name != &"" and _anim_has_method_tracks(_art_ap.get_animation(current_anim_name)):
		return
	_manual_advance = true
	_advance_accum = 0.0
	_art_ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL


func tick(delta: float) -> void:
	# T23 实验：本 tick 已由 `ZombieVisualBatch` 统一推进（见 `tick_batched`）。
	# 只多一次 `Object` 空判断；默认 null，生产路径与改动前完全一致。
	if batch_driver != null:
		return
	PerfProbe.begin(&"vis 动画时钟")
	if not _sa and not _sa_checked and host != null and host.ctx != null:
		_sa_checked = true
		_try_standalone()
	if _sa:
		_sa_tick(delta)
	else:
		_ensure_manual_advance()
	var gpu_skip := _sa or _gpu_can_skip_ap()
	if not _sa and _manual_advance and not gpu_skip:
		# 用**真实物理帧长**（未经 clock 缩放）：speed_scale 里已经含 clock.speed，
		# `advance` 内部还会再乘 speed_scale，这里再乘一次就是倍速平方。
		_advance_accum += get_physics_process_delta_time()
		_advance_flip = not _advance_flip
		if _advance_flip and _advance_accum > 0.0:
			_art_ap.advance(_advance_accum)
			_advance_accum = 0.0
	PerfProbe.end()

	# `gpu_skip` 时 AP **一次采样都不做**（`advance()` 都不调），`speed_scale` 是死参数；
	# 每 tick 为它算一遍 `_current_speed()`（clock → motion_scale → buffs 三层调用）
	# 纯属浪费 —— 45 株植物实测每个 tick 0.7 ms。
	if _art_ap != null and not gpu_skip:
		# 一次性动作（非循环）按**原速**推进播放器：状态机的 `auto_after` 是原速长度，
		# `animation_finished` 和 `auto_after` 必须落在同一时刻，否则接缝会定格或提前切走。
		var want := _play_rate(current_anim_name)
		if not is_equal_approx(_art_ap.speed_scale, want):
			_art_ap.speed_scale = want

	# 受击闪白 + 冰冻变蓝：底色由状态决定。
	#   只有冰冻 → 冰蓝；只有常驻 tint（如叶绿素携带者）→ 常驻色；
	#   两者同时存在 → 两个滤镜相乘（冰蓝 × 绿 = 偏青），和单独冰冻拉开差距。
	# 闪白叠加在最终底色上。对齐 PvZ_HE：冰冻时 SetSpriteGroupShaderParameter("iceSpeedDown")
	# 把单位染蓝，这里用 modulate 达成同样观感（美术是 Sprite2D 集合，没必要为 tint 上 shader）。
	if sprite != null:
		PerfProbe.begin(&"vis tint")
		var base := tint
		# 预览（手持 / 吸附）的 `sprite` 就是宿主根节点：不在这里带上 alpha，
		# prime_visual() 的 tint 写入会把 PlantPreview 设的半透明直接洗回 1。
		# GPU 路径另走 instance color，这里只是保住 CPU 兜底 / 节点 modulate。
		if host != null and host.is_preview():
			base.a *= preview_alpha
		if host != null and host.is_chilled():
			base = CHILL_TINT * tint
		if _flash_time > 0.0:
			_flash_time = maxf(0.0, _flash_time - delta)
			var k := _flash_time / 0.12
			var lift: float = 1.0 + flash_strength * k
			base = Color(base.r * lift, base.g * lift, base.b * lift)
		if sprite.modulate != base:
			sprite.modulate = base
		_last_tint = base
		PerfProbe.end()

	PerfProbe.begin(&"vis GPU")
	_tick_gpu(delta, gpu_skip, not _sa)
	PerfProbe.end()


## GPU 模式下能否**完全跳过 AnimationPlayer 采样**：
##   - 当前动画在烘焙数据里；
##   - 动画是循环的（不循环要靠 animation_finished 驱动状态机，如 die）；
##   - 没有 method 轨（Fire / Produce 这类事件轨还得由播放器触发）。
## 满足时用组件自己的时钟推进帧号，AnimationPlayer 一次采样都不做 —— 这是 GPU 路线
## 真正省下来的那 40-50ms（1000 单位时）。
func _gpu_can_skip_ap() -> bool:
	if not gpu_anim or gpu_data.is_empty() or _art_ap == null:
		return false
	var anim: StringName = current_anim_name
	if anim.is_empty():
		return false
	if _gpu_skip_anim == anim:
		return _gpu_skip_ok
	if _gpu_layer == null:
		_gpu_layer = _resolve_gpu_layer()
		if _gpu_layer == null:
			return false
	if not _gpu_layer.has_state(gpu_data, anim):
		_gpu_skip_anim = anim
		_gpu_skip_ok = false
		return false
	var a: Animation = _art_ap.get_animation(anim)
	var ok: bool = a != null and not _anim_has_method_tracks(a) and _anim_loops(a, anim)
	# 带根运动的动画（walk 等）**不能跳过 AP**：位移是靠 AP 推节点、
	# MoveComponent 读位置差得到的。跳过 AP 就没有位移，单位会卡在原地。
	_gpu_ground_static = false
	if ok:
		var t: Dictionary = _type_info()
		var ground: Dictionary = t.get("ground", {}) as Dictionary
		var key := String(anim)
		if ground.has(key):
			# **只有真的会动的地面轨道才禁止跳过 AP。**
			# 转换器给所有单位都烤了一条 ground（站桩植物整条是 0），原来只要 key 存在
			# 就判"有根运动"，于是坚果这类单位被迫继续让 AnimationPlayer 逐帧采样 ——
			# 45 株实测 2.0 ms/tick（500 僵尸档的 44%）。
			var pts: Variant = ground[key]
			if pts is Array and _ground_track_moves(pts):
				ok = false
			else:
				_gpu_ground_static = true
	_gpu_skip_anim = anim
	_gpu_skip_ok = ok
	return ok


## 地面轨道有没有实际位移（整条都是 0 = 站桩）。
##
## 只看 x：根运动的语义就是"沿 x 前进"，y 是美术对齐用的常量。
## 结果按 `gpu_data|动画名` 进程级缓存 —— 1000 只僵尸出生时每只都会问一次，
## 不缓存就是 1000 × 轨道长度 的白扫。
func _ground_track_moves(pts: Array) -> bool:
	var key := gpu_data + "|" + String(_gpu_skip_anim)
	if _ground_moves_cache.has(key):
		return bool(_ground_moves_cache[key])
	var n: int = pts.size()
	var moves := false
	if n >= 2:
		var first: Array = pts[0] as Array
		var x0: float = float(first[0])
		for i in range(1, n):
			var p: Array = pts[i] as Array
			if absf(float(p[0]) - x0) > 0.01:
				moves = true
				break
	_ground_moves_cache[key] = moves
	return moves


## 这个动画是不是"一直循环、不靠 animation_finished 驱动状态"。
## 不能只看 Animation.loop_mode：转换器导出的 walk/eat 是 LOOP_NONE，靠状态机在
## finished 后自己重播（节点 loop = true）。跳过 AP 时要按状态机的语义判断。
func _anim_loops(a: Animation, anim: StringName) -> bool:
	if a.loop_mode != Animation.LOOP_NONE:
		return true
	if _loop_action == anim:
		return true
	if host == null:
		return false
	var chart: Variant = host.get("chart")
	if chart == null:
		return false
	var node: Variant = chart.call("state_node", chart.get("current"))
	if node == null:
		return false
	return StringName(node.get("anim")) == anim and bool(node.get("loop"))


## GPU 逐帧动画：当前动画在烘焙数据里就隐藏旧美术、由 GpuUnitAnim 画；
## 否则回退旧 Sprite 树（大招 / 浇水 / 受伤阶段等）。
func _tick_gpu(delta: float = 0.0, skip_ap: bool = false, advance_time: bool = true) -> void:
	if not gpu_anim:
		return
	if not _gpu_data_resolved:
		_gpu_data_resolved = true
		if gpu_data.is_empty() and host != null and not host.scene_file_path.is_empty():
			var m := GpuUnitAnim.manifest()
			if m.has(host.scene_file_path):
				gpu_data = String(m[host.scene_file_path])
	if gpu_data.is_empty():
		return
	if _gpu_layer == null:
		_gpu_layer = _resolve_gpu_layer()
		if _gpu_layer == null:
			return
	var anim: StringName = current_anim_name
	# 当前动画是否在烘焙数据里：只有动画切换才查（每 tick 查一次等于每单位一次
	# 静态字典查找 + 一次 String 分配，1000 单位时白烧 CPU）。
	var usable := false
	if anim == _state_anim:
		usable = _state_ok
	else:
		usable = not anim.is_empty() and _gpu_layer.has_state(gpu_data, anim)
		_state_anim = anim
		_state_ok = usable
	if not usable:
		# 不回 CPU：数据里没有当前动画时，用 idle 兜底继续走 GPU。
		# 宁可帧停在 idle，也不要切回 Sprite2D（纹理已清空，切回去等于空白）。
		#
		# 兜底结果按类型缓存：狙击手/跳舞僵尸这类缺状态的单位会**每 tick** 走到这里，
		# 原来每 tick 两次 `has_state()`（静态表查找 + String 分配）。状态表在进程缓存期内
		# 不变，所以只在第一次确定，之后直接读 `_fallback_state`。
		if _fallback_state == FB_UNSET:
			if _gpu_layer.has_state(gpu_data, &"idle"):
				_fallback_state = FB_IDLE
			elif _gpu_layer.has_state(gpu_data, &"walk"):
				_fallback_state = FB_WALK
			else:
				_fallback_state = FB_NONE
		if _fallback_state == FB_IDLE:
			anim = &"idle"
			usable = true
		elif _fallback_state == FB_WALK:
			anim = &"walk"
			usable = true
	if usable:
		if not _gpu_attached:
			_gpu_attached = _gpu_layer.attach(self, anim)
		if _gpu_attached:
			_set_art_hidden(true)
			var t := 0.0
			if skip_ap:
				# 自己推进动画时钟，AnimationPlayer 一次采样都不做。
				if _gpu_anim != anim:
					_gpu_anim = anim
					_gpu_time = _art_ap.current_animation_position if _art_ap != null else 0.0
				if advance_time:
					_gpu_time += delta * _play_rate(anim)
				else:
					_gpu_time = _sa_time
				# 全 0 的地面轨道没有采样价值（结果恒等于首帧），跳过。
				if not _gpu_ground_static:
					_gpu_ground_step(anim)
				t = _gpu_time
			elif _art_ap != null:
				t = _art_ap.current_animation_position
				_gpu_time = t
			# G61：standalone 的 `_sa_tick` 已经算过本 tick 帧号，直接传下去复用。
			var hint: int = _sa_frame if _sa else -1
			# M9 姿态插值：`pose_blend = true` 让 `push()` 写**浮点**帧位置，
			# shader 用 `floor`/`fract` 在相邻两帧矩阵之间 mix。
			# 这里是非僵尸批单位（植物 / 巨人僵尸 / 偶尔掉出批的僵尸）唯一的主推送点。
			#
			# 预览也写浮点帧（30 fps 数据在高刷屏上才不顿），但**不进 `_pose_units`**：
			# 预览的时针由 `GpuUnitAnim._preview_step()` 每渲染帧直推（`preview_advance()`），
			# 再进那张按物理 tick 双缓冲的名单只会两个写入者抢同一个实例。
			var is_prev: bool = host != null and host.is_preview()
			_gpu_layer.push(self, anim, t, _last_tint, _gpu_variant_dirty, hint, true)
			if is_prev:
				# 预览的逐帧推进由图层驱动（`_preview_step`）：这里顺手补齐登记，
				# 覆盖"先 bind、后被 `preview_set_active(true)` 重新挂回"这条路径。
				_gpu_layer.register_preview(self)
			else:
				_record_pose_frame(anim)
			_gpu_variant_dirty = false
			return
	if _gpu_attached:
		# 回退前把播放器对齐到自己推进的时钟，否则旧 Sprite 会从第 0 帧开始跳一下。
		if _gpu_skip_ok and _art_ap != null and _gpu_anim == current_anim_name and _gpu_time > 0.0:
			var own: Animation = _art_ap.get_animation(_gpu_anim)
			var seek_t: float = _gpu_time
			if own != null and own.length > 0.0:
				seek_t = fmod(_gpu_time, own.length)
			_art_ap.seek(seek_t, true)
		_gpu_layer.detach(self)
		_gpu_attached = false
	_set_art_hidden(false)


## 记录本 tick 的帧位置与位置，供渲染帧在两次逻辑 tick 之间补间（M9 扩展）。
##
## 取值来源是 `push()` **真正写进实例**的值（`UnitRef.frame - start`），所以渲染帧补间的
## 起点与"物理 tick 写入值"逐位一致，不会出现两套帧号。
func _record_pose_frame(anim: StringName) -> void:
	var u := gpu_ref as GpuUnitAnim.UnitRef
	if u == null or u.count <= 0:
		return
	var f: float = u.frame - float(u.start)
	var p: Vector2 = host.global_position if host != null else Vector2.ZERO
	# 第一次记录 / 换了动画（walk→eat、攻击、die）时两端取同一个值：
	#   - 从第 0 帧"滑"过来会让身体一瞬间从起步姿势拉到现在；
	#   - 跨状态插值更糟：`_pose_prev_f` 属于上一个状态，帧号基数不同，
	#     插出来的中间值可能落在别的状态的行上（画面上是部件错位）。
	var first := _pose_cur_f < 0.0 or anim != _pose_anim
	# 帧推进那一 tick 的位移 → 渲染帧按"帧内进度"铺开（根运动是逐动画帧走的，
	# 按 tick 铺会出现"走一格停一格"，见 `pose_pos_at()`）。
	if first:
		_pose_step = 0.0
	elif floorf(f) != floorf(_pose_cur_f):
		_pose_step = p.x - _pose_cur_pos.x
	_pose_prev_f = f if first else _pose_cur_f
	_pose_cur_f = f
	_pose_prev_pos = p if first else _pose_cur_pos
	_pose_cur_pos = p
	_pose_tint = _last_tint
	_pose_anim = anim


## 复位渲染帧姿态插值的双缓冲（= "下一帧不插值，直接画当前值"）。
##
## **什么时候必须调**：本单位要（重新）登记进 `GpuUnitAnim._pose_units` 之前。
## 名单是"进批即摘、掉批重登"的自愈名单，而受击闪白 / 换 z / 换变体 / 走进画面
## 都会让同一只僵尸在一场战斗里进出名单很多次。摘除时不清缓冲的话，重登后的第一帧
## 会拿"上一次掉批时"的帧位置与位置去插值 —— 实测偏差最大 10.4 帧姿态 / 20.7 px 位置
## （2026-12-04 开窗口探针），画面上就是"僵尸被打一下抽一下、身体飘出去再弹回来"。
func reset_pose_interpolation() -> void:
	_pose_prev_f = -1.0
	_pose_cur_f = -1.0
	_pose_prev_pos = Vector2.ZERO
	_pose_cur_pos = Vector2.ZERO
	_pose_step = 0.0
	_pose_anim = &""


## 渲染帧 alpha 对应的**状态内局部帧位置**（不含 `fbase`）。`-1` = 还没推过 / 未挂槽。
##
## 抽成独立函数是为了可测：headless 下 `MultiMesh.get_instance_custom_data()` 走 dummy
## 渲染器读不回来（实测返回全 0），所以回归只断言这个纯计算结果，
## 写入那一句是直通（`pose_interpolate()`）。
func pose_frame_at(alpha: float) -> float:
	if _pose_cur_f < 0.0:
		return -1.0
	var u := gpu_ref as GpuUnitAnim.UnitRef
	if u == null or u.count <= 0:
		return -1.0
	var cnt: float = float(u.count)
	# **循环回绕那一 tick 不能插值**：时间被 `fmod` 拉回起点，插值会让动画反着播一帧。
	var f: float = _pose_cur_f if _pose_cur_f < _pose_prev_f \
		else _pose_prev_f + (_pose_cur_f - _pose_prev_f) * clampf(alpha, 0.0, 1.0)
	var local: float
	if u.loop:
		local = fmod(f, cnt)
		if local < 0.0:
			local += cnt
	else:
		local = f
	# shader 的下一帧是 `floor(ff) + 1`，帧表跨状态连续 —— 末帧留小数会 mix 到下一个
	# 状态的第 0 帧矩阵。与 `GpuUnitAnim.push()` 的 `pose_blend` 分支同一条夹取规则。
	return minf(local, cnt - 1.0)


## 渲染帧 alpha 对应的实例位置。静止单位返回 `_pose_cur_pos`。
##
## **位移过大时不插值**（瞬间换位：出生 / 击退 / 瞬移 / 吸附）。否则那一帧会画出
## 一条从旧位置横穿到新位置的残影。阈值取 2 格宽（没有 ctx 时退回 160 px）。
const TELEPORT_PX_FALLBACK := 160.0

func pose_pos_at(alpha: float) -> Vector2:
	if _pose_prev_pos.distance_squared_to(_pose_cur_pos) > _teleport_px_sq():
		return _pose_cur_pos
	if _pose_step == 0.0:
		# 站定 / 速度驱动：按 tick 插值即可（这类单位位置本来就逐 tick 连续变化）。
		return _pose_prev_pos.lerp(_pose_cur_pos, clampf(alpha, 0.0, 1.0))
	# 根运动：位移是**逐动画帧**推进的（30 fps 数据 = 每 2 个 60 Hz tick 走一格），
	# 按 tick 插值的结果是"一帧走满一格、下一帧原地不动"。这里按帧内进度铺开：
	#   位置 = 当前帧位置 + 帧步长 × (帧内进度 − 当前帧号)
	# `lf` 与姿态用的是同一个插值帧，所以**身体和姿势严格同步**（不顿、不打滑）。
	# 帧边界上的误差只有相邻两帧步长之差（实测 <0.1 px），肉眼不可见。
	var lf := pose_frame_at(alpha)
	if lf < 0.0:
		return _pose_cur_pos
	return Vector2(_pose_cur_pos.x + _pose_step * (lf - _pose_cur_f), _pose_cur_pos.y)


func _teleport_px_sq() -> float:
	var d := TELEPORT_PX_FALLBACK
	if host != null and host.ctx != null and host.ctx.grid != null:
		d = host.ctx.grid.cell_size.x * 2.0
	return d * d


## 渲染帧：把姿态（以及移动中的位置）在上一 tick 与本 tick 之间插值后写进 GPU 实例。
##
## 由 `GpuUnitAnim.write_pose_interpolated()` 调用，**已进僵尸批的单位不会走到这里**
## （那条路在 `ZombieVisualBatch.write_interpolated()` 里做同样的插值）。
##
## 硬切项与 shader 一致：UV / visible / 逐帧 modulate 不参与插值（shader 侧取当前帧），
## 这里只改 `INSTANCE_CUSTOM.x` 的小数部分，等价于只插值部件矩阵。
func pose_interpolate(alpha: float) -> void:
	# 组件被停用（死亡 / 被宿主整体关掉）后**不再写实例**：此时动画由 tween 的
	# `_sa_death_step()` 逐帧 `push()`，两条路抢同一个实例就是高频闪烁（2026-12-05）。
	if not enabled or not _gpu_attached or _pose_cur_f < 0.0:
		return
	var u := gpu_ref as GpuUnitAnim.UnitRef
	if u == null or u.mm == null or u.count <= 0 or u.idx < 0:
		return
	var local := pose_frame_at(alpha)
	if local < 0.0:
		return
	var mm: MultiMesh = u.mm
	var idx: int = u.idx
	mm.set_instance_custom_data(idx, Color(float(u.start) + local,
		_pose_tint.r, _pose_tint.g, _pose_tint.b))
	# 位置：只有真的在动才写（植物静止，`prev == cur` 时一次比较就跳过）。
	if _pose_prev_pos != _pose_cur_pos:
		var vs: float = visual_scale
		mm.set_instance_transform_2d(idx,
			Transform2D(Vector2(vs, 0.0), Vector2(0.0, vs), pose_pos_at(alpha)))


# ------------------------------------------------------------------
# 独立 GPU 模式：组件自己当状态机，删掉 AnimationPlayer 和 Sprite2D 树
# ------------------------------------------------------------------

## 数据里 `standalone=true` 的单位：删播放器/美术节点，改由组件用烘焙数据推进。
## 需要 ctx（预览实例没有 ctx，仍走旧 Sprite 路径）。
func _try_standalone(allow_preview: bool = false) -> bool:
	# 注意：这里**不要求** `host.ctx` —— 选卡面板的预览没有战斗坐标系，
	# 但它有自己的本地图层（`preview_layer`），同样能独立 GPU。
	if not gpu_anim or host == null:
		return false
	# 预览实例带着 ctx 但不进 tick：默认走 Sprite2D 路径；
	# bind_for_preview 会显式 allow_preview，并在删除后立刻 push 一帧 GPU。
	if host.is_preview() and not allow_preview:
		return false
	if gpu_data.is_empty():
		var m := GpuUnitAnim.manifest()
		if m.has(host.scene_file_path):
			gpu_data = String(m[host.scene_file_path])
		_gpu_data_resolved = true
	if gpu_data.is_empty():
		return false
	if _gpu_layer == null:
		_gpu_layer = _resolve_gpu_layer()
	if _gpu_layer == null:
		return false
	var t := _type_info()
	if t.is_empty():
		return false
	if not bool(t.get("standalone", false)) and not _can_self_drive(t):
		return false
	_sa = true
	# 只删**主**播放器：子场景（PlantFoodFx 等）自己的播放器不能动，
	# 否则叶绿素特效会静默失效。主播放器就是 `_on_bind` 认的那个直接子节点。
	var main_ap := _art_ap
	if main_ap == null and sprite != null:
		main_ap = sprite.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if main_ap != null:
		main_ap.queue_free()
	_art_ap = null
	if bool(t.get("strip_tree", false)):
		# 整棵美术树都不要：Ground（位移参考）先挪到根下，再删 Point。
		var ground := host.get_node_or_null("Point/anim/Ground") as Node2D
		if ground != null:
			ground.reparent(host, false)
		var pt := host.get_node_or_null("Point")
		if pt != null:
			pt.queue_free()
	else:
		# 只删精灵，保留容器节点：防具三档 / 断肢用容器显隐表达变体。
		# 根运动不靠精灵：用一个纯 Node2D 接住烘焙的 ground 逐帧位移，
		# MoveComponent 照旧读它的位置差，逻辑一行不改。
		if _ground_motion != null and is_instance_valid(_ground_motion):
			var rm := Node2D.new()
			rm.name = &"GpuRootMotion"
			host.add_child(rm)
			rm.transform = _ground_motion.transform
			_ground_motion = rm
		for s in host.find_children("*", "Sprite2D", true, false):
			var rel := String(host.get_path_to(s))
			if rel.begins_with("Point/anim/"):
				s.queue_free()
	# **切独立前先把"一次性播放"的待办接过来**（2026-12-06 土豆雷事故）：
	# 状态机在组件还没绑好时就会 `play_action_once(plant)`（AP 路径），第一个 tick
	# 才 `_try_standalone()` → `_sa_start(idle)` 会把它当过期回调清掉 → 种植动画播完
	# 没人接 → 土豆雷永远卡在 plant 态、自己不出土。
	# 只有"待办片段 == 当前状态动画"（种植 / 出土这类开场一次性动作）才需要续上；
	# 其余（绑定早期误播的 idle 轮播）仍按过期清掉。
	var pending_once: StringName = _once_action
	var pending_cb: Callable = _once_cb
	_sa_start(ART_IDLE)
	# 预制体已经没有 AnimationPlayer 时，出生时 StateChart.start() 发出的初始动画
	# （僵尸是 walk）会被旧路径丢掉，独立模式这里必须按当前状态重新对齐，
	# 否则僵尸一直停在 idle、根运动也不动。
	if host != null and host.has_method(&"current_state_anim"):
		var want: StringName = host.call(&"current_state_anim") as StringName
		if want != &"" and _gpu_layer != null and _gpu_layer.has_state(gpu_data, want):
			_sa_start(want)
	if pending_once != &"":
		if pending_once == current_anim_name:
			_once_action = pending_once
			_once_cb = pending_cb
		else:
			_once_action = &""
			_once_cb = Callable()
	if _sa and not _sa_ground.is_empty():
		var move_comp := host.get_component(&"move") as MoveComponent
		# 预制体把 Point 整棵删掉后，场景里已经没有 Ground 节点：
		# 用烘焙数据里的 ground 样本新建一个纯 Node2D 接住逐帧位移。
		if _ground_motion == null and move_comp != null:
			var rm := Node2D.new()
			rm.name = &"GpuRootMotion"
			host.add_child(rm)
			_ground_motion = rm
		if _ground_motion != null:
			# 对齐首帧样本，避免切换瞬间跳一格；再让移动组件重新绑定新节点。
			_ground_motion.position = _sa_ground[0]
			if move_comp != null:
				move_comp.rebind_ground_motion()
	return true


## 预制体已经没有**主** AnimationPlayer（僵尸 / 向日葵删掉了）时，不能只认数据里的
## `standalone` 标记：只要烘焙数据自己够独立驱动（有 `states` + `lengths`，循环 /
## 地面位移 / 方法事件都在），就让组件接管状态机。
##
## 只看 `sprite` 直接子节点：`_on_bind` 拿到的 `_art_ap` 就是这一个；`PlantFoodFx`
## 这类子场景里还有自己的播放器，不能当成"主播放器"（否则向日葵会被判定为
## "还有 AP"，但实际没有任何播 idle/special 的播放器 → 不播动画、不出阳光）。
func _can_self_drive(t: Dictionary) -> bool:
	if host == null:
		return false
	# 主播放器还在就交给它：方法轨 / 状态动画都以它为准。
	if sprite != null and sprite.get_node_or_null("AnimationPlayer") != null:
		return false
	var states: Dictionary = t.get("states", {}) as Dictionary
	var lengths: Dictionary = t.get("lengths", {}) as Dictionary
	return not states.is_empty() and not lengths.is_empty()


## 切一段烘焙动画：重置时钟 / 结束标记 / 事件游标 / 地面样本。
func _sa_start(anim: StringName) -> void:
	if not _sa or _gpu_layer == null:
		return
	var t := _type_info()
	if t.is_empty():
		return
	if not (t.get("states", {}) as Dictionary).has(String(anim)):
		return
	current_anim_name = anim
	_gpu_anim = anim
	_sa_time = 0.0
	_gpu_time = 0.0
	# 帧号必须一起归零：`_tick_gpu(0, true, false)` 会拿 `_sa_frame` 当 frame_hint，
	# 留着上一段动画的帧号（如 walk 的 60）会让新动画**首帧直接画成末帧**
	# （push 里非循环夹到 count-1），看起来就是"动作一上来就结束"。
	_sa_frame = 0
	_sa_done = false
	_sa_fps = float(t.get("fps", 30.0))
	_sa_len = float((t.get("lengths", {}) as Dictionary).get(String(anim), 0.0))
	var loops: Dictionary = t.get("loops", {}) as Dictionary
	# 循环有三种来源，优先级从高到低：
	#   1. `force_no_loop()` 的显式覆盖（wallnut / bonkchoy 的"一段播完接下一段"）；
	#   2. **调用方请求的循环**（`play_action_loop()`，典型 = 叶绿素大招 plantfood）；
	#   3. 烘焙数据 `loops`（idle / walk 循环，攻击 / die 不循环）。
	# 第 2 条是 2026-12-06 补的：原来 `_sa_start` 只读数据，于是"大招动画要比逻辑活得更久"
	# 这条需求在独立 GPU 单位上根本表达不出来 —— plantfood 播一遍就定格，
	# 只能靠"播完重启"在 AP 路径上凑合，看着就是一闪然后卡住。
	var key := String(anim)
	var req_loop := false
	if _sa_loops_override.has(key):
		req_loop = bool(_sa_loops_override[key])
	elif idle_playlist.has(anim):
		# 待机轮播的一段：**必须不循环**，否则永远播不完、也就永远换不到下一段。
		# 判定放在数据 `loops` 之前，早于 `force_no_loop()` 的调用时机也成立。
		req_loop = false
	elif _loop_action == anim:
		req_loop = true
	else:
		req_loop = bool(loops.get(key, false))
	_sa_loop = req_loop
	# **清掉过期的一次性动作**：拿到新动画时旧的 `_once_action` 已经不可能播完
	# （它的片段不在屏幕上了），留着只会让 `_on_art_anim_finished` 的分支永远错位。
	# 典型事故：绑定早期的 `play_action_once(idle3)` 被 `_try_standalone` 的
	# `_sa_start(idle)` 顶掉 → `_once_action=idle3` 永久残留 → 待机走了循环分支，
	# 轮播再也不触发（菜问 / 坚果"站着不动、偶尔闪一下"）。
	if _once_action != &"" and _once_action != anim:
		_once_action = &""
		_once_cb = Callable()
	_sa_events = (t.get("methods", {}) as Dictionary).get(String(anim), []) as Array
	_sa_event_i = 0
	_sa_ground = _ground_samples(t, anim)
	_gpu_variant_dirty = true
	# 换动画 → 批量准入的前提（循环 / 有方法事件 / 状态在数据里）全部可能变了。
	#
	# **立刻按新状态推一帧**：状态切换发生在本 tick 的视觉推进之后
	# （`chart.update` 在组件 tick 之后跑），不补这一发，渲染帧会先重复上一状态的
	# 最后一帧 —— 肉眼就是"动画衔接时卡一帧"。所有单位（植物 / 僵尸 / 巨人）同一处理。
	if _gpu_attached and _gpu_layer != null and host != null and not host.is_preview():
		_tick_gpu(0.0, true, false)
		# 把状态缓存标脏：批量准入的契约仍是"换动画当帧不可批量"，
		# 下一 tick 回慢路径重算一次（只多一次 has_state 查表）。
		_state_anim = &""


## 取某动画的地面样本：优先用类型级预编译的 `PackedVector2Array`（`GpuUnitAnim` 建缓存时生成）。
##
## 兼容分支：老缓存 / 手工构造的字典没有 `ground_packed` 时，按旧路径临时转换一次，
## 保证不会因为缓存形态差异丢掉逐帧位移（这条只在异常数据下走）。
func _ground_samples(t: Dictionary, anim: StringName) -> PackedVector2Array:
	var key := String(anim)
	var packed: Dictionary = t.get("ground_packed", {}) as Dictionary
	var hit: Variant = packed.get(key)
	if hit is PackedVector2Array:
		return hit
	var raw: Array = (t.get("ground", {}) as Dictionary).get(key, []) as Array
	var pts := PackedVector2Array()
	pts.resize(raw.size())
	for i in raw.size():
		var p: Array = raw[i] as Array
		pts[i] = Vector2(float(p[0]), float(p[1]))
	return pts


## 每帧：时钟 → 事件帧 → 地面位移 → 结束回调（非循环）。
func _sa_tick(delta: float) -> void:
	if not _sa or _gpu_layer == null:
		return
	var fps := _sa_fps
	_sa_time += delta * _play_rate(current_anim_name)
	if _sa_len > 0.0 and _sa_loop and _sa_time > _sa_len:
		_sa_time = fmod(_sa_time, _sa_len)
		_sa_event_i = 0
	var frame := int(_sa_time * fps)
	_sa_frame = frame
	while _sa_event_i < _sa_events.size():
		var ev: Array = _sa_events[_sa_event_i] as Array
		if int(ev[0]) > frame:
			break
		_fire_event(ev)
		_sa_event_i += 1
	if _ground_motion != null and not _sa_ground.is_empty():
		var gi: int = mini(frame, _sa_ground.size() - 1)
		_ground_motion.position = _sa_ground[gi]
	if not _sa_loop and _sa_len > 0.0 and _sa_time >= _sa_len:
		_sa_time = _sa_len
		if not _sa_done:
			_sa_done = true
			_on_art_anim_finished(current_anim_name)


## 本 tick 能否交给批量驱动：只做**字段读取**，不查表、不分配。
##
## 前提全部满足时才走批量推进；任何一条不满足（换动画、受击闪白、变体脏、
## 一次性动作已经播完）就返回 false，由调用方退回 `tick()` 原路径。
## **循环与一次性动作都能批**：一次性动作（巨人 eat / smash_left / fire、读报两段式）
## 的末帧夹取、方法事件（`smash_cell` / `emit_at`）由批量循环按同一语义处理。
##
## **不要给这个判定加结果缓存**（试过一次，已回退）：`_sa_events` / `_gpu_attached` /
## `_flash_time` / `_gpu_variant_dirty` 都可能被**测试夹具或调试指令直接改字段**，
## 绕过任何 setter；缓存一旦和这些字段失步，就会把"不可批量"的单位判成可批量
## （表现是闪白/换动画当帧不生效）。判定本身只有 7 次字段读（≈0.15µs），
## 不值得用一个会失步的缓存换 —— 真正的收益在推进循环里，不在这个闸门。
func batch_ready() -> bool:
	# `enabled` 必须在这里判：调用方（批次驱动）虽然也判，但资格函数本身
	# 必须回答"这个单位现在能不能被批量推进"，否则任何新调用方都会漏掉死亡/禁用。
	if not enabled:
		return false
	return _batch_check()


## `batch_ready()` 的判定体（与入口分开只是为了把注释留在两处，不改变求值顺序）。
func _batch_check() -> bool:
	if not _sa or not _gpu_attached or _gpu_layer == null:
		return false
	# 当前动画必须已经在烘焙数据里（`_state_ok` 由 `_tick_gpu` 在换动画那帧刷新）。
	# 换动画 / 数据缺状态时这里为 false → 当帧退回原路径，不会把单位画成空白或冻住。
	if not _state_ok or _state_anim != current_anim_name:
		return false
	if _sa_len <= 0.0:
		return false
	# **已经播完的一次性动作必须交回慢路径**：批量推进到末帧就当 tick `_drop`，
	# 下一 tick 由 `_sa_tick` 补 `_sa_done` 与结束回调（`auto_to` 转移）。
	# 少了这条，它会在 准入 → 推进到末帧 → 交还 → 再准入 之间每 tick 空转，
	# 结束回调永远轮不到（与 2026-12-05 的啃食空转同一形态）。
	if not _sa_loop and _sa_time >= _sa_len:
		return false
	if _flash_time > 0.0 or _gpu_variant_dirty:
		return false
	if host == null:
		return false
	# 有活跃 buff（冰冻 / 减速 / 加速）时不能批：快速推进循环按 `_tsb` 跑满速，
	# 而且那里只写 `v.tint`，会把 CHILL_TINT 隔帧洗回原色（实测冰蓝闪一帧就没）。
	# 交回慢路径后 `tick_batched()` 才按 `motion_rate()` 推进并写冰蓝实例色。
	var b: Variant = host.get("buffs")
	if b != null and (b as BuffComponent).enabled:
		return false
	return true


## 批量驱动调用的最小 tick（T23 实验）。
##
## **等价性**：本函数逐句对应 `_sa_tick()` + `tick()` 的 tint 段 + `_tick_gpu()` 的
## standalone 分支（`skip_ap=true, advance_time=false`），表达式与顺序都不改：
##   1. `_sa_time += delta × clock_base × motion_scale() × walk_scale`（= `_current_speed()`）
##   2. 循环回跳 `fmod`，事件游标清零（前提保证事件表为空）
##   3. `frame = int(_sa_time × fps)` → `_sa_frame`
##   4. 根运动：`_ground_motion.position = _sa_ground[min(frame, n-1)]`
##   5. tint：`tint` / `CHILL_TINT × tint`（闪白已由 `batch_ready()` 排除）
##   6. `push(..., anim_time=_sa_time, hint=frame)`，并把 `_gpu_time` 对齐
##
## `clock_base` 由批次在循环外算一次（`maxf(0.1, clock.speed)`），**同一 tick 内不变**。
func tick_batched(delta: float, clock_base: float) -> void:
	# 与 `_play_rate()` 同式：一次性动作**不乘 `walk_scale`**（步幅标定只属于循环的位移动画）。
	var speed: float = clock_base * motion_scale() * (walk_scale if _sa_loop else 1.0)
	_sa_time += delta * speed
	if _sa_len > 0.0 and _sa_loop and _sa_time > _sa_len:
		_sa_time = fmod(_sa_time, _sa_len)
		_sa_event_i = 0
	elif _sa_len > 0.0 and _sa_time > _sa_len:
		_sa_time = _sa_len
	var frame: int = int(_sa_time * _sa_fps)
	_sa_frame = frame
	if _ground_motion != null and not _sa_ground.is_empty():
		_ground_motion.position = _sa_ground[mini(frame, _sa_ground.size() - 1)]
	if sprite != null:
		var base := tint
		if host != null and host.is_chilled():
			base = CHILL_TINT * tint
		if sprite.modulate != base:
			sprite.modulate = base
		_last_tint = base
	_gpu_time = _sa_time
	_gpu_layer.push(self, current_anim_name, _sa_time, _last_tint, false, frame)


## 方法事件：烘焙存 [帧, "节点路径", 方法名, 参数数组]，和 AnimationPlayer 的
## 方法轨语义一致（直接调目标节点的方法）。节点路径是相对宿主的（`Produce` / `Fire`）。
func _fire_event(ev: Array) -> void:
	if ev.size() < 4 or host == null:
		return
	var path := String(ev[1])
	# 兼容老格式 "节点:方法"；标准烘焙只存节点路径（`Produce`）。
	var cut := path.find(":")
	if cut > 0:
		path = path.substr(0, cut)
	var node := host.get_node_or_null(NodePath(path))
	if node == null:
		return
	var method := StringName(ev[2])
	var args_v: Variant = ev[3]
	var args: Array = []
	if typeof(args_v) == TYPE_ARRAY:
		args = args_v as Array
	elif args_v != null:
		args = [args_v]
	node.callv(method, args)


## 跳过 AP 时手动采样 Ground 位移轨：僵尸的位移只读这个节点的 transform
## （`MoveComponent._tick` 拿它算本帧位移）。只采这一条轨，比整台播放器便宜得多。
func _gpu_ground_step(anim: StringName) -> void:
	if _ground_motion == null or _art_ap == null:
		return
	var a: Animation = _art_ap.get_animation(anim)
	if a == null or a.length <= 0.0:
		return
	if _gpu_ground_anim != anim:
		_gpu_ground_anim = anim
		_gpu_ground_track = -1
		var root: Node = null
		if _art_ap.root_node != NodePath():
			root = _art_ap.get_node_or_null(_art_ap.root_node)
		if root == null:
			root = _art_ap.get_parent()
		if root == null:
			return
		var rel := String(root.get_path_to(_ground_motion))
		var want_transform := rel + ":transform"
		var want_position := rel + ":position"
		for i in a.get_track_count():
			var path := String(a.track_get_path(i))
			if path == want_transform:
				_gpu_ground_track = i
				_gpu_ground_is_transform = true
				break
			if path == want_position:
				_gpu_ground_track = i
				_gpu_ground_is_transform = false
				break
	if _gpu_ground_track < 0:
		return
	var t := fmod(_gpu_time, a.length)
	var v: Variant = a.value_track_interpolate(_gpu_ground_track, t)
	if _gpu_ground_is_transform and v is Transform2D:
		_ground_motion.transform = v
	elif not _gpu_ground_is_transform and v is Vector2:
		_ground_motion.position = v


## 受伤阶段 / 盔甲会改 `part_*` 容器的显隐，这些是**运行时状态**、没烘进动画数据，
## GPU 画不出来 —— 这种单位回退旧 Sprite 树（正确性优先，装甲/断肢单位本来也不多）。
func _torso_needs_sprites() -> bool:
	if _sa:
		return false
	if host == null:
		return false
	var ds := host.get_component(&"damage_stage") as DamageStageComponent
	if ds != null and ds.stage > 0:
		return true
	return false


func _set_art_hidden(hidden: bool) -> void:
	if _art_root == null or not is_instance_valid(_art_root):
		return
	if _art_root.visible != not hidden:
		_art_root.visible = not hidden


func _gpu_release() -> void:
	if _gpu_layer != null and is_instance_valid(_gpu_layer):
		_gpu_layer.unregister_preview(self)
		if _gpu_attached:
			_gpu_layer.detach(self)
	_gpu_attached = false
	# 脱槽后不允许再由批量驱动推进（否则 `tick()` 会一直早退，单位冻住）。
	batch_driver = null
	_set_art_hidden(false)


## 容器显隐 / 防具阶段变了。DamageStage / Armor 组件通过 host 转调这里。
func invalidate_variant() -> void:
	_gpu_variant_dirty = true


## 预览（手持 / 吸附虚影）的显隐。预览不 tick，`Node2D.visible=false` 拦不住
## `GpuUnitAnim` 里的实例，必须显式摘槽；重新显示前再 `prime_visual()` 会重新挂上。
func preview_set_active(active: bool) -> void:
	if active:
		return
	if _gpu_layer != null and is_instance_valid(_gpu_layer):
		_gpu_layer.unregister_preview(self)
		if _gpu_attached:
			_gpu_layer.detach(self)
	_gpu_attached = false
	_set_art_hidden(true)


## 部件/容器组显隐（**数据驱动**）：名字来自 data.json 的 `groups`
## （全路径 `part_head/gate_head_armor_cone_norm` 或叶子名 `gate_head_armor_cone_norm`）。
##
## 预制体还有同名容器时同步改一下（未删 Point 的单位行为不变）；
## 没有容器时只记覆盖，GPU 变体 mesh 仍能正确换档 —— 这就是删掉 Point 后
## 防具三档 / 断臂掉头 / 黄油墨水仍可用的入口。
## 返回是否真的作用到了容器或数据组（用来决定要不要报警）。
func set_part_visible(part: StringName, visible: bool) -> bool:
	if part == &"":
		return false
	var applied := false
	if sprite != null:
		var node := _find_named(sprite, part)
		if node != null:
			node.visible = visible
			applied = true
	if has_part_group(part):
		applied = true
	# **无条件记录**：防具 / 断肢的初始档位在 spawn 时设置，那时 GPU 图层可能还没
	# attach；先记下来，等 attach 用 group_variant_key 一次性算出正确的变体位。
	_group_override[part] = visible
	_gpu_variant_dirty = true
	return applied


## 数据里有没有这个组（全路径或叶子名）。给"容器改名前先查引用"用。
func has_part_group(part: StringName) -> bool:
	if part == &"":
		return false
	var t := _type_info()
	for g in (t.get("groups", []) as Array):
		var full := String(g)
		if full == String(part) or full.get_file() == String(part):
			return true
	return false


## 把数据组覆盖拼成变体位串（`GpuUnitAnim` 在找不到场景容器时用它选 mesh）。
## 基准是数据里的 `default_vkey`（没有就全 0），再叠加 `set_part_visible` 的覆盖。
func group_variant_key() -> String:
	var t := _type_info()
	if t.is_empty():
		return ""
	var groups: Array = t.get("groups", []) as Array
	if groups.is_empty():
		return ""
	var base := String(t.get("default_vkey", ""))
	if base.length() != groups.size():
		base = "0".repeat(groups.size())
	var bits: Array[String] = []
	for i in groups.size():
		bits.append(base[i])
	for i in groups.size():
		var full := String(groups[i])
		var leaf := full.get_file()
		if _group_override.has(full):
			bits[i] = "1" if bool(_group_override[full]) else "0"
		elif _group_override.has(leaf):
			bits[i] = "1" if bool(_group_override[leaf]) else "0"
	return "".join(bits)


func _type_info() -> Dictionary:
	if not gpu_anim or gpu_data.is_empty():
		return {}
	if not _type_data.is_empty():
		return _type_data
	if _gpu_layer == null:
		# spawn 阶段的防具 / 断肢初始化也要能查到 groups：ctx 已就绪就提前把图层建出来。
		_gpu_layer = _resolve_gpu_layer()
		if _gpu_layer == null:
			return {}
	# gpu_data 只在解析阶段赋值一次（空 → manifest 路径），之后不再变；
	# 刷新时按单位重新绑定同一个组件，新单位从空缓存重新取。
	_type_data = _gpu_layer.type_info(gpu_data)
	return _type_data


func _on_unbind() -> void:
	_gpu_release()


## 实体被 queue_free 时不会走组件 _unbind，这里兜底：离开场景树就把槽位还回去，
## 否则 GPU 槽位数组里会留下失效对象。
func _exit_tree() -> void:
	_gpu_release()


# ------------------------------------------------------------------
# 地面层（Ground）
# ------------------------------------------------------------------

# ------------------------------------------------------------------
# 美术变换层（大小 / 对齐）
# ------------------------------------------------------------------

## 找到承载美术变换的节点，并记下它的**原生**缩放（只在第一次绑定时记）。
func _resolve_art_root() -> void:
	if _art_applied:
		return
	_art_root = host.get_node_or_null(art_root_path) as Node2D
	if _art_root == null:
		# 没配路径就按结构约定找：根下名为 Point 的那层（转换器产物的约定）
		_art_root = _find_named(host, &"Point")
	if _art_root != null:
		_art_native_scale = _art_root.scale
	elif native_art_scale > 0.0:
		# Point 已删除：用 Inspector 填的原生缩放，保证掉落物和位移换算与旧版一致。
		_art_native_scale = Vector2(native_art_scale, native_art_scale)
	_art_native_body = body_size
	_art_applied = true


## 把数据表的 `visual_scale` 落到美术层上。
##
## 只改 `Point.scale`（美术层），**不动根节点** —— 这就是"角色一直在原点"的做法：
## 放大只放大画面，不放大坐标。体型 `body_size` 跟着放大（掉落锚点、产出口高度要用），
## 但移动速度 / 射程这些**玩法数值不跟**（它们来自数据表，且地面驱动会反向补偿）。
## 运行时改大小（调试 / 将来的"变大"效果）：改完立刻生效，根节点仍然不动。
## 生成期不要调这个 —— 那时组件还没 bind，工厂直接写 `visual_scale` 字段即可。
func set_visual_scale(value: float) -> void:
	visual_scale = maxf(value, 0.01)
	if is_bound():
		_apply_art_scale()


func _apply_art_scale() -> void:
	_resolve_art_root()
	if _art_root != null:
		_art_root.scale = _art_native_scale * visual_scale
	body_size = _art_native_body * visual_scale
	# M7：缓存 `art_scale()` 的结果。`MoveComponent.tick()` 每 tick 每单位要问它一次
	# （位置写入 / 标定 / 速度平滑三处共用），而它只在 `set_visual_scale` 或重新解析
	# 美术根时才会变。缓存把"一次方法调用 + 两次字段读 + 一次乘"降到"一次字段读"。
	_art_scale_cache = _art_native_scale.x * visual_scale


## `art_scale()` 的缓存值，由 `_apply_art_scale()` 维护。
## 0 表示还没算过（`_art_native_scale` 尚未解析），此时退回现算。
var _art_scale_cache: float = 0.0


## 美术当前的**绝对**缩放（原生 × 数据倍率）。
## 掉落碎片按它缩放 —— 不要再从部件精灵的 `global_scale / scale` 反推。
##
## M7：热路径（`MoveComponent.tick` 每 tick 每单位一次）读缓存；缓存未建立时现算一次。
func art_scale() -> float:
	if _art_scale_cache > 0.0:
		return _art_scale_cache
	return _art_native_scale.x * visual_scale


## 找 Ground 容器并隐藏它；同时挑出带位移轨道的子节点作为"移动参考"。
## 找不到 Ground 时一切照旧（MoveComponent 会退回速度驱动）。
func _setup_ground() -> void:
	if sprite == null:
		return
	_ground_root = _find_named(sprite, &"Ground")
	if _ground_root == null:
		return
	# 代码里再保一道隐藏：地面层只是数据参考，不该画出来（美术里通常也已隐藏）。
	_ground_root.visible = false
	# 优先 ground_swatch（转换器产物），否则取第一个 Node2D 子节点。
	_ground_motion = _find_named(_ground_root, &"ground_swatch")
	if _ground_motion == null:
		for c in _ground_root.get_children():
			if c is Node2D:
				_ground_motion = c as Node2D
				break


## 阴影层：美术里的 Shadow 是装饰，必须统一压到所有角色之下。
## 否则每株的 Shadow 与自己的部件 z 带交错，图集合批被打断
## （实测：45 株向日葵 80 draw call，阴影改全局后 2）。
const SHADOW_Z := -4090


func _setup_shadow() -> void:
	for root in [sprite, host]:
		var root_node := root as Node
		if root_node == null:
			continue
		var shadow := root_node.get_node_or_null("Shadow") as CanvasItem
		if shadow == null:
			continue
		shadow.z_as_relative = false
		shadow.z_index = SHADOW_Z
		return


func _find_named(root: Node, target: StringName) -> Node2D:
	for c in root.get_children():
		if c.name == target and c is Node2D:
			return c as Node2D
		var found := _find_named(c, target)
		if found != null:
			return found
	return null


func has_ground_motion() -> bool:
	return _ground_motion != null and is_instance_valid(_ground_motion)


func ground_motion_node() -> Node2D:
	return _ground_motion


## 冰冻时把单位染成冰蓝（有 chill buff 就染，buff 到期自动恢复）。
const CHILL_TINT := Color(0.62, 0.82, 1.35)


## 受击反馈。由伤害结算方显式调用（不是信号）。
func flash(duration: float = 0.12) -> void:
	_flash_time = duration


## 播放动作：只驱动真实动画；没有对应动画就什么都不做（不模拟）。
func play_action(action: StringName) -> void:
	_rate_override = -1.0
	_loop_action = &""
	_once_action = &""
	_once_cb = Callable()
	_play_art_anim(action)


## 循环播放一个动作，直到再次调用 play_action（或 play_action_loop）切走。
## 对应 PvZ2 `playAnimation("Food", Infinity)`：大招动画要比逻辑活得更久。
## 存的是**解析后的动画名**，不是动作名 —— 动画映射表改了也能对上。
func play_action_loop(action: StringName) -> void:
	_rate_override = -1.0
	_once_action = &""
	_once_cb = Callable()
	_loop_action = resolve_anim(action)
	_play_art_anim(action)


## 待机片段轮播（数据驱动）：给一组片段，空闲时"播完接下一段"重复，随机不连同一个。
##
## 为什么放在组件里而不是各植物自己回调：植物（菜问 / 坚果）原来在
## `_on_character_spawn` 里手工 `force_no_loop + play_action_once`，但那一刻组件可能
## 还没完成绑定（图层 / 数据未就绪）→ 第一次调用静默失效，待机退化成"数据里循环的那一段"，
## 表现是站着不动 / 偶尔闪一下、轮播再也不触发。
## 改成**声明式列表**后不受调用时机影响：谁来播 idle（状态机 / 大招结束 / 换损伤档）
## 都会自动走轮播。
var idle_playlist: Array[StringName] = []
## 上一段播的是列表里的第几段（随机 avoid-repeat）。
var _idle_index: int = -1
## 防止 `_play_art_anim(idle)` ↔ `_start_next_idle()` 递归。
var _idle_pick_active: bool = false


## 设置待机轮播列表（空列表 = 回到"数据里 idle 循环"的老行为）。
## `clips` 允许是 `Array[StringName]` 或普通 Array；重复项 / 空名会被丢掉。
func set_idle_playlist(clips: Array) -> void:
	idle_playlist.clear()
	for c in clips:
		var n := StringName(c)
		if n != &"" and not idle_playlist.has(n):
			idle_playlist.append(n)
	_idle_index = -1
	for n in idle_playlist:
		force_no_loop(n)
	# 当前正停在 idle：立刻换到新列表的一段（坚果换损伤档时用）。
	# 注意 `current_anim_name` 可能还是旧列表里的片段，也要算"在待机"。
	if not idle_playlist.is_empty() and _idle_pick_active == false:
		if current_anim_name == ART_IDLE or idle_playlist.has(current_anim_name) 				or (not _sa and _art_ap != null):
			_start_next_idle()


## 播列表里的下一段待机（随机、不连着同一个；单段列表就固定那一段）。
func _start_next_idle() -> void:
	if _idle_pick_active:
		return
	var n := idle_playlist.size()
	if n == 0:
		return
	var pick := 0
	if n > 1:
		pick = randi() % n
		if pick == _idle_index:
			pick = (pick + 1) % n
	_idle_index = pick
	_idle_pick_active = true
	_play_art_anim(idle_playlist[pick])
	_idle_pick_active = false


## 一次性动作：播完停在末帧并回调一次（不自动回 idle）。
## 用于 plantfood_on / plantfood_off 这类"必须和下一段接上"的动画。
## 没有对应动画时立刻回调，避免大招序列卡死。
func play_action_once(action: StringName, on_finished: Callable = Callable()) -> bool:
	_rate_override = -1.0
	_loop_action = &""
	_once_action = &""
	_once_cb = Callable()
	var anim := resolve_anim(action)
	if anim == &"":
		if on_finished.is_valid():
			on_finished.call()
		return false
	_once_action = anim
	_once_cb = on_finished
	if not _play_art_anim(action):
		_once_action = &""
		_once_cb = Callable()
		if on_finished.is_valid():
			on_finished.call()
		return false
	return true


## 当前动画的**一次性播放倍率**：>0 时覆盖 `_play_rate()` 的常规速率。
## 用途 = 叶绿素大招的 `plantfood_on/off` 起手 / 收招放慢一点提高存在感。
## `plantfood` 正片**不用倍率**：它靠 `play_action_loop()` 原速循环到逻辑结束，
## 片段的静态尾帧已在烘焙数据里裁掉；时长比片段短就截断，比片段长就继续回绕。
## `play_action*` 入口会重置，不会漏到普攻 / 待机。
var _rate_override: float = -1.0


## 给**刚播放**的动画设一次性倍率（紧跟 `play_action_once` / `play_action_loop` 调用）。
func set_action_rate(rate: float) -> void:
	_rate_override = rate if rate > 0.0 else -1.0


## 这个动作在美术里有没有对应动画。
func has_action(action: StringName) -> bool:
	return resolve_anim(action) != &""


## 把某个动作对应的动画强制设成**不循环**（只改内存里的资源，不动磁盘文件）。
##
## 用途：`play_action_once` 靠 `animation_finished` 回调，而引擎循环的片段永远不结束 ——
## "一段播完接下一段"的待机轮换会卡在这个片段上（菜问的 idle 在美术里就是 loop_mode=1）。
## 同款植物共用同一份动画资源，改一次对全部实例生效，行为一致。
func force_no_loop(action: StringName) -> bool:
	var anim := resolve_anim(action)
	if anim == &"":
		return false
	if _sa:
		_sa_loops_override[String(anim)] = false
		if current_anim_name == anim:
			_sa_loop = false
		return true
	if _art_ap == null:
		return false
	var a := _art_ap.get_animation(anim)
	if a == null:
		return false
	if a.loop_mode != Animation.LOOP_NONE:
		a.loop_mode = Animation.LOOP_NONE
	return true


## 烘焙数据里某段动画的长度（秒）；数据里没有返回 -1。
##
## 独立 GPU 模式没有 AnimationPlayer，状态机的 `auto_after`（两段式动作的串联时长）
## 只能以烘焙产物为唯一真相 —— 不要把这个数字手抄进 .tscn（美术重导就会漂移）。
func baked_length(anim: StringName) -> float:
	if gpu_data.is_empty():
		var m := GpuUnitAnim.manifest()
		if host != null and m.has(host.scene_file_path):
			gpu_data = String(m[host.scene_file_path])
	if gpu_data.is_empty():
		return -1.0
	var t := _type_info()
	var lengths: Dictionary = t.get("lengths", {}) as Dictionary
	if not lengths.has(String(anim)):
		return -1.0
	return float(lengths[String(anim)])


## 独立 GPU（精灵树已删）时，从**烘焙图集**直接拼出"掉落用精灵组"。
##
## 返回一个**未入树**的 Node2D（子节点是带 region 的 Sprite2D，世界变换已按当前帧算好），
## 调用方交给 `DropPiece.spawn_group()` 后自行 queue_free。找不到该组返回 null。
##
## **优先用 `ParticleDrops` 的烘制备份**（转换器烘的"掉落件"：断臂是小臂+手掌，
## 掉头是整颗头），而不是身上的整条手臂；没有对应粒子组时才退到同名身体容器。
## 几何口径与 shader 完全一致：每帧 15 个 float =
##   [m11, m21, m12, m22, tx, ty, visible, u0, v0, u1, v1, r, g, b, a]
## 四边形尺寸 = uv_px（裁剪后的图块），锚点偏移 = (base 原点 + offset) × (uv_px / base_px)。
func bake_drop_group(group_name: StringName) -> Node2D:
	if gpu_data.is_empty() or _gpu_layer == null or host == null or group_name == &"":
		return null
	var t := _type_info()
	var atlas := t.get("atlas") as Texture2D
	var parts: Array = t.get("parts", []) as Array
	if atlas == null or parts.is_empty():
		return null
	var asked := String(group_name).trim_prefix("particles:")
	# 掉落件优先：`ParticleDrops/head` / `ParticleDrops`（手臂）/ 身体同名组。
	var candidates: Array[String] = []
	if asked.contains("head"):
		candidates = ["ParticleDrops/head", asked]
	elif asked.contains("arm"):
		candidates = ["ParticleDrops/arm", "ParticleDrops", asked]
	else:
		candidates = [asked]
	var gname := ""
	for cand in candidates:
		for p0 in parts:
			for g in ((p0 as Dictionary).get("groups", []) as Array):
				if String(g) == cand:
					gname = cand
					break
			if gname != "":
				break
		if gname != "":
			break
	if gname == "":
		return null
	var u := gpu_ref as GpuUnitAnim.UnitRef
	var frame_f: float = u.frame if u != null and u.frame >= 0.0 else float(_sa_frame)
	var fi_req: int = int(floorf(frame_f))
	var root := Node2D.new()
	root.transform = Transform2D(Vector2(visual_scale, 0.0), Vector2(0.0, visual_scale),
		host.global_position)
	var count := 0
	for i in parts.size():
		var p2: Dictionary = parts[i]
		var hit := false
		for g in (p2.get("groups", []) as Array):
			if String(g) == gname:
				hit = true
				break
		if not hit:
			continue
		var frames: Array = p2.get("frames", []) as Array
		if frames.is_empty():
			continue
		var fi: int = clampi(int(floorf(frame_f)), 0, frames.size() - 1)
		var f: Array = frames[fi] as Array
		if f.size() < 15 or float(f[6]) < 0.5:
			continue
		var base := Vector2(float(p2["base_px"][0]), float(p2["base_px"][1]))
		var atlas_size := atlas.get_size()
		var uv_px := Vector2(absf(float(f[9]) - float(f[7])),
			absf(float(f[10]) - float(f[8]))) * atlas_size
		var k := Vector2(uv_px.x / maxf(base.x, 0.001), uv_px.y / maxf(base.y, 0.001))
		var x0 := -base.x * 0.5 if bool(p2["centered"]) else 0.0
		var y0 := -base.y * 0.5 if bool(p2["centered"]) else 0.0
		var off := Vector2(float(p2["offset"][0]), float(p2["offset"][1]))
		var m11 := float(f[0])
		var m21 := float(f[1])
		var m12 := float(f[2])
		var m22 := float(f[3])
		var sp := Sprite2D.new()
		sp.texture = atlas
		sp.region_enabled = true
		sp.region_rect = Rect2(Vector2(float(f[7]), float(f[8])) * atlas_size, uv_px)
		sp.centered = false
		sp.offset = Vector2((x0 + off.x) * k.x, (y0 + off.y) * k.y)
		sp.position = Vector2(float(f[4]), float(f[5]))
		sp.rotation = atan2(m21, m11)
		var sx := Vector2(m11, m21).length()
		var sy := Vector2(m12, m22).length()
		if m11 * m22 - m12 * m21 < 0.0:
			sx = -sx
		sp.scale = Vector2(sx, sy)
		sp.modulate = Color(float(f[11]), float(f[12]), float(f[13]), float(f[14]))
		sp.z_index = count
		root.add_child(sp)
		count += 1
	if count == 0:
		root.free()
		return null
	# 归一化倍率：`ParticleDrops` 副本的帧矩阵没有跟着本体的归一化缩放（本体部件被
	# 转换器压到 0.78125，副本还是原尺度），直接掉会比本体大约 1.28 倍 ——
	# 玩家报的"掉落部件都很大"。用**同名部件**在粒子组 / 本体组里的矩阵缩放比还原。
	# 由 `DamageStageComponent._spawn_drop` 取这条 meta 传给 `DropPiece.spawn_group`。
	if gname.begins_with("ParticleDrops"):
		var body_group := "part_head" if asked.contains("head") else "part_arm_outer"
		root.set_meta(&"drop_uniform_scale", _baked_scale_ratio(parts, gname, body_group, fi_req))
	return root


## 同名部件在**粒子组 / 本体组**里的矩阵缩放比（中位数）。1.0 = 不需要缩放。
func _baked_scale_ratio(parts: Array, particle_group: String, body_group: String,
		frame_index: int) -> float:
	var body: Dictionary[String, float] = {}
	for p0 in parts:
		var p2: Dictionary = p0
		if not _part_in_group(p2, body_group):
			continue
		var frames: Array = p2.get("frames", []) as Array
		if frames.is_empty():
			continue
		var f: Array = frames[clampi(frame_index, 0, frames.size() - 1)] as Array
		if f.size() < 15 or float(f[6]) < 0.5:
			continue
		body[String(p2["name"]).get_file()] = Vector2(float(f[0]), float(f[1])).length()
	if body.is_empty():
		return 1.0
	var ratios: Array[float] = []
	for p0 in parts:
		var p3: Dictionary = p0
		if not _part_in_group(p3, particle_group):
			continue
		var frames2: Array = p3.get("frames", []) as Array
		if frames2.is_empty():
			continue
		var f2: Array = frames2[clampi(frame_index, 0, frames2.size() - 1)] as Array
		if f2.size() < 15 or float(f2[6]) < 0.5:
			continue
		var leaf := String(p3["name"]).get_file()
		if not body.has(leaf):
			continue
		var src: float = Vector2(float(f2[0]), float(f2[1])).length()
		if src > 0.0001:
			ratios.append(body[leaf] / src)
	if ratios.is_empty():
		return 1.0
	ratios.sort()
	return clampf(ratios[ratios.size() / 2], 0.2, 5.0)


func _part_in_group(part: Dictionary, group: String) -> bool:
	for g in (part.get("groups", []) as Array):
		if String(g) == group:
			return true
	return false


## 把动作切到真动画。返回是否真的播了。
## 动作名先查映射表，查不到就用动作名本身当动画名。
func _play_art_anim(action: StringName) -> bool:
	if _sa:
		var a := resolve_anim(action)
		if a == &"":
			return false
		# 待机轮播：任何"播 idle"的入口（状态机 / 大招结束 / 换档）都换成列表里的下一段。
		if action == ART_IDLE and not idle_playlist.is_empty() and not _idle_pick_active:
			_start_next_idle()
			return true
		_sa_start(a)
		return true
	if _art_ap == null or sprite == null:
		return false
	var anim: StringName = action
	if ART_ANIMS.has(action):
		anim = ART_ANIMS[action]
	if not _art_ap.has_animation(anim):
		return false
	_play_ap(anim)
	return true


## 播放动画的唯一出口。常量轨的待写值必须补：这些轨已被
## `AnimationTrackPruner` 关掉采样，不补就会停在上一条动画留下的
## `visible` / `texture` 状态（典型：idle 隐藏的部件在 walk 里没显示出来）。
##
## **写值必须延迟到帧末**：AnimationPlayer 的轨道采样本来就发生在帧末/下一帧，
## 同步写会让 `play()` 的调用方在同一帧里读到新动画姿态。实测这会破坏掉落尺寸归一化
## （`DamageStageComponent` 在掉头那一帧用本体容器量世界缩放，提前变形就量错）。
func _play_ap(anim: StringName) -> void:
	if _sa:
		_sa_start(anim)
		return
	if _art_ap == null:
		return
	_art_ap.speed_scale = _current_speed()
	_art_ap.play(anim)
	current_anim_name = anim
	_pending_const_anim = anim
	if not _pending_const_queued:
		_pending_const_queued = true
		call_deferred("_apply_pending_constants")
	_sync_process_mode(anim)
	# 状态切换发生在视觉推进之后（`chart.update` 在后面跑）：立刻按新动画第 0 帧推一发，
	# 否则渲染帧会先重复上一状态的最后一帧（植物换动作时的"卡一帧"）。
	# 只对已挂 GPU 的非预览单位生效；批量准入仍按原契约在下一 tick 重新判定。
	if _gpu_attached and _gpu_layer != null and host != null and not host.is_preview():
		_tick_gpu(0.0, false, false)


## 按动画是否有方法轨切换推进方式：
##   有方法轨 → 引擎逐帧采样（方法事件与 transform 轨同帧一致，产出口/发射口位置正确）
##   无方法轨 → 隔帧手动推进（walk/idle/eat 这类纯关键帧动画）
func _sync_process_mode(anim: StringName) -> void:
	if _sa or _art_ap == null or host == null or host.ctx == null or host.is_preview():
		return
	var a: Animation = _art_ap.get_animation(anim)
	var has_methods := _anim_has_method_tracks(a)
	if has_methods:
		if _manual_advance:
			_manual_advance = false
			_advance_accum = 0.0
		if _art_ap.callback_mode_process != AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE:
			_art_ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
		return
	# 无方法轨：交回手动隔帧推进
	if not _manual_advance:
		_manual_advance = true
		_advance_accum = 0.0
	if _art_ap.callback_mode_process != AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL:
		_art_ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL


func _anim_has_method_tracks(a: Animation) -> bool:
	if a == null:
		return false
	var id: int = a.get_instance_id()
	if _method_anim_cache.has(id):
		return bool(_method_anim_cache[id])
	var found := false
	for t in a.get_track_count():
		if a.track_get_type(t) == Animation.TYPE_METHOD:
			found = true
			break
	_method_anim_cache[id] = found
	return found


## 帧末把当前动画的常量轨值写进本实例的节点（同帧多次切换取最后一次）。
##
## **先 `advance(0)` 再补常量**：常量轨（典型 `visible`）和变化轨（`transform`）必须是
## 同一个采样帧的值。只提前补写 visible 而 transform 还是上一帧/场景默认，就会出现
## "花瓣/脸显示在脚底"这种错位。`advance(0)` 不推进时间，只把当前时间点的轨道应用一遍。
func _apply_pending_constants() -> void:
	_pending_const_queued = false
	if _sa:
		return
	if _art_ap == null or not is_instance_valid(_art_ap):
		return
	_art_ap.advance(0.0)
	AnimationTrackPruner.apply_constants(_art_ap, _pending_const_anim)


## 动作播完的回调：状态机驱动优先。
func _on_art_anim_finished(name: StringName) -> void:
	if _art_ap == null and not _sa:
		return

	# 一次性动作（plantfood_on / plantfood_off）：停在末帧，回调给大招序列。
	# 必须在"循环动作"和"状态机驱动"之前，否则会被 idle 兜底抢走。
	if _once_action != &"" and name == _once_action:
		_once_action = &""
		var cb := _once_cb
		_once_cb = Callable()
		if cb.is_valid():
			cb.call()
		return

	# 待机轮播：这一段播完 → 接下一段。放在一次性动作之后、状态机之前：
	# 列表里的片段在数据里可能是 loop=true（美术把它当循环做的），不能让它吃掉轮播。
	if idle_playlist.has(name):
		_start_next_idle()
		return

	# 循环动作（叶绿素大招）：播完立刻从头再来，直到 play_action 切走。
	# 必须放在"状态机驱动"之前：大招期间 chart 一直是 idle，会被下面的兜底抢走。
	if _loop_action != &"" and name == _loop_action:
		_play_ap(name)
		return

	var chart: StateChart = host.get("chart") if host != null else null
	if chart != null and chart.current != &"":
		var node := chart.state_node(chart.current)
		if node != null and node.anim != &"":
			if node.anim == name:
				if node.loop:
					# 循环状态（walk / eat / idle）：无缝重播
					_play_ap(name)
					return
				# 非循环：die 停在末帧；两段式动作在**当 tick** 就推进状态机。
				# 不推进的话 `auto_after` 要下一 tick 才兑现，渲染帧会重复末帧一 tick
				# （肉眼就是"衔接时卡一帧"）。只对按动画长度校准过的状态生效 ——
				# 植物 produce 的 auto_after 是业务节奏，不能被动画末端抢走。
				if _sa and node.auto_to != &"":
					var ln: float = baked_length(name)
					if ln > 0.0 and absf(node.auto_after - ln) < 0.02:
						chart.change(node.auto_to)
						return
				return
			# 状态已切走（竞态）：立刻切到新状态的动画
			if _play_art_anim(node.anim):
				return

	# 兜底（状态没声明动画的素材，如豌豆的 attack）：非循环动作播完回 idle。
	#
	# **预览实例**（选卡面板里的展示、手持虚影）没有状态机在跑（chart.current 为空），
	# 走到这里就没人接手了 —— 非循环的 idle 片段播完会定在最后一帧，看着像卡死。
	# 所以预览自己接一段 idle：反复播放，和"在场上一直重复待机"是同一条规则。
	if name == ART_IDLE:
		if host != null and host.is_preview():
			_play_ap(name)
		return
	if _sa:
		# 独立模式：烘焙数据里 idle 循环就不用管；非循环才补播一次。
		if _gpu_layer != null and _gpu_layer.has_state(gpu_data, ART_IDLE) \
				and not bool(_sa_loops_override.get(String(ART_IDLE), true)):
			_play_ap(ART_IDLE)
		return
	if _art_ap.has_animation(ART_IDLE):
		var idle_anim := _art_ap.get_animation(ART_IDLE) as Animation
		if idle_anim.loop_mode != Animation.LOOP_LINEAR:
			_play_ap(ART_IDLE)


## 本单位的**表观倍率**：不含全局时钟（clock.speed 由 `_current_speed` 单独乘）。
##
## 这是"动画播多快"的唯一算式：
##   个体差异(time_scale) × 区域加成(speed_boost) × 该单位的位移倍率(host.motion_rate())
##
## **位移也读它**（`MoveComponent` 的速度驱动分支），所以任何时候
## "动画多快 = 走多快"都成立；给僵尸上减速，动作和位移一起慢下来，不会滑步
## （原版同机制：位移来自动画轨道，加速的唯一入口是推进速率）。
func motion_scale() -> float:
	var unit := 1.0
	if host != null:
		unit = host.motion_rate()
	return maxf(0.0, time_scale * speed_boost * unit)


## 动画真正用的播放速率（含全局倍速 / 暂停恢复后的值）。调试和测试可直接读。
func art_speed_scale() -> float:
	return _current_speed()


## 当前动画一个完整循环的长度（秒）。步幅标定按整周期平均，
## 避免被动画里的"快段/慢段"单帧带偏。
## 没有当前动画时返回 0：`AnimationPlayer.current_animation_length` 在 stop 之后
## 会每帧报 "AnimationPlayer has no current animation"，不能让它兜底。
func current_animation_length() -> float:
	if _sa:
		return _sa_len
	if _art_ap == null or current_anim_name == &"":
		return 0.0
	if _art_ap.current_animation != current_anim_name:
		return 0.0
	return _art_ap.current_animation_length


## 当前正在播的动画名（测试 / 调试用）。读 `_play_ap` 维护的缓存，不碰引擎属性。
func current_animation() -> StringName:
	return current_anim_name


## 本单位是不是**独立 GPU**（主 AnimationPlayer 与部件精灵树都已删除，动画由烘焙数据驱动）。
## 别的组件要按名字找 `Sprite2D`（掉落锚点等）之前必须先问这个：独立模式下精灵不存在，
## "找不到"是既定事实，不是缺资源 —— 只有非独立单位查不到时才该报警告。
func is_standalone() -> bool:
	return _sa


## 某个动画里地面层的**自然前进速度**（Point 局部像素 / 动画秒，未乘美术缩放）。
## 直接从 Ground 的 transform 轨道首尾差算，不需要真的播一遍。
## MoveComponent 用它做"瞬时步幅标定"：切到 walk 时第一帧就把 walk_scale 设对，
## 避免"狂暴第一轮还按旧倍率慢慢走"。
func natural_ground_speed(anim: StringName) -> float:
	if _sa:
		if _gpu_layer == null:
			return 0.0
		var info := _type_info()
		var samples: Array = (info.get("ground", {}) as Dictionary).get(String(anim), []) as Array
		var ln := float((info.get("lengths", {}) as Dictionary).get(String(anim), 0.0))
		if samples.size() < 2 or ln <= 0.0:
			return 0.0
		var first: Array = samples[0] as Array
		var last: Array = samples[samples.size() - 1] as Array
		return absf(float(last[0]) - float(first[0])) / ln
	if _art_ap == null or _ground_motion == null or not _art_ap.has_animation(anim):
		return 0.0
	var a: Animation = _art_ap.get_animation(anim)
	if a == null or a.length <= 0.0:
		return 0.0
	var root: Node = null
	if _art_ap.root_node != NodePath():
		root = _art_ap.get_node_or_null(_art_ap.root_node)
	if root == null:
		root = _art_ap.get_parent()
	if root == null:
		return 0.0
	var rel := String(root.get_path_to(_ground_motion))
	var want_transform := rel + ":transform"
	var want_position := rel + ":position"
	for i in a.get_track_count():
		var path := String(a.track_get_path(i))
		if path != want_transform and path != want_position:
			continue
		var keys: int = a.track_get_key_count(i)
		if keys < 2:
			continue
		var first: Variant = a.track_get_key_value(i, 0)
		var last: Variant = a.track_get_key_value(i, keys - 1)
		var dx: float = 0.0
		if first is Transform2D and last is Transform2D:
			dx = (last as Transform2D).origin.x - (first as Transform2D).origin.x
		elif first is Vector2 and last is Vector2:
			dx = (last as Vector2).x - (first as Vector2).x
		else:
			continue
		return absf(dx) / a.length
	return 0.0


func _current_speed() -> float:
	var base: float = 1.0
	if host != null and host.ctx != null:
		base = maxf(0.1, host.ctx.clock.speed)
	return base * motion_scale() * walk_scale


## "原速"播放倍率：全局倍速 × 表观倍率（`time_scale` / `speed_boost` / buff），
## **不含步幅标定** `walk_scale`。
func _natural_rate() -> float:
	var base: float = 1.0
	if host != null and host.ctx != null:
		base = maxf(0.1, host.ctx.clock.speed)
	return base * motion_scale()


## 这个动画**应该用多快的倍率播**。
##
## `walk_scale` 是"让走路轨道速度等于数据速度"的反推系数（见 `MoveComponent` 的
## 步幅标定），语义上只对**循环的移动/待机状态**（walk / walk_newspaper / eat / idle）
## 成立。套到**一次性动作**（砸击 `smash_left` / 投掷 `fire` / 破报纸 `newspaper_defeat` /
## 大招 `plantfood_on`·`plantfood_off` / `die`）上会出两个问题：
##   1. 片段按 1.9–4 倍速播完（僵尸 `walk_scale≈1.9`、狂暴读报僵尸实测 3.16），
##      动作被压扁成一闪而过；
##   2. 状态机的 `auto_after` 是**原速**长度（`_calibrate_auto_after()` 取 Animation 长度），
##      于是"两段连起来的动画"在接缝处必然对不上 —— 尾巴定格等超时、或提前切走。
##      实测：`paper_break`（42 帧 / 1.4 s）在狂暴读报僵尸身上 3.16 倍速播完，
##      之后冻在原地约 1 秒才接 `walk`。
## 一次性动作回到原速后两者严格对齐：片段正好铺满状态，接缝是连续的一帧。
##
## 性能：`(动画名 -> 是否循环)` 单槽缓存，命中时只有一次 StringName 比较 + 两次乘法
## （未缓存时每次要走类型表查找，实测 1.23 µs/次；`_current_speed()` 基线 0.80 µs）。
func _play_rate(anim: StringName) -> float:
	var base: float = 1.0
	if host != null and host.ctx != null:
		base = maxf(0.1, host.ctx.clock.speed)
	# 一次性倍率（大招三段拼接）必须写在时钟之后，否则会被 `base = ...` 覆盖。
	if _rate_override > 0.0:
		base *= _rate_override
	var ms := motion_scale()
	if anim != _rate_anim:
		var t := _type_info()
		if t.is_empty():
			# 烘焙数据还没就绪（首 tick）：按"循环"处理 = 旧行为，且**不缓存**结论。
			return base * ms * walk_scale
		var loops: Dictionary = t.get("loops", {}) as Dictionary
		_rate_anim = anim
		_rate_is_loop = true if loops.is_empty() else bool(loops.get(String(anim), true))
	return base * ms * (walk_scale if _rate_is_loop else 1.0)


## 烘焙数据里这个动画是不是循环状态（循环 = 状态内语义，见 GPU动画总览 §4.4）。
## 只读类型表（进程级缓存）；没有 GPU 数据时按循环处理（保持旧行为）。
func _anim_loops_gpu(anim: StringName) -> bool:
	if anim == &"":
		return true
	var t := _type_info()
	if t.is_empty():
		return true
	var loops: Dictionary = t.get("loops", {}) as Dictionary
	if loops.is_empty():
		return true
	return bool(loops.get(String(anim), true))


## 解析动作名 → 真动画名（映射表 + 动作名兜底）。没有对应动画返回空。
func resolve_anim(action: StringName) -> StringName:
	if _sa:
		var anim_sa: StringName = action
		if ART_ANIMS.has(action):
			anim_sa = ART_ANIMS[action]
		if _gpu_layer != null and _gpu_layer.has_state(gpu_data, anim_sa):
			return anim_sa
		return &""
	if _art_ap == null:
		return &""
	var anim: StringName = action
	if ART_ANIMS.has(action):
		anim = ART_ANIMS[action]
	return anim if _art_ap.has_animation(anim) else &""


## 动作对应的动画时长（逻辑秒；没有对应动画返回 0）。
func action_length(action: StringName) -> float:
	var anim := resolve_anim(action)
	if anim == &"":
		return 0.0
	if _sa:
		if _gpu_layer == null:
			return 0.0
		var info := _type_info()
		return float((info.get("lengths", {}) as Dictionary).get(String(anim), 0.0))
	return _art_ap.get_animation(anim).length


## 死亡表现：**先播完 die 动画，再整身淡出**。
## die 动画由 state_chart 切到 die 态时触发（StateNode.anim），这里负责
## "等它播完 → modulate 渐隐 → 回调通知宿主回收"。
##
## **不再返回时长让调用方按固定时间排队**：僵尸被减速时动画会拉长，固定超时
## 会在 die 播完之前就把实体回收（实测"被减速了会超时"）。现在改成 tween 播完
## 的事件驱动，**不限时间**；tween 的 speed_scale 仍跟 _current_speed()
## （含全局倍速与减速），暂停时视觉 tween 照走 —— 与掉落物同一先例。
## 没有 sprite 时也要保证回调被调一次，否则实体永远不回收。
func play_death(on_finished: Callable = Callable()) -> void:
	if sprite == null:
		if on_finished.is_valid():
			on_finished.call()
		return
	# **先把本单位从渲染帧姿态补间名单里摘掉**（2026-12-05 修）。
	# 死后宿主不再 tick，die 动画改由下面的 tween 逐帧 `push()`；如果还留在
	# `_pose_units` 里，渲染帧的 `pose_interpolate()` 会继续拿**死前最后一帧的局部帧号**
	# 写同一个实例 —— 而那个帧号此时已经被当成"die 的帧"，被夹到 `count-1`：
	# 实测 die（55 帧）被写死在 `start+54`，画面就是"一死直接躺平"，并且和 tween
	# 逐帧写互相抢同一个实例（高频闪烁）。
	if _gpu_layer != null:
		_gpu_layer.forget_pose(self)
	var die_len := action_length(&"die")
	var fade := 0.35
	# 独立 GPU 模式没有 AnimationPlayer 可以"交回引擎"：实体死亡后 alive=false、
	# tick 停止，_sa_tick 不会再推进 —— 不额外驱动的话 die 会冻在第一帧。
	# 用 tween 按真实时长推进帧号，结束后再淡出。
	if _sa:
		var tw_sa := host.create_tween()
		# die 是**一次性动作**，按原速播（`_play_rate`）：套上步幅标定会让死亡动画
		# 按 1.9–4 倍速放完，尸体会一闪就没。与状态机的 `auto_after` 也对不上。
		tw_sa.set_speed_scale(maxf(0.1, _play_rate(&"die")))
		if die_len > 0.0 and _gpu_layer != null and _gpu_layer.has_state(gpu_data, &"die"):
			tw_sa.tween_method(_sa_death_step, 0.0, die_len, die_len)
		tw_sa.tween_property(sprite, "modulate:a", 0.0, fade)
		if on_finished.is_valid():
			tw_sa.tween_callback(on_finished)
		return
	# 死亡后宿主不再 tick（alive=false / 组件全关），把 die 动画交回引擎 idle 推进。
	# 一次性、量小；不交回的话手动模式下死亡动画会冻在第一帧。
	if _manual_advance and _art_ap != null:
		_manual_advance = false
		_art_ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	var tw := host.create_tween()
	tw.set_speed_scale(maxf(0.1, _play_rate(&"die")))
	if die_len > 0.0:
		tw.tween_interval(die_len)
	tw.tween_property(sprite, "modulate:a", 0.0, fade)
	if on_finished.is_valid():
		tw.tween_callback(on_finished)


## 死亡动画由 tween 驱动时的单帧写入（实体已经不 tick）。
##
## `pose_blend = true`：tween 每个**渲染帧**都会用平滑时间调这里，但 push 默认写整数帧，
## 30 fps 烘焙数据在 60–144 Hz 上每帧重复 2–5 次 —— 死亡动画看起来一顿一顿。
## 传 true 后 shader 在两帧矩阵间插值，死得和活着一样顺。
## 名单登记不会抢写：`pose_interpolate()` 在 `enabled == false` 时直接返回（见其注释）。
func _sa_death_step(t: float) -> void:
	if _gpu_layer == null:
		return
	_sa_time = t
	_gpu_time = t
	_gpu_layer.push(self, &"die", t, _last_tint, _gpu_variant_dirty, -1, true)
	_gpu_variant_dirty = false
