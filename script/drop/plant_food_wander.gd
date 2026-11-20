class_name PlantFoodWander
extends DropNodeBase

## 叶绿素掉落物本体：在草坪上随机游走。
##
## Gardendless 参考里**没有**随机漫游：plantFood extends dropping，
## 只有「重力下落 → 落地静止 → 撞草坪边界反弹 → 点击收集飞向库存栏」。
## 这里借用它的「匀速 + 撞边界反射」，改成持续随机行走：
## 随机方向 / 随机速度 / 随机改向时机 + 边界反弹 + 轻微上下浮动。
##
## 手感数值只在 tuning_all.gd 的 plantfood_wander_*，_ready 时取一份；
## 时间走 GameClock（暂停不飘、倍速同步），仿 drop_piece.gd。
##
## 边界：有相机（已放进 battle.tscn）→ stages_all 的草坪矩形；
##       无相机（F6 单独跑场景）→ 视口预览矩形，方便直接看效果。
## 根节点是玩法锚点；美术变换不碰 Point / anim（转换器产物受保护）。

## F6 独立预览时的活动范围（默认在 1280×720 视口内缩一圈）。
@export var preview_rect: Rect2 = Rect2(96, 96, 1088, 528)

var _t: TuningDefinition = null
var _clock: GameClock = null
var _bounds: Rect2 = Rect2()
var _bounds_override: Rect2 = Rect2()
var _base: Vector2 = Vector2.ZERO
var _dir: Vector2 = Vector2.RIGHT
var _speed: float = 0.0
var _turn_in: float = 0.0
var _elapsed: float = 0.0
## 收集飞行中：系统接管位置，本节点不再自驱动游走。
var _collecting: bool = false


## 接入战斗系统时显式注入时钟与活动范围；不调用则按预览模式自己算。
func setup(p_clock: GameClock, p_bounds: Rect2) -> void:
	_clock = p_clock
	_bounds_override = p_bounds
	if is_inside_tree() and _t != null:
		_bounds = _resolve_bounds()
		_base = _bounds.get_center()


## 掉落生成时用：从指定世界坐标开始游走（默认出生在草坪中心，只适合单独预览）。
func spawn_at(pos: Vector2) -> void:
	_base = pos
	global_position = pos


func _ready() -> void:
	# 与阳光同一固定层：叶子会被植物挡住是因为根节点没抬层。
	# children 自己的局部 z（1..6）会让叶绿素叠在阳光之上，仍在光标层之下。
	z_index = BattleGrid.Z_SUN_FIXED
	_t = GameData.get_tuning()
	if _t == null:
		push_error("PlantFoodWander: 读不到全局调参表（DataPacks.TUNING）")
		return
	if _clock == null:
		_clock = GameClock.new()
	_bounds = _resolve_bounds()
	_base = _bounds.get_center()
	global_position = _base
	_pick_direction()


func _resolve_bounds() -> Rect2:
	var margin: float = _t.plantfood_wander_edge_margin_px if _t != null else 0.0
	if _bounds_override.size.x > 0.0 and _bounds_override.size.y > 0.0:
		return _bounds_override.grow(-margin)
	var cam: Camera2D = get_viewport().get_camera_2d() as Camera2D
	if cam == null:
		return preview_rect.grow(-margin)
	var st: StageDefinition = GameData.get_stage(&"modern")
	if st == null:
		return preview_rect.grow(-margin)
	var size: Vector2 = Vector2(st.cell_size.x * float(st.columns), st.cell_size.y * float(st.rows))
	return Rect2(st.origin, size).grow(-margin)


func _pick_direction() -> void:
	_dir = Vector2.RIGHT.rotated(randf() * TAU)
	_speed = _t.plantfood_wander_speed * randf_range(0.75, 1.30)
	_turn_in = _t.plantfood_wander_turn_time * randf_range(0.7, 1.4)


## 收集飞行期间系统通过 DropFieldBase 写 place_at()，这里必须让出位置控制权。
func set_interactive(on: bool) -> void:
	_collecting = not on


func _process(delta: float) -> void:
	if _collecting or _t == null or _clock == null or _clock.paused:
		return
	var dt: float = delta * maxf(0.1, _clock.speed)
	_elapsed += dt
	_turn_in -= dt
	if _turn_in <= 0.0:
		_pick_direction()
	_base += _dir * _speed * dt
	_bounce()
	var bob: float = sin(_elapsed * _t.plantfood_wander_bob_speed) * _t.plantfood_wander_bob_height
	global_position = _base + Vector2(0.0, bob)


## 撞到边界就反射对应分量并夹回范围（Gardendless dropping 的边界思路）。
func _bounce() -> void:
	var lo: Vector2 = _bounds.position
	var hi: Vector2 = _bounds.position + _bounds.size
	if _base.x < lo.x:
		_base.x = lo.x
		_dir.x = absf(_dir.x)
	elif _base.x > hi.x:
		_base.x = hi.x
		_dir.x = -absf(_dir.x)
	if _base.y < lo.y:
		_base.y = lo.y
		_dir.y = absf(_dir.y)
	elif _base.y > hi.y:
		_base.y = hi.y
		_dir.y = -absf(_dir.y)
