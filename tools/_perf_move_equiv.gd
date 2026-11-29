extends Node

## T47 功能 A/B：用**同一段固定操作序列**给 Move 后端录轨迹，换后端后逐行 diff。
##
## 运行（开窗口，保证动画/GPU 路径一致）：
##   $env:MOVE_TRACE_TAG="array"; Godot_v4.7-stable_win64_console.exe --path . res://tools/_perf_move_equiv.tscn
## 输出：`user://move_trace_<tag>.txt` + 终端里的 sha256 与行数。
##
## 覆盖：地面采样位移、格位同步、动画切换/步幅标定、start/stop、减速 buff、
## 读报狂暴 scale_speed、击退、草坪外加速倍率。
##
## 确定性：所有单位的 `rate` / `visual.time_scale` 统一成 1.0（工厂的随机抖动会污染轨迹）；
## 其余随机（阳光产出等）不参与轨迹。

const FRAMES := 120
const DT := 1.0 / 60.0

var _battle: Node = null
var _ctx: BattleContext = null
var _basic: ZombieBase = null
var _basic2: ZombieBase = null
var _news: ZombieBase = null


func _ready() -> void:
	Engine.max_fps = 0
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_battle.start_battle([&"sunflower"] as Array[StringName])
	await get_tree().process_frame
	_battle.set_process(false)
	_ctx.set_physics_process(false)
	for i in 6:
		await get_tree().process_frame

	_ctx.clear_sun_drops()
	for e in _ctx.registry.all().duplicate():
		if e != null and is_instance_valid(e):
			_ctx._destroy(e)
	for i in 3:
		await get_tree().process_frame

	var pre: Array = _ctx.level.pre_plants if _ctx.level != null else []
	for entry in pre:
		if entry == null:
			continue
		_ctx.spawn_plant(entry.plant_id, entry.cell, false)
	var right: float = _ctx.grid.lawn_right()
	_basic = _ctx.spawn_zombie(&"zombie_basic", 3, right + 60.0) as ZombieBase
	_basic2 = _ctx.spawn_zombie(&"zombie_basic", 4, right + 160.0) as ZombieBase
	_news = _ctx.spawn_zombie(&"zombie_newspaper", 3, right + 260.0) as ZombieBase
	for i in 3:
		await get_tree().process_frame
	if _basic == null or _basic2 == null or _news == null:
		print("BLOCKED：僵尸没生成")
		get_tree().quit(2)
		return

	# 去掉工厂随机抖动，保证两次运行的动画推进完全一致。
	_basic.rate = 1.0
	_basic.visual.time_scale = 1.0
	_basic2.rate = 1.0
	_basic2.visual.time_scale = 1.0
	_news.rate = 1.0
	_news.visual.time_scale = 1.0

	var tag: String = OS.get_environment("MOVE_TRACE_TAG") if OS.has_environment("MOVE_TRACE_TAG") else "trace"
	var lines: PackedStringArray = PackedStringArray()
	for f in FRAMES:
		_apply_ops(f)
		_ctx._physics_process(DT)
		_record(f, lines)

	var path: String = "user://move_trace_%s.txt" % tag
	var fa := FileAccess.open(path, FileAccess.WRITE)
	if fa == null:
		print("BLOCKED：写不了 %s" % path)
		get_tree().quit(2)
		return
	fa.store_string("\n".join(lines) + "\n")
	fa.close()

	var text: String = "\n".join(lines)
	print("== move trace tag=%s lines=%d sha256=%s ==" % [tag, lines.size(), text.sha256_text()])
	print("   文件：%s" % ProjectSettings.globalize_path(path))
	get_tree().quit(0)


func _apply_ops(f: int) -> void:
	match f:
		20:
			_basic.apply_slow(0.5, 3.0)
		40:
			_basic2.move.stop()
		55:
			_basic2.move.start()
		70:
			_news.move.scale_speed(2.0)
		90:
			_news.move.push(120.0)


func _record(f: int, lines: PackedStringArray) -> void:
	for z in [_basic, _basic2, _news]:
		var zb := z as ZombieBase
		if zb == null or not is_instance_valid(zb):
			continue
		var v := zb.visual
		lines.append("%03d %s x=%.6f y=%.6f cell=%d moving=%d aspeed=%.6f walk=%.6f boost=%.6f anim=%s" % [
			f, String(zb.data.id),
			zb.global_position.x, zb.global_position.y, zb.grid_pos.x,
			1 if zb.move.moving else 0,
			zb.move.actual_speed_px,
			v.walk_scale, v.speed_boost, String(v.current_anim_name)])
