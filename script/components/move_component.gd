class_name MoveComponent
extends ComponentBase

## 直线移动（僵尸 / 载具 / 弹跳类都可用）。
##
## 参考项目的 GroundMoveComponent 是“按动画位移反推进位置”：
## 每帧比较 {@code groundNode.position} 的差值来推主角色的 global_position。
## 好处是自动和动画同步；坏处是：动画暂停/切剪辑时位移会跳变，
## 而且没有动画就没有移动，逻辑与美术强耦合。
##
## 本项目**两级驱动**（对齐 PvZ2 根运动，见 pvz2逆向结论/文档/07_僵尸移动与根运动.md）：
##   1) 有地面层（美术里的 Ground/ground_swatch，walk 动画里它逐帧前进）
##      → 用它的**逐帧位移差**映射成角色前进（根运动：位置读轨道，不滑步）；
##        **数据速度不直接加位移**，而是反推"动画推进倍率"（visual.walk_scale =
##        数据速度 ÷ 动画自然轨道速度）——这就是原版"速度喂推进速率、位置读轨道"，
##        也让数据表里的速度成为权威值（对齐 Gardendless 的可填 WalkSPS）。
##   2) 没有地面层（植物、其它角色）
##      → 退回速度驱动（speed × `VisualComponent.motion_scale()`）。
##
## **两种驱动都不在这里读 buff**：减速 / 加速只有一个入口 ——
## `VisualComponent.motion_scale()`（内含 host.motion_rate() = buff 位移倍率）。
## 地面驱动时动画慢下来、轨道推进变慢，位移自然跟着慢；速度驱动时直接乘这个倍率。
## 这样"给僵尸上减速"不需要区分它走的是哪条驱动，也不会出现"减速平方"。
##
## 两者的切换是自动的：start() 时探测一次，有 Ground 就用它。

## 移动速度（像素/逻辑秒）。**由数据表灌入**（zombies_all 的 move_speed_cells × 格宽）。
## 它现在是**权威速度**（对齐 PvZ2 的 WalkSPS / Gardendless 的可填速度）：
##   有 Ground 层：位移仍读轨道（根运动），但这个速度决定**动画推进倍率**
##                 （visual.walk_scale = 数据速度 ÷ 动画自然轨道速度）——
##                 即原版"速度喂推进速率、位置读轨道"（见逆向文档 07）。
##   没有 Ground 层：直接按它做速度驱动。
@export var speed: float = 0.0
## 方向：-1 向左，1 向右。
@export var direction: float = -1.0
## 是否在越过草坪左边界时通知 ctx（僵尸用）。
@export var report_home: bool = true

## 有地面层时是否用它驱动位移（关掉就强制走 speed）。
@export var use_ground_motion: bool = true
## 地面位移 → 角色位移的映射系数（美术整体缩放时补偿，一般 1.0）。
@export var ground_motion_scale: float = 1.0
## 单帧位移差的异常阈值：动画循环回跳那一帧会突然反向，超过就丢弃。
##
## **单位是"每 tick 位移"**，所以它和逻辑步长绑定：当前 `project.godot` 是 **60 Hz**，
## 每 tick 的 ground 位移 = 30 Hz 的一半，阈值同步取 **40**（30 Hz 时代是 80）。
## 偏小会把正常步幅当成"循环回跳"丢掉（表现：僵尸只播动画不前进）；偏大则漏掉真回跳。
## 换 tick 率时一起改这里与 `docs/角色位移与速率.md`。
@export var ground_jump_threshold: float = 40.0

## 是否在移动。
var moving: bool = false

## 接管资格版本号：`moving` / 击退 / 地面参考**任何一项变化**都 +1。
##
## 给批量驱动用：它每 tick 要判断"这一只还能不能接着接管"，逐项读 `moving` /
## `_knock_left` / `_ground_node` 是三次属性读（1000 单位 ≈0.25 ms/tick）。
## 这三项只在 start / stop / push / 重新绑定时变，所以改成"变一次记一次"，
## 校验退化成一次整数比较。
var _move_rev: int = 0

## 击退：剩余待位移像素 / 方向。**独立于 `moving`** —— 正在啃食（`stop()` 之后
## `moving = false`）的僵尸也会被推，这正是上勾拳想要的"把它从植物身上打下来"。
## 速度固定（不走 `speed` / `motion_scale`）：击退是一记冲量，不该被减速 buff 拉长。
const KNOCKBACK_SPEED := 320.0
var _knock_left: float = 0.0
var _knock_dir: float = 0.0

## **最近一帧的实际前进速度**（像素/逻辑秒，指数平滑）。
## 地面驱动时 = 动画轨道逐帧位移换算（比数据表 speed 更接近真实观感，
## 数据里的 speed 只是"没配 Ground 时"的兜底值）；速度驱动时 = speed × 表观倍率。
## 停止时归零。投手的落点预测读这个，而不是数据 speed ——
## 否则预测会按 44px/s 算、僵尸实际只走 33px/s，僵尸一停下啃植物
## 预测落点就固定偏 48px，正好擦着命中容差（49px）的边 → "有概率打不中"。
var actual_speed_px: float = 0.0

## 草坪外（还没走上草地那一段）的移动倍率 —— 数值在 `tuning_all.gd`
## 的 `off_lawn_speed_boost`（全局调参，不在这里写死）。
## 通过 `visual.speed_boost` 抬高**动画播放倍率**：地面驱动的位移读的是动画位移，
## 所以动画和位移一起变快，永远不会滑步（不要用 Engine.time_scale）。

var _home_reported: bool = false
## 地面位移参考节点（有就用它驱动，没有就退回 speed）。
var _ground_node: Node2D = null
var _ground_prev: Vector2 = Vector2.ZERO
## 步幅标定当前值（收敛后的 visual.walk_scale）。
var _walk_scale: float = 1.0
## 步幅标定：累计**一个完整动画周期**内的地面位移 / 动画时间。
## 按整周期平均，避免被动画里的"快段/慢段"单帧带偏（这会导致 walk_scale 一路掉到 0.n，
## 表现就是走得比数据慢、动画一轮远超 3 秒）。
var _cal_dx: float = 0.0
var _cal_anim_time: float = 0.0
## 上一帧的动画名：切换动画（walk_newspaper → walk）时立刻重新标定。
var _last_anim: StringName = &""
## Visual 组件缓存：每帧要用它算倍率/动画名/动画长度，不要每帧 `get_component`。
var _visual_cache: VisualComponent = null
## 当前动画长度缓存（动画名不变就不用再问 AnimationPlayer）。
var _anim_len_cache: float = 0.0
var _anim_len_for: StringName = &""

# ------------------------------------------------------------------
# 棋盘常量 / 局部坐标缓存（M1，生产默认开）
# ------------------------------------------------------------------
#
# `lawn_right()` / `defeat_x()` 是**纯函数**，输入只有 `BattleGrid.origin/columns/cell_size/
# defeat_offset_cells`。棋盘在 `BattleContext.setup()` 里创建，战斗期间**没有任何写入入口**
# （`reset()` 也不重建 grid，只清实体和计时），所以这些值在一个 ctx 生命周期内是常量。
#
# 失效条件（三条，覆盖全部重绑路径）：
#   1. `_on_unbind()`（组件被解绑 / 实体销毁）→ 清空标记；
#   2. `ctx` 换了（`host.ctx` 与缓存时的实例不同）→ 重算；
#   3. 显式 `refresh_board_cache()`（测试夹具 / 未来若出现换地图）→ 重算。
#
# **局部坐标**：`ctx.entity_root` 及其父链变换恒等（`tools/_perf_m1_check.tscn` 现场断言
# 5/5 PASS，含"移动 40 tick 后 `position == global_position`"）。所以热路径可以直接读写
# `host.position.x`，省掉 `global_position` getter/setter 的父链换算。
# `_local_pos` 是运行期兜底：万一将来 entity_root 被摆到非原点，`start()` 会把它判成 false，
# 自动退回 `global_position` 写法 —— 两种写法的**结果完全相同**，只有价格不同。
static var board_cache: bool = true
var _lawn_right_c: float = 0.0
var _defeat_x_c: float = 0.0
## 格位反推用的内联常量（= `BattleGrid.origin.x` / `cell_size.x`）。
var _cell_origin_x: float = 0.0
var _cell_w: float = 1.0
var _board_ready: bool = false
var _board_ctx: BattleContext = null
## `host.position` 与 `host.global_position` 是否等价（start() 时现场判定）。
var _local_pos: bool = false
## 上次交给视觉层的 speed_boost（避免每帧做一次 Visual 属性读 + 浮点比较）。
var _boost_sent: float = -1.0
## 本 tick 生效的草坪外倍率（诊断计数读它，不再为此多算一次）。
var _boost_now: float = 1.0

## T32 分支命中计数（只在 `StageProbe.move_enabled` 打开时累加；生产恒为 0）。
static var stat_ground: int = 0
static var stat_speed: int = 0
static var stat_boost: int = 0
static var stat_knock: int = 0
static var stat_cross: int = 0
static var stat_home: int = 0

static func reset_branch_stats() -> void:
	stat_ground = 0
	stat_speed = 0
	stat_boost = 0
	stat_knock = 0
	stat_cross = 0
	stat_home = 0


func _init() -> void:
	component_id = &"move"


## 取 Visual。**稳态直接返回缓存引用，不再每次做 `is_instance_valid`。**
##
## 生命周期契约（这是省掉校验的依据，别在没证明前删）：
## - Visual 组件与 Move 组件挂在同一个实体预制体下，同生共死；实体被 `queue_free`
##   时子节点一起出树，`_exit_tree` → `_gpu_release()` 兜底，tick 不会再跑。
## - Visual 不会被替换成另一个实例（没有换装 / 复用池把组件换掉的路径），
##   所以缓存只在**解绑**时清（见 `_on_unbind`）。
##
## 一次 `_vis()` 实测 0.31µs，而 `tick()` 里要取 3 次（`_sync_visual_boost` / 动画名 /
## `_motion_scale`）。1000 单位下这是每 tick 近 1ms 的纯查询开销。
func _vis() -> VisualComponent:
	if _visual_cache != null:
		return _visual_cache
	if host != null:
		_visual_cache = host.get_component(&"visual") as VisualComponent
	return _visual_cache


## 解绑：主机 / 组件即将失效，缓存必须清，否则下一次绑到别的单位会拿到旧引用。
func _on_unbind() -> void:
	_visual_cache = null
	_board_ready = false
	_board_ctx = null
	_local_pos = false
	_boost_sent = -1.0


func tick(delta: float) -> void:
	# T32 分段计时（默认关）：关闭时每个计时点只是一次 static bool 读。
	var t_total := 0
	var t_seg := 0
	if StageProbe.move_enabled:
		t_total = Time.get_ticks_usec()
		t_seg = t_total
	# 击退优先：啃食中（moving=false）也要能被打退，所以放在 moving 判断之前。
	if _knock_left > 0.0:
		if StageProbe.move_enabled:
			stat_knock += 1
		_step_knockback(delta)
	if StageProbe.move_enabled:
		StageProbe.add(StageProbe.M_ENTRY, Time.get_ticks_usec() - t_seg)
		t_seg = Time.get_ticks_usec()
	if not moving:
		if StageProbe.move_enabled:
			StageProbe.add(StageProbe.M_TOTAL, Time.get_ticks_usec() - t_total)
		return

	# ---- M3：本 tick 的 x 与 Visual 各只取一次 ----
	# 现行代码在四处各读一次 `host.position.x`（`_off_lawn_boost` 里的比较、
	# `x += step` 里的读、`_sync_grid_pos` 里的读、失败线里的读），非恒等父链时
	# 每次都要重算一遍变换（实测 `global_position` getter ≈200 ns，`position` ≈100 ns）。
	# 这里读一次、写一次、沿调用链往下传；`_vis()` 同理（原来 `_apply_boost` /
	# `_cal_accumulate` / `_motion_scale` 各自取一遍）。
	#
	# **顺序不能动**：取 x 必须在击退之后（击退改过位置）、在位置写入之前
	# （`_apply_boost` 语义就是"用本 tick 开始时的 x 判草坪线"）。
	var visual := _vis()
	var x_now: float = host.position.x if _local_pos else host.global_position.x

	# 草坪外加速：只抬高动画倍率（speed_boost），位移两种驱动都靠它生效。
	# M1：合并成一个入口 —— 原来每 tick 都要 "读 boost → 读 Visual.speed_boost →
	# 浮点比较 → 可能要写"，而 boost 只在跨草坪线那一次会变。
	_apply_boost(visual, x_now)
	if StageProbe.move_enabled:
		if _boost_now > 1.0:
			stat_boost += 1
		StageProbe.add(StageProbe.M_BOOST, Time.get_ticks_usec() - t_seg)
		t_seg = Time.get_ticks_usec()

	# 动画一换（读报碎纸 walk_newspaper → walk）就按新轨道瞬时重标定，
	# 否则第一轮会沿用旧 walk_scale：狂暴后看起来"先慢慢走一轮再正常"。
	if visual != null:
		var anim: StringName = visual.current_anim_name
		if anim != _last_anim:
			_last_anim = anim
			calibrate_current_animation()
	if StageProbe.move_enabled:
		StageProbe.add(StageProbe.M_ANIM, Time.get_ticks_usec() - t_seg)
		t_seg = Time.get_ticks_usec()

	if _ground_node != null and is_instance_valid(_ground_node):
		# 地面层驱动（僵尸走这条）：读 ground_swatch 的逐帧位移，映射成角色前进。
		var cur := _ground_node.position
		if StageProbe.move_enabled:
			stat_ground += 1
		# 地面层在动画里向前走（x 递增），角色据此朝 direction（-1 = 向左）前进。
		var d := cur - _ground_prev
		_ground_prev = cur
		if absf(d.x) > ground_jump_threshold:
			d.x = 0.0                    # 动画循环回跳那一帧，丢弃
		# 这里不乘任何**速率**倍率：动画播得快，d.x 自己就大；再乘一次就是"加速平方"。
		# buff 减速通过 Visual 的动画速率生效（动作慢 → 轨道推进慢 → 位移慢），
		# 这条正是原版做法，见 pvz2逆向结论/文档/07_僵尸移动与根运动.md。
		# 只乘**美术缩放**（Point 原生 × data visual_scale）：根节点和可见动画在同一个世界尺度，
		# 否则美术放大后脚和身体会互相打滑（0.204 看起来比 1× 动画慢就是这个原因）。
		# 数据速度仍是权威值：美术倍率变化由 walk_scale 标定反推（见 _cal_accumulate）。
		var art_scale: float = maxf(visual.art_scale(), 0.01)
		# **步幅标定**：数据速度是权威值，这里反推"动画应该播多快"，
		# 使轨道推进速率 = 数据速度（原版：速度喂推进速率、位置读轨道）。
		# 每个地面帧都要累计时间（包括轨道静止的帧），只在有位移的帧累计会漏掉"速度 0"的时间，
		# 把自然速度算高，walk_scale 越标越小 —— 表现就是越走越慢。
		if StageProbe.move_enabled:
			StageProbe.add(StageProbe.M_GROUND, Time.get_ticks_usec() - t_seg)
			t_seg = Time.get_ticks_usec()
		if speed > 0.0 and delta > 0.0:
			_cal_accumulate(visual, d.x, delta, art_scale)
		if StageProbe.move_enabled:
			StageProbe.add(StageProbe.M_CAL, Time.get_ticks_usec() - t_seg)
			t_seg = Time.get_ticks_usec()
		var step: float = direction * d.x * ground_motion_scale * art_scale
		if _local_pos:
			x_now += step
			host.position.x = x_now
		else:
			host.global_position.x += step
			x_now = host.global_position.x
		if StageProbe.move_enabled:
			StageProbe.add(StageProbe.M_WRITE, Time.get_ticks_usec() - t_seg)
			t_seg = Time.get_ticks_usec()
		_update_actual_speed(absf(d.x) * ground_motion_scale * art_scale, delta)
		if StageProbe.move_enabled:
			StageProbe.add(StageProbe.M_SPEED, Time.get_ticks_usec() - t_seg)
			t_seg = Time.get_ticks_usec()
	else:
		# 没有地面层：速度驱动。
		# 只乘**一个**倍率 —— Visual.motion_scale()（个体差异 × 区域加成 × buff 位移倍率）。
		# 不要在这里再单独读 buff / 再乘 speed_boost：那是两条路，会变成"减速平方"。
		if StageProbe.move_enabled:
			stat_speed += 1
		var step2 := speed * _motion_scale() * delta
		if _local_pos:
			x_now += direction * step2
			host.position.x = x_now
		else:
			host.global_position.x += direction * step2
			x_now = host.global_position.x
		_update_actual_speed(step2, delta)
		if StageProbe.move_enabled:
			StageProbe.add(StageProbe.M_WRITE, Time.get_ticks_usec() - t_seg)
			t_seg = Time.get_ticks_usec()
		if StageProbe.move_enabled:
			StageProbe.add(StageProbe.M_GROUND, Time.get_ticks_usec() - t_seg)
			t_seg = Time.get_ticks_usec()
		if StageProbe.move_enabled:
			StageProbe.add(StageProbe.M_SPEED, Time.get_ticks_usec() - t_seg)
			t_seg = Time.get_ticks_usec()

	# 同步格位（只动 x，行不变）。
	_sync_grid_pos(x_now)
	if StageProbe.move_enabled:
		StageProbe.add(StageProbe.M_GRID, Time.get_ticks_usec() - t_seg)
		t_seg = Time.get_ticks_usec()

	if report_home and not _home_reported:
		# M1：先比较再求值。绝大多数僵尸离失败线还有几十格，一次 float 比较就能返回，
		# 不必每 tick 调一次 `grid.defeat_x()`（方法调用 + 两次属性读 + 乘减）。
		var on_line: bool
		if board_cache and _board_ready:
			on_line = x_now <= _defeat_x_c
		else:
			on_line = x_now <= host.ctx.grid.defeat_x()
		if on_line:
			# 只有**真的判负**才标记已上报：推车救场时返回 false，僵尸继续走还得能再报。
			if host.ctx.on_zombie_reached_home(host):
				_home_reported = true
	if StageProbe.move_enabled:
		StageProbe.add(StageProbe.M_HOME, Time.get_ticks_usec() - t_seg)
		StageProbe.add(StageProbe.M_TOTAL, Time.get_ticks_usec() - t_total)


## 重算棋盘常量缓存。外部在换地图 / 测试夹具重建后调用；`start()` 也会在首绑时调一次。
func refresh_board_cache() -> void:
	if host == null or host.ctx == null or host.ctx.grid == null:
		_board_ready = false
		return
	var g := host.ctx.grid
	_lawn_right_c = g.lawn_right()
	_defeat_x_c = g.defeat_x()
	_cell_origin_x = g.origin.x
	_cell_w = maxf(g.cell_size.x, 0.001)
	_board_ctx = host.ctx
	_board_ready = true


## 击退一记（像素，正 = 向右）：匀速滑完，不是瞬移。
## 调用方是近战组件（菜问上勾拳）；位置推完由下一帧正常逻辑接手。
func push(px: float) -> void:
	if is_zero_approx(px) or host == null:
		return
	_knock_left = absf(px)
	_knock_dir = signf(px)
	_move_rev += 1


## 击退是否还在推（调试 / 测试用）。

func _step_knockback(delta: float) -> void:
	var step: float = minf(_knock_left, KNOCKBACK_SPEED * delta)
	_knock_left -= step
	host.global_position.x += _knock_dir * step
	if _knock_left <= 0.0:
		_knock_dir = 0.0
		_move_rev += 1
	# 击退会改位置，且它跑在 `tick()` 取 `x_now` 之前，所以这里自己重新读一次。
	# 击退是低频事件（只有上勾拳那一下），不值得为它把 x 的读取再绕一层。
	_sync_grid_pos(host.position.x if _local_pos else host.global_position.x)


## 位置变化后把格位同步一次（x 可能跨格；行不变）。
##
## M1：内联 `cell_at()` 的 x 分量。原来每 tick 要构造一个 `Vector2`（含 y 分量和
## 一次无用的除法）再做两次 `floori`；这里只算 x，且常量来自棋盘缓存
## （`_cell_origin_x` / `_cell_w` 在 `refresh_board_cache()` 里取，
## 与 `BattleGrid.cell_at` 的算式一致：`floori((x - origin.x)/cell_size.x) + 1`）。
## M3：x 由调用方传进来（它刚算过），不再自己读一次 `host.position`。
func _sync_grid_pos(x_now: float) -> void:
	if host == null or host.ctx == null:
		return
	# 非批次路径也会搬位置（击退 / 未接管单位）→ 告诉 ctx 本 tick 深度排序不能整段短路。
	host.ctx._depth_moved = true
	var cell_x: int
	if board_cache and _board_ready:
		cell_x = int(floorf((x_now - _cell_origin_x) / _cell_w)) + 1
	else:
		cell_x = host.ctx.grid.cell_at(
			Vector2(x_now, host.position.y if _local_pos else host.global_position.y)).x
	if cell_x != host.grid_pos.x:
		if StageProbe.move_enabled:
			stat_cross += 1
		host.set_grid_pos(Vector2i(cell_x, host.grid_pos.y))


func start() -> void:
	moving = true
	_move_rev += 1
	_home_reported = false
	_cal_dx = 0.0
	_cal_anim_time = 0.0
	_boost_sent = -1.0
	# 棋盘常量与"局部坐标是否等价"都在这里定一次：start() 之后到解绑之前不会变。
	if not _board_ready or _board_ctx != host.ctx:
		refresh_board_cache()
	_local_pos = host.is_inside_tree() and host.position == host.global_position
	_bind_ground_motion()

## 探测地面层：有 Ground 位移节点就切到"地面驱动"，否则保持 speed 驱动。
func _bind_ground_motion() -> void:
	if not use_ground_motion:
		_ground_node = null
		return
	var v := _vis()
	if v == null or not v.has_ground_motion():
		_ground_node = null
		return
	_ground_node = v.ground_motion_node()
	_ground_prev = _ground_node.position
	_move_rev += 1


## 视觉层切到独立 GPU 后，地面参考节点会从 Sprite2D 换成纯 Node2D，
## 需要重新绑定，否则还拿着已释放的旧节点。
func rebind_ground_motion() -> void:
	_bind_ground_motion()
	_move_rev += 1


func stop() -> void:
	moving = false
	_move_rev += 1
	actual_speed_px = 0.0     # 停下（啃食/被定住）时预测落点就该用 0


## 数据速度变化时**立即重算步幅标定**（读报僵尸狂暴 ×4）。
## 只改 speed 不改 walk_scale 的话，第一轮动画仍按旧推进倍率播 ——
## 表现就是"狂暴后第一轮走得很慢，走完一轮才正常"。
## 能从动画数据算出自然速度就一次算准；算不出来才退回按倍率乘。
func scale_speed(factor: float) -> void:
	if factor <= 0.0:
		return
	var old_scale: float = _walk_scale
	speed *= factor
	if calibrate_current_animation():
		return
	_walk_scale = clampf(old_scale * factor, 0.2, 5.0)
	var v := _vis()
	if v != null:
		v.walk_scale = _walk_scale


## 按**当前动画**的地面轨道算一次 walk_scale。
## 直接读 Animation 的 transform 轨道首尾差，不用等动画播完一轮。
## 返回 false = 当前动画没有地面位移（吃/死亡/过渡），保持原标定。
func calibrate_current_animation() -> bool:
	if _ground_node == null or speed <= 0.0:
		return false
	var v := _vis()
	if v == null:
		return false
	var natural: float = v.natural_ground_speed(v.current_anim_name)
	if natural <= 0.01:
		return false
	var natural_world: float = natural * maxf(v.art_scale(), 0.01)
	_walk_scale = clampf(speed / natural_world, 0.2, 5.0)
	v.walk_scale = _walk_scale
	_cal_dx = 0.0
	_cal_anim_time = 0.0
	return true


## 指数平滑：单帧位移/delta 噪声大（动画循环回跳已被丢弃），平滑后再给预测用。
func _update_actual_speed(step_px: float, delta: float) -> void:
	if delta <= 0.0:
		return
	var inst := step_px / delta
	actual_speed_px = lerpf(actual_speed_px, inst, 0.25)


## 步幅标定（对齐 PvZ2 根运动模型，见 pvz2逆向结论/文档/07）：
##   位移永远读地面轨道（不滑步），速度只用来改"动画推进速率"。
##   核心：**累计一个完整动画周期**的轨道位移 ÷ 动画时间 = 动画在倍率 1 时的自然速度，
##   再用 数据速度 ÷ 自然速度 得到 walk_scale。
##
## 为什么不能按单帧算：walk 轨道的逐帧位移很不均匀（有 0.45px 的慢段、也有 4.7px 的快段），
## 按单帧 measured/delta 会让 walk_scale 被快段带低，收敛到 0.n，动画一轮远超 3 秒。
## 按整周期累计后，快慢段相互抵消，得到真正的自然速度。
##
## 注意：`_cal_anim_time` 累加的是**动画时间**（art_speed × 真实 delta），不是逻辑时间，
## 所以草坪外 2×、冰冻减速、个体 time_scale 都不会污染自然速度。
##
## **必须用真实 delta，不能用传进来的逻辑 delta**：逻辑 delta 已经乘过 clock.speed，
## 而 `art_speed_scale()` 里也含 clock.speed；两者再相乘会把倍速平方 ——
## 2× 时测出的自然速度只有一半，walk_scale 被反推到 2×，僵尸实际跑成 4×。
func _cal_accumulate(v: VisualComponent, dx: float, delta: float, art_scale: float) -> void:
	if v == null:
		return
	# M7：直接展开 `v.motion_scale() × v.walk_scale`，不走三层方法链
	# （`motion_scale` → `host.motion_rate` → `buffs.move_multiplier`，release 下 3 次调用 ≈130 ns）。
	# **求值顺序与 `motion_scale()` 逐字一致**：
	#   那是 `maxf(0.0, time_scale * speed_boost * unit)`（左结合），
	#   这里先算 `time_scale * speed_boost` 再乘 unit，最后 maxf。
	# 换成别的结合顺序会差 1ulp，`_perf_m2_equiv` 那类逐位对拍会挂。
	var unit: float = 1.0
	var h := v.host
	if h != null:
		unit = h.motion_rate()
	var rate: float = maxf(0.0, v.time_scale * v.speed_boost * unit) * v.walk_scale
	if rate <= 0.0001:
		return
	# M1：原来这里读 `art_speed_scale()`（= clock.speed × motion_scale × walk_scale）
	# 再乘 `delta / clock.speed` —— 全局倍速在同一个表达式里被读一次、除一次，净效果为零。
	# 直接乘 `motion_scale × walk_scale` 与之**数学等价**（clock.speed ≥ 0.1 > 0，
	# 不会出现除零），省掉一次 `ctx.clock` 属性链 + 一次除法。
	# 注意：这是**浮点等价**而非逐位等价（少一次乘除会带来 ~1ulp 差异）；
	# 该值只用于累计标定窗口，窗口满后重算 walk_scale 并 clamp 到 [0.2, 5.0]，
	# 1ulp 不足以跨过 clamp 边界或改变任何可观察行为。
	_cal_dx += dx
	_cal_anim_time += rate * delta
	if _anim_len_for != v.current_anim_name:
		_anim_len_for = v.current_anim_name
		_anim_len_cache = v.current_animation_length()
	var window: float = _anim_len_cache
	if window <= 0.0:
		window = 3.0
	if _cal_anim_time < window:
		return
	# 地面局部位移 × 美术缩放 = 肉眼看到的自然位移；数据速度要和它对齐
	var natural_move: float = (_cal_dx / _cal_anim_time) * ground_motion_scale * art_scale
	if natural_move > 0.5 and speed > 0.0:
		_walk_scale = clampf(speed / natural_move, 0.2, 5.0)
		if not is_equal_approx(v.walk_scale, _walk_scale):
			v.walk_scale = _walk_scale
	_cal_dx = 0.0
	_cal_anim_time = 0.0


## 表观倍率：优先问 Visual（它把个体差异 / 区域加成 / buff 三样乘齐了）；
## 没有 Visual 的单位退回 EntityBase.motion_rate()（buff 位移倍率）。
func _motion_scale() -> float:
	var v := _vis()
	if v != null:
		return v.motion_scale()
	return host.motion_rate()


## 草坪外倍率：还没走进草坪就加速通过（走上草地立刻恢复）。
##
## 倍率来自全局调参表，`GameData.get_tuning()` 每次要过一次 `_ensure_loaded()` + 两个属性读；
## 草坪外排队的僵尸每 tick 每只都会调它，而调参表在**一场战斗内是不可变的**
## （`GameData.reload()` 只在启动 / 测试里调用，战斗中没有运行期改写入口）。
## 所以第一次读到之后直接复用。若将来出现战斗内热重载，必须在 reload 处清这里，
## 否则倍率会停在旧值。
var _off_lawn_boost_cached: float = 1.0
var _off_lawn_boost_ready: bool = false


## 本 tick 的草坪外倍率（按需计算，草坪内直接 1.0）。
## M3：x 由调用方传入（它本 tick 已经取过一次）。
func _off_lawn_boost(x_now: float) -> float:
	if host == null or host.ctx == null:
		return 1.0
	if board_cache and _board_ready:
		if x_now <= _lawn_right_c:
			return 1.0
	elif host.ctx.grid == null or x_now <= host.ctx.grid.lawn_right():
		return 1.0
	if not _off_lawn_boost_ready:
		_off_lawn_boost_ready = true
		var t := GameData.get_tuning()
		_off_lawn_boost_cached = t.off_lawn_speed_boost if t != null else 1.0
	return _off_lawn_boost_cached


## 取本 tick 的 boost 并交给视觉层（它统一算动画 speed_scale，业务代码不直接碰
## AnimationPlayer）。
##
## M1：合并原来的 `_off_lawn_boost()` + `_sync_visual_boost()` 两次调用。
## 关键点是**幂等短路**：boost 只在跨草坪线那一次变，之后每 tick 都相同，
## 所以 `_boost_sent` 命中时整段只剩一次 float 比较 —— 不再读 `Visual.speed_boost`、
## 不再调 `_vis()`、不再进 `is_equal_approx`。
## M3：`v` 与 `x_now` 由调用方传入。
func _apply_boost(v: VisualComponent, x_now: float) -> void:
	var boost := _off_lawn_boost(x_now)
	_boost_now = boost
	if boost == _boost_sent:
		return
	if v == null:
		return
	v.speed_boost = boost
	_boost_sent = boost
