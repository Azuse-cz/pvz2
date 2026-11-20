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

## 常驻底色：由玩法状态设置（例：叶绿素携带者整体染绿）。
## 冰冻蓝优先于它；受击闪白叠加在最终底色上。
## 和 CHILL_TINT 同一条通路：美术是 Sprite2D 集合，直接用 modulate 染色。
var tint: Color = Color.WHITE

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
	var art := sprite.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if art != null:
		_art_ap = art
		# 幂等：预览（bind_for_preview）与 add_child 时的 _on_bind 可能都走这里，
		# 重复 connect 会报 "Signal already connected"。
		if not _art_ap.animation_finished.is_connected(_on_art_anim_finished):
			_art_ap.animation_finished.connect(_on_art_anim_finished)
		_art_ap.speed_scale = _current_speed()
	_setup_ground()
	_apply_art_scale()

	# spawn 即进入 idle：由动画轨道接管部件显隐（转换器导出的场景里，
	# 所有皮肤变体 / 备用部件初始都是可见的，不播动画会"一排部件"站出来）。
	_play_art_anim(ART_IDLE)


## 选卡阶段的"僵尸预览"用：不经过 spawn、不注册 tick，只把美术绑定并播 idle。
## 只做 _on_bind 的事（解析美术根 / 播 idle），不动任何玩法状态。
func bind_for_preview() -> void:
	_on_bind()


func tick(delta: float) -> void:
	if _art_ap != null:
		var want := _current_speed()
		if not is_equal_approx(_art_ap.speed_scale, want):
			_art_ap.speed_scale = want

	# 受击闪白 + 冰冻变蓝：底色由状态决定。
	#   只有冰冻 → 冰蓝；只有常驻 tint（如叶绿素携带者）→ 常驻色；
	#   两者同时存在 → 两个滤镜相乘（冰蓝 × 绿 = 偏青），和单独冰冻拉开差距。
	# 闪白叠加在最终底色上。对齐 PvZ_HE：冰冻时 SetSpriteGroupShaderParameter("iceSpeedDown")
	# 把单位染蓝，这里用 modulate 达成同样观感（美术是 Sprite2D 集合，没必要为 tint 上 shader）。
	if sprite != null:
		var base := tint
		if host != null and host.is_chilled():
			base = CHILL_TINT * tint
		if _flash_time > 0.0:
			_flash_time = maxf(0.0, _flash_time - delta)
			var k := _flash_time / 0.12
			var lift: float = 1.0 + flash_strength * k
			base = Color(base.r * lift, base.g * lift, base.b * lift)
		if sprite.modulate != base:
			sprite.modulate = base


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


## 美术当前的**绝对**缩放（原生 × 数据倍率）。
## 掉落碎片按它缩放 —— 不要再从部件精灵的 `global_scale / scale` 反推。
func art_scale() -> float:
	var base: float = _art_native_scale.x if _art_root != null else 1.0
	return base * visual_scale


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
	_loop_action = &""
	_once_action = &""
	_once_cb = Callable()
	_play_art_anim(action)


## 循环播放一个动作，直到再次调用 play_action（或 play_action_loop）切走。
## 对应 PvZ2 `playAnimation("Food", Infinity)`：大招动画要比逻辑活得更久。
## 存的是**解析后的动画名**，不是动作名 —— 动画映射表改了也能对上。
func play_action_loop(action: StringName) -> void:
	_once_action = &""
	_once_cb = Callable()
	_loop_action = resolve_anim(action)
	_play_art_anim(action)


## 一次性动作：播完停在末帧并回调一次（不自动回 idle）。
## 用于 plantfood_on / plantfood_off 这类"必须和下一段接上"的动画。
## 没有对应动画时立刻回调，避免大招序列卡死。
func play_action_once(action: StringName, on_finished: Callable = Callable()) -> bool:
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
	if anim == &"" or _art_ap == null:
		return false
	var a := _art_ap.get_animation(anim)
	if a == null:
		return false
	if a.loop_mode != Animation.LOOP_NONE:
		a.loop_mode = Animation.LOOP_NONE
	return true


## 把动作切到真动画。返回是否真的播了。
## 动作名先查映射表，查不到就用动作名本身当动画名。
func _play_art_anim(action: StringName) -> bool:
	if _art_ap == null or sprite == null:
		return false
	var anim: StringName = action
	if ART_ANIMS.has(action):
		anim = ART_ANIMS[action]
	if not _art_ap.has_animation(anim):
		return false
	_art_ap.speed_scale = _current_speed()
	_art_ap.play(anim)
	return true


## 动作播完的回调：状态机驱动优先。
func _on_art_anim_finished(name: StringName) -> void:
	if _art_ap == null:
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

	# 循环动作（叶绿素大招）：播完立刻从头再来，直到 play_action 切走。
	# 必须放在"状态机驱动"之前：大招期间 chart 一直是 idle，会被下面的兜底抢走。
	if _loop_action != &"" and name == _loop_action:
		_art_ap.speed_scale = _current_speed()
		_art_ap.play(name)
		return

	var chart: StateChart = host.get("chart") if host != null else null
	if chart != null and chart.current != &"":
		var node := chart.state_node(chart.current)
		if node != null and node.anim != &"":
			if node.anim == name:
				if node.loop:
					# 循环状态（walk / eat / idle）：无缝重播
					_art_ap.speed_scale = _current_speed()
					_art_ap.play(name)
				# 非循环（die）：停在末帧，等待移除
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
			_art_ap.speed_scale = _current_speed()
			_art_ap.play(name)
		return
	if _art_ap.has_animation(ART_IDLE):
		var idle_anim := _art_ap.get_animation(ART_IDLE) as Animation
		if idle_anim.loop_mode != Animation.LOOP_LINEAR:
			_art_ap.speed_scale = _current_speed()
			_art_ap.play(ART_IDLE)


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
func current_animation_length() -> float:
	if _art_ap == null:
		return 0.0
	return _art_ap.current_animation_length


## 当前正在播的动画名（测试 / 调试用）。
func current_animation() -> StringName:
	return _art_ap.current_animation if _art_ap != null else &""


## 某个动画里地面层的**自然前进速度**（Point 局部像素 / 动画秒，未乘美术缩放）。
## 直接从 Ground 的 transform 轨道首尾差算，不需要真的播一遍。
## MoveComponent 用它做"瞬时步幅标定"：切到 walk 时第一帧就把 walk_scale 设对，
## 避免"狂暴第一轮还按旧倍率慢慢走"。
func natural_ground_speed(anim: StringName) -> float:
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


## 解析动作名 → 真动画名（映射表 + 动作名兜底）。没有对应动画返回空。
func resolve_anim(action: StringName) -> StringName:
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
	var die_len := action_length(&"die")
	var fade := 0.35
	var tw := host.create_tween()
	tw.set_speed_scale(maxf(0.1, _current_speed()))
	if die_len > 0.0:
		tw.tween_interval(die_len)
	tw.tween_property(sprite, "modulate:a", 0.0, fade)
	if on_finished.is_valid():
		tw.tween_callback(on_finished)
