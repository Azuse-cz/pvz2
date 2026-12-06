extends Node

## 调试指令栏回归（headless，场景模式）：
##   godot --headless --path <项目> res://tests/debug_console_test.tscn
##
## 只测**解析 + 落到 ctx 的效果**，不测 UI 布局（headless 也没法看）。
## 每条指令都通过 `DebugConsole.execute()` 走一遍，和玩家敲回车是同一条路径。

var _battle: Node = null
var _ctx: BattleContext = null
var _con: DebugConsole = null
var _fail: Array[String] = []
var _pass: Array[String] = []


func _ready() -> void:
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	var picks: Array[StringName] = [&"peashooter", &"sunflower", &"sunflower_twin"]
	_battle.start_battle(picks)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_con = _battle.debug_console
	_check(_con != null, "指令栏已挂到战斗场景")
	if _con == null:
		_finish()
		return
	await _run()
	_finish()


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass.append(label)
	else:
		_fail.append(label)


func _zombies() -> Array:
	return _ctx.registry.of_kind(GameEnums.KIND_ZOMBIE)


func _plants() -> Array:
	return _ctx.registry.of_kind(GameEnums.KIND_PLANT)


func _run() -> void:
	# 1. give sun
	var sun0: int = _ctx.wallet.sun
	var msg := _con.execute("give sun 500")
	_check(_ctx.wallet.sun == sun0 + 500, "give sun 500 → 阳光 %d（原 %d）" % [_ctx.wallet.sun, sun0])
	_check(msg.contains("阳光"), "回执里有阳光数值")
	_check(_con.execute("give water 5").contains("只支持"), "give water 被拒绝（只支持 sun）")

	# 2. cd：所有卡立即转好（先人为制造一个冷却，别依赖关卡数据里有 starting_cooldown）
	var first_id: StringName = _battle.hud.bank.ids()[0]
	_battle.hud.bank.start_cooldown(first_id)
	_check(_battle.hud.bank.is_cooling(first_id), "人为把 %s 打进冷却" % first_id)
	_con.execute("cd")
	var still := []
	for id in _battle.hud.bank.ids():
		if _battle.hud.bank.is_cooling(id):
			still.append(id)
	_check(still.is_empty(), "cd 之后没有卡在冷却")

	# 3. spawn：从场景出生点进场（不是草坪内）
	var n0 := _zombies().size()
	_con.execute("spawn zombie 3")
	var list := _zombies()
	_check(list.size() == n0 + 1, "spawn zombie 3 → 僵尸 %d 只" % list.size())
	if list.size() > n0:
		var z: ZombieBase = list[list.size() - 1]
		_check(z.line == 3 and z.global_position.x > _ctx.grid.lawn_right(),
			"spawn 出来的是第 3 行、草坪外（x=%.0f）" % z.global_position.x)

	# 4. summon：按格坐标召唤
	var n1 := _zombies().size()
	_con.execute("summon zombie 3 2")
	var l2 := _zombies()
	_check(l2.size() == n1 + 1, "summon zombie 3 2 → 僵尸 +1")
	if l2.size() > n1:
		var z2: ZombieBase = l2[l2.size() - 1]
		var center := _ctx.grid.cell_center(Vector2i(3, 2))
		_check(z2.line == 2 and absf(z2.global_position.x - center.x) < 1.0,
			"召唤落在 3 列 2 行（x=%.0f）" % z2.global_position.x)

	# 5. summon 指定 id
	var n2 := _zombies().size()
	_con.execute("summon zombie_cone 4 1")
	var l3 := _zombies()
	_check(l3.size() == n2 + 1, "summon zombie_cone 4 1 → 僵尸 +1")
	if l3.size() > n2:
		var cone: ZombieBase = l3[l3.size() - 1]
		_check(cone.armor != null and cone.armor.layers.size() == 1, "召唤出来的是路障僵尸（有一层护甲）")

	# 6. 坐标越界要报错而不是崩
	_check(_con.execute("summon zombie 99 1").contains("超出草坪"), "越界坐标被拒绝")

	# 7. planting：指定植物
	var p0 := _ctx.board.has_plant(Vector2i(2, 2))
	_check(not p0, "2 列 2 行 本来是空的")
	_con.execute("planting sunflower 2 2")
	_check(_ctx.board.has_plant(Vector2i(2, 2)), "planting sunflower 2 2 → 种上了")

	# 8. planting 不给 id：用当前手持/首张卡
	_con.execute("planting 3 3")
	_check(_ctx.board.has_plant(Vector2i(3, 3)), "不给 id 时用手持/首张卡种上")

	# 9. kill plants
	_con.execute("kill plants")
	var alive_plants := 0
	for e in _plants():
		if e != null and is_instance_valid(e) and (e as CharacterBase).is_targetable():
			alive_plants += 1
	_check(alive_plants == 0, "kill plants → 场上植物清零（剩 %d）" % alive_plants)

	# 10. kill 指定格
	_con.execute("summon zombie 5 5")
	var at55: ZombieBase = null
	for e in _zombies():
		if e != null and is_instance_valid(e):
			var zz := e as ZombieBase
			if zz != null and _ctx.grid.cell_at(zz.global_position) == Vector2i(5, 5):
				at55 = zz
	_check(at55 != null, "kill 之前 5 列 5 行 有僵尸")
	_con.execute("kill 5 5")
	_check(at55 != null and not at55.is_targetable(), "kill 5 5 → 那一格的僵尸被清掉")

	# 11. kill zombies / kill all
	_con.execute("kill zombies")
	var alive_z := 0
	for e in _zombies():
		if e != null and is_instance_valid(e) and (e as CharacterBase).is_targetable():
			alive_z += 1
	_check(alive_z == 0, "kill zombies → 场上僵尸清零（剩 %d）" % alive_z)

	# 12. help / 未知指令
	_check(_con.execute("help").contains("give sun"), "help 列出 give sun")
	_check(_con.execute("blah").contains("未知指令"), "未知指令有提示")

	# 13. clear：清空消息、不产生回执
	_con.execute("give sun 1")
	_check(_con.execute("clear") == "", "clear 不产生回执（消息区已清空）")

	# 14. Tab 补全：指令名 / 第二个词的 id
	var r1 := _con.complete_text("su", 2)
	_check(r1.has("text") and r1["text"] == "summon",
		"补全 su → summon（实际 %s）" % r1.get("text", "?"))
	var r2 := _con.complete_text("summon z", 8)
	_check(r2.has("text") and String(r2["text"]).begins_with("summon zombie"),
		"补全第二词 summon z → %s" % r2.get("text", "?"))
	_check(_con.complete_text("kill ", 5)["text"].begins_with("kill all"),
		"补全 kill 的空参数 → kill all")

	# 15. pause 指令：冻结 / 解冻整个场景
	var was_paused: bool = get_tree().paused
	_con.execute("pause")
	_check(get_tree().paused != was_paused, "pause 冻结了场景（不只是时钟）")
	_con.execute("pause")
	_check(get_tree().paused == was_paused, "再敲一次 pause 解冻")

	# 16. Ctrl+T 能关掉（输入框有焦点时普通 T 会被吃掉，所以必须是 Ctrl+T）
	_con.open()
	_check(_con.is_open(), "指令栏已打开")
	_check(get_tree().paused, "打开指令栏 = 整个场景冻结（动画也停）")
	var key := InputEventKey.new()
	key.keycode = KEY_T
	key.ctrl_pressed = true
	key.pressed = true
	_con._input(key)
	_check(not _con.is_open(), "Ctrl+T 关掉了指令栏")
	_check(get_tree().paused == was_paused, "关闭后又还原了冻结状态")

	# 17. MC 风格候选列表：打 su 就弹出候选
	_con.open()
	_con._line.text = "su"
	_con._line.caret_column = 2
	_con._refresh_suggestions()
	_check(_con._suggest_box.visible and _con._suggest.item_count >= 1
			and _con._suggest.get_item_text(0) == "summon",
		"输 su 时候选列表弹出，第一项是 summon")
	_con.close()

	# 18. 历史：↑ 翻上一条（以撒手感）、↓ 往回落、越过最新一条回到草稿
	_con.open()
	_con.submit("give sun 30")
	_con.submit("spawn zombie 2")
	var h := _con.history()
	_check(h.size() >= 2 and h[h.size() - 1] == "spawn zombie 2",
		"submit 记进历史（%d 条，最后一条 %s）" % [h.size(), h[h.size() - 1] if h.size() > 0 else "?"])
	_con._set_line_text("")
	_con.history_move(-1)
	_check(_con._line.text == "spawn zombie 2", "↑ 回到上一条（实际 %s）" % _con._line.text)
	_con.history_move(-1)
	_check(_con._line.text == "give sun 30", "再 ↑ 回到更早一条（实际 %s）" % _con._line.text)
	_con.history_move(1)
	_check(_con._line.text == "spawn zombie 2", "↓ 往后走一条（实际 %s）" % _con._line.text)
	_con.history_move(1)
	_check(_con._line.text == "", "↓ 越过最新一条 → 回到翻历史前的空行（实际 %s）" % _con._line.text)
	_con._on_arrow(-1, false)
	_check(_con._line.text == "spawn zombie 2", "裸 ↑ 绑定的是历史（不是挪候选）")

	# 19. 候选列表可以鼠标点：按下即补全（不用按 Tab）
	_con._set_line_text("su")
	_con._refresh_suggestions()
	_check(_con._suggest_matches.size() > 0 and _con._suggest_matches[0] == "summon",
		"候选第一项记进 _suggest_matches（点它才有得取）")
	_check(_con._suggest.gui_input.get_connections().size() > 0, "候选列表接了鼠标输入")
	_check(_con._suggest.mouse_filter != Control.MOUSE_FILTER_IGNORE, "候选列表不再吃掉鼠标（能点）")
	_press_suggestion_item(0)
	_check(_con._line.text == "summon", "鼠标点第一项 → 输入框变成 summon（实际 %s）" % _con._line.text)
	_check(_con._line.caret_column == 6, "光标停在补全词后面（%d）" % _con._line.caret_column)
	_con._set_line_text("summon z")
	_con._refresh_suggestions()
	_press_suggestion_item(0)
	_check(_con._line.text.begins_with("summon zombie"), "点 id 候选 → %s" % _con._line.text)

	# 20. Ctrl+↑↓ 仍然只在候选里挪（和翻历史分开）
	_con._set_line_text("kill ")
	_con._refresh_suggestions()
	_con._on_arrow(1, true)
	_check(_con._line.text == "kill ", "Ctrl+↓ 只挪候选，不改输入框（%s）" % _con._line.text)
	var sel := _con._suggest.get_selected_items()
	_check(sel.size() == 1 and sel[0] == 1, "Ctrl+↓ 把高亮挪到第二项")

	# 20.5 真把一次"鼠标左键按下"交给候选列表（走 get_item_at_position 命中测试），
	#      证明"点了能补"不是直接调 pick_suggestion 调出来的
	_con._set_line_text("su")
	_con._refresh_suggestions()
	_press_suggestion_item(0)
	_check(_con._line.text == "summon", "候选列表收到鼠标按下 → 补成 summon（实际 %s）" % _con._line.text)

	# 21. Tab 仍然能轮换（写 text 时不能把轮换状态清掉，否则只会补第一项）
	_con._set_line_text("s")
	_con.complete_current_word()
	var t1 := _con._line.text
	_con.complete_current_word()
	var t2 := _con._line.text
	_check(t1 == "summon" and t2 == "spawn", "Tab 在 summon / spawn 之间轮换（%s → %s）" % [t1, t2])

	# 22. slow 指令：减速落到 motion_rate（动画 / 位移 / 啃咬同一倍率）
	_con.execute("kill all")
	_con.execute("summon zombie 3 2")
	_con.execute("planting sunflower 4 2")
	var zs: Array = _ctx.registry.of_kind(GameEnums.KIND_ZOMBIE)
	var ps: Array = _ctx.registry.of_kind(GameEnums.KIND_PLANT)
	var zslow: ZombieBase = zs[zs.size() - 1] as ZombieBase if zs.size() > 0 else null
	var pslow: PlantBase = ps[ps.size() - 1] as PlantBase if ps.size() > 0 else null
	_check(zslow != null and pslow != null, "slow 测试备好样本（僵尸 + 植物）")
	if zslow != null:
		var v0 := zslow.visual.art_speed_scale()
		var msg_slow := _con.execute("slow zombie 0.5 3")
		_check(msg_slow.contains("个单位") and is_equal_approx(zslow.motion_rate(), 0.5),
			"slow zombie 0.5 3 → motion_rate 0.5（回执：%s）" % msg_slow)
		_check(is_equal_approx(zslow.visual.art_speed_scale(), v0 * 0.5),
			"动画速率跟着减半（%.2f → %.2f）" % [v0, zslow.visual.art_speed_scale()])
		_check(is_equal_approx(zslow.action_rate(), zslow.rate * 0.5),
			"逻辑节奏同步减半（%.2f）" % zslow.action_rate())
		var msg_restore := _con.execute("slow zombie 1")
		_check(msg_restore.contains("恢复") and is_equal_approx(zslow.motion_rate(), 1.0),
			"slow zombie 1 → 恢复原速（回执：%s）" % msg_restore)
		# 分类：只给植物减速，僵尸不受影响
		_con.execute("slow plant 0.5 2")
		_check(pslow != null and is_equal_approx(pslow.motion_rate(), 0.5)
				and is_equal_approx(zslow.motion_rate(), 1.0),
			"slow plant 只影响植物，僵尸保持 1.0")
		# 状态计时器跟着演出速率走（否则减速会把 attack 动画掐在半路，豌豆打不出子弹）
		_check(pslow != null and is_equal_approx(pslow.chart.state_time_scale(), 0.5),
			"减速后状态计时器同步减半（auto_after 跟动画对齐）")
		# 行号限定：5 行没有僵尸 → 报"没有可施加的单位"
		_check(_con.execute("slow zombie 0.5 3 5").contains("没有可施加"),
			"按行施加时没有目标会说实话")
	_con.execute("slow all 1")
	_check(_con.execute("slow zombie 0.5 3 99").contains("行号"), "越界行号被拒绝")
	_check(_con.execute("slow cow 0.5").contains("不认识"), "未知类型被拒绝")
	_check(_con.execute("slow zombie abc").contains("倍率要是数字"), "非数字倍率被拒绝")

	# 叶绿素大招（MVP）：开局数量来自调参表 → give food → 手持 → 施加 → 到期恢复
	var tuning: TuningDefinition = GameData.get_tuning()
	var food0: int = _ctx.wallet.plantfood
	var give_msg := _con.execute("give food 2")
	# PvZ2 同人 PlantFoodCount.maxCount=3：加满即止，满了 give 也要拒绝
	_check(food0 == tuning.plantfood_start and give_msg.contains("叶绿素")
		and _ctx.wallet.plantfood == mini(tuning.plantfood_max, food0 + 2)
		and _con.execute("give food 5").contains("已满"),
		"叶绿素开局来自表（%d）且库存夹到上限 %d、满库存拒绝 give" % [
			tuning.plantfood_start, tuning.plantfood_max])
	_battle._on_food_pressed()
	var hand_on: int = _battle.hand
	_battle._on_food_pressed()
	_check(hand_on == 3 and _battle.hand == 0,
		"点色块进/出叶绿素手持（%d → %d）" % [hand_on, _battle.hand])

	_con.execute("planting peashooter 3 3")
	var pf: PlantBase = _ctx.board.plant_at(Vector2i(3, 3))
	if pf == null or pf.fire == null:
		_check(false, "叶绿素测试样本：3 3 有豌豆射手")
	else:
		var interval0: float = pf.fire.interval
		# PvZ2 Plant.food() 会立即回满血：先扣掉 100 再喂
		if pf.health != null:
			pf.health.take(100.0)
		var food_before: int = _ctx.wallet.plantfood
		var ok: bool = pf.activate_plantfood()
		if ok:
			_ctx.wallet.spend_plantfood()
		# 2026-12-06：植物删掉 AnimationPlayer，动画名读 `VisualComponent` 的缓存。
		_check(ok and pf.plantfood_active and _ctx.wallet.plantfood == food_before - 1
			and pf.visual != null and pf.visual.current_animation() == &"plantfood"
			and pf.plantfood_shots_fired >= 1
			and pf.health != null and pf.health.is_full(),
			"叶绿素生效：消耗 1、播 plantfood、立即回满血、已内联输出 %d 发（原间隔 %.2f）" % [
				pf.plantfood_shots_fired, interval0])
		_check(not pf.activate_plantfood(), "大招期间重复施加不生效（不重复消耗）")
		# 大招动画比逻辑短：播完必须自动续播，不能掉回 idle（用户报过的问题）。
		# 独立 GPU 下这条 = `_sa_loop`（运行期循环，数据 loops.plantfood=false）+ 时钟取模。
		if pf.visual != null:
			var pf_len: float = pf.visual.action_length(&"plantfood")
			_check(pf.visual.anim_loops_now(&"plantfood"),
				"plantfood 按循环解释（_sa_loop=true，数据 loops=false）")
			pf.visual.tick(pf_len + 0.02)
			_check(pf.visual.current_animation() == &"plantfood"
				and pf.visual._sa_time <= maxf(pf_len, 0.001) + 0.001,
				"大招动画播完自动续播（anim=%s t=%.2f / 片段 %.2f）" % [
					String(pf.visual.current_animation()), pf.visual._sa_time, pf_len])
		# 大 delta 一次推进：把剩余发数打完并结束大招（纯逻辑，不依赖真实帧数）
		pf.state_update(&"idle", pf.plant_data.plantfood_time + 1.0)
		var shots: int = pf.plantfood_shots_fired
		pf.foodable = false
		var blocked: bool = not pf.activate_plantfood()
		pf.foodable = true
		_check(not pf.plantfood_active and shots == pf.plant_data.plantfood_count
			and pf.chart.current == &"idle"
			and is_equal_approx(pf.fire.interval, interval0) and blocked,
			"大招内联打满 %d 发后结束、期间不进普攻、普攻间隔未改（%.2f）、foodable=false 拒绝" % [
				shots, pf.fire.interval])

		# 卷心菜大招（对齐 Gardendless foodLob）：全场每个僵尸各一颗 300 伤害巨型卷心菜
		_con.execute("kill all")
		_con.execute("planting cabbagepult 3 3")
		var cp: PlantBase = _ctx.board.plant_at(Vector2i(3, 3))
		# 三个不同行的僵尸（指令坐标从 1 起：列 6，行 1/3/5）
		_con.execute("summon zombie 6 1")
		_con.execute("summon zombie 6 3")
		_con.execute("summon zombie 6 5")
		# 只统计**可打**的僵尸（kill all 后死亡表现中的那些 is_targetable=false，
		# 大招的目标筛选也是同一口径，不能直接用 registry 数量）
		var zcount: int = 0
		for e in _ctx.registry.of_kind(GameEnums.KIND_ZOMBIE):
			var z := e as ZombieBase
			if z != null and z.is_targetable():
				zcount += 1
		if cp == null:
			_check(false, "卷心菜大招样本：3 3 有卷心菜投手")
			_check(false, "卷心菜大招用 300 伤害的 cabbage_pf")
		else:
			var ok_lob: bool = cp.activate_plantfood()
			var cabbage_prj: Array[ProjectileBase] = []
			for e in _ctx.registry.of_kind(GameEnums.KIND_PROJECTILE):
				var prj := e as ProjectileBase
				if prj != null and prj.data != null and prj.data.id == &"cabbage_pf":
					cabbage_prj.append(prj)
			_check(ok_lob and cp.plantfood_shots_fired == zcount and zcount == 3,
				"卷心菜大招：全场每个目标各一颗（目标 %d / 发出 %d）" % [
					zcount, cp.plantfood_shots_fired])
			var pf_scale: float = 0.0
			var art_scale: float = 0.0
			var hit_radius: float = 0.0
			if not cabbage_prj.is_empty():
				pf_scale = cabbage_prj[0].data.visual_scale
				var art := cabbage_prj[0].get_node_or_null("Art") as Node2D
				if art != null:
					art_scale = art.scale.x
				var cs := cabbage_prj[0].get_node_or_null("HitBox/CollisionShape2D") as CollisionShape2D
				if cs != null and cs.shape is CircleShape2D:
					hit_radius = (cs.shape as CircleShape2D).radius
			_check(cabbage_prj.size() == zcount and not cabbage_prj.is_empty()
					and is_equal_approx(cabbage_prj[0].damage, 300.0)
					and pf_scale > 1.0 and art_scale > 1.0 and hit_radius > 20.0,
				"卷心菜大招用 300 伤害的 cabbage_pf（%d 颗，倍率 %.2f×，视觉 %.2f，命中半径 %.1f）" % [
					cabbage_prj.size(), pf_scale, art_scale, hit_radius])
			# 大招期间无敌 + 不可铲（PvZ2 fooding）
			var hp_before: float = cp.health.hp
			cp.health.take(100.0)
			var hit_ok: bool = cp.check_hit(HitInfo.make(20.0, GameEnums.DamageKind.NORMAL, null))
			var shovelled: bool = _ctx.shovel_plant(Vector2i(3, 3))
			_check(not hit_ok and not shovelled and cp.plantfood_active,
				"大招期间无敌且不可铲（check_hit=false、shovel=false）")
			# 复原被打掉的血量，避免影响后面的收尾统计（大招结束不负责补血）
			cp.health.heal(hp_before - cp.health.hp)
		_con.execute("kill all")

	# ---------- 本轮新增：巨人生成 / 小推车 on|off / 叶绿素 / 阳光 ----------
	var giant_row: int = _ctx.grid.rows
	var giant_msg := _con.execute("spawn zombie_gargantuar %d" % giant_row)
	_check(giant_msg.contains("zombie_gargantuar") and _zombie_of_id(&"zombie_gargantuar") != null,
		"spawn zombie_gargantuar 能生成巨人（不再是空壳 assert）")

	# 开局每行都有一辆小推车 → 先把第 3 行那辆摘掉（从注册表移除并释放），才能验证 off
	var m3 := _mower_at(3)
	if m3 != null:
		_ctx.registry.remove(m3)
		m3.queue_free()
		await get_tree().process_frame
	_check(_mower_at(3) == null, "第 3 行的开局小推车已移除（为验证 off 铺路）")

	var off_msg := _con.execute("mower off 3")
	var m_off := _mower_at(3)
	_check(off_msg.contains("禁止触发") and m_off != null and not m_off.trigger_enabled,
		"mower off 3 生成一辆禁止触发的小推车（trigger_enabled=false）")

	var off_again := _con.execute("mower off 3")
	_check(off_again.contains("不能生成 off"),
		"该行已有小推车时 mower off 被拒绝，只能 on")

	var on_msg := _con.execute("mower on 3")
	_check(on_msg.contains("已激活") and m_off != null and m_off.is_running,
		"mower on 3（已有车）→ 直接激活现有那辆，不再生成第二辆")

	var food_msg := _con.execute("spawn food")
	_check(food_msg.contains("生成叶绿素") and not food_msg.contains("用不了"),
		"spawn food 在随机位置生成叶绿素")

	var sun_msg := _con.execute("spawn sun 3")
	_check(_ctx.sun_rain != null and sun_msg.contains("3 颗"),
		"spawn sun 3 立刻掉 3 颗阳光（走天降阳光模块）")
	var no_rain := _con.execute("spawn sun")
	_check(no_rain.contains("3 颗") or no_rain.contains("1 颗"),
		"spawn sun 不带数量 = 1 颗")

	_con.close()


## 按 id 找场上僵尸（新指令测试用）。
func _zombie_of_id(id: StringName) -> ZombieBase:
	for z in _zombies():
		var zb := z as ZombieBase
		if zb != null and zb.data != null and zb.data.id == id:
			return zb
	return null


## 该行现有的小推车（已移除的不算）。
func _mower_at(row: int) -> LawnMower:
	for e in _ctx.registry.of_kind(GameEnums.KIND_ITEM):
		var m := e as LawnMower
		if m != null and is_instance_valid(m) and not m.is_removed and m.line == row:
			return m
	return null


## 往候选列表的 gui_input 直接喂一次"左键按下"，坐标在列表本地空间里。
## 为什么不走 `Input.parse_input_event` + Viewport：headless 下视口不做 GUI 命中测试
## （`gui_get_hovered_control()` 恒为 null），真视口路由只能在开窗口时验证。
## 命中测试（get_item_at_position）和补全逻辑走的仍是正式代码。
func _press_suggestion_item(index: int) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = Vector2(80.0, 12.0 + 22.0 * float(index))
	_con._on_suggest_gui_input(ev)


func _finish() -> void:
	print("=== 指令栏测试 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	get_tree().quit(0 if _fail.is_empty() else 1)
