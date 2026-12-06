extends Node

## M1 前置证明探针（开发期，只读不改）。
##
## 回答三个"能不能用局部坐标"的问题，全部**现场断言**，不靠推断：
##   1. `ctx.entity_root` 的变换是不是恒等（否则 `global_position != position`）；
##   2. 实体根节点（`ZombieBase`）与 entity_root 之间有没有中间节点引入变换；
##   3. 一只真实僵尸的 `global_position` 与 `position` 在**移动之后**是否仍然逐位相同。
##
## 只有三条全 PASS，才允许在热路径用 `position.x` 代替 `global_position.x`。
## 运行：res://tools/_perf_m1_check.tscn

var _ok := 0
var _bad := 0


func _check(cond: bool, label: String) -> void:
	if cond:
		_ok += 1
		print("  PASS  %s" % label)
	else:
		_bad += 1
		print("  FAIL  %s" % label)


func _ready() -> void:
	print("== M1 前置证明 %s ==" % Time.get_datetime_string_from_system())
	var battle: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(battle)
	await get_tree().process_frame
	var ctx: BattleContext = battle.ctx
	battle.start_battle([&"sunflower"] as Array[StringName])
	await get_tree().process_frame

	var er: Node2D = ctx.entity_root
	print("  entity_root=%s transform=%s position=%s scale=%s" % [
		er.name, str(er.transform), str(er.position), str(er.scale)])
	_check(er.transform.is_equal_approx(Transform2D.IDENTITY),
		"entity_root.transform == IDENTITY")
	_check(er.get_parent() is Node2D and (er.get_parent() as Node2D).transform.is_equal_approx(Transform2D.IDENTITY),
		"entity_root 的父节点（Battle）变换 == IDENTITY")

	# 放 6 只僵尸，跑 40 tick 让它们真的移动，再比对坐标。
	for i in 6:
		ctx.spawn_zombie(&"zombie_basic", (i % 5) + 1, ctx.grid.lawn_right() + 200.0 + float(i) * 44.0)
	await get_tree().process_frame
	for i in 40:
		ctx._physics_process(1.0 / 60.0)

	var bad_eq := 0
	var bad_parent := 0
	var n := 0
	for e in ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE):
		var z := e as ZombieBase
		if z == null or not is_instance_valid(z):
			continue
		n += 1
		if z.position != z.global_position:
			bad_eq += 1
			print("     不一致 %s position=%s global=%s" % [z.name, str(z.position), str(z.global_position)])
		if z.get_parent() != er:
			bad_parent += 1
			print("     中间节点 %s parent=%s" % [z.name, z.get_parent().name])
	_check(n >= 6, "采样到 %d 只僵尸" % n)
	_check(bad_parent == 0, "全部僵尸的父节点就是 entity_root（%d 例外）" % bad_parent)
	_check(bad_eq == 0, "移动 40 tick 后 position == global_position（%d 例外）" % bad_eq)

	print("\n=== %d/%d ===" % [_ok, _ok + _bad])
	get_tree().quit(0 if _bad == 0 else 1)
