extends Node

## Temporary probe: measure per-render-frame motion cadence + frame pacing in a normal
## battle (45 plants + zombies + falling sun). Run with and without GPU_NO_POSE.
##   $env:POSE_OFF="1"  → GpuUnitAnim.pose_blend_enabled = false
##   "D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --path . res://tools/_tmp_cadence.tscn

const FRAMES := 300


func _ready() -> void:
	if OS.has_environment("POSE_OFF"):
		GpuUnitAnim.pose_blend_enabled = false
	var battle: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(battle)
	await get_tree().process_frame
	var ctx: BattleContext = battle.ctx
	battle.start_battle([&"sunflower"] as Array[StringName])
	await get_tree().process_frame
	seed(777)
	for e in ctx.registry.all().duplicate():
		if e is PlantBase and is_instance_valid(e):
			ctx._destroy(e)
	ctx.board.clear()
	await get_tree().process_frame
	var cols: int = ctx.grid.columns
	var rows: int = ctx.grid.rows
	for r in rows:
		for c in range(1, cols + 1):
			ctx.spawn_plant(&"sunflower", Vector2i(c, r + 1), false)
	var right: float = ctx.grid.lawn_right()
	var zb: ZombieBase = ctx.spawn_zombie(&"zombie_basic", 3, right + 300.0)
	for i in 10:
		ctx.spawn_zombie(&"zombie_basic", (i % rows) + 1, right + 60.0 + float(i / rows) * 44.0)
	# 几颗自然掉落的阳光
	for i in 4:
		var sp := SunSpawn.new()
		sp.value = 25
		sp.mode = SunSpawn.Mode.FALL
		sp.from = Vector2(right - 120.0 - float(i) * 90.0, ctx.grid.lawn_top() + 40.0)
		sp.to = sp.from + Vector2(0.0, 200.0)
		ctx.spawn_sun(sp)
	await get_tree().physics_frame

	var suns: Array = ctx.sun_field.suns() if ctx.sun_field != null else []
	print("== cadence probe: pose=%s plants=%d zombies=%d suns=%d" % [
		str(GpuUnitAnim.pose_blend_enabled), ctx.registry.all().size(), 11, suns.size()])

	var prev_t := Time.get_ticks_usec()
	var dts: Array[float] = []
	var zb_prev := Vector2.INF
	var sun_prev := Vector2.INF
	var zb_steps: Array[float] = []
	var sun_steps: Array[float] = []
	var zb_zero := 0
	var sun_zero := 0
	for i in FRAMES:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		dts.append(float(now - prev_t) / 1000.0)
		prev_t = now
		var u := zb.visual.gpu_ref as GpuUnitAnim.UnitRef
		if u != null and u.mm != null:
			var o: Vector2 = u.mm.get_instance_transform_2d(u.idx).origin
			if zb_prev.is_finite():
				var st := zb_prev.distance_to(o)
				zb_steps.append(st)
				if st < 0.01:
					zb_zero += 1
			zb_prev = o
		if suns.size() > 0 and is_instance_valid(suns[0]):
			var sp2: Vector2 = (suns[0] as Node2D).global_position
			if sun_prev.is_finite():
				var st2 := sun_prev.distance_to(sp2)
				sun_steps.append(st2)
				if st2 < 0.01:
					sun_zero += 1
			sun_prev = sp2

	dts.sort()
	zb_steps.sort()
	sun_steps.sort()
	print("frame dt ms: p50=%.2f p95=%.2f max=%.2f" % [
		dts[int(dts.size() * 0.5)], dts[int(dts.size() * 0.95)], dts[-1]])
	if zb_steps.size() > 0:
		print("zombie instance step px: p50=%.2f p95=%.2f max=%.2f  zero-step frames=%d/%d" % [
			zb_steps[int(zb_steps.size() * 0.5)], zb_steps[int(zb_steps.size() * 0.95)],
			zb_steps[-1], zb_zero, zb_steps.size()])
	if sun_steps.size() > 0:
		print("sun node step px:       p50=%.2f p95=%.2f max=%.2f  zero-step frames=%d/%d" % [
			sun_steps[int(sun_steps.size() * 0.5)], sun_steps[int(sun_steps.size() * 0.95)],
			sun_steps[-1], sun_zero, sun_steps.size()])
	get_tree().quit(0)
