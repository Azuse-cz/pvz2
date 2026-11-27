class_name PlantFoodField
extends DropFieldBase

## 叶绿素掉落物的规则系统（叶绿素库存 / 大招仍归 PlayerWallet 与 PlantBase 管）。
##
## 本体（plant_food.tscn / PlantFoodWander）自己负责随机游走与闪电特效；
## 这里只做生成、点选、收集、过期闪烁 / 淡出与清理。
## **收集链（点选 → 飞向叶绿素 HUD 槽位 → 到达加值 → 回收）由 DropFieldBase
## 统一实现**，和阳光共用同一段缓出飞行动画，不再「点一下就凭空消失」。
##
## 库存满时不可收集（Gardendless plantFood.collectable_after 的 full() 判定）。
## 掉落物不在实体注册表里（和阳光同一先例），列表只在这里维护。

@export_file("*.tscn") var drop_scene_path: String = "res://scenes/drop/plant_food.tscn"

## 叶绿素掉落物的阶段：游走等待 → 过期淡出。
enum Phase { WANDER, FADING }

## 落地后能待多久（逻辑秒）。初值来自 tuning_all.gd 的 plantfood_lifetime。
var expire_time: float = 12.0
## 过期淡出时长（逻辑秒）。
var fade_time: float = 0.6


func _ready() -> void:
	var t := GameData.get_tuning()
	if t != null:
		collect_radius = t.plantfood_collect_radius
		# 收集飞行时长与阳光共用一份手感参数，不另开字段。
		fly_duration = t.sun_fly_duration
		expire_time = t.plantfood_lifetime
		fade_time = t.plantfood_fade_time
		warn_time = t.drop_warn_time
		blink_hz_min = t.drop_blink_hz_min
		blink_hz_max = t.drop_blink_hz_max


# ------------------------------------------------------------------
# DropFieldBase 钩子
# ------------------------------------------------------------------

func _collect_target() -> Vector2:
	return ctx.plantfood_target_world if ctx != null else Vector2.ZERO


func _grant(_e: Entry) -> void:
	if ctx == null:
		return
	ctx.wallet.add_plantfood(1)
	# HUD 数量每帧 pull（battle_hud.gd），暂不需要额外的弹出动画。


## 游走由节点自己的 _process 驱动；系统负责过期闪烁 / 淡出。
func _tick_own(e: Entry, delta: float) -> void:
	match e.phase:
		Phase.WANDER:
			e.timer -= delta
			# 剩余时间进入警示窗口后开始闪，越接近过期闪得越快。
			e.node.set_alpha(blink_alpha(e, e.timer, delta))
			if e.timer <= 0.0:
				e.phase = Phase.FADING
				e.timer = fade_time
				# 淡出中停止游走，也不再接受点选。
				e.node.set_interactive(false)
		Phase.FADING:
			e.timer -= delta
			e.node.set_alpha(e.timer / maxf(fade_time, 0.01))
			if e.timer <= 0.0:
				_remove(e)


## 只有游走等待阶段可以被收集；淡出中不再收。
func _can_collect(e: Entry) -> bool:
	return e.phase == Phase.WANDER


# ------------------------------------------------------------------
# 生成 / 收集
# ------------------------------------------------------------------

## 在 from 处生成一个掉落物。生成方只给位置；游走/特效由掉落物本体决定。
func spawn(from: Vector2) -> PlantFoodWander:
	if ctx == null or ctx.is_over() or ctx.entity_root == null:
		return null
	var scene := load(drop_scene_path) as PackedScene
	if scene == null:
		push_error("PlantFoodField: 无法加载叶绿素掉落场景 %s" % drop_scene_path)
		return null
	var node := scene.instantiate() as PlantFoodWander
	if node == null:
		push_error("PlantFoodField: 掉落场景根节点不是 PlantFoodWander：%s" % drop_scene_path)
		return null
	ctx.entity_root.add_child(node)
	node.setup(ctx.clock, _lawn_rect())
	node.spawn_at(from)

	var e := Entry.new()
	e.node = node
	e.motion = SunMotion.new()
	e.phase = Phase.WANDER
	e.timer = expire_time
	_entries.append(e)
	return node


## 草坪矩形（世界坐标）：随机游走的活动范围。
func _lawn_rect() -> Rect2:
	if ctx == null or ctx.grid == null:
		return Rect2()
	var g := ctx.grid
	return Rect2(g.origin, Vector2(float(g.columns), float(g.rows)) * g.cell_size)


## 收集一个掉落物：库存已满时不收（原地保留）。返回是否成功**发起收集飞行**。
func collect(node: PlantFoodWander) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	if ctx == null or ctx.wallet.plantfood_full():
		return false
	return request_collect(node)


## 点选并收集：点到且库存没满返回 true（此时只是开始飞，到达才加值）。
func collect_at(pos: Vector2) -> bool:
	var d := drop_at(pos) as PlantFoodWander
	return d != null and collect(d)


## 点选查询（调试 / 测试用）。
func food_at(pos: Vector2) -> PlantFoodWander:
	return drop_at(pos) as PlantFoodWander
