extends SceneTree

## C11.1 真实攻击链：正常状态机启动 attack，统计真实 fire/launch/Projectile。

var ctx: BattleContext
var pea: PlantBase
var ap: AnimationPlayer
var checks: Array = []
var frame := 0
var shots0 := 0
var attacks := 0
var t := 0.0


func _initialize() -> void:
	var er := Node2D.new(); root.add_child(er)
	ctx = BattleContext.new(); root.add_child(ctx)
	ctx.setup(er, null, 9, 5, Vector2(96, 104), Vector2(150, 110))
	ctx.wallet.sun = 500
	pea = ctx.spawn_plant(&"peashooter", Vector2i(1, 3))
	ctx.spawn_zombie(&"zombie_basic", 3, 900.0)
	ap = pea.get_node("Art/AnimationPlayer")
	shots0 = ctx.stats.shots_fired
	_check("Visual finds AP", pea.visual.get("_art_ap") == ap)


func _process(delta: float) -> bool:
	frame += 1
	if frame < 3:
		return false
	t += delta
	if attacks == 0 and t > 0.1:
		attacks = 1
		pea.chart.change(&"attack", true)
	elif attacks == 1 and t > 1.3:
		_check("first attack -> 1 shot", ctx.stats.shots_fired - shots0 == 1)
		_check("first attack projectile exists", ctx.registry.count_kind(GameEnums.KIND_PROJECTILE) >= 1)
		shots0 = ctx.stats.shots_fired
		attacks = 2
		t = 0.0
		pea.chart.change(&"attack", true)
	elif attacks == 2 and t > 1.3:
		_check("second attack -> 1 shot", ctx.stats.shots_fired - shots0 == 1)
		var failed := 0
		for c in checks:
			if not c[1]: failed += 1
		print("C11 FIRE: %s (%d checks, %d failed) shots=%d" % ["PASS" if failed == 0 else "FAIL", checks.size(), failed, ctx.stats.shots_fired])
		quit(0)
		return true
	return false


func _check(name: String, ok: bool) -> void:
	checks.append([name, ok])
	print(("OK   " if ok else "FAIL ") + name)
