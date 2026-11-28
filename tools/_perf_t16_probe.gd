extends Node

## T11 / T16 支撑探针（开发期）：把"每单位每 tick 被重复调用的小函数"单独计价。
##
## 目的：`ent _on_tick` 与 `vis 动画时钟` 两个分段里都有一串"看起来只有一次属性读"的函数，
## 只有把单次调用成本测出来，才能判断该不该动它们。
##
## 运行（开窗口，保证和压测同一条渲染路径）：
##   "D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --path . res://tools/_perf_t16_probe.tscn
##
## 每项 20 万次调用，报 µs/次；再按"每单位每 tick 调 2 次 × 1000 单位"折算 ms/tick。

const N := 200000
const UNITS := 1000
const CALLS_PER_TICK := 2.0

var _battle: Node = null
var _ctx: BattleContext = null
var _sink: float = 0.0


func _ready() -> void:
	Engine.max_fps = 0
	print("== T11/T16 调用成本探针 %s ==" % Time.get_datetime_string_from_system())
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_battle.start_battle([&"sunflower"] as Array[StringName])
	await get_tree().process_frame
	_battle.set_process(false)
	_ctx.set_physics_process(false)
	for i in 10:
		await get_tree().process_frame

	var z: ZombieBase = null
	for e in _ctx.registry.bucket_of(GameEnums.KIND_ZOMBIE):
		z = e as ZombieBase
		break
	if z == null:
		z = _ctx.spawn_zombie(&"zombie_basic", 3, _ctx.grid.lawn_right() + 80.0) as ZombieBase
	for i in 2:
		await get_tree().process_frame
	if z == null or z.buffs == null:
		print("   BLOCKED：拿不到带 buff 组件的僵尸")
		get_tree().quit(2)
		return

	print("   僵尸=%s buffs=%d 节点=%d" % [z.name, z.buffs._buffs.size(), z.get_child_count()])
	print("\n---- 无 buff（压测的真实状态）----")
	_bench("clock.speed 直接读（T11 目标）", func() -> void: _sink += float(z.ctx.clock.speed))
	_bench("motion_rate()", func() -> void: _sink += z.motion_rate())
	_bench("buffs.move_multiplier()", func() -> void: _sink += z.buffs.move_multiplier())
	_bench("chart.state_time_scale()", func() -> void: _sink += z.chart.state_time_scale())
	_bench("visual.motion_scale()", func() -> void: _sink += z.visual.motion_scale())
	_bench("visual._current_speed()", func() -> void: _sink += z.visual._current_speed())
	_bench("move._vis()（T12 目标）", func() -> void: _sink += 1.0 if z.move._vis() != null else 0.0)
	_bench("host.get_component(visual)", func() -> void: _sink += 1.0 if z.get_component(&"visual") != null else 0.0)
	_bench("is_chilled()（T14）", func() -> void: _sink += 1.0 if z.is_chilled() else 0.0)
	_bench("sprite.modulate 读（T14）", func() -> void: _sink += z.visual.sprite.modulate.r)
	_bench("is_instance_valid(z)（T15）", func() -> void: _sink += 1.0 if is_instance_valid(z) else 0.0)

	print("\n---- 1 个减速 buff（0.5×）----")
	z.buffs.apply_slow(0.5, 0.0, &"probe_slow")
	for i in 2:
		await get_tree().process_frame
	_bench("motion_rate()", func() -> void: _sink += z.motion_rate())
	_bench("buffs.move_multiplier()", func() -> void: _sink += z.buffs.move_multiplier())
	z.buffs.remove(&"probe_slow")

	print("\n---- 参考：空循环 ----")
	_bench("空 lambda 调用", func() -> void: _sink += 1.0)
	print("\n== done（sink=%.1f 仅用于防止被优化掉）==" % _sink)
	get_tree().quit(0)


func _bench(label: String, fn: Callable) -> void:
	for i in 2000:
		fn.call()
	var t0 := Time.get_ticks_usec()
	for i in N:
		fn.call()
	var us := float(Time.get_ticks_usec() - t0) / float(N)
	var per_tick := us * CALLS_PER_TICK * float(UNITS) / 1000.0
	print("   %-28s %7.3f us/call  → 折算 %5.2f ms/tick（%d 单位 × %.0f 次）" % [
		label, us, per_tick, UNITS, CALLS_PER_TICK])
