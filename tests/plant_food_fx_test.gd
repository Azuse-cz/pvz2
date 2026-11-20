extends Node

## 叶绿素闪电特效 / 本体随机游走回归（headless，场景模式）：
##   "D:\godot\本体\Godot_v4.7-stable_win64_console.exe" --headless \
##     --path "D:\godot\工程\pvz2同人" res://tests/plant_food_fx_test.tscn
##
## 覆盖：特效挂在本体上、动画库有 animation/animation2、确实在播（不是无效的
## idle）、播完持续轮换且相邻不重复、本体位置确实随时间变化并留在活动范围内。

var _fail: Array[String] = []
var _pass: Array[String] = []


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass.append(label)
	else:
		_fail.append(label)


func _ready() -> void:
	var scene: PackedScene = load("res://scenes/drop/plant_food.tscn")
	var root: Node = scene.instantiate()
	add_child(root)
	await get_tree().process_frame

	var wander: PlantFoodWander = root as PlantFoodWander
	_check(wander != null, "叶绿素本体挂有随机游走脚本")
	var arc: PlantFoodArc = root.get_node_or_null("ArcFx") as PlantFoodArc
	_check(arc != null, "叶绿素本体挂有闪电特效 ArcFx")
	var ap: AnimationPlayer = null
	if arc != null:
		ap = arc.get_node_or_null("AnimationPlayer") as AnimationPlayer
	_check(ap != null and ap.has_animation(&"animation") and ap.has_animation(&"animation2"),
		"特效库里有 animation / animation2")
	_check(ap != null and ap.is_playing(), "特效已在播放弧光")
	var cur: StringName = ap.current_animation if ap != null else &"none"
	_check(cur == &"animation" or cur == &"animation2",
		"播的是弧光而不是无效的 idle（实际 %s）" % cur)

	var p0: Vector2 = root.global_position
	await get_tree().create_timer(0.3).timeout
	var p1: Vector2 = root.global_position
	_check(p0.distance_to(p1) > 1.0, "本体在随机游走（0.3s 位移 %.1f px）" % p0.distance_to(p1))

	# 每段 0.7s，等 3 段以上看轮换
	await get_tree().create_timer(2.4).timeout
	if arc != null:
		var hist: Array[StringName] = arc.played_history()
		var both: bool = hist.has(&"animation") and hist.has(&"animation2")
		var alternating: bool = true
		for i in range(1, hist.size()):
			if hist[i] == hist[i - 1]:
				alternating = false
		_check(hist.size() >= 3, "弧光一直轮换（已播 %d 段）" % hist.size())
		_check(both and alternating, "两段都出现且相邻不重复")

	var p2: Vector2 = root.global_position
	_check(p1.distance_to(p2) > 1.0, "游走持续进行（又位移 %.1f px）" % p1.distance_to(p2))
	var bounds: Rect2 = wander.preview_rect.grow(-64.0) if wander != null else Rect2()
	_check(wander != null and bounds.has_point(p2), "位置仍在活动范围内")

	root.queue_free()
	_finish()


func _finish() -> void:
	print("=== 叶绿素特效 / 游走测试 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	get_tree().quit(0 if _fail.is_empty() else 1)
