extends Node

## 掉落物基类 / 收集链回归（headless，场景模式）：
##   "D:\godot\本体\Godot_v4.7-stable_win64_console.exe" --headless \
##     --path "D:\godot\工程\pvz2同人" res://tests/drop_collect_test.tscn
##
## 覆盖：两类 Field 共用 DropFieldBase、两类节点共用 DropNodeBase、
## 阳光收集链未破坏、叶绿素也有「点 → 飞行 → 到达加值 → 回收」、
## 库存满不收、手持工具层高于所有行（4 路遮挡回归）。

var _battle: Node = null
var _ctx: BattleContext = null
var _fail: Array[String] = []
var _pass: Array[String] = []


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass.append(label)
	else:
		_fail.append(label)


func _ready() -> void:
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	var picks: Array[StringName] = [&"peashooter", &"sunflower"]
	_battle.start_battle(picks)
	await get_tree().process_frame
	_ctx = _battle.ctx

	# 1. 共用基类
	_check(_ctx.sun_field is DropFieldBase, "SunField 继承 DropFieldBase")
	_check(_ctx.plant_food_field is DropFieldBase, "PlantFoodField 继承 DropFieldBase")

	# 2. 手持工具层高于所有行（4 路遮挡铲子的根因回归）
	var top: int = _ctx.grid.z_row_top(5)
	_check(BattleGrid.Z_CURSOR_FIXED > top and BattleGrid.Z_CURSOR_FIXED > BattleGrid.Z_SUN_FIXED,
		"手持铲子层 %d > 第 5 行顶层 %d" % [BattleGrid.Z_CURSOR_FIXED, top])

	# 3. 阳光：收集链未破坏（点后飞行，到达才加值）
	var sun0: int = _ctx.wallet.sun
	var s: SunDrop = _ctx.spawn_sun(SunSpawn.falling(Vector2(0, -200), Vector2(0, 0), 25))
	_check(s != null and s is DropNodeBase, "阳光节点继承 DropNodeBase")
	if s != null:
		_ctx.sun_field.collect(s)
		_check(_ctx.sun_field.phase_of(s) == &"flying", "点阳光进入收集飞行")
		await get_tree().create_timer(0.1).timeout
		_check(_ctx.wallet.sun == sun0, "阳光飞行途中不加值")
		await get_tree().create_timer(0.55).timeout
		_check(_ctx.wallet.sun == sun0 + 25, "到达 HUD 后阳光 +25")

	# 4. 叶绿素：同一条收集链（新补的飞行动画）
	var food0: int = _ctx.wallet.plantfood
	var d: PlantFoodWander = _ctx.spawn_plant_food_drop(Vector2(100, 0))
	_check(d != null and d is DropNodeBase, "叶绿素节点继承 DropNodeBase")
	_check(d != null and d.z_index == BattleGrid.Z_SUN_FIXED,
		"叶绿素与阳光同层（z=%d）" % (d.z_index if d else -999999))
	if d != null:
		await get_tree().process_frame
		var p0: Vector2 = d.global_position
		var got: bool = _ctx.collect_plant_food_at(p0)
		_check(got, "点叶绿素发起收集")
		_check(is_instance_valid(d), "收集瞬间节点还在（不是凭空消失）")
		await get_tree().create_timer(0.15).timeout
		var p1: Vector2 = d.global_position
		_check(p0.distance_to(p1) > 1.0, "叶绿素沿收集动画飞行（%.1f px）" % p0.distance_to(p1))
		_check(_ctx.wallet.plantfood == food0, "叶绿素飞行途中不加值")
		await get_tree().create_timer(0.5).timeout
		_check(not is_instance_valid(d), "飞行到达后回收")
		_check(_ctx.wallet.plantfood == food0 + 1, "到达后叶绿素 +1")

	# 5. 库存满时不收（Gardendless full() 语义保留）
	if _ctx.wallet.plantfood_full():
		var d2: PlantFoodWander = _ctx.spawn_plant_food_drop(Vector2(-100, 0))
		await get_tree().process_frame
		var before: int = _ctx.wallet.plantfood
		var got2: bool = _ctx.collect_plant_food_at(d2.global_position)
		_check(not got2 and _ctx.wallet.plantfood == before, "库存满时点叶绿素不收")

	# 6. 携带者只由关卡波次数据决定，不再按出生概率随机判定
	var z_plain: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 1)
	_check(z_plain != null and not z_plain.plantfood_carrier,
		"未标记 plantfood 的僵尸不是携带者（无随机）")
	var z_food: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 2, NAN, true)
	_check(z_food != null and z_food.plantfood_carrier,
		"波次显式 plantfood 的僵尸是携带者")

	_battle.queue_free()
	_finish()


func _finish() -> void:
	print("=== 掉落物基类 / 收集链测试 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	get_tree().quit(0 if _fail.is_empty() else 1)
