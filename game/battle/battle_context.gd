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

const PROJECTILE_SCENE_PATH := "res://game/entities/projectile.tscn"
const POOL_PROJECTILE := &"projectile"
const LOG_MAX := 6

var clock: GameClock = null
var grid: BattleGrid = null
var board: BattleBoard = null
var registry: EntityRegistry = null
var pool: ObjectPool = null
var wallet: PlayerWallet = null
var factory: EntityFactory = null
var stats: BattleStats = null
var rng := RandomNumberGenerator.new()

## 实体挂载点（z 排序由这个节点的子节点顺序决定）。
var entity_root: Node2D = null

## 本场战斗的关卡配置。
var level: LevelConfig = null

## 已放出的波次序号（HUD 读它显示进度）。
var wave_index: int = 0

var result: int = GameEnums.MatchResult.ONGOING

## 僵尸死亡掉落阳光的概率。
var sun_drop_chance: float = 0.4

## 最近几条战斗事件，HUD 直接读。
var event_log: Array[String] = []

var _remove_queue: Array[EntityBase] = []
var _delayed_remove: Array[Dictionary] = []


# ------------------------------------------------------------------
# 初始化
# ------------------------------------------------------------------

func setup(p_entity_root: Node2D, p_level: LevelConfig = null, p_columns: int = 9, p_rows: int = 5,
		p_cell_size: Vector2 = Vector2(96, 104), p_origin: Vector2 = Vector2(120, 96)) -> void:
	entity_root = p_entity_root
	level = p_level
	clock = GameClock.new()
	grid = BattleGrid.new(p_columns, p_rows, p_cell_size, p_origin)
	board = BattleBoard.new(grid)
	registry = EntityRegistry.new()
	wallet = PlayerWallet.new()
	if level != null:
		wallet.sun = level.initial_sun
	stats = BattleStats.new()
	rng.randomize()

	pool = ObjectPool.new()
	pool.name = "ObjectPool"
	add_child(pool)
	var proj_scene := load(PROJECTILE_SCENE_PATH) as PackedScene
	if proj_scene != null:
		pool.register(POOL_PROJECTILE, proj_scene, 24, 64)
	else:
		push_error("投射物预制体缺失：%s" % PROJECTILE_SCENE_PATH)

	factory = EntityFactory.new()
	factory.ctx = self
	factory.load_all()


# ------------------------------------------------------------------
# 主循环
# ------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if clock == null:
		return  # 还没 setup（例如作为场景节点时的第一帧）
	_process_delayed_removals()

	var dt := clock.tick(delta)
	if dt <= 0.0:
		return

	_tick_entities(dt)
	flush_removals()


## 固定更新顺序：植物（开火）-> 僵尸（移动/啃食）-> 投射物（飞行/命中）。
## 参考项目靠各节点自己的 _physics_process，顺序取决于节点在树中的位置，
## 同一个场景里换个节点顺序，战斗表现就可能变。
func _tick_entities(dt: float) -> void:
	for e in registry.of_kind(GameEnums.KIND_PLANT):
		e.tick(dt)
	for e in registry.of_kind(GameEnums.KIND_ZOMBIE):
		e.tick(dt)
	for e in registry.of_kind(GameEnums.KIND_PROJECTILE):
		e.tick(dt)


# ------------------------------------------------------------------
# 实体生成
# ------------------------------------------------------------------

func spawn_plant(plant_id: StringName, cell: Vector2i, pay_sun: bool = true) -> PlantBase:
	if result != GameEnums.MatchResult.ONGOING:
		return null
	var data := factory.get_plant_data(plant_id)
	if data == null:
		return null
	if board.has_plant(cell):
		log_event("这一格已经有植物了")
		return null
	if pay_sun and not wallet.spend_sun(data.sun_cost):
		log_event("阳光不足，无法种植%s" % data.display_name)
		return null
	var p := factory.create_plant(plant_id, cell)
	if p == null and pay_sun:
		wallet.add_sun(data.sun_cost)  # 落位失败，退还
	return p


## 铲除格子上的植物。复用死亡管线：播表现、清格、延迟移除，成功返回 true。
func shovel_plant(cell: Vector2i) -> bool:
	var p := board.plant_at(cell)
	if p == null or not is_instance_valid(p) or not p.is_targetable():
		return false
	log_event("铲除了 %s" % p.data.display_name)
	p.begin_death()
	return true


func spawn_zombie(zombie_id: StringName, line: int, start_x: float = -1.0) -> ZombieBase:
	if result != GameEnums.MatchResult.ONGOING:
		return null
	return factory.create_zombie(zombie_id, line, start_x)


func spawn_projectile(projectile_id: StringName, shooter: CharacterBase, damage: float) -> ProjectileBase:
	var data := factory.get_projectile_data(projectile_id)
	if data == null:
		push_error("未注册的投射物 id：%s" % projectile_id)
		return null

	var p := pool.spawn(POOL_PROJECTILE, entity_root) as ProjectileBase
	if p == null:
		return null
	p.data = data
	p.damage = damage
	p.direction = 1.0
	p.source_faction = shooter.faction
	p.global_position = shooter.global_position + Vector2(
		shooter.body_width() * 0.45, -shooter.body_height() * 0.62
	)
	p.spawn(self, shooter.grid_pos)
	registry.add(p)
	stats.shots_fired += 1
	return p


# ------------------------------------------------------------------
# 伤害
# ------------------------------------------------------------------

## 全项目唯一的伤害入口。
func deal_damage(target: CharacterBase, hit: HitInfo) -> DamageReport:
	var report := DamageSystem.resolve(target, hit)
	if report.dealt <= 0.0:
		return report

	stats.damage_dealt += report.dealt
	target.visual.flash()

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
	var max_x := grid.lawn_right()
	if range_cells > 0:
		max_x = minf(max_x, shooter.global_position.x + range_cells * grid.cell_size.x)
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
		if p == null or not is_instance_valid(p) or not p.is_targetable():
			continue
		if not GameEnums.is_hostile(p.faction, actor.faction):
			continue
		if absf(actor.global_position.x - p.global_position.x) <= reach:
			return p
	return null


## 投射物命中检测：只查同一行的僵尸，按身体半宽做区间判定。
func projectile_hit_test(p: ProjectileBase) -> ZombieBase:
	if p.data == null:
		return null
	for e in registry.on_line(p.line):
		if e == null or not is_instance_valid(e):
			continue
		if not (e is ZombieBase):
			continue
		var z := e as ZombieBase
		if not z.is_targetable():
			continue
		var half := z.body_width() * 0.5
		if absf(p.global_position.x - z.global_position.x) <= half + p.data.radius:
			return z
	return null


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


## 延迟移除（死亡表现播完再回收）。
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
		var e: EntityBase = item["entity"]
		if e == null or not is_instance_valid(e):
			continue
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
		pool.despawn(POOL_PROJECTILE, e)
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

func on_produced(producer: CharacterBase, amount: int) -> void:
	wallet.add_sun(amount)
	if producer.visual != null:
		producer.visual.punch(0.12)
	log_event("%s 产出 %d 阳光" % [producer.data.display_name, amount])


func on_zombie_reached_home(z: ZombieBase) -> void:
	if result != GameEnums.MatchResult.ONGOING:
		return
	result = GameEnums.MatchResult.LOSE
	log_event("僵尸突破防线（%s），战斗失败" % z.data.display_name)
	request_remove(z)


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


func reset() -> void:
	for e in registry.all().duplicate():
		_destroy(e)
	registry.clear()
	board.clear()
	_remove_queue.clear()
	_delayed_remove.clear()
	event_log.clear()
	wallet.sun = level.initial_sun if level != null else 50
	wallet.coins = 0
	stats.reset()
	wave_index = 0
	result = GameEnums.MatchResult.ONGOING
	clock.reset()
