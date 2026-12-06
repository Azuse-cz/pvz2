extends Node

## GPU 姿态插值覆盖回归（M9 扩展：**不进僵尸批**的单位）。
##
## 背景：M9 的姿态插值最初只实现在 `ZombieVisualBatch` 的 SoA 推进里 —— 只有
## standalone（删了 AP）且循环、无方法事件的僵尸吃到。植物与巨人僵尸走的是
## `VisualComponent._tick_gpu()` 的主推送，`push()` 原来写**整数帧**，
## 30 fps 烘焙数据在 60–144 fps 下每帧重复 2–5 次 → 一顿一顿。
##
## 现在 `push(..., pose_blend=true)` 写**浮点帧位置**（整数 = 帧号、小数 = blend），
## 渲染帧由 `GpuUnitAnim.write_pose_interpolated()` 调 `VisualComponent.pose_interpolate()` 补间。
##
## **为什么断言组件状态而不是 GPU 缓冲**：headless 的 dummy 渲染器下
## `MultiMesh.get_instance_custom_data()` / `get_instance_transform_2d()` 读回来全是
## 默认值（实测 `(0,0,0,1)` / 原点），所以这里断言 `UnitRef.frame`（= 真正写进实例的那个
## 值）与 `pose_frame_at()` / `pose_pos_at()`（写入前的纯计算），
## 并用"批内单位不被二次写"来守双重写入。
##
## 断言：
##   1. 菜问挂在 GPU 槽位、不在僵尸批、已登记姿态插值（**菜问是"非批单位"样本**）；
##      巨人僵尸与普通僵尸都走僵尸批（walk 循环 + 无方法事件 → 可批量）；
##   2. 物理 tick 写入的帧位置带小数（= shader 真能 blend）；
##   3. 渲染帧 alpha 0→1 改变菜问的插值结果，且局部帧号恒在本状态帧区间内（末帧夹取）；
##   4. 巨人僵尸的批内位置数组在推进；静止植物位置双缓冲不变；
##   5. 闪白掉批 → 交回慢路径 → 闪白结束重新进批；进僵尸批的普通僵尸不会被
##      `write_pose_interpolated()` 二次写。
##
## 运行：res://tests/gpu_pose_iv_test.tscn

const PLANT_ID := &"bonkchoy"
const GARG_ID := &"zombie_gargantuar"
const ZOMBIE_ID := &"zombie_basic"
const WARMUP := 6
const TICKS := 20

var _ctx: BattleContext = null
var _layer: GpuUnitAnim = null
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
	print("== GPU 姿态插值覆盖（菜问 / 巨人僵尸）==")
	var battle: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(battle)
	await get_tree().process_frame
	_ctx = battle.ctx
	battle.start_battle([&"sunflower"] as Array[StringName])
	await get_tree().process_frame
	battle.set_process(false)
	_ctx.set_physics_process(false)

	var dt: float = 1.0 / float(Engine.physics_ticks_per_second)
	seed(777)
	# 清掉 `level_1.json` 铺满的 45 格预置植物（否则植物格位被占、僵尸出生就切 eat）。
	for e in _ctx.registry.all().duplicate():
		if e is PlantBase and is_instance_valid(e):
			_ctx._destroy(e)
	_ctx.board.clear()
	await get_tree().process_frame

	var plant: PlantBase = _ctx.spawn_plant(PLANT_ID, Vector2i(3, 3), false)
	_check(plant != null, "菜问生成成功")
	var garg: ZombieBase = _ctx.spawn_zombie(GARG_ID, 2,
		_ctx.grid.lawn_left() + _ctx.grid.cell_size.x * 6.0)
	_check(garg != null, "巨人僵尸生成成功")
	var zombie: ZombieBase = _ctx.spawn_zombie(ZOMBIE_ID, 4,
		_ctx.grid.lawn_right() + 80.0)
	_check(zombie != null, "普通僵尸生成成功")
	if plant == null or garg == null or zombie == null:
		_finish()
		return

	for i in WARMUP:
		_ctx._physics_process(dt)

	_layer = _ctx.entity_root.get_node_or_null(GpuUnitAnim.LAYER_NAME) as GpuUnitAnim
	_check(_layer != null, "GPU 动画层已创建")

	var pv: VisualComponent = plant.visual
	var gv: VisualComponent = garg.visual
	var uv: VisualComponent = zombie.visual
	var pu := pv.gpu_ref as GpuUnitAnim.UnitRef
	var gu := gv.gpu_ref as GpuUnitAnim.UnitRef
	var zu := uv.gpu_ref as GpuUnitAnim.UnitRef
	_check(pu != null and pu.mm != null, "菜问已挂进 GPU 槽位（动画 %s，%d 帧）" % [
		String(pv.current_anim_name), 0 if pu == null else pu.count])
	_check(gu != null and gu.mm != null, "巨人僵尸已挂进 GPU 槽位（动画 %s，%d 帧）" % [
		String(gv.current_anim_name), 0 if gu == null else gu.count])
	if pu == null or gu == null or zu == null:
		_finish()
		return

	# ---- 1. 通道归属 ----
	_check(pv.batch_driver == null and pu.pose_registered,
		"菜问走主推送且已登记姿态插值（batch_driver=null, registered=true）")
	# 巨人僵尸现在与普通僵尸同属僵尸批（walk 是循环、无方法事件 → 可批量），
	# 它的位置 / 帧号插值由 `ZombieVisualBatch.write_interpolated()` 负责。
	_check(gv.batch_driver != null, "巨人僵尸走僵尸批（walk 循环 / 无方法事件 → 可批量）")
	_check(uv.batch_driver != null, "普通僵尸由僵尸批推进（batch_driver 非空）")

	# ---- 2. 物理 tick 写入的帧位置带小数 ----
	var p_frac_seen := false
	var g_frac_seen := false
	var p_frac_max := 0.0
	var g_frac_max := 0.0
	var out_of_range := 0
	for i in TICKS:
		_ctx._physics_process(dt)
		var pf: float = pu.frame - float(pu.start)
		var gf: float = gu.frame - float(gu.start)
		var pa: float = pf - floorf(pf)
		var ga: float = gf - floorf(gf)
		if pa > 0.001:
			p_frac_seen = true
			p_frac_max = maxf(p_frac_max, pa)
		if ga > 0.001:
			g_frac_seen = true
			g_frac_max = maxf(g_frac_max, ga)
		if pf < 0.0 or pf > float(pu.count - 1) + 1.0:
			out_of_range += 1
		if gf < 0.0 or gf > float(gu.count - 1) + 1.0:
			out_of_range += 1
	_check(p_frac_seen, "菜问的帧位置带小数（blend 最大 %.3f）" % p_frac_max)
	_check(g_frac_seen, "巨人僵尸的帧位置带小数（blend 最大 %.3f）" % g_frac_max)
	_check(out_of_range == 0, "局部帧号始终落在本状态区间内（越界 %d 次）" % out_of_range)

	# ---- 3. 渲染帧插值：alpha 0→1 改变结果，且不越界 ----
	if pv._pose_cur_f < pv._pose_prev_f:
		# 循环回绕那一 tick 按设计不插值（回退到 `_pose_cur_f`），换个 alpha 也不变。
		_check(is_equal_approx(pv.pose_frame_at(0.0), pv.pose_frame_at(1.0)),
			"菜问处在循环回绕 tick：两端取同一帧（不回播）")
	else:
		var f0 := pv.pose_frame_at(0.0)
		var f1 := pv.pose_frame_at(1.0)
		_check(not is_equal_approx(f0, f1),
			"渲染帧 alpha 0→1 改变菜问的插值帧（%.3f → %.3f）" % [f0, f1])
		_check(f0 >= 0.0 and f0 <= float(pu.count - 1) and f1 >= 0.0 and f1 <= float(pu.count - 1),
			"插值帧夹在本状态帧区间内（%.3f / %.3f ∈ [0, %d]）" % [f0, f1, pu.count - 1])

	var g0 := gv.pose_frame_at(0.0)
	var g1 := gv.pose_frame_at(1.0)
	_check(g0 < 0.0 and g1 < 0.0,
		"巨人僵尸在批内：姿态补间名单不写它（pose_cur=%.1f）" % gv._pose_cur_f)

	# ---- 4. 位置：巨人僵尸由僵尸批推进（位置数组逐 tick 前进） ----
	# 注意：批内位置权威是 `ZombieVisualBatch._x`（逻辑 + 渲染都读它，节点位置是分相提交的
	# 物理代理），渲染帧插值走 `write_interpolated()`；这里断言数组确实在推进。
	var vb := _ctx.visual_batch
	var gi: int = vb._zobj.find(garg)
	_check(gi >= 0, "巨人僵尸在僵尸批数组里（下标 %d）" % gi)
	var gx0: float = float(vb._x[gi]) if gi >= 0 else 0.0
	for i in 12:
		_ctx._physics_process(dt)
	_check(gi >= 0 and float(vb._x[gi]) != gx0,
		"巨人僵尸的批内位置在推进（x %.2f → %.2f）" % [gx0, float(vb._x[gi]) if gi >= 0 else 0.0])
	_check(pv._pose_prev_pos == pv._pose_cur_pos, "菜问静止（位置双缓冲相同，跳过实例变换写入）")

	# ---- 6. 播放倍率：`walk_scale` 只作用于**循环**状态 ----
	# 一次性动作（砸击 / 破报纸 / 大招 on-off / die）按原速播，状态机的
	# `auto_after`（原速长度）才对得上，接缝才不会定格或提前切走。
	var ws_before: float = gv.walk_scale
	gv.walk_scale = 2.5
	_check(is_equal_approx(gv._play_rate(&"walk"), gv._current_speed()),
		"循环状态仍吃步幅标定（walk 倍率 %.3f = %.3f）" % [
			gv._play_rate(&"walk"), gv._current_speed()])
	_check(gv._play_rate(&"smash_left") < gv._current_speed(),
		"一次性状态不吃步幅标定（smash_left %.3f < _current_speed %.3f）" % [
			gv._play_rate(&"smash_left"), gv._current_speed()])
	_check(is_equal_approx(gv._play_rate(&"smash_left"), gv._natural_rate()),
		"一次性状态播原速（= time_scale × speed_boost × motion_rate）")
	gv.walk_scale = ws_before

	# ---- 7. 闪白 → 交回慢路径 → 结束后重新进批（姿态双缓冲保持复位态） ----
	# 独立 GPU（`_sa=true`）的单位不进 `_pose_units`：它的帧号插值在批次里做
	# （`_advance` 写浮点帧位置）。掉批期间只能走整数帧，所以这里守的是
	# "闪白当帧交还、闪白结束重新进批、双缓冲不残留旧值"这条进出契约。
	uv.flash(0.12)
	var dropped := false
	for i in 3:
		_ctx._physics_process(dt)
		if uv.batch_driver == null:
			dropped = true
			break
	_check(dropped, "闪白期间交回慢路径（batch_driver=null）")
	_check(uv._pose_cur_f >= 0.0 and is_equal_approx(uv._pose_prev_f, uv._pose_cur_f),
		"掉批第一帧姿态双缓冲两端同值（prev %.3f / cur %.3f）" % [
			uv._pose_prev_f, uv._pose_cur_f])
	for i in 12:
		_ctx._physics_process(dt)
	_check(uv.batch_driver != null, "闪白结束后重新进批（batch_driver 非空）")
	_check(uv._pose_cur_f < 0.0, "重新进批复位姿态双缓冲（cur=%.1f）" % uv._pose_cur_f)

	# ---- 8. 死亡后必须退出姿态插值名单（2026-12-05） ----
	# 死后宿主不再 tick，die 动画由 tween 逐帧 `push()`；如果还留在名单里，渲染帧会拿
	# 死前最后一帧的局部帧号去写同一个实例 —— 那个帧号被当成 die 的帧并夹到 `count-1`，
	# 实测 55 帧的 die 被写死在 `start+54`（一死直接躺平），并和 tween 抢实例（高频闪烁）。
	_ctx.deal_damage(zombie, HitInfo.make(99999.0, GameEnums.DamageKind.NORMAL, null))
	_ctx._physics_process(dt)
	_check(not uv.enabled, "僵尸死亡后视觉组件被停用")
	_check(not _layer._pose_units.has(uv), "死亡后已退出姿态插值名单（名单 %d 个）" % _layer._pose_units.size())
	_check(uv._pose_cur_f < 0.0, "死亡后姿态双缓冲已复位（cur=%.1f）" % uv._pose_cur_f)
	var zf_dead: float = zu.frame
	uv.pose_interpolate(0.5)
	_check(is_equal_approx(zu.frame, zf_dead),
		"死亡后 pose_interpolate 不再写实例（u.frame 未变 %.3f）" % zf_dead)

	# ---- 5. 批内单位不被二次写 ----
	var zf_before: float = zu.frame
	_layer.write_pose_interpolated(0.37)
	_check(is_equal_approx(zu.frame, zf_before),
		"write_pose_interpolated 不写批内僵尸（u.frame 未变 %.3f）" % zf_before)
	_check(_layer._pose_units.size() <= 8,
		"姿态插值名单只含非批单位（%d 个）" % _layer._pose_units.size())

	_finish()


func _finish() -> void:
	print("\n=== %d/%d ===" % [_ok, _ok + _bad])
	get_tree().quit(0 if _bad == 0 else 1)
