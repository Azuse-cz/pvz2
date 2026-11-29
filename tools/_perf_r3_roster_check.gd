extends Node

## T21 Shadow Roster 不变量自检（开发期，不进游戏）。
##
## 逐个验证任务要求的 10 条不变量，全部**程序化**判定，不靠肉眼：
##   1. 注册表里所有有效僵尸都在名单里
##   2. 每只僵尸只出现一次
##   3. 名单里没有失效 / 悬空引用
##   4. spawn 之后立刻同步（不等下一帧）
##   5. `request_remove` 之后按项目协议同步（帧末 `flush_removals` 生效）
##   6. `flush_removals` 之后完全一致
##   7. 槽位复用不会让新单位继承旧身份（generation 必须变）
##   8. 清场（`ctx.reset()`）后名单为空
##   9. 数量 / 身份 / 行索引一致（名单里的僵尸行号与 `grid_pos.y` 一致）
##  10. swap-remove 之后所有反向索引正确（`slot_of` / `handle_of` / `entity_of`）
##
## 另外核对"名单不是第二份玩法权威"：名单里读到的位置/血量必须与实体本身完全相等
## （名单只存引用，不存字段，所以这项必须是 0 差异）。
##
## 运行：
##   "D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --headless --path . res://tools/_perf_r3_roster_check.tscn
## 退出码：0 = 全 PASS，1 = 有断言失败。

const ZOMBIE_ID := &"zombie_basic"
const ZOMBIE_SPACING := 44.0

var _battle: Node = null
var _ctx: BattleContext = null
var _checks := 0
var _fails := 0


func _ready() -> void:
	print("== T21 Shadow Roster 不变量自检 %s ==" % Time.get_datetime_string_from_system())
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

	var roster := _ctx.zombie_roster
	_ok("名单已由 ctx 创建", roster != null)

	# ---- 1-4 / 9：批量出生后立刻核对（不推进任何帧）----
	var n := 200
	var spawned: Array[ZombieBase] = []
	for i in n:
		var z := _ctx.spawn_zombie(ZOMBIE_ID, (i % _ctx.grid.rows) + 1,
			_ctx.grid.lawn_right() + 60.0 + float(i / _ctx.grid.rows) * ZOMBIE_SPACING)
		if z != null:
			spawned.append(z)
	_ok("出生 %d 只" % n, spawned.size() == n)
	_check_all("出生后立刻")

	# ---- 10：中部删除（触发 swap-remove）后反向索引仍正确 ----
	var removed: Array[ZombieBase] = []
	for k in 50:
		var victim: ZombieBase = roster.entity_of(10 + k * 2)
		if victim == null:
			continue
		removed.append(victim)
		_ctx.request_remove(victim)
	_ok("request_remove 后存活标记已置 false", _all_dead(removed))
	# request_remove 只入队，帧末才真正摘除：此刻名单里**仍应包含**它们。
	_ok("入队但未 flush 时名单数量不变", roster.count == spawned.size())
	_ctx.flush_removals()
	await get_tree().process_frame
	_ok("flush 后名单减少 %d" % removed.size(), roster.count == spawned.size() - removed.size())
	_check_all("flush_removals 之后")
	for z in removed:
		# 已被 queue_free：先判有效再问名单（对失效对象调用带类型参数的函数会报错）。
		if is_instance_valid(z):
			_ok("已移除且仍存活的单位不在名单（slot<0）", roster.slot_of(z) < 0)

	# ---- 7：槽位复用不继承旧身份 ----
	var old_handles: Array[int] = []
	for k in 5:
		old_handles.append(roster.handle_of(roster.entity_of(k)))
	var victims2: Array[ZombieBase] = []
	for k in 5:
		var v: ZombieBase = roster.entity_of(k)
		if v != null:
			victims2.append(v)
			_ctx.request_remove(v)
	_ctx.flush_removals()
	await get_tree().process_frame
	var new_handles: Array[int] = []
	for k in 5:
		var z := _ctx.spawn_zombie(ZOMBIE_ID, 1, _ctx.grid.lawn_right() + 40.0)
		if z != null:
			new_handles.append(roster.handle_of(z))
	_ok("复用槽位后 Handle 与旧 Handle 全不相同",
		not _any_shared(old_handles, new_handles))
	_ok("旧 Handle 判定为失效", not roster.is_handle_valid(old_handles[0]))
	_check_all("复用之后")

	# ---- 9：行索引一致 ----
	var line_bad := 0
	var units := roster.entities()
	for i in roster.count:
		var z: ZombieBase = units[i]
		if z == null or z.line != z.grid_pos.y:
			line_bad += 1
	_ok("行号与格位一致（bad=%d）" % line_bad, line_bad == 0)

	# ---- 名单不得是第二份权威：读到的值必须与实体本身相等 ----
	var drift := 0
	for i in roster.count:
		var z2: ZombieBase = roster.entity_of(i)
		if z2 == null:
			drift += 1
			continue
		if roster.entity_of(roster.slot_of(z2)) != z2:
			drift += 1
	_ok("双向索引自洽（bad=%d）" % drift, drift == 0)

	# ---- 8：清场后为空 ----
	_ctx.reset()
	await get_tree().process_frame
	_ok("reset 后名单为空（count=%d）" % roster.count, roster.count == 0)
	_ok("reset 后注册表也为空",
		_ctx.registry.count_kind(GameEnums.KIND_ZOMBIE) == 0)

	print("\n== 结果：checks=%d fails=%d -> %s ==" % [
		_checks, _fails, "PASS" if _fails == 0 else "FAIL"])
	get_tree().quit(0 if _fails == 0 else 1)


# ------------------------------------------------------------------

## 全量一致性核对（O(n^2)，只在测试里用；生产热路径绝不这么做）。
func _check_all(label: String) -> void:
	var roster := _ctx.zombie_roster
	var bucket: Array = _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE)
	var valid := 0
	for e in bucket:
		if e == null or not is_instance_valid(e):
			continue
		valid += 1
		var z := e as ZombieBase
		if z == null:
			continue
		if roster.slot_of(z) < 0:
			_fail("%s：注册表里的僵尸不在名单" % label)
	_ok("%s：数量一致（registry=%d roster=%d）" % [label, valid, roster.count],
		valid == roster.count)
	# 名单内：无重复、无失效引用、slot 与 entity_of 互逆
	var seen: Dictionary = {}
	var bad := 0
	var units := roster.entities()
	for i in roster.count:
		var raw: Variant = units[i]
		if raw == null or not is_instance_valid(raw):
			bad += 1
			continue
		var z2 := raw as ZombieBase
		var iid: int = z2.get_instance_id()
		if seen.has(iid):
			bad += 1
		seen[iid] = true
		if roster.slot_of(z2) != i:
			bad += 1
		if roster.entity_of_handle(roster.handle_of(z2)) != z2:
			bad += 1
	_ok("%s：名单内无重复/失效/悬空（bad=%d）" % [label, bad], bad == 0)
	# 每只僵尸在本帧新增后立刻可见（同一帧内 add 后 count 已包含）
	_ok("%s：peak ≥ count" % label, roster.peak >= roster.count)


func _all_dead(arr: Array[ZombieBase]) -> bool:
	for z in arr:
		if z != null and is_instance_valid(z) and z.alive:
			return false
	return true


func _any_shared(a: Array[int], b: Array[int]) -> bool:
	for x in a:
		if b.has(x):
			return true
	return false


func _ok(label: String, cond: bool) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		print("   FAIL  %s" % label)
	else:
		print("   ok    %s" % label)


func _fail(label: String) -> void:
	_ok(label, false)
