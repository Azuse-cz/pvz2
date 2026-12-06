extends Node

## R4 · T28 VisualBatch 资格 / 回退 / 生命周期自动化测试（开发期，不进游戏）。
##
## 每条断言都是程序化的；不靠肉眼，也不靠"跨运行指纹"（R3 已验证那不可靠）。
##
## 核心方法：**同状态配对**。对同一单位、同一 tick：
##   存状态 → 走原路径 `tick()` → 记录 → 还原 → 走批量 `tick_batched()` → 记录 → 精确比较
## 于是"批量路径 vs 原路径"的差异不会被两次随机搭场景掩盖。
##
## 运行：
##   "D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --headless --path . res://tools/_perf_r4_batch_test.tscn
## 退出码：0 = 全 PASS。

const ZOMBIE_ID := &"zombie_basic"
const NEWSPAPER_ID := &"zombie_modern_newspaper"
const ZOMBIE_SPACING := 44.0

var _battle: Node = null
var _ctx: BattleContext = null
var _checks := 0
var _fails := 0


func _ready() -> void:
	print("== R4 T28 VisualBatch 边界测试 %s ==" % Time.get_datetime_string_from_system())
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_battle.start_battle([&"sunflower"] as Array[StringName])
	await get_tree().process_frame
	_battle.set_process(false)
	_ctx.set_physics_process(false)
	for i in 6:
		await get_tree().process_frame

	await _setup()
	await _case_steady()
	await _case_anim_switch()
	await _case_non_loop()
	await _case_method_events()
	await _case_flash_chill()
	await _case_variant_dirty()
	await _case_attach_detach()
	await _case_lifecycle()
	await _case_special()
	await _case_buff_expiry()
	await _case_knockback()
	await _case_state_cycle()
	await _case_gargantuar_smash()

	print("\n== 结果：checks=%d fails=%d -> %s ==" % [
		_checks, _fails, "PASS" if _fails == 0 else "FAIL"])
	get_tree().quit(0 if _fails == 0 else 1)


# ------------------------------------------------------------------
# 用例 1：稳态循环 walk —— 60 tick 逐 tick 配对比较
# ------------------------------------------------------------------

func _case_steady() -> void:
	print("\n-- [1] 稳态循环 walk：逐 tick 配对比较 --")
	var units := _units()
	var bad_time := 0
	var bad_frame := 0
	var bad_ground := 0
	var bad_tint := 0
	var compared := 0
	var ticks := 60
	for t in ticks:
		for v in units:
			if not v.batch_ready():
				continue
			var r := _pair_tick(v, 1.0 / 60.0)
			compared += 1
			if not bool(r[0]):
				bad_time += 1
			if not bool(r[1]):
				bad_frame += 1
			if not bool(r[2]):
				bad_ground += 1
			if not bool(r[3]):
				bad_tint += 1
		# 用原路径推进本 tick（让状态继续演化）
		for v in units:
			v.batch_driver = null
			v.tick(1.0 / 60.0)
	_ok("[1] 配对样本 %d 个（%d 单位 × %d tick）" % [compared, units.size(), ticks], compared > 0)
	_ok("[1] 动画时间完全一致", bad_time == 0)
	_ok("[1] 帧号完全一致", bad_frame == 0)
	_ok("[1] 根运动位置完全一致", bad_ground == 0)
	_ok("[1] tint 完全一致", bad_tint == 0)


# ------------------------------------------------------------------
# 用例 2：批量期间切换动画 → 当帧必须退出批量，且新动画从 0 开始
# ------------------------------------------------------------------

func _case_anim_switch() -> void:
	print("\n-- [2] 动画切换：当帧退出批量 + 新动画起点正确 --")
	var units := _units()
	var v: VisualComponent = units[0] if not units.is_empty() else null
	if v == null:
		_ok("[2] 有可用单位", false)
		return
	_ok("[2] 切换前可批量", v.batch_ready())
	v._sa_start(&"eat")   # 直接切到 eat（等价于状态机 on_state_anim）
	_ok("[2] 换动画后 `_state_ok` 不再匹配 → 当帧不可批量", not v.batch_ready())
	# 走一次原路径，让 `_tick_gpu` 刷新状态缓存
	v.tick(1.0 / 60.0)
	_ok("[2] 原路径刷新后可重新批量", v.batch_ready())
	_ok("[2] 换动画后动画时间从 0 重新开始（<_sa_len）", v._sa_time < v._sa_len)
	v._sa_start(&"walk")
	v.tick(1.0 / 60.0)


# ------------------------------------------------------------------
# 用例 3：非循环动画（die）→ 不可批量
# ------------------------------------------------------------------

func _case_non_loop() -> void:
	print("\n-- [3] 非循环动画 --")
	var units := _units()
	for u in units:
		u.batch_driver = null
	var v: VisualComponent = units[1] if units.size() > 1 else null
	if v == null:
		_ok("[3] 有可用单位", false)
		return
	# **必须走生产路径**：`begin_death()` 是 `chart.change(&"die")`，不是直接 `_sa_start`。
	# R4 直接 `_sa_start(&"die")` 而 chart 仍停在 walk，于是 die 播完的回调会判定
	# "状态已切走" 并把视觉切回 walk —— 那不是组件缺陷，是测试绕过了状态机。
	var z := v.host as ZombieBase
	if z != null and z.chart != null and z.chart.has_state(&"die"):
		z.chart.change(&"die", true)
	else:
		v._sa_start(&"die")
	_ok("[3] die 非循环 → 不可批量", not v.batch_ready())
	_ok("[3] 当前动画就是 die", v.current_anim_name == &"die")
	# 逐 tick 跑到结束：时间**从不超过** `_sa_len`（不回绕），且结束后停在末帧
	var overshoot := 0.0
	for i in 400:
		v.tick(1.0 / 60.0)
		overshoot = maxf(overshoot, v._sa_time - v._sa_len)
		if v._sa_done:
			break
	_ok("[3] 非循环动画时间从不越过 _sa_len（overshoot=%.9f）" % overshoot, overshoot <= 0.0001)
	_ok("[3] 到结尾后 _sa_done 置位", v._sa_done)
	_ok("[3] 到结尾后停在末帧（time==len）", is_equal_approx(v._sa_time, v._sa_len))
	_ok("[3] 结束后动画仍是 die（不被兜底抢走）", v.current_anim_name == &"die")
	# 复原到可推进状态（后续用例要用）
	if z != null and z.chart != null and z.chart.has_state(&"walk"):
		z.chart.change(&"walk", true)
	v.tick(1.0 / 60.0)


# ------------------------------------------------------------------
# 用例 4：方法轨事件 → 仍可批量（事件由推进循环按帧号触发）
# ------------------------------------------------------------------

func _case_method_events() -> void:
	print("\n-- [4] 方法轨事件 --")
	var units := _units()
	var v: VisualComponent = units[2] if units.size() > 2 else null
	if v == null:
		_ok("[4] 有可用单位", false)
		return
	_ok("[4] walk 无方法轨 → 可批量", v.batch_ready())
	var saved: Array = v._sa_events
	# 2026-12-05 契约变更：巨人的 `smash_cell` / 投掷的 `emit_at` 都靠批量循环按
	# `int(ev[0]) <= 局部帧号` 触发（与 `_sa_tick` 同一判据），事件不再挡批量。
	# 退出批次时 `_drop` 把事件游标（`_sa_event_i`）交还，同一事件不会触发两次。
	v._sa_events = [[0, "Fire", "noop", []]]
	_ok("[4] 注入方法事件后仍可批量（事件由批次触发）", v.batch_ready())
	v._sa_events = saved
	_ok("[4] 移除事件后恢复可批量", v.batch_ready())


# ------------------------------------------------------------------
# 用例 5：闪白 / 冰冻 / 减速
# ------------------------------------------------------------------

func _case_flash_chill() -> void:
	print("\n-- [5] 闪白 / 冰冻 / 减速 --")
	var units := _units()
	var v: VisualComponent = units[3] if units.size() > 3 else null
	if v == null:
		_ok("[5] 有可用单位", false)
		return
	var z := v.host as ZombieBase
	v.flash(0.12)
	_ok("[5] 闪白期间不可批量", not v.batch_ready())
	# 闪白用原路径消耗掉（保证 tint 正确）
	for i in 10:
		v.tick(1.0 / 60.0)
	_ok("[5] 闪白结束后恢复可批量", v.batch_ready())
	# 冰冻：**不能进 SoA 快路径**。`_advance` 只写 `v.tint`、按 `_tsb` 跑满速，
	# 冰蓝染色与减速倍率都会被洗掉；所以 `_batch_check` 主动把活跃 buff 交回原路径
	# （`tick()` 走 `motion_rate()` + CHILL_TINT）。这里验证"交还 / 恢复"这条契约。
	if z != null and z.buffs != null:
		z.apply_chill(1.0, 0.5)
		_ok("[5] 冰冻期间交回原路径（不可批量）", not v.batch_ready())
		z.buffs.remove(&"chill")
		v.tick(1.0 / 60.0)
		_ok("[5] 冰冻结束后恢复可批量", v.batch_ready())
	else:
		_ok("[5] 单位带 BuffComponent", false)


# ------------------------------------------------------------------
# 用例 6：变体脏标记
# ------------------------------------------------------------------

func _case_variant_dirty() -> void:
	print("\n-- [6] 变体脏标记 --")
	var units := _units()
	var v: VisualComponent = units[4] if units.size() > 4 else null
	if v == null:
		_ok("[6] 有可用单位", false)
		return
	_ok("[6] 初始可批量", v.batch_ready())
	v.invalidate_variant()
	_ok("[6] 变体脏 → 不可批量", not v.batch_ready())
	v.tick(1.0 / 60.0)          # push 里消费掉脏标记
	_ok("[6] 一次 push 后恢复可批量", v.batch_ready())


# ------------------------------------------------------------------
# 用例 7：attach / detach（脱槽后不得再由批量推进）
# ------------------------------------------------------------------

func _case_attach_detach() -> void:
	print("\n-- [7] GPU attach / detach --")
	var units := _units()
	var v: VisualComponent = units[5] if units.size() > 5 else null
	if v == null:
		_ok("[7] 有可用单位", false)
		return
	_ok("[7] 已附着", v._gpu_attached and v.batch_ready())
	var layer := v._gpu_layer
	layer.detach(v)
	v._gpu_attached = false
	_ok("[7] detach 后不可批量", not v.batch_ready())
	_ok("[7] detach 后直接引用被清空（不留悬空）", v.gpu_ref == null)
	# batch_driver 必须被允许重新推进（否则 tick 永久早退）
	v.batch_driver = null
	var t_before: float = v._sa_time
	v.tick(1.0 / 60.0)
	_ok("[7] detach 后原路径仍能推进", v._sa_time > t_before)
	_ok("[7] 重新 attach", layer.attach(v, &"walk"))
	v._gpu_attached = true
	v.tick(1.0 / 60.0)
	_ok("[7] 重新 attach 后可批量", v.batch_ready())


# ------------------------------------------------------------------
# 用例 8：死亡 / 移除 / 同 tick 出生
# ------------------------------------------------------------------

func _case_lifecycle() -> void:
	print("\n-- [8] 生命周期 --")
	var units := _units()
	var v: VisualComponent = units[6] if units.size() > 6 else null
	if v == null:
		_ok("[8] 有可用单位", false)
		return
	var z := v.host as ZombieBase
	z.mark_removed()
	_ok("[8] mark_removed 后 alive=false", not z.alive)
	_ok("[8] mark_removed 后组件被禁用", not v.enabled)
	_ok("[8] 禁用后不可批量", not v.batch_ready())
	# 批量驱动跳过死人：跑一 tick，确认没有被推进
	var t_before: float = v._sa_time
	_ctx.visual_batch.set_enabled(true)
	_ctx.visual_batch.tick(1.0 / 60.0)
	_ok("[8] 批量驱动不推进已移除单位", is_equal_approx(v._sa_time, t_before))
	_ctx.visual_batch.set_enabled(false)
	# 同 tick 出生：新僵尸不会进本 tick 的名单遍历（先取 count）
	var before := _ctx.zombie_roster.count
	_ctx.spawn_zombie(ZOMBIE_ID, 1, _ctx.grid.lawn_right() + 80.0)
	_ok("[8] 出生后名单立刻 +1", _ctx.zombie_roster.count == before + 1)


# ------------------------------------------------------------------
# 用例 9：特殊单位走原路径
# ------------------------------------------------------------------

func _case_special() -> void:
	print("\n-- [9] 特殊单位 --")
	var z := _ctx.spawn_zombie(NEWSPAPER_ID, 2, _ctx.grid.lawn_right() + 120.0)
	if z == null:
		_ok("[9] 读报僵尸能生成（缺资源则跳过）", true)
		return
	var v: VisualComponent = z.visual
	_ok("[9] 读报僵尸可生成", v != null)
	if v != null:
		# 读报走 AP+GPU 双跑：`_sa` 为 false（不是 standalone）→ 必须不可批量
		_ok("[9] 读报不是 standalone（_sa=false）→ 不可批量", not v.batch_ready())
		_ok("[9] 读报有 AnimationPlayer（AP 未删）", v._art_ap != null or v.sprite == null)


# ------------------------------------------------------------------
# R6 新增：效果负载（T51 ship gate）
# ------------------------------------------------------------------

## [10] 减速 Buff **到期**：到期前一帧 / 到期帧 / 后一帧逐 tick 配对。
## 这是"批量路径在 Buff 边界上不跳帧、不重复累积时间"的核心证据。
func _case_buff_expiry() -> void:
	print("\n-- [10] 减速 Buff 到期（逐 tick 配对）--")
	var units := _units()
	for u in units:
		u.batch_driver = null
	var v: VisualComponent = units[7] if units.size() > 7 else null
	if v == null:
		_ok("[10] 有可用单位", false)
		return
	var z := v.host as ZombieBase
	if z == null or z.buffs == null:
		_ok("[10] 单位带 BuffComponent", false)
		return
	z.apply_slow(0.5, 0.06, &"slow")
	var bad := 0
	var ticks := 0
	for i in 30:
		var was := not z.buffs.has(&"slow")
		var r := _pair_tick(v, 1.0 / 60.0)
		ticks += 1
		if not (bool(r[0]) and bool(r[1]) and bool(r[2]) and bool(r[3])):
			bad += 1
		v.batch_driver = null
		v.tick(1.0 / 60.0)
		if not was and not z.buffs.has(&"slow"):
			print("     （第 %d tick 观察到期边界，已配对比较）" % i)
	_ok("[10] 到期前后 %d tick 全部一致（bad=%d）" % [ticks, bad], bad == 0)


## [11] 击退期间（Move 独立冲量）：视觉批量资格不受影响，配对仍一致。
func _case_knockback() -> void:
	print("\n-- [11] 击退期间 --")
	var units := _units()
	for u in units:
		u.batch_driver = null
	var v: VisualComponent = units[8] if units.size() > 8 else null
	if v == null:
		_ok("[11] 有可用单位", false)
		return
	var z := v.host as ZombieBase
	_ok("[11] 初始可批量", v.batch_ready())
	if z != null and z.move != null:
		z.move.push(96.0)
	var bad := 0
	for i in 20:
		var r := _pair_tick(v, 1.0 / 60.0)
		if not (bool(r[0]) and bool(r[1]) and bool(r[2]) and bool(r[3])):
			bad += 1
		v.batch_driver = null
		v.tick(1.0 / 60.0)
	_ok("[11] 击退 20 tick 配对一致（bad=%d）" % bad, bad == 0)


## [12] walk → eat → walk：状态切换时当帧退出批量、回来后再进入，且画面状态一致。
func _case_state_cycle() -> void:
	print("\n-- [12] walk → eat → walk --")
	var units := _units()
	for u in units:
		u.batch_driver = null
	var v: VisualComponent = units[9] if units.size() > 9 else null
	if v == null:
		_ok("[12] 有可用单位", false)
		return
	var z := v.host as ZombieBase
	if z == null or z.chart == null:
		_ok("[12] 有状态机", false)
		return
	z.chart.change(&"eat", true)
	_ok("[12] 切到 eat 当帧不可批量", not v.batch_ready())
	v.tick(1.0 / 60.0)
	_ok("[12] eat 刷新后可批量", v.batch_ready())
	var r1 := _pair_tick(v, 1.0 / 60.0)
	_ok("[12] eat 状态下配对一致", bool(r1[0]) and bool(r1[1]) and bool(r1[2]) and bool(r1[3]))
	z.chart.change(&"walk", true)
	v.tick(1.0 / 60.0)
	_ok("[12] 回到 walk 后可批量", v.batch_ready())
	var r2 := _pair_tick(v, 1.0 / 60.0)
	_ok("[12] walk 状态下配对一致", bool(r2[0]) and bool(r2[1]) and bool(r2[2]) and bool(r2[3]))


# ------------------------------------------------------------------
# 用例 13：一次性动作由批次推进 → 方法事件**只触发一次**（巨人砸击）
# ------------------------------------------------------------------
#
# 2026-12-05 起 eat / smash_left 也进批：伤害来自烘焙的 `Attack.smash_cell` 事件，
# 由 `_advance` 按帧号触发。这条守的是"批内触发了、退出批次（播完 / 换动画）时
# 事件游标交还，不会在慢路径上再打一次"——重复触发会静默变成双倍砸击伤害。
func _case_gargantuar_smash() -> void:
	print("\n-- [13] 一次性动作 + 方法事件（巨人砸击）--")
	# 用例 [8] 结束时把批次关掉了（测试"禁用后不可批量"），这里恢复默认开关。
	_ctx.visual_batch.set_enabled(true)
	# 清场后重铺：只留"一株高血量植物 + 一只巨人"，避免其它僵尸啃到同一目标。
	for e in _ctx.registry.all().duplicate():
		if e is PlantBase and is_instance_valid(e):
			_ctx._destroy(e)
	_ctx.board.clear()
	var row: int = _ctx.grid.rows
	var plant: PlantBase = _ctx.spawn_plant(&"peashooter", Vector2i(3, row), false)
	if plant == null or plant.health == null:
		_ok("[13] 生成挡路植物", false)
		return
	plant.health.max_hp = 90000.0
	plant.health.hp = 90000.0
	var g: ZombieBase = _ctx.spawn_zombie(&"zombie_gargantuar", row,
		plant.global_position.x + _ctx.grid.cell_size.x * 0.7)
	if g == null or g.visual == null or g.attack == null:
		_ok("[13] 生成巨人", false)
		return
	var dmg: float = g.attack.smash_damage
	var hp0: float = plant.health.hp
	var dt: float = 1.0 / float(Engine.physics_ticks_per_second)
	var batched_oneshot := false
	var reached_smash := false
	for i in int(14.0 / dt):
		_ctx._physics_process(dt)
		if g.visual.batch_driver != null and g.chart.current != &"walk":
			batched_oneshot = true
		if g.chart.current == &"smash_left":
			reached_smash = true
		if plant.health.hp < hp0:
			break
	_ok("[13] 一次性动作（eat / smash_left）在僵尸批内推进", batched_oneshot)
	_ok("[13] 走到砸击第二段（smash_left）", reached_smash)
	var lost: float = hp0 - plant.health.hp
	_ok("[13] 一次砸击只结算一次（掉血 %.0f，单次 %.0f）" % [lost, dmg],
		lost > 0.0 and absf(lost - dmg) < dmg * 0.02)


# ------------------------------------------------------------------
# 同状态配对（核心工具）
# ------------------------------------------------------------------

## 返回 [时间一致, 帧号一致, 根运动一致, tint 一致]。
## 走完两条路径后**保留批量路径的结果**（由调用方决定是否回滚）。
func _pair_tick(v: VisualComponent, dt: float) -> Array:
	var base: float = maxf(0.1, _ctx.clock.speed)
	var gnode: Node2D = v._ground_motion
	var t0: float = v._sa_time
	var f0: int = v._sa_frame
	var ev: int = v._sa_event_i
	var lt: Color = v._last_tint
	var gt: float = v._gpu_time
	var dirty: bool = v._gpu_variant_dirty
	var g0: Vector2 = gnode.position if gnode != null else Vector2.ZERO
	var mod0: Color = v.sprite.modulate if v.sprite != null else Color.WHITE

	v.batch_driver = null
	v.tick(dt)
	var ta: float = v._sa_time
	var fa: int = v._sa_frame
	var ga: Vector2 = gnode.position if gnode != null else Vector2.ZERO
	var la: Color = v._last_tint

	v._sa_time = t0
	v._sa_frame = f0
	v._sa_event_i = ev
	v._last_tint = lt
	v._gpu_time = gt
	v._gpu_variant_dirty = dirty
	if gnode != null:
		gnode.position = g0
	if v.sprite != null:
		v.sprite.modulate = mod0

	v.batch_driver = self
	v.tick_batched(dt, base)
	var tb: float = v._sa_time
	var fb: int = v._sa_frame
	var gb: Vector2 = gnode.position if gnode != null else Vector2.ZERO
	var lb: Color = v._last_tint

	# "只走一条路径"证明：驱动标记还在时再调 tick() 必须早退（不能重复推进）。
	var t_after: float = v._sa_time
	v.tick(dt)
	if not is_equal_approx(v._sa_time, t_after):
		_ok("!! 批量与本 tick 的 tick() 同时推进了动画时间", false)
	v.batch_driver = null

	return [ta == tb, fa == fb, ga == gb, la == lb]


# ------------------------------------------------------------------

func _setup() -> void:
	var right: float = _ctx.grid.lawn_right()
	var lines: int = _ctx.grid.rows
	for i in 200:
		_ctx.spawn_zombie(ZOMBIE_ID, (i % lines) + 1, right + 60.0 + float(i / lines) * ZOMBIE_SPACING)
	for i in 4:
		await get_tree().process_frame
	_ctx.visual_batch.set_enabled(true)


func _units() -> Array:
	var out: Array = []
	for e in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE):
		var z := e as ZombieBase
		if z == null or not is_instance_valid(z) or not z.alive:
			continue
		var v: VisualComponent = z.visual
		if v != null and v._gpu_attached:
			out.append(v)
	return out


func _ok(label: String, cond: bool) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		print("   FAIL  %s" % label)
	else:
		print("   ok    %s" % label)
