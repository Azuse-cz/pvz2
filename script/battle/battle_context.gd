class_name BattleContext
extends Node

## 战斗上下文：战斗域**唯一**的对外通道与规则中心。
##
## 为什么要它：
## 参考项目里，实体想干点什么都得直接摸全局单例：
##   TowerDefenseManager.xxx() / Global.xxx / SceneManager.currentScene == "..." 
## 于是出现了 BroadCastManager 这种“广播一下让感兴趣的人自己来接”的中间层，
## 也就是所谓“满天飞的信号”。问题不在于 signal 本身，而在于：
##   - 谁订阅了、有没有订阅上，只能靠全局搜索；
##   - 时序不确定（emit 时对方可能还没 _ready）；
##   - 强弱引用不明，节点删了连接还在；
##   - 一条业务链被拆成“发信号 -> 若干监听者各自猜”，调试成本极高。
##
## 这里把战斗内的交互全部收敛成 ctx 上的显式方法调用：
##   伤害     -> ctx.deal_damage(target, hit)  ->  返回 DamageReport
##   生成     -> ctx.spawn_projectile(...)     ->  返回 ProjectileBase
##   移除     -> ctx.request_remove(e)         ->  帧末统一处理
##   查询     -> ctx.has_target_in_row(...)    ->  返回 bool
##   结算     -> ctx.on_zombie_reached_home(z) ->  直接改结果
## 调用方拿到返回值就能继续决策，整条链路一次读完。
##
## ctx 由战斗场景创建并**显式注入**给实体（EntityBase.ctx），
## 不放进服务定位器，所以同时开两场战斗也不会互相污染。

## 物理盒“热身”时间（秒）：Area2D 的 overlap 至少一个物理帧才建立，
## 太新的实体先用数学判定兜底，避免子弹穿过第一个僵尸。
##
## **必须 ≥ 1 个逻辑步长**：逻辑 30 Hz（`project.godot`）时一步 = 33.3 ms，
## 0.04 s 只比它多 6.7 ms 余量。改成更小的值会让新生成的子弹在第一步内就放弃
## 数学兜底，直接漏掉第一击。
const BOX_WARMUP := 0.04

const LOG_MAX := 6

var clock: GameClock = null
## 防线兜底：僵尸走到失败线时先问它"本行推车还能不能救"（由 battle 注入舞台表现层）。
## 推车待命位在草坪左缘（-918 左右）而失败线更靠左（-1209 左右），
## 僵尸偶尔会因为高速跨帧跳过物理触发区 —— 只靠 TriggerArea 会漏，这里做最后一道兜底。
var defense_guard: Object = null
var grid: BattleGrid = null
var board: BattleBoard = null

## 只读查询（"问"）。持有 grid / registry / board 的引用，不持有可写状态。
var queries: BattleQueries = null
var registry: EntityRegistry = null

# ------------------------------------------------------------------
# 僵尸运行时层（视觉批量，生产默认开启）
# ------------------------------------------------------------------
#
# `zombie_roster`   : 注册表的紧凑镜像（不持有玩法状态，只回答"有哪些僵尸、在第几槽"）。
# `visual_batch`    : 视觉批量推进，`enabled` 默认 true；任何前提不满足就当帧退回逐单位路径。
#
# 两者都只"接管执行方式"，不复制玩法字段。
var zombie_roster: ZombieRoster = null
var visual_batch: ZombieVisualBatch = null
## GPU 动画层缓存（`entity_root/GpuUnitAnim`）。只在 `_process` 里做姿态插值用；
## 节点由 `GpuUnitAnim.ensure()` 在首个单位 attach 时创建，被回收后下一次自动重建。
var _gpu_layer_cache: GpuUnitAnim = null

var pool: ObjectPool = null
var wallet: PlayerWallet = null
var factory: EntityFactory = null
var stats: BattleStats = null
## 天降阳光模块（关卡 JSON 启用 `sun_rain` 时由模块运行器创建）。可空。
var sun_rain: SunRainModule = null
## 关卡模块运行器（battle 注入）。常驻系统（天降阳光 / 种子库 / 小推车开关）
## 由关卡数据 `modules` 决定是否启用，tick / reset 跟着战斗时钟走。
var level_modules: LevelModuleRunner = null
## 阳光系统（场景里 BattleContext 的子节点）。规则在 SunField，阳光节点只是表现。
var sun_field: SunField = null
## 叶绿素掉落系统（场景里 BattleContext 的子节点）。规则在 PlantFoodField。
var plant_food_field: PlantFoodField = null
## HUD 阳光图标的世界位置（收集飞行目标）。battle.gd 在 ready 时设置。
var sun_target_world: Vector2 = Vector2.ZERO
## HUD 叶绿素槽位的世界位置（叶绿素收集飞行目标）。与阳光同一套屏幕→世界换算。
var plantfood_target_world: Vector2 = Vector2.ZERO
## HUD 引用（收集到阳光时触发弹出显示）。
var hud: CanvasLayer = null
var rng := RandomNumberGenerator.new()

## 实体挂载点（z 排序由这个节点的子节点顺序决定）。
var entity_root: Node2D = null

## 本场战斗的关卡配置。
var level: LevelDefinition = null

## 关卡事件运行器（battle 注入）。事件实现不绑定世界，可跨关卡复用；
## tick / reset 都跟着战斗时钟走，所以放在 ctx 里统一驱动。
var level_events: LevelEventRunner = null

## 已放出的波次序号（HUD 读它显示进度）。
var wave_index: int = 0

## 僵尸出生点（按行从上到下排好，索引 = line - 1）。
## 由 `battle.gd` 从场景里的 `ZombieSpawnPoint/Marker2D*` 灌进来 —— "从屏幕哪个位置进场"
## 属于场景/关卡信息，不该写死在工厂里。空数组 = 退回"草坪右侧外 40px"的老算法。
var zombie_spawn_points: Array[Vector2] = []

var result: int = GameEnums.MatchResult.ONGOING

## 僵尸死亡掉落阳光的概率。
var sun_drop_chance: float = 0.4

## 最近几条战斗事件，HUD 直接读。
var event_log: Array[String] = []

var _remove_queue: Array[EntityBase] = []
## 本 tick 有待结算近战伤害的目标（见 `queue_melee_damage`）。
var _melee_queue: Array[CharacterBase] = []
var _delayed_remove: Array[Dictionary] = []

## T25 实验开关：`true` = 用注册表内部桶直接遍历（不复制数组）；
## `false` = 旧的 `of_kind()`（每 tick 复制一份 1000 元素数组）。
## 两者遍历到的元素与顺序完全一致，只有分配差别。
static var depth_use_bucket: bool = true

## 若 `entity_root` 整条父链变换恒等（`tools/_perf_m1_check.tscn` 现场断言 5/5 PASS），
## 深度排序就能用局部坐标 `position` 而不是 `global_position`（少一次父链换算）。
## 每 tick 只判一次，不逐单位判；不成立就整段退回 `global_position`。
var _depth_local: bool = false

## 上一次真正跑排序时的僵尸数（配合 `visual_batch.moved_last` 做整段短路）。
var _depth_last_n: int = -1
## 深度排序的节拍计数（有人在走时限到 30 Hz，见 `refresh_zombie_depth`）。
var _depth_tick: int = 0
## "有僵尸被**非批次路径**搬动过"（`MoveComponent` 自己走 / 击退）。
## `moved_last` 只统计被行走接管的那批；没有这一位，未接管单位的移动会被短路漏掉。
var _depth_moved: bool = false


# ------------------------------------------------------------------
# 初始化
# ------------------------------------------------------------------

func setup(p_entity_root: Node2D, p_level: LevelDefinition = null, p_columns: int = 9, p_rows: int = 5,
		p_cell_size: Vector2 = Vector2(96, 104), p_origin: Vector2 = Vector2(120, 96)) -> void:
	entity_root = p_entity_root
	level = p_level
	clock = GameClock.new()
	# 插值相位的分母：一个逻辑步有多少微秒（当前 60 Hz = 16666.7）。
	# 从 `Engine.physics_ticks_per_second` 现读，换步长不用改这里。
	_step_usec = 1000000.0 / maxf(1.0, float(Engine.physics_ticks_per_second))
	_last_step_usec = 0
	grid = BattleGrid.new(p_columns, p_rows, p_cell_size, p_origin)
	board = BattleBoard.new(grid)
	registry = EntityRegistry.new()
	queries = BattleQueries.new()
	queries.setup(grid, registry, board)
	# 影子名单 / 集中调度 / 视觉批量：都挂在注册表的增删钩子上，
	# 所以"出生后立刻同步、移除后完全一致"是结构性的，不靠每帧轮询。
	zombie_roster = ZombieRoster.new()
	visual_batch = ZombieVisualBatch.new()
	visual_batch.setup(self, zombie_roster)
	registry.on_add = _on_registry_add
	registry.on_remove = _on_registry_remove
	wallet = PlayerWallet.new()
	if level != null:
		wallet.sun = level.initial_sun
	_init_plantfood()
	stats = BattleStats.new()
	rng.randomize()

	pool = ObjectPool.new()
	pool.name = "ObjectPool"
	add_child(pool)

	factory = EntityFactory.new()
	factory.ctx = self

	# 阳光系统是场景里的子节点（可在 Inspector 调过期/淡出/飞行时长）。
	sun_field = get_node_or_null("SunField") as SunField
	if sun_field != null:
		sun_field.setup(self)

	# 叶绿素掉落系统（同样在场景里，规则集中于 PlantFoodField）。
	plant_food_field = get_node_or_null("PlantFoodField") as PlantFoodField
	if plant_food_field != null:
		plant_food_field.setup(self)


# ------------------------------------------------------------------
# 主循环
# ------------------------------------------------------------------

## T27 诊断开关：真实物理回调计时（默认关，关闭时只多一次 `static bool` 读）。
##
## `stat_steps` / `stat_usec` 是**累计值**，由探针按渲染帧取差分，
## 用来回答"引擎实际调用这个回调一次要多少时间，一个渲染帧里被调了几次"。
static var step_probe: bool = false
static var stat_steps: int = 0
static var stat_usec: int = 0

static func reset_step_stats() -> void:
	stat_steps = 0
	stat_usec = 0


## 渲染帧插值相位：**上次物理 tick 到现在**过去了多少个 tick（0..1，单调）。
##
## 为什么不用 `Engine.get_physics_interpolation_fraction()`（实测依据，2026-12-04）：
## 引擎那个值在本项目的帧率组合下（渲染 60–70 fps / 逻辑 60 Hz）**不是**
## "本 tick 已过去多少"，而是 `MainTimerSync` 的 `time_accum / physics_step`（累加器
## 余量）。实测它会在 0.92 → 0 之间**倒着走**（每帧 −0.083）再跳回 0.92，
## 约 12 帧一个循环，与物理 tick 完全不同步。拿它当插值权重，画面上就是：
##   - 位置每帧倒退 0.4 px（`prev + (cur−prev)*α` 的 α 反向走）；
##   - 周期性"两帧不动、一帧突然走两步"的抖动。
## 这就是"接入补间后僵尸开始抖"的直接原因。
##
## 自己按墙钟算就没有这个问题：`(now − 上一次 tick 的时刻) / tick 周期`，
## 一个 tick 内严格 0→1，任何时候都不会倒退。
var _step_usec: float = 16666.6667
var _last_step_usec: int = 0
## 上一个物理 tick 的实际耗时（微秒，含组件 / 批次 / 深度排序 / 帧末移除）。
## 给 debug 帧率显示用：帧率受 vsync 与渲染影响，tick 成本才是这个项目的真实瓶颈。
var last_step_usec: int = 0


## 上一次物理 tick 结束的墙钟时刻（微秒）。`_interp_alpha()` 的唯一数据来源。
func _interp_alpha() -> float:
	if _last_step_usec <= 0:
		# 还没跑过物理 tick（测试 / 场景刚建）：退回引擎值，行为与改动前一致。
		return clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)
	var a := float(Time.get_ticks_usec() - _last_step_usec) / _step_usec
	return clampf(a, 0.0, 1.0)


## 渲染帧：把僵尸的 GPU 实例位置按物理插值相位补间。
##
## 逻辑跑 60 Hz、渲染跑 60–144 fps，位置每 16.7 ms 才变一次 —— 中间那些帧如果照搬，
## 僵尸就是"每 2–5 帧跳一格"，这是"卡"的主因之一（不是掉帧）。
##
## Godot 内置的 `physics_interpolation` 只插值 `Node2D.transform`，而 GPU 动画层
## 直写 `MultiMesh` 实例变换，绕过 Node2D，所以必须在这里手动补。
## 相位来源见 `_interp_alpha()`（**不要**换回引擎的 fraction，理由写在那里）。
##
## 开销：每渲染帧每单位一次 `set_instance_transform_2d`（≈71 ns），500 单位 ≈ 0.036 ms。
func _process(_delta: float) -> void:
	var alpha := _interp_alpha()
	if visual_batch != null and visual_batch.enabled:
		visual_batch.write_interpolated(alpha)
	# 不进僵尸批的单位（植物 / 巨人僵尸）由 GPU 层自己的名单补间姿态（M9 扩展）。
	# 层是首个单位 attach 时建的，这里缓存一次引用；节点被回收时下一次重建。
	if _gpu_layer_cache == null or not is_instance_valid(_gpu_layer_cache):
		_gpu_layer_cache = null
		if entity_root != null:
			_gpu_layer_cache = entity_root.get_node_or_null(GpuUnitAnim.LAYER_NAME) as GpuUnitAnim
	if _gpu_layer_cache != null:
		_gpu_layer_cache.write_pose_interpolated(alpha)


func _physics_process(delta: float) -> void:
	if clock == null:
		return  # 还没 setup（例如作为场景节点时的第一帧）
	var t_step := Time.get_ticks_usec()
	if step_probe:
		var t0 := Time.get_ticks_usec()
		_physics_step(delta)
		stat_steps += 1
		stat_usec += Time.get_ticks_usec() - t0
		last_step_usec = Time.get_ticks_usec() - t_step
		return
	_physics_step(delta)
	last_step_usec = Time.get_ticks_usec() - t_step


## 一个逻辑步。与改动前 `_physics_process` 的函数体逐行相同。
func _physics_step(delta: float) -> void:
	PerfProbe.begin(&"ctx 整个帧")
	_process_delayed_removals()

	var dt := clock.tick(delta)
	if dt <= 0.0:
		PerfProbe.end()
		return

	_tick_entities(dt)
	# 常驻模块（天降阳光等）先 tick，再跑时间轴事件；两者都跟随同一时钟。
	if level_modules != null:
		PerfProbe.begin(&"ctx 关卡模块")
		level_modules.tick(dt)
		PerfProbe.end()
	# 关卡事件最后 tick：事件生成实体后，本帧仍走同一套刷新 / 帧末移除。
	if level_events != null:
		PerfProbe.begin(&"ctx 关卡事件")
		level_events.tick(dt)
		PerfProbe.end()
	# 位置是本帧最终值，排完再画：僵尸之间的前后关系只看实际 x，不看格位。
	PerfProbe.begin(&"ctx 僵尸深度排序")
	refresh_zombie_depth()
	PerfProbe.end()
	PerfProbe.begin(&"ctx 帧末移除")
	flush_removals()
	PerfProbe.end()
	PerfProbe.end()
	# 本 tick 的状态到这里已经算完 → 记下时刻，渲染帧从它开始算插值相位。
	# 放在最末尾（而不是开头）：位置/帧号是这几步算出来的，用"算完的时刻"当相位零点
	# 才不会把本 tick 的计算耗时算成"已经过去的时间"。
	_last_step_usec = Time.get_ticks_usec()


## 固定更新顺序：植物（开火）-> 僵尸（移动/啃食）-> 投射物（飞行/命中）。
## 参考项目靠各节点自己的 _physics_process，顺序取决于节点在树中的位置，
## 同一个场景里换个节点顺序，战斗表现就可能变。
func _tick_entities(dt: float) -> void:
	_tick_sun_drops(dt)
	_tick_kind(GameEnums.KIND_PLANT, dt)
	# T23 实验（默认关闭）：先批量推进僵尸视觉，再让实体 tick 跑其余组件。
	# 关闭时 `enabled == false`，这里只多一次 bool 读，热路径与改动前一致。
	if visual_batch != null and visual_batch.enabled:
		visual_batch.tick(dt)
	_tick_kind(GameEnums.KIND_ZOMBIE, dt)
	# 近战伤害在本 tick 的僵尸全部走完后统一结算（等价于逐只结算的总和，
	# 但把 N 次 "HitInfo + DamageReport + 护甲链" 压成每目标一次）。
	flush_melee_damage()
	_tick_kind(GameEnums.KIND_PROJECTILE, dt)
	# 场景物件（小推车这类）：碾压判定走物理信号，位移走统一 tick（可暂停/倍速）。
	_tick_kind(GameEnums.KIND_ITEM, dt)


# ------------------------------------------------------------------
# 注册表钩子 → 僵尸运行时层同步
# ------------------------------------------------------------------
#
# 为什么挂在注册表钩子上而不是"每帧比对"：
# 出生 / 移除是低频事件，同步成本可以忽略；而每帧全量比对在 1000 单位下就是
# 每 tick 一次 O(n) 扫描 + 一次数组分配 —— 那正是要避免的东西。

func _on_registry_add(e: EntityBase) -> void:
	if e == null or e.kind_tag != GameEnums.KIND_ZOMBIE:
		return
	var z := e as ZombieBase
	if z == null:
		return
	zombie_roster.add(z)


func _on_registry_remove(e: EntityBase) -> void:
	if e == null or e.kind_tag != GameEnums.KIND_ZOMBIE:
		return
	zombie_roster.remove(e as ZombieBase)


## 按注册表内部桶直接遍历（不复制数组）。先取 size：本帧 tick 中新生成的实体
## 留到下一帧，和旧实现「先取快照再遍历」的时机一致。
func _tick_kind(kind: StringName, dt: float) -> void:
	var bucket: Array = registry.bucket_of(kind)
	var count: int = bucket.size()
	PerfProbe.begin(kind)
	for i in count:
		var e: EntityBase = bucket[i]
		if e != null:
			e.tick(dt)
	PerfProbe.end()


## 近战伤害聚合：同一 tick 内对同一目标的啃咬按数值累加，tick 末结算一次。
##
## **等价性**：啃咬伤害是 `dps × delta × rate`，对同一目标、同一伤害类型求和后
## 一次性结算，与逐次结算的最终血量、死亡时机完全相同（护甲无溢出时结算线性；
## 本项目默认 `overflow_damage = false`）。差别只有 `last_hit` 记录的是本 tick
## 第一个来源、`on_hit` 每目标每 tick 调用一次（而不是每个啃食者各一次）。
func queue_melee_damage(target: CharacterBase, amount: float, source: CharacterBase) -> void:
	if target == null or amount <= 0.0:
		return
	target._melee_pending += amount
	if not target._melee_queued:
		target._melee_queued = true
		target._melee_source = source
		_melee_queue.append(target)


## 结算本 tick 聚合的近战伤害（`_tick_entities` 在僵尸 tick 之后调用）。
func flush_melee_damage() -> void:
	var n: int = _melee_queue.size()
	if n == 0:
		return
	for i in n:
		var t: CharacterBase = _melee_queue[i]
		if t == null or not is_instance_valid(t):
			continue
		var amount: float = t._melee_pending
		t._melee_pending = 0.0
		t._melee_queued = false
		if amount > 0.0 and t.alive and not t.is_removed:
			deal_damage(t, HitInfo.make(amount, GameEnums.DamageKind.NORMAL, t._melee_source))
		t._melee_source = null
	_melee_queue.clear()


## 掉落物：规则全在各自的 Field（继承 DropFieldBase 共用收集链），
## 这里只按逻辑帧驱动 + 转发生成；暂停/倍速统一走 clock。
func _tick_sun_drops(dt: float) -> void:
	if sun_field != null:
		sun_field.tick(dt)
	if plant_food_field != null:
		plant_food_field.tick(dt)


## 生成一颗阳光。生成方只给描述（SunSpawn），怎么演、活多久由 SunField 决定。
func spawn_sun(spawn: SunSpawn) -> SunDrop:
	if sun_field == null:
		return null
	return sun_field.spawn(spawn)


## 点击拾取：返回点击半径内最靠近的阳光（没有则 null）。
func sun_drop_at(pos: Vector2, radius: float = 70.0) -> SunDrop:
	return sun_field.sun_at(pos, radius) if sun_field != null else null


## 请求收集某颗阳光（等价于点它一下）。
func collect_sun_drop(s: SunDrop) -> void:
	if sun_field != null:
		sun_field.collect(s)


## 清空场上所有阳光（重开 / 换关用）。
func clear_sun_drops() -> void:
	if sun_field != null:
		sun_field.clear()


# ------------------------------------------------------------------
# 叶绿素掉落（规则在 PlantFoodField）
# ------------------------------------------------------------------

## 在 from 处生成一个叶绿素掉落物（携带者僵尸死亡时调用）。
func spawn_plant_food_drop(from: Vector2) -> PlantFoodWander:
	if plant_food_field == null:
		return null
	return plant_food_field.spawn(from)


## 点选并收集：点到且库存没满返回 true（库存满时掉落物原地保留）。
func collect_plant_food_at(pos: Vector2) -> bool:
	return plant_food_field != null and plant_food_field.collect_at(pos)


## 清空场上所有叶绿素掉落物（重开 / 换关用）。
func clear_plant_food_drops() -> void:
	if plant_food_field != null:
		plant_food_field.clear()


# ------------------------------------------------------------------
# 实体生成
# ------------------------------------------------------------------

func spawn_plant(plant_id: StringName, cell: Vector2i, pay_sun: bool = true) -> PlantBase:
	if result != GameEnums.MatchResult.ONGOING:
		return null
	var data := GameData.get_plant(plant_id)
	if data == null:
		return null
	# 花费属于卡片，不属于植物实体
	var card := GameData.get_card_for_plant(plant_id)
	if card == null:
		return null
	if board.has_plant(cell):
		log_event("这一格已经有植物了")
		return null
	if pay_sun and not wallet.spend_sun(card.sun_cost):
		log_event("阳光不足，无法种植%s" % data.display_name)
		return null
	var p := factory.create_plant(plant_id, cell)
	if p == null and pay_sun:
		wallet.add_sun(card.sun_cost)  # 落位失败，退还
	return p


## 铲除格子上的植物。复用死亡管线：播表现、清格、延迟移除，成功返回 true。
func shovel_plant(cell: Vector2i) -> bool:
	var p := board.plant_at(cell)
	if p == null or not is_instance_valid(p) or not p.is_targetable():
		return false
	# PvZ2 Plant.fooding 期间 shovelable = false：大招不能被打断
	if p is PlantBase and (p as PlantBase).plantfood_active:
		return false
	log_event("铲除了 %s" % p.data.display_name)
	p.begin_death()
	return true


## start_x 用 NAN 表示"不指定"（不能用负数：草坪世界坐标本来就是负的，-499 是合法位置）。
func spawn_zombie(zombie_id: StringName, line: int, start_x: float = NAN,
		carries_plantfood: bool = false) -> ZombieBase:
	if result != GameEnums.MatchResult.ONGOING:
		return null
	return factory.create_zombie(zombie_id, line, start_x, carries_plantfood)


## 画面右缘的世界坐标（含相机 transform）。
## 取不到视口/相机（极端情况、单测）时退回"草坪右缘"，保证行为不比旧版更差。
func _visible_world_right() -> float:
	var lawn_right: float = grid.lawn_left() + float(grid.columns) * grid.cell_size.x
	var vp: Viewport = entity_root.get_viewport() if entity_root != null else null
	if vp == null:
		return lawn_right
	var inv: Transform2D = vp.get_canvas_transform().affine_inverse()
	var screen: Rect2 = Rect2(Vector2.ZERO, vp.get_visible_rect().size)
	# 相机不旋转，取对角线两个角就够（不做旋转矩形的包围盒）
	var a: Vector2 = inv * screen.position
	var b: Vector2 = inv * screen.end
	var view_right: float = maxf(a.x, b.x)
	return maxf(lawn_right, view_right)


## 每帧重排僵尸的绘制层次：**绝对 x 分带（空间） + 同带按到达顺序（时间）**。
##
## 为什么不再用"行内相对排名"：
##   1. 排名是相对的 —— 相邻两只 0.1 px 的相对位移就会互换 rank → 换 z → 换 GPU 槽，
##      千尸档实测过整批抖动（旧实现溢出分支的注释里记着每 tick drop 162 / append 254）。
##   2. 排名要错开 48 z 是为了防 **Sprite 部件树**互相穿插（一个角色的部件跨 41 个 z）。
##      GPU 单位是**一个 MultiMesh 实例**（部件已烘进同一份顶点数据），两只同 z 也不可能
##      穿插，所以那套"整段错开"对 GPU 单位不成立，已经删掉。
##
## 规则：
##   - **空间**：z 只由自己的 x 决定 —— 草坪按 `Z_ZOMBIE_BANDS` 条等宽分带，
##     走过一个带宽（modern ≈ 49 px）才换一次 z；邻居怎么动都不影响自己。
##   - **时间**：同一带内 z 相同，谁盖谁由 GPU 槽的**实例顺序**决定；槽内按
##     "先来在前"排（`GpuUnitAnim._attach_slot` 把新单位插在最底），
##     所以同一位置永远是先到的那只盖住后来的，且不会每帧翻。
##
## 短路（保持原样）：这一 tick 一只都没挪 + 名单长度没变 → 整段跳过；
## 有人在走时限到 30 Hz（z 只管"谁盖谁"，晚一 tick 看不出来）。
func refresh_zombie_depth() -> void:
	if grid == null or registry == null:
		return
	if visual_batch != null and visual_batch.enabled \
			and registry.count_kind(GameEnums.KIND_ZOMBIE) == _depth_last_n:
		if visual_batch.moved_last == 0 and not _depth_moved:
			return
		if (_depth_tick & 1) == 0:
			_depth_tick += 1
			return
	_depth_tick += 1
	_depth_moved = false
	_depth_last_n = registry.count_kind(GameEnums.KIND_ZOMBIE)
	_depth_local = entity_root != null \
		and entity_root.global_transform.is_equal_approx(Transform2D.IDENTITY)
	var zombies: Array = registry.bucket_of(GameEnums.KIND_ZOMBIE) \
		if depth_use_bucket else registry.of_kind(GameEnums.KIND_ZOMBIE)
	# 带内 6–7 只共档是有意的：槽位数量由"离散档数"决定，不由单位数决定。
	var band_px: float = maxf(8.0,
		float(grid.columns) * grid.cell_size.x / float(BattleGrid.Z_ZOMBIE_BANDS))
	var lawn_right: float = grid.lawn_right()
	for e in zombies:
		var z := e as ZombieBase
		if z == null or not is_instance_valid(z):
			continue
		var zx: float = z.position.x if _depth_local else z.global_position.x
		var band: int = clampi(int((lawn_right - zx) / band_px), 0, BattleGrid.Z_ZOMBIE_BANDS - 1)
		z.set_depth_z(grid.z_zombie(z.line, band))


## 场景里配了出生点没有。
func has_zombie_spawn_points() -> bool:
	return not zombie_spawn_points.is_empty()


## 第 line 行（1 起）的出生点世界坐标。没配就返回 Vector2.ZERO。
func zombie_spawn_point(line: int) -> Vector2:
	if zombie_spawn_points.is_empty():
		return Vector2.ZERO
	return zombie_spawn_points[clampi(line - 1, 0, zombie_spawn_points.size() - 1)]


## 投射物能被允许飞到的右边界。
## **不是草坪右缘**：僵尸现在从草坪外的 `ZombieSpawnPoint` 进场，子弹必须能追出去，
## 否则刚入场的僵尸站在草坪外，子弹飞到草坪边就自己回收了。
## 取"草坪右缘"和"最右出生点"里更靠右的那个，再留一格余量。
func field_right() -> float:
	if grid == null:
		return 0.0
	var right := grid.lawn_right()
	for p in zombie_spawn_points:
		right = maxf(right, p.x)
	var t := GameData.get_tuning()
	var pad: float = t.field_right_padding_cells if t != null else 0.0
	return right + grid.cell_size.x * pad


## 生成一发投射物。
## **伤害来自子弹数据**（ProjectileDefinition.damage），不由发射方传 ——
## 同一颗 pea 谁打出去都一样疼；发射方只决定"打哪种子弹、从哪出、怎么飞"。
func spawn_projectile(projectile_id: StringName, shooter: CharacterBase,
		target_line: int = -1, spawn_pos: Vector2 = Vector2.ZERO,
		launch: ProjectileLaunch = null) -> ProjectileBase:
	var data := GameData.get_projectile(projectile_id)
	if data == null:
		return null

	# 每种子弹一个池（kind = "proj:<id>"），场景来自 ProjectileDefinition.scene
	var pool_kind := StringName("proj:" + String(projectile_id))
	if not pool.is_registered(pool_kind):
		if data.scene == null:
			push_error("投射物 %s 没有配置 scene（scenes/bullet/<id>.tscn）" % projectile_id)
			return null
		pool.register(pool_kind, data.scene, 12, 64)
	var p := pool.spawn(pool_kind, entity_root) as ProjectileBase
	p.data = data
	p.damage = data.damage
	p.direction = 1.0
	p.source_faction = shooter.faction
	# 这一发"怎么飞"由发射方决定（默认直线），不是子弹数据决定的
	var spec: ProjectileLaunch = launch if launch != null else ProjectileLaunch.straight()
	p.motion = spec.motion
	p.arc_range_cells = spec.arc_range_cells
	p.arc_height = spec.arc_height
	p.arc_time = spec.arc_time
	p.same_lane_only = spec.same_lane_only
	p.lock_target = spec.lock_target
	p.track_target = spec.track_target
	if spawn_pos != Vector2.ZERO:
		p.global_position = spawn_pos
	else:
		p.global_position = shooter.global_position + Vector2(
			shooter.body_width() * 0.45, -shooter.body_height() * 0.62
		)
	# 行号优先用发射方**显式**指定的值：抛投口在高处，按 y 反推会被算成第 0 行
	# （逆向结论 09：弹丸自带 m_targetRow，是攻击方写进去的，不是按坐标猜的）。
	# 只有没指定时，才沿用"多口武器按 marker 高度反推行号"的老规则。
	var line: int = target_line
	if line <= 0:
		line = grid.cell_at(spawn_pos).y if spawn_pos != Vector2.ZERO else shooter.grid_pos.y
	p.spawn(self, Vector2i(shooter.grid_pos.x, line))
	# 速度倍率必须在 _on_spawn 之后写：_on_spawn 会按数据表重算 speed_px。
	# 写**绝对值**而不是乘：投射物走对象池，复用实例里还留着上一发的倍率。
	if grid != null:
		p.speed_px = grid.cells_to_px(data.speed_cells) * spec.speed_scale
	registry.add(p)
	stats.shots_fired += 1
	return p


# ------------------------------------------------------------------
# 伤害
# ------------------------------------------------------------------

## 全项目唯一的伤害入口。
func deal_damage(target: CharacterBase, hit: HitInfo) -> DamageReport:
	var report := DamageSystem.resolve(target, hit)
	# 打到护甲也算"被打了"：只要扣了血或吸收了伤害都要闪一下，
	# 否则戴头盔的僵尸完全不反馈（之前只判断 dealt）。
	if report.dealt > 0.0 or report.absorbed > 0.0:
		target.visual.flash()
	if report.dealt <= 0.0:
		return report

	stats.damage_dealt += report.dealt

	if report.killed:
		_handle_kill(target)
	return report


func _handle_kill(target: CharacterBase) -> void:
	if target is PlantBase:
		stats.plants_lost += 1
		log_event("%s 被吃掉" % target.data.display_name)
	elif target is ZombieBase:
		log_event("%s 被击杀" % target.data.display_name)
		if rng.randf() < sun_drop_chance:
			var drop := 15 + rng.randi_range(0, 10)
			wallet.add_sun(drop)
			log_event("僵尸掉落 %d 阳光" % drop)
	target.begin_death()


# ------------------------------------------------------------------
# 查询（替代 get_nodes_in_group + filter）
# ------------------------------------------------------------------

# ------------------------------------------------------------------
# 只读查询（"问"）
# ------------------------------------------------------------------
#
# 实现在 `BattleQueries`（不创建、不销毁、不写实体字段），这里只做转发 ——
# 调用点仍然写 `ctx.has_target_in_row(...)`，一行都不用改。
# 这样"哪些接口会改世界"看文件分区就知道：本段以下才是"做"。

func has_target_in_row(shooter: CharacterBase, range_cells: int) -> bool:
	return queries.has_target_in_row(shooter, range_cells)


func find_blocking_target(actor: CharacterBase, reach: float) -> CharacterBase:
	return queries.find_blocking_target(actor, reach)


func projectile_hit_test(p: ProjectileBase) -> ZombieBase:
	return queries.projectile_hit_test(p)


func find_plant_in_hitbox(hit_box: HitBox, faction: int) -> PlantBase:
	return queries.find_plant_in_hitbox(hit_box, faction)


# ------------------------------------------------------------------
# 移除（统一延迟到帧末，避免遍历中改容器）
# ------------------------------------------------------------------

func request_remove(e: EntityBase) -> void:
	if e == null or not is_instance_valid(e):
		return
	if e.is_removed or _remove_queue.has(e):
		return
	# 立刻停 tick，视觉表现仍可继续（tween 由引擎驱动）。
	e.alive = false
	_remove_queue.append(e)


## 通用延迟移除（按逻辑时间排队）。
## **死亡表现不再走这里**：改由 `VisualComponent.play_death()` 的 tween 播完回调
## 事件驱动，避免减速把 die 动画拉长后固定超时提前回收。本方法保留给其它延迟回收场景。
func schedule_remove(e: EntityBase, delay: float) -> void:
	if e == null or not is_instance_valid(e):
		return
	if delay <= 0.0:
		request_remove(e)
		return
	e.alive = false
	_delayed_remove.append({"entity": e, "at": clock.time + delay})


func _process_delayed_removals() -> void:
	if _delayed_remove.is_empty():
		return
	var remaining: Array[Dictionary] = []
	for item in _delayed_remove:
		# 先用无类型变量接住：条目里的实体可能已被别处 free，直接赋给类型化
		# 变量会让 Godot 报 "Trying to assign invalid previously freed instance"，
		# 且异常发生在有效性检查之前，坏条目会永远留在队列里每帧刷一次错误。
		var raw: Variant = item["entity"]
		if raw == null or not is_instance_valid(raw):
			continue
		var e: EntityBase = raw as EntityBase
		if clock.time >= float(item["at"]):
			request_remove(e)
		else:
			remaining.append(item)
	_delayed_remove = remaining


func flush_removals() -> void:
	if _remove_queue.is_empty():
		return
	var batch := _remove_queue.duplicate()
	_remove_queue.clear()
	for e in batch:
		_destroy(e)


func _destroy(e: EntityBase) -> void:
	if e == null or not is_instance_valid(e):
		return
	if e is PlantBase and board.plant_at(e.grid_pos) == e:
		board.remove_plant(e.grid_pos)
	if e is ProjectileBase:
		e.mark_removed()
		registry.remove(e)
		pool.despawn_auto(e)
		return
	registry.remove(e)
	e.mark_removed()
	var parent := e.get_parent()
	if parent != null:
		parent.remove_child(e)
	e.queue_free()


# ------------------------------------------------------------------
# 业务回调（由实体/组件显式调用过来）
# ------------------------------------------------------------------

## 僵尸走到失败线。返回**是否真的判负**（false = 本行推车把它兜住了，本次不结算）。
##
## 调用方（`MoveComponent`）只在返回 true 时标记"已上报"，否则推车离场后
## 僵尸再继续往左走还能再报一次 —— 不能一次报完就永远不判负。
func on_zombie_reached_home(z: ZombieBase) -> bool:
	if result != GameEnums.MatchResult.ONGOING:
		return true
	# 推车还在（待命或正在冲）= 它兜得住，这一帧不判负。
	if defense_guard != null and defense_guard.has_method("try_lawn_mower_save"):
		if bool(defense_guard.call("try_lawn_mower_save", z.line)):
			return false
	result = GameEnums.MatchResult.LOSE
	log_event("僵尸突破防线（%s），战斗失败" % z.data.display_name)
	request_remove(z)
	return true


func on_all_waves_cleared() -> void:
	if result != GameEnums.MatchResult.ONGOING:
		return
	result = GameEnums.MatchResult.WIN
	log_event("所有僵尸已清除，战斗胜利")


# ------------------------------------------------------------------
# 杂项
# ------------------------------------------------------------------

func log_event(msg: String) -> void:
	event_log.append("[%6.1f] %s" % [clock.time, msg])
	while event_log.size() > LOG_MAX:
		event_log.pop_front()


func is_over() -> bool:
	return result != GameEnums.MatchResult.ONGOING


func set_paused(v: bool) -> void:
	clock.paused = v


func toggle_pause() -> bool:
	return clock.toggle_pause()


func set_speed(v: float) -> void:
	clock.set_speed(v)


## 叶绿素开局数量只由全局调参表决定（UI / 指令栏都不自己定初值）。
func _init_plantfood() -> void:
	var tuning: TuningDefinition = GameData.get_tuning()
	if tuning == null:
		return
	wallet.plantfood_max = maxi(0, tuning.plantfood_max)
	wallet.plantfood = clampi(tuning.plantfood_start, 0, wallet.plantfood_max)


func reset() -> void:
	for e in registry.all().duplicate():
		_destroy(e)
	registry.clear()
	# 影子名单 / 视觉批量：清场后必须为空（`registry.clear()` 不走 remove 钩子）。
	if visual_batch != null:
		# **必须先 release_all()**：SoA 数组里还攥着刚被销毁的组件的引用，
		# 不先清空的话下一场要逐个判失效再丢掉（1000 单位实测每 tick 多 6ms）。
		# 然后再恢复**生产默认值**（不是硬编码 false），否则重开一局会静默关掉批次。
		visual_batch.release_all()
		visual_batch.set_enabled(ZombieVisualBatch.DEFAULT_ENABLED)
	if zombie_roster != null:
		zombie_roster.clear()
	# GPU 层缓存：单位全销毁后层节点可能已失效，下一帧由 `_process` 重新解析。
	_gpu_layer_cache = null
	board.clear()
	# 阳光不在注册表里，重开时必须单独清，否则旧阳光会飘在新一局里。
	clear_sun_drops()
	# 叶绿素掉落同理：不在注册表里，重开单独清。
	clear_plant_food_drops()
	# 关卡模块：常驻系统自己的计时 / 状态归零（实体回收已在上面做完）。
	if level_modules != null:
		level_modules.reset()
	# 关卡事件：清掉活动事件、时间轴归零，重开后能重新触发。
	if level_events != null:
		level_events.reset()
	_remove_queue.clear()
	_delayed_remove.clear()
	event_log.clear()
	wallet.sun = level.initial_sun if level != null else 50
	wallet.coins = 0
	_init_plantfood()
	stats.reset()
	wave_index = 0
	result = GameEnums.MatchResult.ONGOING
	clock.reset()
