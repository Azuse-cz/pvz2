extends Node

## 坚果回归（headless，场景模式）：
##   godot --headless --path <项目> res://tests/wallnut_test.tscn
##
## 守的是坚果这一套"会裂 + 会穿甲"的表现链路：
##   1. 本体 3000 血，出生**没有装甲**（装甲由叶绿素开大装上）
##   2. 待机在 idle / idle2 之间轮播，且**不连着同一个**
##   3. 4 个损伤点：100/75/50/25 → damage / damage2 / damage3（本体血量比例驱动）
##   4. 开大：装 3000 铁甲 + 头盔按装甲档位换容器（norm / damage_01 / damage_02）
##      循环动画跟着装甲档走（plantfood / plantfood2 / plantfood3）
##   5. 装甲是独立血条：装甲在时本体不掉血；装甲碎了才回到本体档位
##   6. 卡片：50 阳光 / 20 秒冷却 / 有图标

var _battle: Node = null
var _ctx: BattleContext = null
var _nut: Wallnut = null
var _pass: Array[String] = []
var _fail: Array[String] = []


func _ready() -> void:
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	var picks: Array[StringName] = [&"peashooter", &"sunflower", &"wallnut"]
	_battle.start_battle(picks)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_nut = _ctx.spawn_plant(&"wallnut", Vector2i(6, 2), false) as Wallnut
	await get_tree().process_frame
	await get_tree().process_frame
	await _run()
	_finish()


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass.append(label)
	else:
		_fail.append(label)


func _anim() -> StringName:
	return _nut.visual.current_animation() if _nut != null and _nut.visual != null else &""


func _armor_part(part: StringName) -> Node2D:
	return _nut.get_node_or_null("Point/anim/%s" % part) as Node2D


## 按真实时长等：等一个逻辑条件成立（最多 max_sec 秒）。
func _wait_sec(pred: Callable, max_sec: float, label: String) -> bool:
	var t := 0.0
	while t < max_sec:
		if pred.call():
			return true
		await get_tree().create_timer(0.05).timeout
		t += 0.05
	print("  TIMEOUT ", label)
	return false


## 真实打一次（走 ctx.deal_damage → DamageSystem → 防具 / 本体）。
func _hit(amount: float) -> void:
	_ctx.deal_damage(_nut, HitInfo.make(amount, GameEnums.DamageKind.NORMAL, null))


func _run() -> void:
	# ---------- 1. 基础数值 ----------
	_check(_nut != null, "坚果能生成（数据 / prefab / 工厂链路通）")
	if _nut == null:
		return
	_check(is_equal_approx(_nut.health.max_hp, 3000.0),
		"本体 3000 血（实际 %.0f）" % _nut.health.max_hp)
	var pd: PlantDefinition = GameData.get_plant(&"wallnut")
	_check(pd != null and pd.damage_stages.size() == 4
		and is_equal_approx(pd.damage_stages[1], 0.75)
		and is_equal_approx(pd.damage_stages[3], 0.25),
		"4 个损伤点阈值来自数据表（100/75/50/25）")
	_check(pd != null and pd.damage_anims.size() == 3 and pd.idle_anims.size() == 2,
		"损伤动画 3 段 / 待机动画 2 段来自数据表")
	_check(_nut.armor != null and not _nut.armor.has_layer(&"wallnut_armor"),
		"出生不穿甲（装甲等叶绿素开大）")

	# ---------- 2. 待机轮播 ----------
	_check(_anim() == &"idle" or _anim() == &"idle2",
		"出生待机是 idle / idle2（实际 %s）" % _anim())
	# 待机是"一段播完接下一段"（回调驱动，不用循环动画）：
	# 片段必须是非循环的，否则 `animation_finished` 永远不来，轮换会卡住。
	# 注意顺序：先测"接下一段"（此时 _last_idle 与屏幕上的片段一致），
	# 再手动调 _pick_idle_clip() 测轮换规则 —— 手动调用不播动画，会让两者不同步。
	var first: StringName = _anim()
	_check(_nut.visual._once_action == first,
		"待机走一次性播放 + 回调（once=%s）" % _nut.visual._once_action)
	_check(_nut.visual._art_ap != null
		and _nut.visual._art_ap.get_animation(first).loop_mode == Animation.LOOP_NONE,
		"待机片段被设成不循环（loop_mode=0，否则等不到回调）")
	_nut._on_idle_clip_finished()
	await get_tree().physics_frame
	await get_tree().physics_frame
	var second: StringName = _anim()
	_check(second != first and (second == &"idle" or second == &"idle2"),
		"待机播完自动接下一段（%s → %s）" % [first, second])
	var a: StringName = _nut._pick_idle_clip()
	var b: StringName = _nut._pick_idle_clip()
	var c: StringName = _nut._pick_idle_clip()
	_check(a != b and b != c and (a == &"idle" or a == &"idle2"),
		"0 档待机在 idle / idle2 之间轮流（%s → %s → %s，不连着同一个）" % [a, b, c])

	# ---------- 3. 4 个损伤点 ----------
	_hit(900.0)      # 3000 → 2100 = 70%
	_check(_nut.stage == 1 and _anim() == &"damage",
		"70%% → 1 档播 damage（档 %d / 动画 %s）" % [_nut.stage, _anim()])
	_hit(700.0)      # 2100 → 1400 ≈ 46.7%
	_check(_nut.stage == 2 and _anim() == &"damage2",
		"46%% → 2 档播 damage2（档 %d / 动画 %s）" % [_nut.stage, _anim()])
	_hit(800.0)      # 1400 → 600 = 20%
	_check(_nut.stage == 3 and _anim() == &"damage3",
		"20%% → 3 档播 damage3（档 %d / 动画 %s）" % [_nut.stage, _anim()])
	_hit(300.0)      # 600 → 300 = 10%，仍是最后一档
	_check(_nut.stage == 3, "档位只进不退（10%% 仍是 3 档，实际 %d）" % _nut.stage)

	# ---------- 4. 开大：装铁甲 ----------
	# 没有输出的植物，正片时长 = 一遍循环片段（按片段算，不写死）。
	# `plantfood_on` 是独立的起手阶段，不进正片计时；off 不播。
	var on_len: float = _nut.visual.action_length(&"plantfood_on")
	var food_len: float = _nut.visual.action_length(&"plantfood")
	# off 不播（会把头盔精灵写不可见），所以玩家看到的总时长 = on + 一遍循环片段
	var want_len: float = on_len + food_len
	_check(absf(_nut._plantfood_duration() - maxf(0.2, food_len)) < 0.01,
		"大招正片时长 = 循环片段（%.2f = max(0.2, %.2f)，on %.2f 另算）" % [
			_nut._plantfood_duration(), food_len, on_len])
	_ctx.set_speed(4.0)
	var t0: float = _ctx.clock.time
	var ok_pf: bool = _nut.activate_plantfood()
	_check(ok_pf, "坚果能吃叶绿素（没有输出组件也能开大）")
	_check(_nut.armor.has_layer(&"wallnut_armor") and is_equal_approx(_nut.armor.layer_hp(&"wallnut_armor"), 3000.0),
		"开大装上 3000 铁甲（实际 %.0f）" % _nut.armor.layer_hp(&"wallnut_armor"))
	_check(_nut.armor.stage_of(&"wallnut_armor") == 0, "装甲 0 档（完好头盔）")
	var norm: Node2D = _armor_part(&"wallnut_armor_norm")
	var d1: Node2D = _armor_part(&"wallnut_armor_damage_01")
	var d2: Node2D = _armor_part(&"wallnut_armor_damage_02")
	_check(norm != null and norm.visible and d1 != null and not d1.visible
		and d2 != null and not d2.visible,
		"头盔容器：norm 显示 / damage_01、02 隐藏")
	_check(_nut._pf_loop_anim() == &"plantfood", "0 档装甲的大招循环是 plantfood")
	_check(is_equal_approx(_nut.health.hp, 3000.0), "开大回满本体血（实际 %.0f）" % _nut.health.hp)

	# 按帧等（不用 0.05s 轮询：4 倍速下一次轮询就跨掉 0.2 逻辑秒，会把"总时长"测长）
	# 同时逐帧盯头盔：整个大招期间一帧都不能消失（off 片段会把它写 false）。
	var helmet: Sprite2D = _nut.get_node_or_null(
		"Point/anim/wallnut_armor_norm/wallnut_plantfood_armor_01") as Sprite2D
	var blink: bool = false
	var pf_frames: int = 0
	while _nut.plantfood_active and pf_frames < 600:
		if helmet == null or not helmet.is_visible_in_tree():
			blink = true
		await get_tree().process_frame
		pf_frames += 1
	var pf_done: bool = not _nut.plantfood_active
	_check(pf_done, "大招按期收尾")
	_check(helmet != null and not blink, "整个大招期间头盔一帧都没闪没（%d 帧）" % pf_frames)
	var elapsed: float = _ctx.clock.time - t0
	_check(absf(elapsed - want_len) < 0.2,
		"大招总时长 = on + plantfood（off 不播，实测 %.2f / 期望 %.2f）" % [elapsed, want_len])
	_check(_nut.armor.has_layer(&"wallnut_armor"), "大招结束装甲留着（常驻到被打碎）")
	_check(_nut.stage == 0 and (_anim() == &"idle" or _anim() == &"idle2"),
		"回满血后回到 0 档待机（档 %d / 动画 %s）" % [_nut.stage, _anim()])

	# ---------- 5. 装甲挡刀 + 三档头盔 ----------
	_ctx.set_speed(1.0)
	_hit(1200.0)     # 装甲 3000 → 1800 = 60%
	var body_hp: float = _nut.health.hp
	_check(is_equal_approx(body_hp, 3000.0),
		"装甲在时本体不掉血（本体 %.0f）" % body_hp)
	_check(_nut.armor.stage_of(&"wallnut_armor") == 1 and _nut._pf_loop_anim() == &"plantfood2",
		"装甲 60% → 1 档（循环换成 plantfood2）")
	_check(d1.visible and not norm.visible and not d2.visible,
		"1 档头盔容器：damage_01 显示 / norm、02 隐藏")
	_hit(900.0)      # 1800 → 900 = 30%
	_check(_nut.armor.stage_of(&"wallnut_armor") == 2 and _nut._pf_loop_anim() == &"plantfood3",
		"装甲 30% → 2 档（循环换成 plantfood3）")
	_check(d2.visible and not norm.visible and not d1.visible,
		"2 档头盔容器：damage_02 显示 / norm、01 隐藏")
	_hit(900.0)      # 900 → 0：装甲碎
	_check(not _nut.armor.has_layer(&"wallnut_armor"),
		"装甲打光后从身上移除")
	_check(not norm.visible and not d1.visible and not d2.visible, "碎甲后三个头盔容器都隐藏")
	_check(is_equal_approx(_nut.health.hp, 3000.0),
		"碎甲这一击不溢出到本体（本体 %.0f）" % _nut.health.hp)

	# ---------- 6. 碎甲后回到本体档位 ----------
	_hit(900.0)      # 3000 → 2100 = 70%
	_check(_nut.stage == 1 and _anim() == &"damage",
		"碎甲后本体重新按比例掉档（档 %d / 动画 %s）" % [_nut.stage, _anim()])

	# ---------- 7. 卡片 ----------
	# 价格 50 是规格；冷却属于"手感调参"，只断言"表 → 定义一致"，不写死秒数。
	var card: CardDefinition = GameData.get_card_for_plant(&"wallnut")
	var card_row: Dictionary = _row_of(DataPacks.CARDS, &"wallnut")
	_check(card != null and card.sun_cost == 50 and not card_row.is_empty()
		and is_equal_approx(card.recharge, float(card_row["recharge"])),
		"坚果卡：50 阳光 / 冷却与表一致（%.0f 秒）" % (card.recharge if card else -1.0))
	_check(CardArt.icon_for(&"wallnut") != null, "卡面图标已登记（wallnut.png）")

	# ---------- 8. 手持虚影（真预制体实例，最容易在新组件上翻车） ----------
	_battle.select_seed(&"wallnut")
	await get_tree().process_frame
	var pv: PlantPreview = _battle.plant_preview
	_check(pv != null and pv.current_id == &"wallnut" and pv.preview_node is Wallnut,
		"手持坚果有半透明虚影（真预制体实例，不抢格不注册）")
	_battle.select_seed(&"wallnut")   # 收回手持


func _row_of(packs: Array[GDScript], id: StringName) -> Dictionary:
	for p in packs:
		var r: Dictionary = p.call("get_row", id)
		if not r.is_empty():
			return r
	return {}


func _finish() -> void:
	set_process(false)
	print("=== 坚果回归 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	get_tree().quit(0 if _fail.is_empty() else 1)
