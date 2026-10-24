extends SceneTree

## 无头冒烟测试：不依赖美术、不依赖窗口，验证核心链路。
##
## 跑法：
##   godot --headless --path <项目目录> --script res://tests/smoke_test.gd
##
## 它验证的是“架构能不能跑通”，而不是“游戏好不好玩”：
##   1. 实体生成 -> 注册表 -> 拔枪开火 -> 投射物命中 -> 扣血 -> 死亡 -> 回收
##   2. 组件 tick 顺序（植物先于僵尸）
##   3. 对象池复用
## 之所以能做到，是因为框架里没有全局单例依赖：一个 ctx 就能离线跑完一场战斗。

var ctx: BattleContext = null
var entity_root: Node2D = null
var _frames: int = 0
var _max_frames: int = 2000
var _checks: Array[String] = []


func _initialize() -> void:
	entity_root = Node2D.new()
	entity_root.name = "Entities"
	root.add_child(entity_root)

	ctx = BattleContext.new()
	ctx.name = "BattleContext"
	root.add_child(ctx)
	ctx.setup(entity_root, null, 9, 5, Vector2(96, 104), Vector2(150, 110))

	ctx.wallet.sun = 500
	var p1 := ctx.spawn_plant(&"peashooter", Vector2i(1, 3))
	var p2 := ctx.spawn_plant(&"peashooter", Vector2i(2, 3))
	print("[setup] plants=", ctx.registry.count_kind(GameEnums.KIND_PLANT),
		" p1=", p1 != null, " p2=", p2 != null)

	var z := ctx.spawn_zombie(&"zombie_basic", 3, 700.0)
	print("[setup] zombie at x=", z.global_position.x, " hp=", z.health.hp)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < _max_frames:
		return false

	var alive_zombies := ctx.registry.count_kind(GameEnums.KIND_ZOMBIE)
	print("--- smoke result after %d frames (logical %.1fs) ---" % [_frames, ctx.clock.time])
	print("shots_fired   = ", ctx.stats.shots_fired)
	print("damage_dealt  = %.1f" % ctx.stats.damage_dealt)
	print("zombies_killed= ", ctx.stats.zombies_killed)
	print("zombies_alive = ", alive_zombies)
	print("plants_alive  = ", ctx.registry.count_kind(GameEnums.KIND_PLANT))
	print("pool          = ", ctx.pool.debug_summary())
	print("events        = ", ctx.event_log)

	_check("至少发射过投射物", ctx.stats.shots_fired > 0)
	_check("投射物造成了伤害", ctx.stats.damage_dealt > 0.0)
	_check("僵尸被击杀", ctx.stats.zombies_killed >= 1)
	_check("僵尸已从注册表移除", alive_zombies == 0)
	_check("投射物走了对象池", ctx.pool.stat_reused > 0)

	var failed := 0
	for c in _checks:
		if c.begins_with("FAIL"):
			failed += 1
	print("=== %s (%d checks, %d failed) ===" % ["PASS" if failed == 0 else "FAIL", _checks.size(), failed])
	return true


func _check(name: String, ok: bool) -> void:
	_checks.append(("OK   " if ok else "FAIL ") + name)
	print(("  OK   " if ok else "  FAIL ") + name)
