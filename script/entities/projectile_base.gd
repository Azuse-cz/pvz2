class_name ProjectileBase
extends EntityBase

## 投射物。
##
## 这里刻意**没有**用组件：一个会飞的判定点不需要状态机。
## 架构不是“万物皆组件”，而是“组件用于可组合的能力”；
## 简单的东西保持简单，才不会把框架本身变成负担。
##
## 它是唯一走对象池的实体（高频生成/销毁），用来演示 ObjectPool 的用法。

var data: ProjectileDefinition = null
## 本发的实际伤害（由开火方覆盖，允许同一类型投射物打出不同伤害）。
var damage: float = 0.0
var direction: float = 1.0
var source_faction: int = 0

## 这一发的飞行参数：**由发射方决定**（ProjectileLaunch），不是子弹数据的属性。
## 所以同一颗 pea 可以被直线打出去，也可以被抛出去。
var motion: int = ProjectileDefinition.Motion.STRAIGHT
var arc_range_cells: float = 6.0
var arc_height: float = 150.0
var arc_time: float = 1.2
var same_lane_only: bool = true
## 抛投锁定的目标（发射时一次算定，参考 PVZ-Godot dream 的追踪抛投）。
## 飞行中贝塞尔终点每帧向它修正（瞄准点 = head_point，累计修正超过调参上限
## lob_track_max_diff_cells 后冻结）；目标丢失则保持 x 坠向本行地面。
## null = 空抛（固定射程）。
## **命中完全交给引擎物理**（落地那一刻查 HitBox × HurtBox 的 overlap），
## 不自研数学距离判定 —— 原版 PvZ2 的判定是 C++，GDScript 里重写它就是造轮子。
var track_target: CharacterBase = null
## 只命中锁定目标（目标死亡/失效后自动解除）。对应原版大招弹的 targetLocked。
var lock_target: bool = false
## 自旋速度（度/逻辑秒，0 = 不自旋）。**子弹自己的表现属性**：默认值来自
## ProjectileDefinition.spin_speed（_on_spawn 时灌入），运行期可按发覆盖。
var spin_speed: float = 0.0

## 命中盒（场景里的 HitBox 子节点）。**没有它就无法命中**（命中 = 物理 overlap）。
var hit_box: HitBox = null
## 视觉容器（场景里的 Art；老场景没有 Art 时退回 Sprite）。
## **缩放/自旋都发生在这里**：根节点始终是玩法锚点。
var _visual: Node2D = null
## 视觉容器原生缩放（第一次 spawn 记一次），之后按 `data.visual_scale` 乘上去；
## 缓存避免对象池复用时二次叠乘。
var _visual_base_scale: Vector2 = Vector2.ONE
var _visual_base_cached: bool = false
## 命中形状的基准半径（第一次 spawn 复制 shape 后记一次）。
var _hit_base_radius: float = 0.0
var _hit_shape_cached: bool = false
## 存活时长（max_flight_time 时间制回收用）。
var age: float = 0.0

var _spent: bool = false

# --- 抛物线（贝塞尔）状态 ---
var _arc_start: Vector2 = Vector2.ZERO
var _arc_ctrl: Vector2 = Vector2.ZERO
var _arc_end: Vector2 = Vector2.ZERO
var _arc_t: float = 0.0
var _arc_dur: float = 1.0
var _arc_active: bool = false
## 终点修正的累计移动量 / 上限（像素，上限来自调参 lob_track_max_diff_cells）。
var _track_diff_x: float = 0.0
var _track_max_diff_px: float = 0.0
## 穿透弹命中后的短暂“不再判定”窗口，避免同一帧反复命中同一目标。
var _pierce_lock: float = 0.0


## 飞行速度（像素/逻辑秒）。
## 数据表里是**格/秒**（`speed_cells`），这里换算一次 —— 子弹不会因为换地图/改 cell_size 变快变慢。
var speed_px: float = 0.0


func _on_spawn() -> void:
	kind_tag = GameEnums.KIND_PROJECTILE
	if data != null and ctx != null and ctx.grid != null:
		speed_px = ctx.grid.cells_to_px(data.speed_cells)
		spin_speed = data.spin_speed
	z_index = BattleGrid.Z_PROJECTILE_FIXED
	if motion == ProjectileDefinition.Motion.ARC:
		_begin_arc()

	# 视觉（Sprite）与命中形状（HitBox 的 CollisionShape2D）都在场景里摆好，
	# 代码只设置碰撞掩码（扫敌方受击层）。
	hit_box = get_node_or_null("HitBox") as HitBox
	if hit_box != null:
		hit_box.setup_for(self, GameEnums.enemy_hurt_layer_of(source_faction))
	# 视觉容器：标准子弹场景叫 "Art"（容器里放 Sprite）；老场景直接放 Sprite 也能用。
	_visual = get_node_or_null("Art") as Node2D
	if _visual == null:
		_visual = get_node_or_null("Sprite") as Sprite2D
	_apply_data_scale()
	# 视觉待美术：目前是纯逻辑实体（命中照常，但不可见）。
	# 接美术时在这里挂 Art 子节点（同植物/僵尸的做法），逻辑不用改。


## **一个倍率同时管美术和碰撞**（Godot 不支持缩放碰撞形状，所以走改 shape 尺寸）。
##   Art.scale = 原生 × visual_scale
##   CircleShape2D.radius = 场景基准半径 × visual_scale
## HitBox 保持在根节点、与 Art 同级，不缩放 HitBox 节点本身。
func _apply_data_scale() -> void:
	var s: float = data.visual_scale if data != null else 1.0
	if _visual != null:
		if not _visual_base_cached:
			_visual_base_scale = _visual.scale
			_visual_base_cached = true
		_visual.scale = _visual_base_scale * maxf(s, 0.01)
	_apply_hit_shape_scale(s)


## 改 CircleShape2D 的实际半径（不是缩放 HitBox 节点）。
## **Shape2D 是共享资源**：每个池实例必须先 duplicate，否则改一个会影响全部子弹。
func _apply_hit_shape_scale(scale_factor: float) -> void:
	if hit_box == null:
		return
	var cs := hit_box.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if cs == null or cs.shape == null:
		return
	if not _hit_shape_cached:
		cs.shape = cs.shape.duplicate()
		if cs.shape is CircleShape2D:
			_hit_base_radius = (cs.shape as CircleShape2D).radius
		_hit_shape_cached = true
	if cs.shape is CircleShape2D:
		(cs.shape as CircleShape2D).radius = _hit_base_radius * maxf(scale_factor, 0.01)
	# 目前子弹都是圆形；以后出现 Capsule/Box 时按类型改 radius/height/extents


## 命中后的**附带效果**（对齐 PvZ_HE：子弹配置里带 buff 参数，命中时挂到目标上）。
## 只在真正造成伤害后挂（被护甲完全挡下的冰豆不减速）。
func _apply_hit_effects(victim: CharacterBase) -> void:
	if data == null or data.chill_time <= 0.0:
		return
	victim.apply_chill(data.chill_time, data.chill_move_mult)


## 组装这一发的命中描述。
## **防具槽位来自子弹数据**（`ProjectileDefinition.armor_slots`）：
## 投手弹不含 SHIELD 位 → 越过铁门 / 报纸 / 梯子，直接打头盔与本体。
func _make_hit() -> HitInfo:
	var hit := HitInfo.make(damage, data.kind, null)
	hit.armor_slots = data.armor_slots
	return hit


## 穿透弹是否被目标的"不可穿透"防具拦下（`ArmorFlag.CANT_PENETRATE`）。
func _blocked_by_armor(victim: CharacterBase) -> bool:
	return victim.armor != null and victim.armor.blocks_penetration()


## 音效接口：数据包行内 preload 的 AudioDefinition，直接交给 AudioManager。
## null / 未接资源时静默跳过，不影响逻辑与测试。
func _play_sfx(cue: AudioDefinition) -> void:
	AudioManager.play_cue(cue)


## 破碎 / 消失（对应参考实现 `commonShot.pop()`）：
## 播 `break_sfx`（如果有），然后回收。未来子弹加破碎动画时，在同一处触发即可。
func _pop() -> void:
	if _spent:
		return
	if data != null:
		_play_sfx(data.break_sfx)
	_spent = true
	ctx.request_remove(self)


## 子弹不按行列排层次：飞行中列号会变，按行列算会被右侧/下一行的角色压住。
func refresh_z() -> void:
	z_index = BattleGrid.Z_PROJECTILE_FIXED


## 由 ObjectPool 在取出时调用。
func on_pool_get() -> void:
	is_removed = false
	alive = true
	_spent = false
	_pierce_lock = 0.0
	_arc_active = false
	_arc_t = 0.0
	_track_diff_x = 0.0
	age = 0.0                    # **必须重置**：age 是池外累计的飞行时长，
								 # 不清零的话复用实例一出生就接近 max_flight_time，
								 # 飞一小段就"超时消失"——命中/伤害全都没走到（曾表现为
								 # "有概率打不中、碰到就消失"）
	if _visual != null:
		_visual.rotation = 0.0   # **必须重置**：同理，复用实例不能带着上一发的旋转角度出生
	visible = true
	modulate.a = 1.0
	z_index = BattleGrid.Z_PROJECTILE_FIXED


## 由 ObjectPool 在回收时调用。
func on_pool_release() -> void:
	_spent = true
	# 池里的节点没被摘树，必须自己隐藏，否则会在最后的位置留下"残影"。
	visible = false


## 起弧：有锁定目标 → 终点 = 目标身体中心；没有 → 前方 arc_range_cells 空抛。
## 用二次贝塞尔（一个控制点）。注意：二次贝塞尔的最高点只有控制点偏移的**一半**
## （B(0.5) = 0.25P0 + 0.5P1 + 0.25P2），所以控制点要抬 2×arc_height，
## 数据里的 arc_height 才是"肉眼看到的弧顶高度"。
func _begin_arc() -> void:
	_arc_start = global_position
	_track_max_diff_px = 0.0
	var t := GameData.get_tuning()
	if t != null:
		_track_max_diff_px = t.lob_track_max_diff_cells * ctx.grid.cell_size.x
	_track_diff_x = 0.0
	if track_target != null and is_instance_valid(track_target) \
			and track_target.is_targetable():
		_arc_end = track_target.head_point()
	else:
		_arc_end = _arc_start + Vector2(arc_range_cells * ctx.grid.cell_size.x * direction, 0.0)
	_arc_ctrl = (_arc_start + _arc_end) * 0.5 + Vector2(0.0, -arc_height * 2.0)
	_arc_dur = maxf(arc_time, 0.05)
	_arc_t = 0.0
	_arc_active = true


## 每帧把终点向锁定目标修正（对齐 PVZ-Godot dream 的 set_enemy_last_global_pos）：
## 目标活着且累计修正没超上限才更新（瞄准点 = head_point，头部锚点）；
## 目标丢失（死亡/失效）→ 不再追踪，菜保持 x 继续下坠，**砸到本行地面为止**
## （line_ground_y 是行的物理下界，只判本行，不追别的行、不追别的目标）。
func _update_track() -> void:
	if track_target != null and is_instance_valid(track_target) \
			and track_target.is_targetable():
		_track_diff_x += absf(track_target.global_position.x - _arc_end.x)
		if _track_max_diff_px <= 0.0 or _track_diff_x < _track_max_diff_px:
			_arc_end = track_target.head_point()
			_arc_ctrl = (_arc_start + _arc_end) * 0.5 + Vector2(0.0, -arc_height * 2.0)
		return
	if ctx != null and ctx.grid != null:
		_arc_end.y = ctx.grid.line_ground_y(grid_pos.y)


## 每帧沿贝塞尔推进；终点随锁定目标修正（带上限）。
## **落地命中完全交给引擎物理**：终点在目标身体内，逼近段的 overlap 早已
## 建立，落地那一刻查一次 HurtBox 即可；查不到（目标死亡/被甩掉）= 空抛回收。
func _tick_arc(delta: float) -> void:
	if not _arc_active:
		_begin_arc()
	_update_track()
	_arc_t += delta / _arc_dur
	var t := clampf(_arc_t, 0.0, 1.0)
	var a := _arc_start.lerp(_arc_ctrl, t)
	var b := _arc_ctrl.lerp(_arc_end, t)
	global_position = a.lerp(b, t)

	if _arc_t >= 1.0:
		var victim := ctx.projectile_hit_test(self)
		if victim != null:
			ctx.deal_damage(victim, _make_hit())
			_apply_hit_effects(victim)
			_play_sfx(data.hit_sfx)
		_pop()


func _on_tick(delta: float) -> void:
	if _spent or data == null:
		return
	age += delta
	# 存活上限（时间制）：出草坪后**继续飞**，不立即消失 —— 测试弹道时
	# 不用再等僵尸进场。直线弹超时回收；抛线弹有落点，通常先落地。
	if data.max_flight_time > 0.0 and age >= data.max_flight_time:
		_pop()
		return

	# 自旋：只转视觉节点，玩法锚点（根节点）与命中形状不动。
	# 放在 motion 分支之前，直线/抛物线两种飞行方式都生效。
	if spin_speed != 0.0 and _visual != null:
		_visual.rotation += deg_to_rad(spin_speed) * delta

	if motion == ProjectileDefinition.Motion.ARC:
		_tick_arc(delta)
		# 飞行中不判定命中（弹丸在天上，不能撞脸）——overlap 查询只在
		# 落地那一刻做一次，见 _tick_arc 的落地分支。
		return
	else:
		global_position.x += direction * speed_px * delta

	if _pierce_lock > 0.0:
		_pierce_lock -= delta
		return

	var victim := ctx.projectile_hit_test(self)
	if victim != null:
		ctx.deal_damage(victim, _make_hit())
		_apply_hit_effects(victim)
		_play_sfx(data.hit_sfx)
		# 穿透弹遇到"不可穿透"防具（CANT_PENETRATE）会被拦下，不再继续飞。
		if data.pierce and not _blocked_by_armor(victim):
			_pierce_lock = 0.12
		else:
			_pop()
		return

	# 旧版这里按"飞出草坪即回收"；现在由上面的 max_flight_time 时间制取代，
	# 子弹出草坪后继续飞（见 ProjectileDefinition.max_flight_time 的注释）。
