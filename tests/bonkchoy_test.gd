extends Node

## 菜问回归（headless，场景模式）：
##   godot --headless --path <项目> res://tests/bonkchoy_test.tscn
##
## 守的是近战这一套（判定形状 / 招式选择 / 命中结算 / 击退 / 范围大招）：
##   1. 数据对齐 Gardendless（0.3s 一拳、15 / 30、击退、5 阳光 150）
##   2. 判定范围**读 HitBox 矩形**，前 / 后 / 两侧三种朝向都能打到
##   3. 招式：前直拳 / 后直拳 / 前后各一拳 / 残血换上勾拳（并击退）
##   4. 待机 idle 1-3 随机轮流、不连着同一个
##   5. 开大 25 拳 × 60，一拳打上下三行；on / off 两段不出伤害（只有正片出拳）

var _battle: Node = null
var _ctx: BattleContext = null
var _nut: Bonkchoy = null
var _pass: Array[String] = []
var _fail: Array[String] = []


func _ready() -> void:
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	var picks: Array[StringName] = [&"peashooter", &"sunflower", &"bonkchoy"]
	_battle.start_battle(picks)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_nut = _ctx.spawn_plant(&"bonkchoy", Vector2i(5, 3), false) as Bonkchoy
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


## 等逻辑时间（按帧走，headless 下比 create_timer 稳）。
func _wait_frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## 等到某个条件成立或超时（返回是否成立）。
func _wait_until(pred: Callable, max_frames: int) -> bool:
	for i in max_frames:
		if pred.call():
			return true
		await get_tree().physics_frame
	return pred.call()


## 把测试区隔出来：停掉别的植物的开火 / 产出，并清掉在飞的弹体。
##
## 大招阶段断言"样本僵尸血量一动不动"，而关卡预置的豌豆射手会往同一行打豌豆，
## 外部伤害会污染这条断言（实测偶发 FAIL）。这里只关组件，不动场景结构。
func _isolate() -> void:
	for e in _ctx.registry.of_kind(GameEnums.KIND_PLANT):
		var p := e as PlantBase
		if p == null or p == _nut or not is_instance_valid(p):
			continue
		if p.fire != null:
			p.fire.enabled = false
		if p.produce != null:
			p.produce.enabled = false
	for e in _ctx.registry.of_kind(GameEnums.KIND_PROJECTILE):
		_ctx.request_remove(e)
	await _wait_frames(2)


func _clear_zombies() -> void:
	for e in _ctx.registry.of_kind(GameEnums.KIND_ZOMBIE):
		var z := e as ZombieBase
		if z != null and is_instance_valid(z):
			z.health.hp = 0.0
			z.begin_death()
	await _wait_frames(6)


func _run() -> void:
	if _nut == null:
		_check(false, "菜问能生成（数据 / prefab / 工厂链路通）")
		return
	var pd: PlantDefinition = GameData.get_plant(&"bonkchoy")
	_check(is_equal_approx(_nut.health.max_hp, 300.0),
		"本体 300 血（实际 %.0f）" % _nut.health.max_hp)
	_check(pd != null and is_equal_approx(pd.punch_interval, 0.3)
		and is_equal_approx(pd.punch_damage, 15.0)
		and is_equal_approx(pd.punch_damage_heavy, 30.0),
		"数值对齐 Gardendless：0.3 秒一拳 / 15 / 30")
	_check(_nut.punch != null, "预制体挂了 Punch 组件")
	if _nut.punch == null:
		return

	# ---------- 1. 判定形状来自 HitBox ----------
	var rect: Rect2 = _nut.punch.attack_rect()
	_check(rect.size.x > 0.0 and absf(rect.size.x - 656.0) < 1.0,
		"判定矩形读的是 HitBox 的 CollisionShape2D（宽 %.0f = 4 格）" % rect.size.x)

	# ---------- 2. 待机 idle 1-3 轮流 ----------
	# 2026-12-06：轮播从植物脚本搬到 `VisualComponent.idle_playlist`（避免绑定时机丢第一次调用），
	# 数据里的 idle_anims 就是唯一权威。
	var pool: Array[StringName] = [&"idle", &"idle2", &"idle3"]
	_check(_nut.visual.idle_playlist == pool,
		"待机列表来自数据表 idle_anims（%s）" % str(_nut.visual.idle_playlist))
	_check(_anim() in pool, "出生待机是 idle 系列（实际 %s）" % _anim())
	# 待机**不靠循环动画**：一段播完自动接下一段（这里等两次切换，验证会一直轮换）
	var first_anim: StringName = _anim()
	var switched: bool = await _wait_until(func() -> bool: return _anim() != first_anim, 200)
	_check(switched and _anim() in pool,
		"待机播完自动接下一段（%s → %s）" % [first_anim, _anim()])
	var second_anim: StringName = _anim()
	_check(await _wait_until(func() -> bool: return _anim() != second_anim, 200),
		"待机一直重复播放、不会停在同一段（%s → %s）" % [second_anim, _anim()])

	# ---------- 2.5 选卡展示：预览实例的待机要自己循环 ----------
	# 预览没有状态机（chart 没 start），所以它的动画由 GPU 图层的**渲染帧**推进
	# （`GpuUnitAnim._preview_step` → `VisualComponent.preview_advance`）——
	# 这就是 SeedPanel 展示台 / 手持虚影的真实路径（都要先 `bind_for_preview()`）。
	# 2026-12-06：植物删掉 AP 后，这条断言从"AP 在播"改成"帧号在前进"。
	var pv: PlantBase = GameData.get_plant(&"bonkchoy").prefab.instantiate() as PlantBase
	pv.set_meta(&"is_preview", true)
	pv.ctx = _ctx
	add_child(pv)
	await _wait_frames(2)
	var pv_vis: VisualComponent = pv.get_component(&"visual") as VisualComponent
	var idle_len: float = pv_vis.action_length(&"idle") if pv_vis != null else 1.0
	var f0 := _preview_frame(pv_vis)
	pv_vis.bind_for_preview()
	await _wait_frames(int((idle_len + 0.4) * 60.0))
	var f1 := _preview_frame(pv_vis)
	_check(pv_vis != null and pv_vis._gpu_attached and f1 >= 0.0 and f0 >= 0.0 and f1 != f0,
		"选卡展示的待机在动（%.1fs 片段播完不会定住：帧 %.1f → %.1f）" % [idle_len, f0, f1])
	pv.queue_free()
	await _wait_frames(2)

	# ---------- 3. 前方直拳 ----------
	var px: float = _nut.global_position.x
	var z1: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 3, px + 130.0)
	await _wait_frames(2)
	var hp0: float = z1.health.hp
	var hit := await _wait_until(func() -> bool: return z1 == null or z1.health.hp < hp0, 90)
	_check(hit and _nut.punch.last_anim == &"attack",
		"前方有人 → 播 attack（右直拳），造成伤害（%.0f → %.0f）" % [
			hp0, z1.health.hp if is_instance_valid(z1) else -1.0])
	_check(is_instance_valid(z1) and is_equal_approx(hp0 - z1.health.hp, 15.0),
		"直拳一下 15 点（实际 %.0f）" % (hp0 - z1.health.hp if is_instance_valid(z1) else -1.0))

	# ---------- 4. 后方直拳（把前面那只挪走） ----------
	z1.health.hp = 0.0
	z1.begin_death()
	await _wait_frames(8)
	var z2: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 3, px - 130.0)
	await _wait_frames(2)
	var hp2: float = z2.health.hp
	_check(await _wait_until(func() -> bool: return _nut.punch.last_anim == &"attack2", 60),
		"后方有人 → 播 attack2（左直拳）")
	# 命中在片段 45% 处结算，要等一会儿才掉血
	var back_hit: bool = await _wait_until(
		func() -> bool: return z2.health.hp < hp2, 60)
	_check(back_hit, "背后的僵尸同样挨打（%.0f → %.0f）" % [
		hp2, z2.health.hp if is_instance_valid(z2) else -1.0])

	# ---------- 5. 两侧都有 → 前后各一拳 ----------
	var z3: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 3, _nut.global_position.x + 140.0)
	await _wait_frames(2)
	var front0: float = z3.health.hp
	var rear0: float = z2.health.hp
	_check(await _wait_until(func() -> bool: return _nut.punch.last_anim == &"attack3", 60),
		"两侧都有 → 播 attack3（前后各一直拳）")
	var both_hit: bool = await _wait_until(
		func() -> bool: return z3.health.hp < front0 and z2.health.hp < rear0, 60)
	_check(both_hit, "attack3 同时打到前后两只（前 %.0f→%.0f / 后 %.0f→%.0f）" % [
		front0, z3.health.hp, rear0, z2.health.hp])
	_clear_zombies()

	# ---------- 6. 残血 → 上勾拳 + 击退 ----------
	var pushes0: int = _nut.punch.pushes
	var z4: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 3, _nut.global_position.x + 130.0)
	z4.health.hp = 20.0
	_check(await _wait_until(func() -> bool: return _nut.punch.last_anim == &"attack4", 60),
		"残血目标 → 换上勾拳 attack4")
	_check(await _wait_until(func() -> bool: return _nut.punch.pushes > pushes0, 60),
		"上勾拳把目标击退（击退次数 %d → %d）" % [pushes0, _nut.punch.pushes])
	await _wait_frames(6)
	_check(not is_instance_valid(z4) or not z4.alive, "上勾拳 30 点收掉残血目标")
	# 上勾拳致死的头：纵向空间被放宽（DropPiece.vertical_mult > 1）。
	var boosted: bool = false
	for drop_node in _ctx.entity_root.get_children():
		if drop_node is DropPiece and (drop_node as DropPiece).vertical_mult > 1.0:
			boosted = true
			break
	_check(boosted, "上勾拳打死的头飞得更高（vertical_mult > 1）")
	_clear_zombies()

	# ---------- 7. 击退本身：啃食中也能被推 ----------
	var z5: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 3, _nut.global_position.x + 160.0)
	await _wait_frames(2)
	z5.move.push(120.0)
	var x0: float = z5.global_position.x
	var moved := await _wait_until(func() -> bool: return z5.global_position.x > x0 + 80.0, 90)
	_check(moved, "击退把僵尸往右推（%.0f → %.0f）" % [x0, z5.global_position.x])
	_clear_zombies()

	# ---------- 8. 开大：25 拳 × 60，打上下三行 ----------
	await _isolate()
	var rows: Array[ZombieBase] = []
	for line in [2, 3, 4]:
		var z: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", line, _nut.global_position.x + 120.0)
		z.health.max_hp = 5000.0
		z.health.hp = 5000.0
		rows.append(z)
	await _wait_frames(2)
	var before: Array[float] = []
	for z in rows:
		before.append(z.health.hp)
	var area_hits: int = _nut.punch.punch_area(60.0, 1)
	_check(area_hits == 3, "范围一拳打到上下三行的 3 只僵尸（实际 %d）" % area_hits)
	var all_hit: bool = true
	for i in rows.size():
		if not is_equal_approx(before[i] - rows[i].health.hp, 60.0):
			all_hit = false
	_check(all_hit, "范围一拳对每只都是 60 点")

	# 阶段闸门：plantfood_on / plantfood_off 不出伤害，只有 plantfood 正片出拳。
	# （用户 2026-11-15：菜问在 on / off 状态下不掉血；所有这类大招只在 plantfood 触发行为）
	var pf_hp0: Array[float] = []
	for z in rows:
		pf_hp0.append(z.health.hp)
	_nut.activate_plantfood()
	_check(_nut.plantfood_active, "菜问能吃叶绿素（没有 fire/produce 也能开大）")
	_check(not _nut.punch.is_busy() and _nut.punch._impact_left < 0.0,
		"开大丢掉手里还没落的那一拳（没有挂在 on 阶段结算的普攻）")
	var on_frames: int = 0
	var on_clean: bool = true
	var on_silent: bool = true
	# 注意：`plantfood_on` 结束时回调会立刻进 FOOD 并打第一发，
	# 所以"一次都没输出"必须在**循环体内**（phase 仍是 ON 时）判断，退出后再读已经晚了。
	while on_frames < 90 and _nut._pf_phase == PlantBase.PfPhase.ON:
		for i in rows.size():
			if not is_equal_approx(rows[i].health.hp, pf_hp0[i]):
				on_clean = false
		if _nut.plantfood_shots_fired != 0:
			on_silent = false
		await get_tree().physics_frame
		on_frames += 1
	_check(on_frames > 0 and on_clean and on_silent,
		"plantfood_on 阶段不出手（%d 帧 / 血量未变 %s / 未输出 %s）" % [
			on_frames, on_clean, on_silent])
	var food_hit: bool = await _wait_until(func() -> bool:
		return not is_equal_approx(rows[0].health.hp, pf_hp0[0]), 240)
	_check(food_hit, "plantfood 正片开始出拳（第一行 %.0f → %.0f）" % [
		pf_hp0[0], rows[0].health.hp])
	var reached_off: bool = await _wait_until(
		func() -> bool: return _nut._pf_phase == PlantBase.PfPhase.OFF, 900)
	_check(reached_off, "正片走完进入 plantfood_off")
	var fired_at_off: int = _nut.plantfood_shots_fired
	var off_silent: bool = true
	var off_frames: int = 0
	while _nut.plantfood_active and off_frames < 240:
		# 收招阶段用"输出次数不再增长"判断（掉血可能是别的植物的弹体打的，
		# 只有 plantfood_shots_fired 能唯一指向菜问自己）。
		if _nut.plantfood_shots_fired != fired_at_off:
			off_silent = false
		await get_tree().physics_frame
		off_frames += 1
	_check(not _nut.plantfood_active, "大招按期收尾")
	_check(off_silent, "plantfood_off 阶段不再出手（%d 帧 / 输出停在 %d）" % [
		off_frames, _nut.plantfood_shots_fired])
	_clear_zombies()

	# ---------- 9. 卡片 ----------
	var card: CardDefinition = GameData.get_card_for_plant(&"bonkchoy")
	var row: Dictionary = _row_of(DataPacks.CARDS, &"bonkchoy")
	_check(card != null and card.sun_cost == 150 and not row.is_empty()
		and is_equal_approx(card.recharge, float(row["recharge"])),
		"菜问卡：150 阳光 / 冷却与表一致（%.0f 秒）" % (card.recharge if card else -1.0))


func _row_of(packs: Array[GDScript], id: StringName) -> Dictionary:
	for p in packs:
		var r: Dictionary = p.call("get_row", id)
		if not r.is_empty():
			return r
	return {}


func _finish() -> void:
	set_process(false)
	print("=== 菜问回归 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	get_tree().quit(0 if _fail.is_empty() else 1)


## 预览实例当前的实例帧号（拿不到返回 -1）。
func _preview_frame(v: VisualComponent) -> float:
	if v == null:
		return -1.0
	var u := v.gpu_ref as GpuUnitAnim.UnitRef
	return u.frame if u != null else -1.0
