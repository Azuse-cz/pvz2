extends Node

## 关卡事件系统回归（headless，场景模式）：
##   godot --headless --path <项目> res://tests/level_event_test.tscn
##
## 覆盖：事件数据可加载 / 场景根节点契约 / 关卡按 id 调用与参数覆盖 /
##       Runner 到点实例化 / 沙尘暴淡入与吹入僵尸 / 到期回收 / 重开重置。

var _pass: Array[String] = []
var _fail: Array[String] = []


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass.append(label)
	else:
		_fail.append(label)


func _ready() -> void:
	var gd: Node = get_node_or_null("/root/GameData")
	_check(gd != null, "GameData Autoload 存在")
	if gd == null:
		_finish()
		return
	if not gd.is_loaded():
		gd.reload()

	# —— 1. 事件数据（独立于世界）——
	var definition: LevelEventDefinition = gd.get_event(&"sandstorm")
	_check(definition != null, "事件 sandstorm 已登记")
	_check(definition != null and definition.scene != null, "沙尘暴事件有独立场景")
	var probe: Node = null
	if definition != null and definition.scene != null:
		probe = definition.scene.instantiate()
	_check(probe is LevelEvent, "沙尘暴场景根节点继承 LevelEvent")
	if probe != null:
		probe.free()
	_check(definition != null and definition.params.has("duration")
		and definition.params.has("zombie_count"), "沙尘暴默认参数在数据表里")

	# —— 2. 关卡调用 + 参数覆盖 ——
	var level: LevelDefinition = gd.get_level(&"level_egypt_1")
	var entry: LevelEventEntry = null
	if level != null:
		for e in level.events:
			if e != null and e.event_id == &"sandstorm":
				entry = e
				break
	_check(entry != null, "level_egypt_1 调用了沙尘暴事件")
	_check(entry != null and is_equal_approx(entry.at, 36.0)
		and is_equal_approx(float(entry.params.get("duration")), 10.0),
		"关卡条目带触发时间与参数覆盖")

	# —— 3. 运行时：Runner 到点实例化 ——
	var battle: Node = load("res://scenes/battle.tscn").instantiate()
	battle.level_id = &"level_egypt_1"
	add_child(battle)
	battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	var ctx: BattleContext = battle.ctx
	var runner: LevelEventRunner = battle.level_events
	var expected: int = level.events.size() if level != null else -1
	_check(runner != null and ctx != null, "战斗场景挂上事件 Runner")
	_check(runner != null and runner.total_count() == expected,
		"Runner 收到关卡事件表（%d 条）" % (runner.total_count() if runner != null else -1))
	_check(runner != null and ctx != null and ctx.level_events == runner,
		"ctx 持有 Runner（tick / reset 统一驱动）")

	var picks: Array[StringName] = [&"sunflower"]
	battle.start_battle(picks)
	await get_tree().process_frame

	# —— 2.5 强制喂食事件：指定格子直接开大，不消耗库存 ——
	var feed_def: LevelEventDefinition = gd.get_event(&"feed_plantfood")
	_check(feed_def != null and feed_def.scene != null, "强制喂食事件已登记")
	var target: PlantBase = ctx.board.plant_at(Vector2i(2, 3))
	var food_before: int = ctx.wallet.plantfood
	if feed_def != null and feed_def.scene != null and target != null:
		var feed := feed_def.scene.instantiate() as LevelEvent
		var feed_entry := LevelEventEntry.new()
		feed_entry.params = {"column": 2, "row": 3}
		add_child(feed)
		feed.setup(ctx, feed_def, feed_entry)
		feed.start()
		_check(target.plantfood_active, "指定格子的植物被强制喂食")
		_check(ctx.wallet.plantfood == food_before, "强制喂食不消耗库存")
		_check(feed.finished, "一次性事件喂完即结束")
		feed.queue_free()

	var at: float = entry.at if entry != null else 0.0
	ctx.clock.time = at + 0.01
	runner.tick(0.05)
	_check(runner.active_count() == 1, "到点实例化事件（active=%d）" % runner.active_count())

	var storm: SandstormEvent = null
	for c in runner.get_children():
		if c is SandstormEvent:
			storm = c as SandstormEvent
	_check(storm != null, "实例化的是沙尘暴事件")
	_check(storm != null and is_equal_approx(storm.duration, 10.0),
		"关卡覆盖参数已合并（duration=%.1f）" % (storm.duration if storm != null else -1.0))
	_check(runner.blocks_victory(), "进行中的事件阻塞胜利判定")

	var before: int = ctx.registry.count_kind(GameEnums.KIND_ZOMBIE)
	if storm != null:
		runner.tick(2.0)
	var after: int = ctx.registry.count_kind(GameEnums.KIND_ZOMBIE)
	_check(storm != null and storm.tint.color.a > 0.0,
		"沙尘暴遮罩已淡入（a=%.2f）" % (storm.tint.color.a if storm != null else -1.0))
	_check(after > before, "沙尘暴把僵尸吹进草坪（%d → %d）" % [before, after])

	if storm != null:
		runner.tick(storm.duration)
	_check(runner.active_count() == 0, "事件到期后回收")
	_check(not runner.blocks_victory(), "事件结束后解除胜利阻塞")

	# —— 4. 重开：ctx.reset() 走 Runner.reset() ——
	ctx.reset()
	_check(runner.active_count() == 0, "重开后活动事件清空")
	ctx.clock.time = at + 0.01
	runner.tick(0.05)
	_check(runner.active_count() == 1, "重开后事件可再次触发")

	battle.queue_free()
	await get_tree().process_frame
	_finish()


func _finish() -> void:
	print("=== 关卡事件测试 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	get_tree().quit(0 if _fail.is_empty() else 1)
