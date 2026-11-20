class_name Potatomine
extends PlantBase

## 土豆地雷：一次性接触爆炸植物（数值全在 `plants_all.gd` 的 ROWS）。
##
## 动画语义（转换产物，名字/层级/轨道一律不动）：
##   plant          种植，播完进 plant_idle
##   plant_idle     还在土里，等 `arm_time` 秒
##   recover        出土，播完进 idle
##   idle / idle2   出土后的待机，按 `idle_anims` 随机轮流（不连着同一个）
##   attack         爆炸：对本行矩形内所有僵尸结算 `blast_damage`，播完自我回收
##   plantfood_on → plantfood → plantfood_off  完整大招流程，由 PlantBase 自动串接
##   plantfood3     大招分身丢出去的球形态（飞行中）
##   plantfood2     球落地，落地即已武装
##
## 设计对齐上一轮查到的 Gardendless 0.13.0：`PotatoMine.ts` 用
## 孢子→grow→activate→explode 的布尔状态机，爆炸委托给格 `LnC.explodeSqudow1x1`；
## 本项目把「范围」收进预制体 HitBox 的矩形（唯一权威），把「伤害/武装时间」放进数据表，
## 状态转移仍由场景里的 StateChart 节点表达，不在代码里 new 状态。
##
## 暂停 / 倍速：所有计时都吃 `state_update` 传进来的逻辑 delta（`ctx.clock`），
## 不用 Tween / Timer /Engine.time_scale。

## 表现参数：分身球飞 0.8 秒；弧顶从原版 200 抬到 240，
## 并由 `_update_ball()` 限制不越出草坪上边界（飞太高会跑到石板路上）。
const BALL_FLIGHT_TIME := 0.8
const BALL_ARC_HEIGHT := 240.0

## 爆炸特效：attack 播完在原地生成，3 段随机挑一段。
## **preload + 实例池**：场景有 145 节点 / 141 精灵、单段动画 600+ 轨道，
## 运行时 load + instantiate 会掉帧（随机 / z 归一化 / 复用由 PotatomineExplosionFx 负责）。
const EXPLOSION_FX_PACKED := preload("res://scenes/effects/potatomine_explosion.tscn")

## 大招：`plantfood` 开始播放后第 0.1 秒才一次性抛出全部分身。
const FOOD_SPAWN_DELAY := 0.1

## 是否已武装（武装后不再被啃、可被僵尸触发）。
var armed: bool = false
## 土里剩余等待（逻辑秒）。
var _arm_left: float = 0.0
## 待机轮播：当前片段还剩多少逻辑秒、上一段是哪个。
var _idle_left: float = 0.0
var _last_idle: StringName = &""
## 分身球飞行插值。
var _ball_from: Vector2 = Vector2.ZERO
var _ball_to: Vector2 = Vector2.ZERO
var _ball_t: float = 0.0
## 一次爆炸只结算一次。
var _exploded: bool = false
## attack 演出期间：无敌、不可铲、不可喂叶绿素（不会被打断）。
var _exploding: bool = false
## 大招分身：plantfood 播到 FOOD_SPAWN_DELAY 才放行，避免刚吃叶就冒出地雷。
var _food_ready: bool = false
var _food_delay_left: float = -1.0


func _on_character_spawn() -> void:
	super()
	var pd: PlantDefinition = plant_data
	_arm_left = pd.arm_time if pd != null else 0.0
	# 注意：这里 chart.start() 还没跑（见 CharacterBase._on_spawn），
	# 初始状态由 StateChart.initial_state = &"plant" 决定，不在这里 change。


# ------------------------------------------------------------------
# 状态 → 动画（StateChart 把 StateNode.anim 交给这里）
# ------------------------------------------------------------------

func on_state_anim(anim: StringName) -> void:
	match anim:
		&"plant":
			_play_once(&"plant", _on_plant_finished)
		&"plant_idle":
			if visual != null:
				visual.play_action_loop(&"plant_idle")
		&"recover":
			_play_once(&"recover", _on_recover_finished)
		&"idle":
			_play_idle_clip()
		&"attack":
			_start_explosion()
		&"plantfood3":
			if visual != null:
				visual.play_action_loop(&"plantfood3")
		&"plantfood2":
			_play_once(&"plantfood2", _on_land_finished)
		_:
			super(anim)


func state_update(state: StringName, delta: float) -> void:
	# 基类在 _pf_active 时会自己 return，所以延迟计时必须放在 super 之前。
	if _pf_active:
		_tick_food_delay(delta)
	super(state, delta)
	if _pf_active or _exploded:
		return
	match state:
		&"plant_idle":
			_arm_left -= delta
			if _arm_left <= 0.0 and chart != null:
				chart.change(&"recover")
		&"idle":
			_idle_left -= delta
			if _idle_left <= 0.0:
				_play_idle_clip()
			_scan_and_trigger()
		&"ball":
			_update_ball(delta)


# ------------------------------------------------------------------
# 种植 → 出土 → 待机
# ------------------------------------------------------------------

func _on_plant_finished() -> void:
	if chart != null and chart.is_in(&"plant"):
		chart.change(&"plant_idle")


func _on_recover_finished() -> void:
	armed = true
	melee_selectable = false
	if chart != null and chart.is_in(&"recover"):
		chart.change(&"idle")


## 待机轮播：和坚果 / 菜问同一套规则（数据表 idle_anims，随机且不连着同一个）。
## 用逻辑计时器而不是动画结束回调 —— 回调在片段缺失时会递归，计时器不会。
func _play_idle_clip() -> void:
	if visual == null:
		return
	var clip: StringName = _pick_idle_clip()
	visual.play_action_loop(clip)
	_idle_left = maxf(0.1, visual.action_length(clip) / maxf(0.01, visual.motion_scale()))


func _pick_idle_clip() -> StringName:
	var pd: PlantDefinition = plant_data
	if pd == null:
		return &"idle"
	var pool: Array[StringName] = pd.idle_anims
	if pool.is_empty():
		return &"idle"
	if pool.size() == 1:
		_last_idle = pool[0]
		return _last_idle
	var pick: StringName = pool[randi() % pool.size()]
	if pick == _last_idle:
		pick = pool[(pool.find(pick) + 1) % pool.size()]
	_last_idle = pick
	return pick


# ------------------------------------------------------------------
# 触发与爆炸
# ------------------------------------------------------------------

## 武装后不吃伤害（对应 Gardendless `grow()` 里 eatDamagable = false）。
## 不用 `is_targetable()` 来挡：`BattleContext.shovel_plant` 也拿它当"能不能铲"的判据，
## 覆写会让武装后的雷铲不掉。僵尸接触的同一帧就会触发爆炸，本来也来不及啃。
func check_hit(hit: HitInfo) -> bool:
	if armed or _exploded or _exploding:
		return false
	return super.check_hit(hit)


## 只在 attack 演出期间退出索敌（顺带挡住铲除），武装待机时仍然可以铲。
func is_targetable() -> bool:
	if _exploding:
		return false
	return super.is_targetable()


func _scan_and_trigger() -> void:
	if not armed or ctx == null or ctx.registry == null:
		return
	var rect: Rect2 = blast_rect()
	if rect.size.x <= 0.0:
		return
	for e in ctx.registry.of_kind(GameEnums.KIND_ZOMBIE):
		var z := e as ZombieBase
		if z == null or not is_instance_valid(z) or not z.is_targetable():
			continue
		if z.line != line:
			continue
		if not _zombie_in_blast(z, rect):
			continue
		if chart != null:
			chart.change(&"attack")
		return


## 僵尸是否压在本格爆炸范围上。
##
## 用僵尸 **HurtBox 矩形（身体）** 与雷格矩形相交，而不是"锚点 x 落在格内"：
## 巨人这种大体型，锚点还在格边时身体已经压进雷格了，只比锚点会漏判
## （原版 `detectEnemy()` 用的也是 `detector` 与僵尸 `bodyRec` 相交）。
func _zombie_in_blast(z: ZombieBase, rect: Rect2) -> bool:
	var hb := z.get_node_or_null("HurtBox") as Area2D
	if hb != null:
		var cs := hb.get_node_or_null("CollisionShape2D") as CollisionShape2D
		if cs != null and cs.shape is RectangleShape2D:
			var sz: Vector2 = (cs.shape as RectangleShape2D).size * cs.get_global_transform().get_scale().abs()
			if Rect2(cs.global_position - sz * 0.5, sz).intersects(rect):
				return true
	# 兜底：物理盒还没建立（出生第一帧）就按锚点 x 判。
	var x: float = z.global_position.x
	return x >= rect.position.x and x <= rect.end.x


## 爆炸范围 = 预制体 `HitBox/CollisionShape2D` 的矩形（世界坐标）。
## 形状是唯一权威，脚本里不存第二份「格」数值。
func blast_rect() -> Rect2:
	var cs := get_node_or_null("HitBox/CollisionShape2D") as CollisionShape2D
	if cs == null:
		return Rect2()
	var shape := cs.shape as RectangleShape2D
	if shape == null:
		return Rect2()
	var size: Vector2 = shape.size * cs.get_global_transform().get_scale().abs()
	return Rect2(cs.global_position - size * 0.5, size)


func _start_explosion() -> void:
	if _exploded:
		return
	_exploded = true
	_exploding = true
	# 爆炸演出期间不可被打断：挡伤害、挡铲、挡叶绿素。
	foodable = false
	# **伤害不在这里结算**：等 attack 播完，和爆炸特效同帧生效。
	# 对齐 Gardendless：die() → 死亡动画的帧事件 explode → LnC.explodeSqudow1x1(dmg)。
	_play_once(&"attack", _on_explosion_finished)


func _on_explosion_finished() -> void:
	# attack 播完这一刻：范围伤害 + 原地爆炸特效**同时**生效，再走统一死亡管线。
	_resolve_blast()
	_spawn_explosion_fx()
	begin_death()


## 爆炸帧判定：扫当前矩形内的同行僵尸，每个吃 blast_damage。
## 范围仍读预制体 HitBox 的形状（唯一权威），不在这里存第二份。
func _resolve_blast() -> void:
	var pd: PlantDefinition = plant_data
	var dmg: float = 0.0
	if pd != null:
		dmg = pd.blast_damage
	var rect: Rect2 = blast_rect()
	if dmg <= 0.0 or rect.size.x <= 0.0 or ctx == null or ctx.registry == null:
		return
	for e in ctx.registry.of_kind(GameEnums.KIND_ZOMBIE):
		var z := e as ZombieBase
		if z == null or not is_instance_valid(z) or not z.is_targetable():
			continue
		if z.line != line:
			continue
		if not _zombie_in_blast(z, rect):
			continue
		# 灰烬伤害：Gardendless `explodeSqudow1x1` 构造
		# `new S(dmg, !1 /* armorProtection=false */, ..., C.potatoMine, !0, !0)`，
		# `Zombie.defaultDealDamage` 里 armorProtection=false 就跳过护甲直接扣本体血。
		# 本项目对应 DamageKind.EXPLOSIVE + HitInfo.pierce（文档：小推车/灰烬用 pierce）。
		var hit := HitInfo.make(dmg, GameEnums.DamageKind.EXPLOSIVE, self)
		hit.pierce = true
		hit.tag = &"ash"
		ctx.deal_damage(z, hit)


## 特效挂在 entity_root（自己马上要被回收）；实例由 PotatomineExplosionFx 池化复用。
func _spawn_explosion_fx() -> void:
	var parent: Node = get_parent()
	if parent == null:
		return
	PotatomineExplosionFx.play_at(parent, global_position, EXPLOSION_FX_PACKED)


# ------------------------------------------------------------------
# 大招：立即武装 + 丢出 plantfood_count 个分身球
# ------------------------------------------------------------------

func _on_plantfood_started() -> void:
	# Gardendless `specialPlantFood()`：未 grown 先 grow()，activated = true。
	armed = true
	melee_selectable = false
	_arm_left = 0.0
	_food_ready = false
	_food_delay_left = -1.0
	# 没有 plantfood_on 的素材不会走 _on_pf_on_finished，这里兜底起算延迟。
	if visual == null or not visual.has_action(&"plantfood_on"):
		_food_delay_left = FOOD_SPAWN_DELAY


## plantfood **只播一遍**（基类默认 play_action_loop 会一直循环），
## 并从这一段开始计时 FOOD_SPAWN_DELAY 秒后再抛分身。
func _on_pf_on_finished() -> void:
	if not _pf_active or _pf_phase != PfPhase.ON:
		return
	_pf_phase = PfPhase.FOOD
	if visual != null:
		visual.play_action_once(&"plantfood", Callable())
	if _pf_fx != null:
		_pf_fx.play_food()
	_food_delay_left = FOOD_SPAWN_DELAY


func _tick_food_delay(delta: float) -> void:
	if _food_ready or _food_delay_left <= 0.0:
		return
	_food_delay_left -= delta
	if _food_delay_left <= 0.0:
		_food_ready = true
		_fire_plantfood_shot()


## 覆写内联输出：**一次性**把 plantfood_count 颗球全丢出去（不按 plantfood_time 分批）。
## 每颗落到一个不同的空格，落地后是已武装的土豆雷。
func _fire_plantfood_shot() -> void:
	# 刚 activate 时基类会立刻调一次；等 plantfood 播到 0.1s 才放行。
	if not _food_ready:
		return
	var volley: int = _pf_shots_left
	if volley <= 0:
		return
	for i in volley:
		var cell: Vector2i = _pick_free_cell()
		if cell.x >= 0 and ctx != null:
			var child := ctx.spawn_plant(&"potatomine", cell, false) as Potatomine
			if child != null and is_instance_valid(child):
				child.start_ball_launch(global_position)
		_pf_shots_left -= 1
		_pf_shots_fired += 1


func _pick_free_cell() -> Vector2i:
	if ctx == null or ctx.grid == null or ctx.board == null:
		return Vector2i(-1, -1)
	var free: Array[Vector2i] = []
	# **格位是 1-based**：BattleGrid.cell_plant_point() 用 (cell.x-1, cell.y-1)。
	# 用 0..rows-1 会把 (0,*) / (*,0) 算到草坪外的石板路上。
	for y in range(1, ctx.grid.rows + 1):
		for x in range(1, ctx.grid.columns + 1):
			var c := Vector2i(x, y)
			if not ctx.grid.is_inside(c):
				continue
			if not ctx.board.has_plant(c):
				free.append(c)
	if free.is_empty():
		return Vector2i(-1, -1)
	return free[randi() % free.size()]


## 由本体在大招生出分身之后调用：把落点格的位置记下来，先回到本体位置飞过去。
func start_ball_launch(from: Vector2) -> void:
	_ball_from = from
	_ball_to = global_position
	_ball_t = 0.0
	global_position = from
	armed = false
	melee_selectable = true
	_arm_left = 0.0
	if chart != null:
		chart.change(&"ball", true)


func _update_ball(delta: float) -> void:
	_ball_t += delta / BALL_FLIGHT_TIME
	var t: float = clampf(_ball_t, 0.0, 1.0)
	var pos: Vector2 = _ball_from.lerp(_ball_to, t)
	pos.y -= sin(t * PI) * BALL_ARC_HEIGHT
	# 别飞出草坪上边界：石板路不是可落子区域，也不该出现地雷。
	if ctx != null and ctx.grid != null:
		pos.y = maxf(pos.y, ctx.grid.origin.y - 40.0)
	global_position = pos
	if _ball_t >= 1.0:
		global_position = _ball_to
		if chart != null:
			chart.change(&"land")


func _on_land_finished() -> void:
	# Gardendless `onLeapEnd()`：落地立刻 grow()，跳过 14 秒倒计时。
	armed = true
	melee_selectable = false
	if chart != null and chart.is_in(&"land"):
		chart.change(&"idle")


func _finish_plantfood(force: bool = false) -> void:
	super(force)
	# PlantBase 收尾会 play_action("idle") 停在一段上，这里接回轮播。
	if chart != null and chart.is_in(&"idle"):
		_play_idle_clip()


# ------------------------------------------------------------------
# 内部
# ------------------------------------------------------------------

## 播一次片段（片段缺失时 VisualComponent 自己会回调，不再重复调用）。
func _play_once(action: StringName, cb: Callable) -> void:
	if visual == null:
		cb.call()
		return
	visual.play_action_once(action, cb)
