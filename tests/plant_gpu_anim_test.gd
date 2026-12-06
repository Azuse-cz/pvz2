extends Node

## 植物 GPU 动画回归（headless）：
##   godot --headless --path <项目> res://tests/plant_gpu_anim_test.tscn
##
## 守的是 2026-12-06 这次"植物并入僵尸那条独立 GPU 路径"的四条契约：
##   1. **统一**：每个植物都是独立 GPU（删主 AP，烘焙数据自驱），且预制体状态机里
##      声明的每段动画都在烘焙数据里（缺了就会静默兜底成 idle）。
##   2. **循环**：idle 这类循环状态自己回绕，不靠 AnimationPlayer 重播。
##   3. **大招循环**：`play_action_loop()` 的请求必须盖过数据里的 `loops=false`
##      —— plantfood 要一直播到逻辑结束，不能演一遍定在末帧。
##   4. **预览**：选卡展示台 / "即将来袭"僵尸这类**不 tick** 的预览，动画由 GPU 图层
##      按渲染帧推进（向日葵没有 CPU 美术，预览只能靠这条路）。
##
## 只断言"单调、可判定"的量（帧号推进 / 回绕 / 槽位），不做像素比对。

var _battle: Node = null
var _ctx: BattleContext = null
var _ok := 0
var _bad := 0
var _dt := 1.0 / 60.0


func _check(cond: bool, label: String) -> void:
	if cond:
		_ok += 1
		print("  PASS  %s" % label)
	else:
		_bad += 1
		print("  FAIL  %s" % label)


func _ready() -> void:
	print("== 植物 GPU 动画回归 ==")
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_battle.start_battle([] as Array[StringName])
	await get_tree().process_frame
	_battle.set_process(false)
	_ctx.set_physics_process(false)
	_dt = 1.0 / float(Engine.physics_ticks_per_second)
	# level_1 的 pre_plants 是用户改的满格测试场：先腾出格子，否则 spawn 一律失败。
	for e in _ctx.registry.all().duplicate():
		if e is PlantBase and is_instance_valid(e):
			_ctx.board.remove_plant((e as PlantBase).grid_pos)
			e.queue_free()
	_ctx._process_delayed_removals()

	_test_all_plants_standalone()
	_test_idle_loops()
	_test_plantfood_loops()
	_test_idle_rotation()
	_test_punch_chain()
	_test_plantfood_sequence()
	_test_potatomine_emerge()
	_test_drop_distance()
	await _test_previews()
	# 末尾必须是 `=== N/N ===`：`tools/dev.ps1` 的 `expect` 用自洽正则
	# `=== (\d+)/\1 ===` 判 PASS（见 config/dev-workflow.json）。
	print("=== %d/%d ===" % [_ok, _ok + _bad])
	get_tree().quit(0 if _bad == 0 else 1)


## 1. 全部植物切独立 GPU + 烘焙数据覆盖预制体状态机的动画。
func _test_all_plants_standalone() -> void:
	var ids: Array[StringName] = [&"sunflower", &"peashooter", &"wallnut", &"bonkchoy",
		&"potatomine", &"cabbagepult", &"ice_cabbagepult", &"sunflower_twin"]
	for pid in ids:
		var d := GameData.get_plant(pid)
		if d == null or d.prefab == null:
			_check(false, "%s 有数据 + 预制体" % pid)
			continue
		var p := _spawn(pid)
		if p == null:
			_check(false, "%s 能生成" % pid)
			continue
		for i in 3:
			_ctx._physics_process(_dt)
		var v := p.visual
		_check(v._sa and v._art_ap == null and v.gpu_ref != null,
			"%s 独立 GPU 自驱（_sa、无 AP、已挂槽）" % pid)
		var info := v._type_info()
		var states: Dictionary = info.get("states", {}) as Dictionary
		var missing: Array[String] = []
		for c in p.chart.get_children():
			var sn := c as StateNode
			if sn != null and sn.anim != &"" and not states.has(String(sn.anim)):
				missing.append(String(sn.anim))
		_check(missing.is_empty(), "%s 状态动画都在烘焙数据里（缺 %s）" % [pid, str(missing)])
		_ctx.request_remove(p)
		_ctx._process_delayed_removals()


## 2. idle 自己回绕（不是 AP 重播、也不是冻在末帧）。
func _test_idle_loops() -> void:
	var p := _spawn(&"peashooter")
	if p == null:
		_check(false, "豌豆能生成（循环用例）")
		return
	for i in 3:
		_ctx._physics_process(_dt)
	var v := p.visual
	var need := int(ceilf((v._sa_len * 1.3 + 0.2) / _dt))
	var prev := -1.0
	var wrapped := 0
	for i in need:
		_ctx._physics_process(_dt)
		var f := _frame_of(v)
		if f < 0.0:
			continue
		if prev >= 0.0 and f < prev - 1.0:
			wrapped += 1
		prev = f
	_check(wrapped >= 1 and v.current_animation() == &"idle",
		"idle 自己回绕 %d 次（%.2fs 片段）" % [wrapped, v._sa_len])
	_ctx.request_remove(p)
	_ctx._process_delayed_removals()


## 3. `play_action_loop` 的循环请求盖过数据 `loops=false`。
func _test_plantfood_loops() -> void:
	var p := _spawn(&"sunflower")
	if p == null:
		_check(false, "向日葵能生成（大招用例）")
		return
	for i in 3:
		_ctx._physics_process(_dt)
	var v := p.visual
	var info := v._type_info()
	var data_loop := bool((info.get("loops", {}) as Dictionary).get("plantfood", true))
	v.play_action_loop(&"plantfood")
	for i in 3:
		_ctx._physics_process(_dt)
	var len_s: float = v.action_length(&"plantfood")
	_check(not data_loop and v.anim_loops_now(&"plantfood"),
		"plantfood 数据不循环（loops=false）但运行期按循环解释")
	var prev := -1.0
	var wrapped := 0
	# 播 2.2 个片段：必须回绕过，而且**动画名不变**（没被"播完重启"顶掉）。
	for i in int(ceilf((v._sa_len * 2.2 + 0.1) / _dt)):
		_ctx._physics_process(_dt)
		var f := _frame_of(v)
		if f < 0.0:
			continue
		if prev >= 0.0 and f < prev - 1.0:
			wrapped += 1
		prev = f
	_check(wrapped >= 1 and v.current_animation() == &"plantfood" and len_s > 0.0,
		"plantfood 一直循环到逻辑结束（%.2fs 片段内回绕 %d 次，anim=%s）" % [
			len_s, wrapped, String(v.current_animation())])
	_ctx.request_remove(p)
	_ctx._process_delayed_removals()


## 待机轮播：数据 idle_anims 全都能播到，`play_action(idle)` 每次换下一段。
func _test_idle_rotation() -> void:
	var p := _spawn(&"bonkchoy")
	if p == null:
		_check(false, "菜问能生成（轮播用例）")
		return
	p.health.max_hp = 999999.0
	p.health.heal(999999.0)
	for i in 3:
		_ctx._physics_process(_dt)
	var want: Array[StringName] = [&"idle", &"idle2", &"idle3"]
	_check(p.visual.idle_playlist == want,
		"待机列表来自数据表 idle_anims（%s）" % str(p.visual.idle_playlist))
	var seen: Array[String] = []
	var prev := &""
	for i in int(4.0 / _dt):
		_ctx._physics_process(_dt)
		var a := p.visual.current_animation()
		if not seen.has(String(a)):
			seen.append(String(a))
		prev = a
	_check(seen.size() >= 2, "待机片段会轮换（4s 内播到 %s）" % str(seen))
	_ctx.request_remove(p)
	_ctx._process_delayed_removals()


## 连击：有目标时两拳之间不回 idle（消除"打一下闪一下"）。
func _test_punch_chain() -> void:
	var p := _spawn(&"bonkchoy")
	if p == null:
		_check(false, "菜问能生成（连击用例）")
		return
	p.health.max_hp = 999999.0
	p.health.heal(999999.0)
	var z: ZombieBase = _ctx.factory.create_zombie(&"zombie_basic", p.line,
		p.global_position.x + 90.0)
	if z != null:
		z.health.max_hp = 999999.0
		z.health.heal(999999.0)
	var punch := p.get_component(&"punch") as PunchComponent
	for i in 3:
		_ctx._physics_process(_dt)
	var last := &""
	var idle_between := 0
	var starts := 0
	var last_swing := 0.0
	for i in 180:
		_ctx._physics_process(_dt)
		var a := p.visual.current_animation()
		if a != last and String(a).begins_with("idle"):
			idle_between += 1
		last = a
		if punch != null and punch._swing_left > last_swing + 0.001:
			starts += 1
		last_swing = punch._swing_left if punch != null else 0.0
	_check(starts >= 5 and idle_between == 0,
		"连击连续（3s 起手 %d 次 / 中途回 idle %d 次）" % [starts, idle_between])
	_ctx.request_remove(p)
	if z != null:
		_ctx.request_remove(z)
	_ctx._process_delayed_removals()


## 大招三段：on →（按逻辑时长铺满的 plantfood）→ off，且每段倍率用完即清。
func _test_plantfood_sequence() -> void:
	var t := GameData.get_tuning()
	for pid in [&"peashooter", &"sunflower_twin", &"bonkchoy"]:
		var p := _spawn(pid)
		if p == null:
			_check(false, "%s 能生成（大招序列用例）" % pid)
			continue
		p.health.max_hp = 999999.0
		p.health.heal(999999.0)
		for i in 3:
			_ctx._physics_process(_dt)
		var v := p.visual
		var has_on: bool = v.has_action(&"plantfood_on")
		var has_off: bool = v.has_action(&"plantfood_off")
		var clip: float = v.action_length(&"plantfood")
		p.activate_plantfood()
		for i in 3:
			_ctx._physics_process(_dt)
		# `_play_rate` 还乘了个体 time_scale（数据表 0.95~1.05），断言按同一因子折算。
		var on_wait := 60
		if has_on:
			# on 段必须落在 [min_time, max_time] 时长窗口里（2026-12-06 契约）：
			# 太短的片段兜底放慢（7 帧起手看不见）、太长的片段封顶（XFL 直烘 30 帧别演 1.44 s）。
			# 所以倍率可以小于也可以大于调参倍率 —— 断言的是**时长**，不是倍率。
			var on_clip: float = v.action_length(&"plantfood_on")
			var on_rate: float = v._play_rate(&"plantfood_on")
			var on_time: float = on_clip / maxf(on_rate, 0.01)
			var want_lo: float = minf(t.plantfood_on_min_time, on_clip)
			var want_hi: float = maxf(t.plantfood_on_max_time, want_lo)
			var on_ok: bool = on_time >= want_lo - 0.05 and on_time <= want_hi + 0.05
			_check(p._pf_phase == 0 and v.current_animation() == &"plantfood_on" and on_ok,
				"%s 先播 on：片段 %.2fs → 实播 %.2fs（%.2f×，窗口 %.2f~%.2fs）" % [
					pid, on_clip, on_time, on_rate, want_lo, want_hi])
			# 等 on 播完的 tick 数按实际倍率算，不能写死。
			on_wait = int(on_time / _dt) + 10
		else:
			_check(p._pf_phase == 1 and v.current_animation() == &"plantfood",
				"%s 没有 on/off → 直接播 plantfood" % pid)
		# on 段播完后才进 FOOD；等它切过去再开始量正片。
		for i in on_wait:
			if p._pf_phase == 1:
				break
			_ctx._physics_process(_dt)
		# 正片不靠倍率：烘焙数据只保留真正有动作的帧，逻辑时长内原速回绕，
		# 到 off 时直接截断（不会在静态尾帧上"卡住"）。
		_check(absf(v._play_rate(&"plantfood") - v.time_scale) <= 0.02,
			"%s 正片原速循环（%.2f×，片段 %.2fs / 时长 %.2fs）" % [
				pid, v._play_rate(&"plantfood"), clip, p.plant_data.plantfood_time])
		var prev := -1.0
		var wraps := 0
		var run := 0
		var max_run := 0
		var samples := 0
		var guard := int((p.plant_data.plantfood_time + 1.0) / _dt)
		for i in guard:
			_ctx._physics_process(_dt)
			if p._pf_phase != 1:
				break
			var u := v.gpu_ref as GpuUnitAnim.UnitRef
			var f := u.frame - float(u.start) if u != null else -1.0
			samples += 1
			if prev >= 0.0:
				if f < prev - 1.0:
					wraps += 1
				elif absf(f - prev) < 0.001:
					run += 1
					max_run = maxi(max_run, run)
				else:
					run = 0
			prev = f
		_check(samples > 30 and wraps >= 3 and max_run <= 3,
			"%s 正片按真实片段回绕 %d 次（%d 采样，最长停 %d tick）" % [
				pid, wraps, samples, max_run])
		if has_off:
			_check(v.current_animation() == &"plantfood_off", "%s 正片结束接 off" % pid)
		for i in 90:
			_ctx._physics_process(_dt)
		_check(v._rate_override < 0.0 and v.current_animation() != &"plantfood",
			"%s 大招结束后倍率复位、回到待机" % pid)
		_ctx.request_remove(p)
		_ctx._process_delayed_removals()


## 土豆雷：绑定早期的一次性回调在切独立 GPU 后必须续上，否则永远不出土。
func _test_potatomine_emerge() -> void:
	var p := _ctx.factory.create_plant(&"potatomine", Vector2i(2, 2)) as Potatomine
	if p == null:
		_check(false, "土豆雷能生成")
		return
	for i in 3:
		_ctx._physics_process(_dt)
	_check(p.visual.current_animation() == &"plant" and p.visual._once_action == &"plant",
		"土豆雷种植片段的一次性回调已挂上（切独立 GPU 没丢）")
	var states: Array[String] = []
	for i in int(18.0 / _dt):
		_ctx._physics_process(_dt)
		if not states.has(String(p.chart.current)):
			states.append(String(p.chart.current))
	_check(p.armed and states.has(&"plant_idle") and states.has(&"recover")
		and states.has(&"idle"),
		"土豆雷能自己出土（状态序列 %s，armed=%s）" % [str(states), str(p.armed)])
	_ctx.request_remove(p)
	_ctx._process_delayed_removals()


## 掉落：伤害→落点距离有上限（WOC 有界飞行等价项），且生成落地投影。
func _test_drop_distance() -> void:
	var t := GameData.get_tuning()
	var tex: Texture2D = load("res://assets/art/Base/Shadow.png") as Texture2D
	if t == null or tex == null:
		_check(false, "掉落用例前置（调参 / 阴影贴图）")
		return
	var dists: Array[float] = []
	for dmg in [20.0, 1100.0]:
		var piece := DropPiece.spawn_texture(_ctx.entity_root, _ctx.clock, tex,
			Vector2(0.0, -120.0), Vector2.ONE, 0.0, 100, dmg,
			Rect2(0.0, -400.0, 0.0, 400.0), 1.0)
		if piece == null:
			dists.append(-1.0)
			continue
		piece.set_process(false)
		var first_touch := -1.0
		var tt := 0.0
		while tt < 4.0:
			var y0 := piece.global_position.y
			piece._process(_dt)
			tt += _dt
			if first_touch < 0.0 and y0 < 0.0 and piece.global_position.y >= 0.0:
				first_touch = piece.global_position.x
		dists.append(first_touch)
		_check(piece._shadow != null, "伤害 %.0f 的掉落件有落地投影" % dmg)
		piece.queue_free()
	_check(dists[0] > 0.0 and dists[1] > dists[0] * 2.0
		and dists[1] <= t.drop_dist_max_px * 1.05,
		"伤害→落点距离有界（20→%.0fpx / 1100→%.0fpx / 上限 %.0fpx）" % [
			dists[0], dists[1], t.drop_dist_max_px])


## 4. 预览：世界坐标（"即将来袭"僵尸）与本地坐标（选卡展示台）两条路都要动。
func _test_previews() -> void:
	# 4a. 选卡阶段的僵尸预览（真实入口：工厂 create_zombie_preview + pose_for_preview）
	var z: ZombieBase = _ctx.factory.create_zombie_preview(&"zombie_basic")
	if z == null:
		_check(false, "僵尸预览能生成")
	else:
		_ctx.entity_root.add_child(z)
		z.global_position = Vector2(-100.0, 0.0)
		z.pose_for_preview()
		var zv := z.get_component(&"visual") as VisualComponent
		var f0 := _frame_of(zv)
		for i in 24:
			await get_tree().process_frame
		var f1 := _frame_of(zv)
		_check(zv._gpu_attached and f0 >= 0.0 and f1 > f0,
			"\"即将来袭\"僵尸预览在动（帧 %.1f → %.1f）" % [f0, f1])
		z.queue_free()
		await get_tree().process_frame

	# 4b. 选卡展示台（HUD 画布 + 本地图层，向日葵没有 CPU 美术，只能靠它显示）
	var panel: Node = load("res://scenes/ui/seed_bank/seed_panel.tscn").instantiate()
	add_child(panel)
	await get_tree().process_frame
	panel.battle_ctx = _ctx
	panel.show_plant(&"sunflower")
	await get_tree().process_frame
	var pv := panel._preview as PlantBase
	# 预览没有 spawn，`PlantBase.visual` 这个成员还没被赋值 —— 直接问组件表。
	var pv_vis: VisualComponent = pv.get_component(&"visual") as VisualComponent if pv != null else null
	var g0 := _frame_of(pv_vis)
	for i in 24:
		await get_tree().process_frame
	var g1 := _frame_of(pv_vis)
	_check(pv_vis != null and pv_vis._gpu_attached
		and pv_vis.preview_layer != null and pv_vis.preview_layer.local_coords,
		"选卡展示台的向日葵挂上了本地 GPU 图层（可见）")
	_check(pv_vis != null and g0 >= 0.0 and g1 > g0,
		"选卡展示台的待机在动（帧 %.1f → %.1f）" % [g0, g1])
	panel.queue_free()
	await get_tree().process_frame


func _spawn(pid: StringName) -> PlantBase:
	var cell := Vector2i(3, 3)
	for x in range(1, 7):
		for y in range(1, 4):
			if not _ctx.board.has_plant(Vector2i(x, y)):
				cell = Vector2i(x, y)
				return _ctx.factory.create_plant(pid, cell)
	return _ctx.factory.create_plant(pid, cell)


func _frame_of(v: VisualComponent) -> float:
	if v == null:
		return -1.0
	var u := v.gpu_ref as GpuUnitAnim.UnitRef
	return u.frame if u != null else -1.0
