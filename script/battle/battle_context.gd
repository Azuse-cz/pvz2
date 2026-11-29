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
const BOX_WARMUP := 0.04

const LOG_MAX := 6

var clock: GameClock = null
## 防线兜底：僵尸走到失败线时先问它"本行推车还能不能救"（由 battle 注入舞台表现层）。
## 推车待命位在草坪左缘（-918 左右）而失败线更靠左（-1209 左右），
## 僵尸偶尔会因为高速跨帧跳过物理触发区 —— 只靠 TriggerArea 会漏，这里做最后一道兜底。
var defense_guard: Object = null
var grid: BattleGrid = null
var board: BattleBoard = null
var registry: EntityRegistry = null

# ------------------------------------------------------------------
# 僵尸运行时层（T21–T23 实验，默认不改变行为）
# ------------------------------------------------------------------
#
# `zombie_roster`   : 注册表的紧凑镜像（不持有玩法状态，只回答"有哪些僵尸、在第几槽"）。
# `zombie_system`   : 集中调度原型，`ZombieSystem.mode` 默认 0 = 走原组件分发。
# `visual_batch`    : 视觉批量推进原型，默认关闭（`enabled = false`）。
#
# 三者都只"接管执行方式"，不复制玩法字段；关闭开关后战斗与改动前完全一致。
## T49 实验：僵尸阴影共享批次（默认关闭，见 `ZombieShadowBatch.enabled`）。
var shadow_batch: ZombieShadowBatch = null
var zombie_roster: ZombieRoster = null
var zombie_system: ZombieSystem = null
var visual_batch: ZombieVisualBatch = null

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
var _delayed_remove: Array[Dictionary] = []

## Z 排序的跨帧状态（见 `refresh_zombie_depth`）：按行索引的数组，避免每帧 Dictionary
## 查找/分配。索引 = line（0 不用），元素 = 该行按 x 降序的僵尸数组。
var _depth_rows: Array = []
var _depth_counts: PackedInt32Array = PackedInt32Array()
var _depth_ranks: PackedInt32Array = PackedInt32Array()
var _depth_cmp_callable: Callable = Callable()

## T25 实验开关：`true` = 用注册表内部桶直接遍历（不复制数组）；
## `false` = 旧的 `of_kind()`（每 tick 复制一份 1000 元素数组）。
## 两者遍历到的元素与顺序完全一致，只有分配差别。
static var depth_use_bucket: bool = true


# ------------------------------------------------------------------
# 初始化
# ------------------------------------------------------------------

func setup(p_entity_root: Node2D, p_level: LevelDefinition = null, p_columns: int = 9, p_rows: int = 5,
		p_cell_size: Vector2 = Vector2(96, 104), p_origin: Vector2 = Vector2(120, 96)) -> void:
	entity_root = p_entity_root
	level = p_level
	clock = GameClock.new()
	grid = BattleGrid.new(p_columns, p_rows, p_cell_size, p_origin)
	board = BattleBoard.new(grid)
	registry = EntityRegistry.new()
	# 影子名单 / 集中调度 / 视觉批量：都挂在注册表的增删钩子上，
	# 所以"出生后立刻同步、移除后完全一致"是结构性的，不靠每帧轮询。
	zombie_roster = ZombieRoster.new()
	zombie_system = ZombieSystem.new()
	zombie_system.setup(self, zombie_roster)
	visual_batch = ZombieVisualBatch.new()
	visual_batch.setup(self, zombie_roster)
	registry.on_add = _on_registry_add
	registry.on_remove = _on_registry_remove
	shadow_batch = ZombieShadowBatch.new()
	shadow_batch.name = "ZombieShadowBatch"
	add_child(shadow_batch)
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


func _physics_process(delta: float) -> void:
	if clock == null:
		return  # 还没 setup（例如作为场景节点时的第一帧）
	if step_probe:
		var t0 := Time.get_ticks_usec()
		_physics_step(delta)
		stat_steps += 1
		stat_usec += Time.get_ticks_usec() - t0
		return
	_physics_step(delta)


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
	# T49 实验（默认关闭）：阴影只跟位置，必须在僵尸写完位置之后、深度排序之前同步。
	if shadow_batch != null and ZombieShadowBatch.enabled:
		PerfProbe.begin(&"ctx 阴影批同步")
		shadow_batch.sync()
		PerfProbe.end()
	PerfProbe.begin(&"ctx 僵尸深度排序")
	refresh_zombie_depth()
	PerfProbe.end()
	PerfProbe.begin(&"ctx 帧末移除")
	flush_removals()
	PerfProbe.end()
	PerfProbe.end()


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
	# T22 实验：默认 `mode == MODE_COMPONENT` → 走原桶遍历；集中调度只在显式开启时接管。
	if zombie_system != null and zombie_system.active():
		zombie_system.tick(dt)
	else:
		_tick_kind(GameEnums.KIND_ZOMBIE, dt)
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
	z.em_fast = _em_plan_simple(z)


func _on_registry_remove(e: EntityBase) -> void:
	if e == null or e.kind_tag != GameEnums.KIND_ZOMBIE:
		return
	zombie_roster.remove(e as ZombieBase)


## 执行记录是否只含 `visual / buff / move`，且顺序就是这一序。
##
## 判定用 `run_order()`（已排除空 tick 组件的有序子序列），所以"多挂了一个
## 会 tick 的组件"这种情况天然落到 false → 走完整通用路径。
func _em_plan_simple(z: ZombieBase) -> bool:
	var order := z.run_order()
	var last_rank := 0
	for c in order:
		var rank := 0
		if c == z.visual:
			rank = 1
		elif c == z.buffs:
			rank = 2
		elif c == z.move:
			rank = 3
		else:
			return false
		if rank < last_rank:
			return false
		last_rank = rank
	return true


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
func spawn_zombie(zombie_id: StringName, line: int, start_x: float = NAN) -> ZombieBase:
	if result != GameEnums.MatchResult.ONGOING:
		return null
	return factory.create_zombie(zombie_id, line, start_x)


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


## 每帧重排僵尸的绘制层次：**按行内实际 x 排名**，与格位无关。
##
## 为什么不能按格位算：一格只有 164px 宽，而一只僵尸的部件本身就占 64 个 z 单位，
## 一格里塞不下第二只的整段 z → 同格两只必然同 z → 谁盖谁退化成子节点顺序
## （也就是出怪顺序），重叠时就会互相穿模。
##
## 排名规则：同一行里 x 从大到小，rank 0 是最靠后的 → z 最小；
## x 越小（越靠前）rank 越大 → z 越大 → **整只**盖住后面那只，中途不会交错。
##
## 只在排名真的变了时写 z_index：改一次会往下传播到几十个部件精灵。
##
## **行内顺序跨帧复用**：同行的 x 相对次序极少变（只有超车才变），所以每帧只做一次
## O(n) 的有序性校验；顺序没变就不排序、不分配数组。1000 只实测从 5.1ms 降到亚毫秒。
func refresh_zombie_depth() -> void:
	if grid == null or registry == null:
		return
	var zombies: Array = registry.bucket_of(GameEnums.KIND_ZOMBIE) \
		if depth_use_bucket else registry.of_kind(GameEnums.KIND_ZOMBIE)
	# 按行索引的计数/数组：行数固定，跨帧复用，不再每帧建 Dictionary。
	var rows_n: int = grid.rows + 1
	if _depth_rows.size() != rows_n:
		_depth_rows.resize(rows_n)
	if _depth_counts.size() != rows_n:
		_depth_counts.resize(rows_n)
	_depth_counts.fill(0)
	for e in zombies:
		var z := e as ZombieBase
		if z == null or not is_instance_valid(z):
			continue
		var line: int = z.line
		if line <= 0 or line >= rows_n:
			continue
		_depth_counts[line] = _depth_counts[line] + 1

	# —— 只让「**真正看得见**的僵尸」参与排名 ——
	# 注意不能拿草坪边界当可视边界：僵尸从草坪右侧外面（`lawn_right + 40`）出生，
	# 还没踩上草坪的那一段**在屏幕里是可见的**。只排除「完全在画面外」的那批，
	# 它们不占档位（否则一条百只长队会把档位顶到上限、最前面几只全挤一档）；
	# 一旦走进画面就重新参与排名。
	var window_right: float = _visible_world_right() + grid.Z_SORT_GAP

	for line in range(1, rows_n):
		var want: int = int(_depth_counts[line])
		if want <= 0:
			continue
		var raw: Variant = _depth_rows[line]
		var arr: Array = raw if raw != null else []
		if arr.is_empty() or arr.size() != want or not _depth_row_ordered(arr, line):
			arr = _rebuild_depth_row(line, zombies)
			_depth_rows[line] = arr
		if arr.is_empty():
			continue

		# 档位（C28 贪心复用）：从最靠后的往前扫，与前一只间距 ≥ Z_SORT_GAP 时
		# 「不可能互相遮挡」，直接复用最低档；只有真正挤在一起的链内才递增。
		_depth_ranks.resize(arr.size())
		_depth_ranks.fill(-1)
		var rank := 0
		var prev_x := INF
		for i in arr.size():
			var z0: ZombieBase = arr[i]
			var x0: float = z0.global_position.x
			if x0 > window_right:
				continue  # 屏幕外右侧排队：本次不占档
			if prev_x - x0 >= grid.Z_SORT_GAP:
				rank = 0
			else:
				rank += 1
			prev_x = x0
			_depth_ranks[i] = rank

		var max_rank: int = 0
		for r in _depth_ranks:
			max_rank = maxi(max_rank, int(r))

		if max_rank <= grid.Z_MAX_RANK:
			# 正常情形：每只独占一档，相邻两只整段错开（部件绝不交错）。
			for i in arr.size():
				var zz: int = grid.z_zombie(line, 0 if _depth_ranks[i] < 0 else int(_depth_ranks[i]))
				(arr[i] as ZombieBase).set_depth_z(zz)
		else:
			# 溢出：可视区里真的挤了超过 30 只重叠。
			# 旧写法 clampi(rank, 0, Z_MAX_RANK) 会把最前面那批**全压成一档**，
			# 同档僵尸的部件互相穿插；这里把 [0, max_rank] 等比压进本行 30 档，
			# 顺序仍单调、每只仍有独立 z。档距变小后相邻两只的部件区间会重叠，
			# 那是 Z 空间的容量上限（见 battle_grid 文件头预算），不会再退化成同档。
			var band: int = BattleGrid.Z_RANK_STEP * (BattleGrid.Z_MAX_RANK + 1)
			var top: int = grid.z_row_top(line)
			var base: int = grid.z_row_base(line) + 2 * BattleGrid.Z_RANK_STEP
			for i in arr.size():
				var zz2: int = base
				if _depth_ranks[i] >= 0:
					zz2 = base + roundi(float(_depth_ranks[i]) * float(band) / float(max_rank + 1))
				(arr[i] as ZombieBase).set_depth_z(mini(zz2, top - 1))


## 行内数组是否仍满足「按 x 降序，且全是本行活僵尸」。
## 只做 O(n) 校验，不排序、不分配；任何一项不满足就整行重建（罕见）。
func _depth_row_ordered(arr: Array, line: int) -> bool:
	var prev_x := INF
	for i in arr.size():
		# 先做有效性检查再强转：跨帧缓存里可能还留着上一帧刚释放的僵尸，
		# 直接 `as ZombieBase` 会报 "Trying to cast a freed object"。
		var raw: Variant = arr[i]
		if raw == null or not is_instance_valid(raw):
			return false
		var z := raw as ZombieBase
		if z.line != line:
			return false
		var x: float = z.global_position.x
		if x > prev_x + 0.001:
			return false
		prev_x = x
	return true


## 重建一行的顺序（只在出怪 / 死亡 / 超车那一帧发生）。
func _rebuild_depth_row(line: int, zombies: Array) -> Array:
	var raw: Variant = _depth_rows[line] if line < _depth_rows.size() else null
	var arr: Array = raw if raw != null else []
	arr.clear()
	for e in zombies:
		var z := e as ZombieBase
		if z == null or not is_instance_valid(z) or z.line != line:
			continue
		arr.append(z)
	if arr.size() > 1:
		if not _depth_cmp_callable.is_valid():
			_depth_cmp_callable = Callable(self, "_depth_cmp")
		arr.sort_custom(_depth_cmp_callable)
	return arr


## x 降序；x 相同时用实例 id 定死先后（sort_custom 不保证稳定，
## 不给兜底的话完全重叠的两只可能每帧换个上下，看着闪）。
func _depth_cmp(a: ZombieBase, b: ZombieBase) -> bool:
	var dx: float = a.global_position.x - b.global_position.x
	if is_zero_approx(dx):
		return a.get_instance_id() < b.get_instance_id()
	return dx > 0.0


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

## 同一行前方是否有敌对目标（植物判断该不该开火）。
func has_target_in_row(shooter: CharacterBase, range_cells: int) -> bool:
	# 1) 物理盒：植物的索敌 HitBox（形状由 FireComponent 按射程配置）
	if shooter.hit_box != null and shooter.age > BOX_WARMUP:
		for hb in shooter.hit_box.query_hurt_boxes():
			var c := hb.owner_entity as CharacterBase
			if c == null or not is_instance_valid(c) or not c.is_targetable():
				continue
			if not GameEnums.is_hostile(c.faction, shooter.faction):
				continue
			if c.line != shooter.line:
				continue
			return true
		# 盒子形状只覆盖草坪内 —— 查不到**不能**直接判"没有目标"，
		# 僵尸还没进场（草坪外）时投手也得能瞄准，继续走数学兜底。

	# 2) 兜底：按行 + x 距离（盒子没配/刚生成/目标在草坪外）
	# range_cells = 0 表示整行（含草坪外），不再被草坪右缘截断；
	# 以前 max_x 被 lawn_right 卡住 → 僵尸在草坪外时投手永远"没有目标"。
	var max_x := INF
	if range_cells > 0:
		max_x = shooter.global_position.x + range_cells * grid.cell_size.x
	for e in registry.on_line(shooter.line):
		if e == null or not is_instance_valid(e):
			continue
		if not (e is CharacterBase):
			continue
		var c := e as CharacterBase
		if not c.is_targetable():
			continue
		if not GameEnums.is_hostile(c.faction, shooter.faction):
			continue
		var x := c.global_position.x
		if x > shooter.global_position.x and x <= max_x:
			return true
	return false


## 挡在前面的目标（僵尸判断该不该啃）。只看当前格与左邻格 —— 这是 PvZ 的格子语义，
## 比“扫一遍全世界再 filter”便宜几个数量级。
func find_blocking_target(actor: CharacterBase, reach: float) -> CharacterBase:
	var cell := grid.cell_at(actor.global_position)
	for dx in [0, -1]:
		var p := board.plant_at(Vector2i(cell.x + dx, actor.line))
		if p == null or not is_instance_valid(p) or not p.is_targetable() or not p.melee_selectable:
			continue
		if not GameEnums.is_hostile(p.faction, actor.faction):
			continue
		if absf(actor.global_position.x - p.global_position.x) <= reach:
			return p
	return null


## 投射物命中检测：**完全交给引擎物理** —— 查询子弹 HitBox 当前 overlap 的
## 敌方 HurtBox（参考 PVZ-Godot dream：命中是物理的事，不自研数学距离判定）。
## 物理盒 overlap 至少一帧才建立：子弹连续飞行逼近目标时早已建立，
## 出生第一帧查不到就下一帧再查（直线弹），落地弹到达终点前已在目标身体内。
func projectile_hit_test(p: ProjectileBase) -> ZombieBase:
	if p.data == null or p.hit_box == null:
		return null
	# 大招锁定弹：目标还活着时只认它；目标死亡/失效后自动解除锁（对应 targetLocked）。
	var locked: CharacterBase = null
	if p.lock_target and p.track_target != null and is_instance_valid(p.track_target) \
			and p.track_target.is_targetable():
		locked = p.track_target
	var best: ZombieBase = null
	for hb in p.hit_box.query_hurt_boxes():
		var c := hb.owner_entity as ZombieBase
		if c == null or not is_instance_valid(c) or not c.is_targetable():
			continue
		if not GameEnums.is_hostile(c.faction, p.source_faction):
			continue
		if p.same_lane_only and c.line != p.line:
			continue
		if locked != null and c != locked:
			continue
		if best == null or c.global_position.x < best.global_position.x:
			best = c
	return best


## 僵尸啃食：从 HitBox 重叠的 HurtBox 里挑"最靠右的"植物
## （僵尸从右往左走，最靠右的才是先啃到的那一株）。
func find_plant_in_hitbox(hit_box: HitBox, faction: int) -> PlantBase:
	if hit_box == null:
		return null
	var owner := hit_box.owner_entity as CharacterBase
	var line := owner.line if owner != null else -1
	var best: PlantBase = null
	for hb in hit_box.query_hurt_boxes():
		var c := hb.owner_entity as PlantBase
		if c == null or not is_instance_valid(c) or not c.is_targetable() or not c.melee_selectable:
			continue
		if not GameEnums.is_hostile(c.faction, faction):
			continue
		if line > 0 and c.line != line:
			continue
		if best == null or c.global_position.x > best.global_position.x:
			best = c
	return best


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
		# 清场后恢复**生产默认值**（不是硬编码 false），否则重开一局会静默关掉批次。
		visual_batch.set_enabled(ZombieVisualBatch.DEFAULT_ENABLED)
	if zombie_roster != null:
		zombie_roster.clear()
	if shadow_batch != null:
		shadow_batch.clear_all()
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
	_depth_rows.clear()
	_depth_counts.clear()
	_depth_ranks.clear()
	event_log.clear()
	wallet.sun = level.initial_sun if level != null else 50
	wallet.coins = 0
	_init_plantfood()
	stats.reset()
	wave_index = 0
	result = GameEnums.MatchResult.ONGOING
	clock.reset()
