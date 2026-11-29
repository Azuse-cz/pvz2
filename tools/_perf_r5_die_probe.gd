extends Node

## R5 · T42 非循环动画收尾根因探针（开发期，headless）。
##
## R4 `_perf_r4_batch_test` 用例 3 的两条断言失败：把 `_sa_time` 置到 `_sa_len-0.001` 再 tick，
## 期望夹到 `_sa_len` 且 `_sa_done=true`，实测都不成立。本探针把 `VisualComponent` 的
## 相关字段逐个打印，判定是"基线行为 / 测试假设错 / 真缺陷"。
##
## 运行：--headless --path . res://tools/_perf_r5_die_probe.tscn

const ZOMBIE_ID := &"zombie_basic"


func _ready() -> void:
	var battle: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(battle)
	await get_tree().process_frame
	var ctx: BattleContext = battle.ctx
	battle.start_battle([&"sunflower"] as Array[StringName])
	await get_tree().process_frame
	battle.set_process(false)
	ctx.set_physics_process(false)
	for i in 4:
		await get_tree().process_frame

	var z := ctx.spawn_zombie(ZOMBIE_ID, 1, ctx.grid.lawn_right() + 60.0)
	for i in 4:
		await get_tree().process_frame
	var v: VisualComponent = z.visual
	print("== T42 die 收尾探针 ==")
	print("初始：sa=%s anim=%s state_ok=%s state_anim=%s len=%.6f loop=%s fps=%.1f events=%d time=%.6f" % [
		str(v._sa), str(v.current_anim_name), str(v._state_ok), str(v._state_anim),
		v._sa_len, str(v._sa_loop), v._sa_fps, v._sa_events.size(), v._sa_time])

	# 走原路径切到 die（等价于状态机 on_state_anim → _sa_start）
	v.play_action(&"die")
	print("切 die 后：anim=%s len=%.6f loop=%s done=%s events=%d time=%.6f batch_ready=%s" % [
		str(v.current_anim_name), v._sa_len, str(v._sa_loop), str(v._sa_done),
		v._sa_events.size(), v._sa_time, str(v.batch_ready())])

	# 逐 tick 推进，观察是否夹住
	for k in 5:
		v.tick(1.0 / 60.0)
		print("  tick%d: time=%.6f len=%.6f done=%s frame=%d loop=%s" % [
			k, v._sa_time, v._sa_len, str(v._sa_done), v._sa_frame, str(v._sa_loop)])

	# 跳到结尾前一帧，验证夹取
	print("-- 跳到结尾前 0.001s --")
	v._sa_time = maxf(0.0, v._sa_len - 0.001)
	v._sa_done = false
	var t_before: float = v._sa_time
	var drv: Variant = v.batch_driver
	var enabled: bool = v.enabled
	var art_ap: Variant = v._art_ap
	print("  前置：time=%.6f driver=%s enabled=%s art_ap=%s" % [
		t_before, str(drv), str(enabled), str(art_ap)])
	v.tick(1.0 / 60.0)
	print("  一次 tick 后：time=%.6f len=%.6f done=%s（期望 time==len 且 done=true）" % [
		v._sa_time, v._sa_len, str(v._sa_done)])
	if not is_equal_approx(v._sa_time, v._sa_len):
		print("  !! 未夹取。差=%.9f；当前动画=%s" % [v._sa_len - v._sa_time, str(v.current_anim_name)])

	# 再验证 batch 路径同样语义（资格应为 false）
	print("  batch_ready=%s（非循环应 false）" % str(v.batch_ready()))
	print("\n== done ==")
	get_tree().quit(0)
