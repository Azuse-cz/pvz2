extends Node

## 铲子手持动效 / 弧线挥铲 / 实时调参回归（headless，场景模式）：
##   "D:\godot\本体\Godot_v4.7-stable_win64_console.exe" --headless \
##     --path "D:\godot\工程\pvz2同人" res://tests/shovel_fx_test.tscn

var _fail: Array[String] = []
var _pass: Array[String] = []


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass.append(label)
	else:
		_fail.append(label)


func _ready() -> void:
	var t: TuningDefinition = GameData.get_tuning()
	_check(t != null and t.shovel_hint_distance_px > 0.0 and t.shovel_swing_arc_deg > 0.0,
		"铲子参数在全局调参表里（弧线 %.0f°）" % (t.shovel_swing_arc_deg if t != null else -1.0))

	# 0. 光标层要压过掉落物的整段局部 z；铲尖朝向就是调参表里那个度数
	var want_blade: float = t.shovel_blade_deg
	_check(BattleGrid.Z_CURSOR_FIXED >= BattleGrid.Z_SUN_FIXED + BattleGrid.Z_DROP_LOCAL_SPAN,
		"光标层压过阳光整段局部 z（%d ≥ %d + %d）" % [
			BattleGrid.Z_CURSOR_FIXED, BattleGrid.Z_SUN_FIXED, BattleGrid.Z_DROP_LOCAL_SPAN])

	# 1. 慢-快-慢：端点附近慢、中段快
	var e0: float = ShovelCursor.hint_ease(0.0)
	var e1: float = ShovelCursor.hint_ease(1.0)
	var near_start: float = ShovelCursor.hint_ease(0.1) - ShovelCursor.hint_ease(0.0)
	var mid: float = ShovelCursor.hint_ease(0.6) - ShovelCursor.hint_ease(0.4)
	_check(is_zero_approx(e0) and is_equal_approx(e1, 1.0) and mid > near_start * 2.0,
		"缓动是慢-快-慢（端点 %.3f / 中段 %.3f）" % [near_start, mid])

	# 2. 手持动效持续前后往复
	var cursor: ShovelCursor = ShovelCursor.new()
	add_child(cursor)
	cursor.sync(true)
	await get_tree().process_frame
	_check(cursor.icon_node != null and absf(cursor.blade_deg() - want_blade) < 0.1,
		"手持铲尖朝向 = 表里的 %.0f°（实际 %.0f°）" % [want_blade, cursor.blade_deg()])
	var h0: Vector2 = cursor.hint_offset
	await get_tree().create_timer(0.18).timeout
	var h1: Vector2 = cursor.hint_offset
	await get_tree().create_timer(0.18).timeout
	var h2: Vector2 = cursor.hint_offset
	_check(h0.distance_to(h1) > 0.5 and h1.distance_to(h2) > 0.5,
		"手持铲子持续前后往复（%.1f / %.1f px）" % [h0.distance_to(h1), h1.distance_to(h2)])
	_check(cursor.icon_node != null, "手持铲子图标已创建")
	cursor.sync(false)
	await get_tree().process_frame
	_check(is_zero_approx(cursor.hint_offset.length()), "取消手持后动效归零")

	# 3. 弧线挥铲
	ShovelSwing.arc_override_deg = 90.0
	var at := Vector2(320.0, 300.0)
	# 方向契约：终点必须落在点击位置的**左上**（往右下 = 拍，是修过的老 bug）
	var a0: float = deg_to_rad(t.shovel_swing_start_deg)
	var a1: float = a0 + deg_to_rad(ShovelSwing.effective_arc_deg())
	var sweep := (Vector2(cos(a1), sin(a1)) - Vector2(cos(a0), sin(a0))) * t.shovel_swing_radius_px
	_check(sweep.x < -1.0 and sweep.y < -1.0,
		"弧线终点落在左上（偏移 %.0f, %.0f px）" % [sweep.x, sweep.y])
	var swing: ShovelSwing = ShovelSwing.spawn(self, at)
	var s0: Vector2 = swing.global_position
	_check(s0.distance_to(at) < 0.01, "挥铲起点落在点击位置")
	# 姿态接着手持：起点就是表里的 shovel_blade_deg
	var b0: float = swing.blade_deg
	_check(absf(b0 - want_blade) < 0.5,
		"起始铲尖朝向 = 表里的 %.0f°（实际 %.0f°）" % [want_blade, b0])
	await get_tree().create_timer(0.18).timeout
	var s1: Vector2 = swing.global_position
	_check(s0.distance_to(s1) > 1.0, "铲子沿弧线移动（%.1f px）" % s0.distance_to(s1))
	_check(s1.x < s0.x and s1.y <= s0.y + 0.5, "实际位移也是往左上（%.0f, %.0f px）" % [s1.x - s0.x, s1.y - s0.y])
	var b1: float = swing.blade_deg
	_check(b1 > b0 + 1.0 and b1 < b0 + t.shovel_swing_blade_spin_deg,
		"挥铲中铲尖顺时针转（%.0f° → %.0f°）" % [b0, b1])
	var dur: float = t.shovel_swing_duration if t != null else 0.42
	await get_tree().create_timer(dur + 0.1).timeout
	_check(not is_instance_valid(swing), "挥铲播完自毁")

	# 4. 指令栏实时调 n°（不改数据表）
	var battle: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(battle)
	var picks: Array[StringName] = [&"peashooter"]
	battle.start_battle(picks)
	await get_tree().process_frame
	var con: DebugConsole = battle.debug_console
	_check(con != null, "指令栏已挂到战斗场景")
	if con != null:
		var msg: String = con.execute("shovel 45")
		_check(is_equal_approx(ShovelSwing.arc_override_deg, 45.0) and msg.contains("45"),
			"shovel 45 实时覆盖弧线角度")
		_check(is_equal_approx(ShovelSwing.effective_arc_deg(), 45.0), "生效角度跟随覆盖值")
		con.execute("shovel 0")
		_check(is_equal_approx(ShovelSwing.effective_arc_deg(), t.shovel_swing_arc_deg),
			"shovel 0 恢复数据表默认值")
		# shovel blade <朝向> <转多少>：铲尖朝向实时覆盖，0 0 = 回表
		con.execute("shovel blade -160 90")
		_check(is_equal_approx(ShovelSwing.effective_blade_deg(), -160.0)
			and is_equal_approx(ShovelSwing.effective_blade_spin_deg(), 90.0),
			"shovel blade 实时覆盖铲尖朝向（%.0f°／自转 %.0f°）" % [
				ShovelSwing.effective_blade_deg(),
				ShovelSwing.effective_blade_spin_deg()])
		con.execute("shovel blade 0 0")
		_check(is_equal_approx(ShovelSwing.effective_blade_deg(), t.shovel_blade_deg),
			"shovel blade 0 0 恢复数据表默认值")
		_check(con.execute("help").contains("shovel"), "help 里列出 shovel")

	cursor.queue_free()
	battle.queue_free()
	_finish()


func _finish() -> void:
	print("=== 铲子动效 / 弧线测试 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	get_tree().quit(0 if _fail.is_empty() else 1)
