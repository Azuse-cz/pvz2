extends Node

## 阳光流程测试（headless，场景模式）：
##   godot --headless --path <项目> res://tests/sun_flow_test.tscn
##
## 覆盖：下落 → 待收集 → 收集加值 / 过期回收 / 向日葵产出 / 双子产出 /
##       F4 调试五档（格子 / 碰撞盒 / 阳光区域 / 全部）。
## 通过标准：全部 OK，退出码 0。
##
## 注意：等待条件写成"按节点 + 目标阶段"的辅助函数，而不是捕获节点的 lambda ——
## 阳光被回收后 lambda 捕获已释放对象会刷 "capture was freed" 错误。

var _battle: Node = null
var _ctx: BattleContext = null
var _field: SunField = null
var _fail: Array[String] = []
var _pass: Array[String] = []


func _ready() -> void:
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_field = _ctx.sun_field
	_check(_field != null, "BattleContext 下挂有 SunField")
	if _field == null:
		_finish()
		return
	var picks: Array[StringName] = [&"peashooter", &"sunflower", &"sunflower_twin"]
	_battle.start_battle(picks)
	_ctx.set_speed(3.0)
	_quiet_other_producers()
	await _run()


## 测试只关心自己造出来的阳光，先让关卡自带的天降 / 向日葵安静下来。
## 注意：改 `interval` **不会**动已经开始的那一轮冷却，必须再调 begin_cycle()
## 把冷却推满；否则预置向日葵会按旧冷却照常产一颗，污染计数。
func _quiet_other_producers() -> void:
	if _ctx.sun_rain != null:
		_ctx.sun_rain.interval = 99999.0
	for e in _ctx.registry.of_kind(GameEnums.KIND_PLANT):
		var p := e.get_component(&"produce") as ProduceComponent
		if p != null:
			p.interval = 99999.0
			p.begin_cycle()


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass.append(label)
	else:
		_fail.append(label)


# ------------------------------------------------------------------
# 等待辅助（不捕获节点）
# ------------------------------------------------------------------

func _wait_phase(sun: SunDrop, phase: StringName, max_frames: int, label: String) -> bool:
	for i in max_frames:
		await get_tree().process_frame
		if not is_instance_valid(sun):
			return false
		if _field.phase_of(sun) == phase:
			return true
	print("  TIMEOUT ", label)
	return false


func _wait_gone(sun: SunDrop, max_frames: int, label: String) -> bool:
	for i in max_frames:
		await get_tree().process_frame
		if not is_instance_valid(sun) or not _field.suns().has(sun):
			return true
	print("  TIMEOUT ", label)
	return false


func _wait_sun_count_above(count: int, max_frames: int, label: String) -> bool:
	for i in max_frames:
		await get_tree().process_frame
		if _field.count() > count:
			return true
	print("  TIMEOUT ", label)
	return false


func _wait_chart_state(plant: PlantBase, state: StringName, max_frames: int, label: String) -> bool:
	for i in max_frames:
		await get_tree().process_frame
		if not is_instance_valid(plant):
			return false
		if plant.chart.current == state:
			return true
	print("  TIMEOUT ", label)
	return false


# ------------------------------------------------------------------

func _run() -> void:
	_field.clear()
	await get_tree().process_frame

	await _test_falling()
	await _test_pop_and_collect()
	await _test_expire()
	await _test_sunflower()
	await _test_twin()
	await _test_debug_modes()

	_finish()


# 1. 天降：系统负责下落，阳光只是被摆到算好的位置
#    **天降不传价值**（第 3 个参数 0）= 阳光自己取默认值 tuning.sun_value
func _test_falling() -> void:
	var sun: SunDrop = _ctx.spawn_sun(
		SunSpawn.falling(Vector2(0.0, -600.0), Vector2(0.0, 120.0), 0, 600.0))
	_check(sun != null, "天降阳光已生成")
	if sun == null:
		return
	_check(_field.phase_of(sun) == &"falling", "初始阶段 = falling（实际 %s）" % _field.phase_of(sun))
	_check(sun.sun_value == 50, "天降不传值 → 阳光取默认价值 50（实际 %d）" % sun.sun_value)
	_check(sun.visual.scale.x > 0.5, "阳光视觉按价值缩放（实际 %.2f）" % sun.visual.scale.x)
	_check(is_equal_approx(sun.collect_radius(), 70.0),
		"收集半径 = 热区半径 70（实际 %.1f）" % sun.collect_radius())

	var ok := await _wait_phase(sun, &"landed", 600, "fall_to_landed")
	_check(ok, "落地后进入 landed")
	if ok:
		_check(absf(sun.global_position.y - 120.0) < 1.0,
			"落点 y 对齐（实际 %.1f）" % sun.global_position.y)


# 2. 弹出 → 待收集；收集 → 系统负责飞行与加值
func _test_pop_and_collect() -> void:
	var sun: SunDrop = _ctx.spawn_sun(
		SunSpawn.popping(Vector2(0.0, -200.0), Vector2(80.0, 60.0), 50))
	_check(sun != null, "弹出阳光已生成")
	if sun == null:
		return
	_check(_field.phase_of(sun) == &"popping", "初始阶段 = popping（实际 %s）" % _field.phase_of(sun))
	_check(sun.visual.scale.x > 0.99, "大阳光视觉缩放 = 1（实际 %.2f）" % sun.visual.scale.x)
	var ok := await _wait_phase(sun, &"landed", 600, "pop_to_landed")
	_check(ok, "弧线结束进入 landed")

	var before: int = _ctx.wallet.sun
	_field.collect(sun)
	_check(_field.phase_of(sun) == &"flying", "点击后阶段 = flying（实际 %s）" % _field.phase_of(sun))
	var gone := await _wait_gone(sun, 600, "collect_done")
	_check(gone, "收集完成后从场上移除")
	_check(_ctx.wallet.sun == before + 50,
		"加值 50（实际 %d，之前 %d）" % [_ctx.wallet.sun, before])


# 3. 过期：规则在 SunField（expire_time），阳光自己不知道有这回事
func _test_expire() -> void:
	var before: int = _ctx.wallet.sun
	var old_expire: float = _field.expire_time
	var old_fade: float = _field.fade_time
	_field.expire_time = 0.3
	_field.fade_time = 0.2

	var sun: SunDrop = _ctx.spawn_sun(
		SunSpawn.falling(Vector2(200.0, -300.0), Vector2(200.0, 100.0), 25, 900.0))
	if sun == null:
		_check(false, "过期样本已生成")
	else:
		var ok := await _wait_gone(sun, 900, "expire_done")
		_check(ok, "超时后回收")
		_check(_ctx.wallet.sun == before, "过期不加值（实际 %d，之前 %d）" % [_ctx.wallet.sun, before])

	_field.expire_time = old_expire
	_field.fade_time = old_fade


# 4. 向日葵：produce 状态 + 产出一颗大阳光
func _test_sunflower() -> void:
	var plant: PlantBase = _ctx.spawn_plant(&"sunflower", Vector2i(0, 0), false)
	_check(plant != null, "向日葵已种植")
	if plant == null:
		return
	_check(plant.chart.has_state(&"produce"), "向日葵 StateChart 有 produce 状态")
	var produce := plant.get_component(&"produce") as ProduceComponent
	_check(produce != null, "向日葵有 Produce 组件")
	if produce == null:
		return
	# 运行期改 interval 不会影响已经开始的那一轮冷却（见 EmitComponent 的契约），
	# 必须再 begin_cycle() 才立刻按新值生效 —— 否则要等原来的 8 秒，测试就会偶发超时。
	produce.interval = 0.05
	produce.begin_cycle()

	# 用状态机的进入计数判断"产出确实由 produce 状态驱动"，
	# 不要用 current/previous 这种瞬时快照 —— 轮询时机稍有偏差就会偶发失败。
	var enters_before: int = plant.chart.enter_count
	var n0: int = _field.count()
	var got := await _wait_sun_count_above(n0, 600, "sunflower_spawn")
	_check(got, "向日葵产出阳光")
	if not got:
		return

	var suns := _field.suns()
	var sun: SunDrop = suns[suns.size() - 1]
	_check(sun.sun_value == 50, "向日葵产大阳光 50（实际 %d）" % sun.sun_value)
	_check(_field.phase_of(sun) == &"popping" or _field.phase_of(sun) == &"landed",
		"产出阳光走 popping/landed（实际 %s）" % _field.phase_of(sun))
	_check(plant.chart.enter_count > enters_before,
		"产出时进入过 produce 状态（进入 %d→%d，current=%s prev=%s，suns=%d）"
		% [enters_before, plant.chart.enter_count, plant.chart.current,
			plant.chart.previous, _field.count()])

	# **先把冷却拉到很长再等回 idle**：interval=0.05 时 produce 状态一结束就立刻被
	# 下一轮抢回去，idle 只存在**一个逻辑 tick**（实测 produce 2.00s → idle 0.02s →
	# produce），按渲染帧轮询几乎必然采不到 —— 那是采样问题，不是"没回 idle"。
	# 冷却现在改完不影响已经开始的这一轮（见 EmitComponent 契约），本轮仍会正常结束。
	produce.interval = 99999.0
	var back := await _wait_chart_state(plant, &"idle", 900, "produce_back_to_idle")
	_check(back, "produce 播完自动回 idle")


# 5. 双子向日葵：同一套组件 / 状态，**口是数组** —— 两个头两个口，各出一颗
func _test_twin() -> void:
	var plant: PlantBase = _ctx.spawn_plant(&"sunflower_twin", Vector2i(0, 1), false)
	_check(plant != null, "双子向日葵已种植")
	if plant == null:
		return
	_check(plant.chart.has_state(&"produce"), "双子 StateChart 有 produce 状态")
	var produce := plant.get_component(&"produce") as ProduceComponent
	if produce == null:
		_check(false, "双子有 Produce 组件")
		return
	var head_gap: float = produce.point_position(0).distance_to(produce.point_position(1))
	_check(produce.point_count() == 2, "双子有 2 个产出口（实际 %d）" % produce.point_count())
	_check(head_gap > 40.0, "两个口相隔 > 40px，是两个地方（实际 %.1fpx）" % head_gap)

	# **单轮**验证：间隔拉到极大，只强制跑一轮 produce，
	# 这一轮内必须出 2 颗（两帧各触发一个口）。多轮累加凑数不算通过。
	produce.interval = 999999.0
	_field.clear()
	await get_tree().process_frame
	plant.chart.change(&"produce", true)

	var got := await _wait_sun_count_above(1, 300, "twin_one_cycle")
	_check(got, "单轮 produce 内出 2 颗（两个口各触发一次）")
	if got:
		var suns := _field.suns()
		_check(suns[0].sun_value == 50 and suns[1].sun_value == 50,
			"双子每颗 50（实际 %d / %d）" % [suns[0].sun_value, suns[1].sun_value])


# 6. 调试层：F4 五档循环（格子/地面/失败区 → 碰撞盒 → 阳光 → 全部 → 关闭）
func _test_debug_modes() -> void:
	var overlay := _battle.debug_overlay as DebugOverlay
	var lawn := _battle.lawn as BattleLawn
	_check(overlay != null, "战斗场景有 DebugOverlay")
	if overlay == null:
		return
	_check(not overlay.visible, "调试层默认关闭")
	_check(lawn != null and not lawn.show_debug, "草坪默认不画格线/地面线/失败区")

	var names: Array[String] = []
	for i in 5:
		names.append(overlay.cycle())
	_check(names == ["格子/地面/失败区", "碰撞盒", "阳光区域", "全部", "关闭"],
		"F4 循环顺序正确（实际 %s）" % str(names))
	_check(not overlay.visible and not lawn.show_debug, "循环一圈后回到关闭")

	overlay.cycle()
	_check(overlay.shows_grid() and lawn.show_debug, "格子档打开 Lawn 的坐标参考线")
	overlay.cycle()
	_check(overlay.shows_boxes() and not lawn.show_debug, "碰撞盒档关掉格线、只画盒子")
	overlay.cycle()
	_check(overlay.shows_sun() and not overlay.shows_boxes(), "阳光档只画阳光区域")
	# 让 _draw 真正跑几帧：场上还有阳光/植物，绘制路径出错会在这里暴露
	await get_tree().process_frame
	await get_tree().process_frame
	overlay.cycle()
	_check(overlay.shows_grid() and overlay.shows_boxes() and overlay.shows_sun(), "全部档三组同时开")
	overlay.cycle()


func _finish() -> void:
	print("=== 阳光流程测试 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	get_tree().quit(0 if _fail.is_empty() else 1)
