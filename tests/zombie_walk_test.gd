extends Node

## 僵尸「确实在前进」回归（**补一个真实空档**）。
##
## 为什么需要它：`tests/` 里原来没有任何用例断言"僵尸走了一段之后 x 变小、格位前移、
## 动画帧推进"。`tests/smoke_test.gd:80` 明确写了"不是量位移（headless 时序不稳）"，
## 走位回归全靠 `tools/` 下的对拍探针。而本项目真实发生过一次"只播动画、人不动"的故障
## （`ground_jump_threshold` 没跟着逻辑步长放，正常步幅被当成循环回跳丢掉，
## 见 `docs/reports/WOC_MIGRATION_20261129.md` §2.2）。
##
## 本用例只断言**单调、可判定的三件事**，不做像素级比对（headless 下时序仍不稳）：
##   1. 位置：跑 N tick 后 x 必须变小，且位移落在合理区间（不是 0，也不是瞬移）；
##   2. 格位：至少跨过一次格，且 `grid_pos.x` 与 `grid.cell_at(位置)` 一致；
##   3. 动画：`_sa_time` 在前进、帧号出现过变化。
##
## 运行：res://tests/zombie_walk_test.tscn

const ZOMBIE_ID := &"zombie_basic"
## 跑 3 **秒**（按当前逻辑步长换算 tick）。**不要写死 tick 数**：逻辑步长从 30 Hz 改到
## 60 Hz 时，写死的 90 会让"3 秒前进约 139 px"的判定悄悄变成只跑 1.5 秒。
const SECONDS := 3.0
const MAX_SPEED_PX_S := 400.0  # 合理上限：数据 44px/s × 草坪外 2× × walk_scale 5 的保守上界

var _ctx: BattleContext = null
var _ok := 0
var _bad := 0
## 本次运行的 tick 数 = `SECONDS × 逻辑步长`（在 `_ready()` 里现算）。
var _ticks := 0


func _check(cond: bool, label: String) -> void:
	if cond:
		_ok += 1
		print("  PASS  %s" % label)
	else:
		_bad += 1
		print("  FAIL  %s" % label)


func _ready() -> void:
	print("== 僵尸前进回归 ==")
	var battle: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(battle)
	await get_tree().process_frame
	_ctx = battle.ctx
	battle.start_battle([&"sunflower"] as Array[StringName])
	await get_tree().process_frame
	battle.set_process(false)
	_ctx.set_physics_process(false)

	var dt: float = 1.0 / float(Engine.physics_ticks_per_second)
	_ticks = maxi(1, int(roundf(SECONDS * float(Engine.physics_ticks_per_second))))
	# 固定随机种子：`EntityFactory._jitter()` 用全局 `randf_range` 抽 0.95~1.05 的
	# 演出速率，不固定的话每次跑的起点位置/速度都会差一点。
	seed(777)
	# **必须先清掉预置植物**：`level_1.json` 的 `pre_plants` 现在铺满 45 格
	# （见 `docs/PROJECT_STATE.md` §4 的既有红项），僵尸一出生就会撞上向日葵切成 eat、
	# `moving=false`、位置不动 —— 那测的就不是"走"了。
	for e in _ctx.registry.all().duplicate():
		if e is PlantBase and is_instance_valid(e):
			_ctx._destroy(e)
	_ctx.board.clear()
	await get_tree().process_frame
	# 放在草坪中段、本行没有植物的地方，保证是纯 walk（不会切 eat 停下）。
	var line := 3
	var start_x: float = _ctx.grid.lawn_left() + _ctx.grid.cell_size.x * 6.5
	var z: ZombieBase = _ctx.spawn_zombie(ZOMBIE_ID, line, start_x)
	_check(z != null, "僵尸生成成功")
	if z == null:
		_finish()
		return
	# 预热：让 GPU attach / 变体位 / 步幅标定起步。
	for i in 4:
		_ctx._physics_process(dt)

	var x0: float = z.position.x
	var t0: float = z.visual._sa_time
	var t_max: float = t0
	var cell0: int = z.grid_pos.x
	var seen_frame: Dictionary = {}
	seen_frame[z.visual._sa_frame] = true
	var min_x: float = x0
	for i in _ticks:
		_ctx._physics_process(dt)
		min_x = minf(min_x, z.position.x)
		t_max = maxf(t_max, z.visual._sa_time)
		seen_frame[z.visual._sa_frame] = true

	var x1: float = z.position.x
	var moved: float = x0 - x1
	var seconds: float = float(_ticks) / float(Engine.physics_ticks_per_second)
	var speed: float = moved / seconds
	var cell1: int = z.grid_pos.x
	var cell_now: int = _ctx.grid.cell_at(z.position).x

	_check(not z.is_removed, "跑完 %d tick 僵尸没被回收" % _ticks)
	_check(z.alive, "僵尸仍然存活（没在草坪中段死掉）")
	_check(moved > 1.0, "位置确实前进了：%.2f px（x %.1f → %.1f）" % [moved, x0, x1])
	_check(speed < MAX_SPEED_PX_S, "前进速度在合理上界内：%.1f px/s < %.0f" % [speed, MAX_SPEED_PX_S])
	_check(cell1 < cell0, "格位前移：第 %d 列 → 第 %d 列" % [cell0, cell1])
	_check(cell_now == cell1, "grid_pos.x 与世界坐标反推一致（%d == %d）" % [cell1, cell_now])
	# **不能断言"结束时 `_sa_time` 比开始时大"**：30 Hz 下 90 tick 正好 3 秒，
	# 等于 walk 的一个完整循环，`_sa_time` 会被 `fmod(_sa_len)` 回绕到接近 0
	# （实测 0.129 → 0.029 是正常现象，不是没推进）。看**峰值**才稳。
	_check(t_max > t0, "动画时钟在推进：起始 %.3f → 峰值 %.3f s" % [t0, t_max])
	_check(seen_frame.size() >= 3, "动画帧号确实在变（观察到 %d 个不同帧）" % seen_frame.size())
	_check(min_x >= x1 - 1.0, "位置单调：没有出现中途回弹到起点右侧（min=%.1f, end=%.1f）" % [min_x, x1])

	_finish()


func _finish() -> void:
	print("\n=== %d/%d ===" % [_ok, _ok + _bad])
	get_tree().quit(0 if _bad == 0 else 1)
