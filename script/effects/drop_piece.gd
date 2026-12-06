class_name DropPiece
extends Node2D

## 断肢 / 掉头 / 掉防具的**掉落物**：飞出去、落地弹跳、旋转、淡出。
##
## 移植自参考工程「新建游戏项目」的 DropPiece（GRAVITY/BOUNCE/FRICTION 等手感参数照搬），
## 改了三处：
##   1. 时间由 `GameClock` 驱动 —— 暂停不落、倍速同步，不用 Engine.time_scale；
##   2. 有三种来源：
##        - `spawn_texture()`：用**专门的掉落图**（参考工程 `Art/Zombies/**/drop/hand.png`、`head.png`）。
##          普通僵尸的断臂/掉头走这条 —— 从角色身上"摘"**单个精灵**只会得到手掌或光秃秃的头骨，
##          玩家看到的是缺眼睛缺下巴的碎片（这就是"图拿不完整"）。
##        - `spawn_group()`：从**容器**整组掉。两种来源：
##          `ParticleDrops/<head|arm>`（首选，转换器烘好的专用掉落件）与
##          角色身上的 `part_head` / `part_arm_outer`（备用）。
##          组内每个 Sprite 的纹理、翻转、region、**世界变换**原样抄，共用一个物理体。
##          外部副本（ParticleDrops）可用 `uniform_scale` 归一化到本体尺寸。
##        - `spawn_from()`：从一个 `Sprite2D` 现场摘贴图/缩放（防具用，路障/铁桶本身就是整张图）。
##   3. **初速按这一击的伤害直接算**（`hit_damage`），越高崩得越远；
##      纵向只在本行内（`band`），横向不设限（可以飞出草坪，测试时看得清）。
##
## 它是一次性特效，不是实体：不进注册表、不参与伤害、生命周期结束后自己 queue_free。

## **所有手感数值都在 `script/data/tuning/tuning_all.gd`**（`drop_*`），这里不写第二份。
## 每次出生时取一份（`_t`），改数据表立刻生效，不用改代码。
var _t: TuningDefinition = null

# ------------------------------------------------------------------
# 初速：直接用**伤害数值**算，不是血量比例
# ------------------------------------------------------------------
#
# 为什么要按伤害绝对值：断臂可能是一颗豌豆（20 点）打出来的，也可能是樱桃（1800 点）
# 炸出来的 —— 后者应该崩得几乎看不见。按比例（伤害/满血）算的话，
# 大伤害容易被"满血"这个分母压平，上限也太低。
#
#   vx = max(drop_vx_base + drop_vx_per_damage × 伤害, drop_vx_min) × 击杀倍率 × 抖动
#   （上限已解除；灰烬爆炸再乘 drop_ash_mult）
#
# 手感参考（横向初速 → 实测落地后离身体约多远，1 格 = 164px），当前调参值：
#   豌豆 20 点   → 117 px/s → 约 40px（0.25 格）
#   100 点       → 227 px/s → 约 70px（0.4 格）
#   200 点       → 364 px/s → 约 100px（0.6 格）
#   铁桶 1100 点 → 1597 px/s（不再被 1500 截断）
#
# 调参记录：第一版每点 5.0（200 点 = 1090 px/s）飞得太远，
# 于是只压斜率（5.0 → 1.37）；2026-11-15 按需求解除 1500 的上限，
# 大伤害与灰烬爆炸才能真正崩得更远。

var _sprite: Sprite2D = null
## 落地投影（WOC 的 `PvzDamagePartDrop._shadow` 同款）：跟着横向位置贴在地面线上，
## 掉落件越高影子越大越淡。用 `top_level` 脱离本体的旋转 —— 碎片在转，影子不能跟着转。
var _shadow: Sprite2D = null
## 地面阴影贴图（惰性加载，只在第一次生成掉落物时读一次盘）。
static var _shadow_tex: Texture2D = null
## 一组掉落件（头/手臂）共用同一个 DropPiece 物理体时，淡出要一起处理。
var _sprites: Array[Sprite2D] = []
var _clock: GameClock = null
var _velocity: Vector2 = Vector2.ZERO
var _angular_velocity: float = 0.0
var _ground_y: float = 0.0
## 纵向活动范围（`Rect2(x 不看, 行顶, 宽 不看, 高)`）：
## **只限制上下**，不让碎片串到隔壁行；横向不限制，可以飞出草坪。
var band: Rect2 = Rect2()
## 触发这一片的伤害（决定初速）；暴露出来方便调试与断言。
var hit_damage: float = 0.0
## 出生瞬间的速度大小（调试 / 测试用）。
var initial_speed: float = 0.0
## 出生瞬间的横向速度（"崩多远"看它；调试 / 测试用）。
var initial_vx: float = 0.0
## 击杀类型带来的初速倍率（灰烬 1.5）/ 纵向空间倍率（上勾拳掉头）。
var launch_mult: float = 1.0
var vertical_mult: float = 1.0
## 用的哪张图（调试 / 测试用）。
var texture: Texture2D = null
## 强行指定横向飞出方向（1 右 / -1 左）。0 = 随机。
var _dir: float = 0.0
var _settled: bool = false
var _fading: bool = false
var _life: float = 0.0


## 用**完整掉落图**生成（断臂 → hand.png，掉头 → head.png）。
## world_pos：起飞点（一般取被打断那个部件的世界坐标）；ground_y：本行站立线；
## hit_damage：触发这一片的伤害，决定初速；
## band：纵向范围（行顶 .. 站立线），留空则不限制。
static func spawn_texture(parent: Node, clock: GameClock, texture: Texture2D,
		world_pos: Vector2, piece_scale: Vector2, ground_y: float, z: int,
		hit_damage: float = 20.0, band: Rect2 = Rect2(), dir: float = 0.0,
		launch_mult: float = 1.0, vertical_mult: float = 1.0) -> DropPiece:
	if parent == null or texture == null:
		return null
	var piece: DropPiece = DropPiece.new()
	piece._clock = clock
	parent.add_child(piece)
	piece.global_position = world_pos
	piece.scale = piece_scale
	piece.z_index = z

	var sp := Sprite2D.new()
	sp.texture = texture
	piece.add_child(sp)
	piece._sprite = sp
	piece._sprites = [sp]
	piece.texture = texture

	piece._begin(ground_y, hit_damage, band, dir, launch_mult, vertical_mult)
	return piece


## 从 source 这个 Sprite2D 身上"摘"一片下来（防具用：整张路障/铁桶图就是一片）。
## z < 0 时用"永远在最上层"的固定层；传入行内 z 可以让它被下一行挡住。
static func spawn_from(parent: Node, clock: GameClock, source: Sprite2D,
		ground_y: float, hit_damage: float = 20.0, band: Rect2 = Rect2(),
		z: int = -1, dir: float = 0.0, launch_mult: float = 1.0,
		vertical_mult: float = 1.0) -> DropPiece:
	if parent == null or source == null or source.texture == null:
		return null
	var piece: DropPiece = DropPiece.new()
	piece._clock = clock
	parent.add_child(piece)

	# **绕自己的中心转**：美术部件通常是 `centered = false`（原点在左上角），
	# 直接照抄会让碎片绕着角甩，看着像一块布在扇。这里换算成"图片中心"再做轴心。
	var size := source.texture.get_size()
	if source.region_enabled:
		size = source.region_rect.size
	piece.global_position = source.get_global_transform() * (size * 0.5)
	piece.rotation = source.global_rotation
	piece.scale = source.global_scale
	piece.z_index = BattleGrid.Z_TOPMOST if z < 0 else z

	var sp := Sprite2D.new()
	sp.texture = source.texture
	sp.centered = true
	sp.flip_h = source.flip_h
	sp.flip_v = source.flip_v
	if source.region_enabled:
		sp.region_enabled = true
		sp.region_rect = source.region_rect
	sp.modulate = source.modulate
	piece.add_child(sp)
	piece._sprite = sp
	piece._sprites = [sp]
	piece.texture = source.texture

	piece._begin(ground_y, hit_damage, band, dir, launch_mult, vertical_mult)
	return piece


## 从**容器**（`Point/anim/ParticleDrops/head`、`part_arm_outer` 这类）整组掉落。
## 组内所有 Sprite2D 的纹理、翻转、region、**世界变换**全部照抄，共用一个物理体，
## 所以掉下来的那一整片尺寸、朝向、内部相对位置和"容器里那片"完全一致。
##
## **为什么抄世界变换、不再乘任何缩放**：掉落物必须和僵尸身上那片一样大。
## 以前这里是 `piece.scale = sources[0].global_scale` + 组内相对变换，
## 于是"部件自己的局部缩放"被乘了两遍（1.37 × 1.0887 = 1.49，本体是 1.07），
## 掉落出来比本体大一圈 —— 玩家看到的就是"碎片比僵尸还大"。
## 现在轴心取整组的**世界包围盒中心**，旋转绕自己中心转，不绕容器原点甩出去。
##
## `uniform_scale`：外部烘制的副本（`ParticleDrops`）没有跟着本体的归一化缩放，
## 需要乘一次还原倍率（见 `DamageStageComponent` 的 `_particle_norm_scale`）。
static func spawn_group(parent: Node, clock: GameClock, group: Node2D,
		ground_y: float, hit_damage: float = 20.0, band: Rect2 = Rect2(),
		z: int = -1, dir: float = 0.0, uniform_scale: float = 1.0,
		launch_mult: float = 1.0, vertical_mult: float = 1.0) -> DropPiece:
	if parent == null or group == null:
		return null
	var sources: Array[Sprite2D] = []
	collect_sprites(group, sources)
	return spawn_sprites(parent, clock, sources, ground_y, hit_damage, band, z, dir,
			uniform_scale, launch_mult, vertical_mult)


## 从一组已经选好的 Sprite2D 直接生成整片掉落（自动粒子识别用）。
## 每个 Sprite 的世界变换原样复制，piece 只做平移 + 可选的等比归一化。
static func spawn_sprites(parent: Node, clock: GameClock, sources: Array[Sprite2D],
		ground_y: float, hit_damage: float = 20.0, band: Rect2 = Rect2(),
		z: int = -1, dir: float = 0.0, uniform_scale: float = 1.0,
		launch_mult: float = 1.0, vertical_mult: float = 1.0) -> DropPiece:
	if parent == null or sources.is_empty():
		return null
	var box: Rect2 = Rect2()
	var has_box: bool = false
	for source: Sprite2D in sources:
		if source.texture == null:
			continue
		var r: Rect2 = _source_world_rect(source)
		box = r if not has_box else box.merge(r)
		has_box = true
	if not has_box:
		return null

	var piece: DropPiece = DropPiece.new()
	piece._clock = clock
	parent.add_child(piece)
	piece.global_position = box.get_center()
	piece.z_index = BattleGrid.Z_TOPMOST if z < 0 else z
	for source: Sprite2D in sources:
		if source.texture == null:
			continue
		var sp := Sprite2D.new()
		sp.texture = source.texture
		sp.centered = source.centered
		sp.offset = source.offset
		sp.flip_h = source.flip_h
		sp.flip_v = source.flip_v
		sp.modulate = source.modulate
		sp.z_index = source.z_index
		if source.region_enabled:
			sp.region_enabled = true
			sp.region_rect = source.region_rect
		piece.add_child(sp)
		sp.global_transform = source.global_transform
		piece._sprites.append(sp)
	if piece._sprites.is_empty():
		piece.queue_free()
		return null
	# 归一化：**绕整组包围盒中心**（piece 原点）等比缩放，组内相对位置/朝向不变。
	# 必须在子精灵抄完 global_transform 之后再设，否则会被 parent 的逆变换抵消。
	if not is_equal_approx(uniform_scale, 1.0) and uniform_scale > 0.0:
		piece.scale = Vector2(uniform_scale, uniform_scale)
	piece._sprite = piece._sprites[0]
	piece.texture = piece._sprite.texture
	piece._begin(ground_y + box.size.y * 0.5 * uniform_scale, hit_damage, band, dir,
			launch_mult, vertical_mult)
	return piece


static func collect_sprites(node: Node, out: Array[Sprite2D]) -> void:
	for child: Node in node.get_children():
		if child is Node2D and String(child.name).begins_with("gate_"):
			continue
		if child is Sprite2D:
			out.append(child as Sprite2D)
		collect_sprites(child, out)


## 一组部件当前的**世界缩放**（取第一个带贴图的精灵；没有可见的再退回第一个）。
## 用来把外部副本（ParticleDrops）归一化到本体尺寸：
## 本体部件精灵被转换器归一化过（僵尸是 0.78125），副本没有，直接掉会大 1.28 倍。
static func group_world_scale(group: Node) -> float:
	if group == null:
		return 0.0
	var sources: Array[Sprite2D] = []
	collect_sprites(group, sources)
	var fallback: float = 0.0
	for sp: Sprite2D in sources:
		if sp.texture == null:
			continue
		var s: float = sp.global_transform.get_scale().x
		if absf(s) <= 0.0001:
			continue
		if sp.visible:
			return absf(s)
		if is_zero_approx(fallback):
			fallback = absf(s)
	return fallback


## 一个精灵当前占据的**世界**矩形（考虑 centered / offset / region / 旋转缩放）。
## static：`spawn_group` 是 static，只能调 static helper。
static func _source_world_rect(source: Sprite2D) -> Rect2:
	var size: Vector2 = source.texture.get_size()
	if source.region_enabled:
		size = source.region_rect.size
	var r: Rect2
	if source.centered:
		r = Rect2(-size * 0.5, size)
	else:
		r = Rect2(Vector2.ZERO, size)
	r.position += source.offset
	return source.global_transform * r


func _begin(ground_y: float, p_damage: float, p_band: Rect2, p_dir: float = 0.0,
		p_launch_mult: float = 1.0, p_vertical_mult: float = 1.0) -> void:
	_t = GameData.get_tuning()
	if _t == null:
		push_error("DropPiece: 读不到全局调参表，碎片手感想参数全部为 0")
	_ground_y = ground_y
	hit_damage = p_damage
	band = p_band
	_dir = p_dir
	launch_mult = p_launch_mult
	vertical_mult = p_vertical_mult
	# 出生点本来就高于行顶（例如掉头、防具在头顶）时，把天花板放宽到出生点，
	# 避免第一帧被硬拽下来。
	if band.size.y > 0.0 and global_position.y < band.position.y:
		var delta_top := band.position.y - global_position.y
		band.position.y = global_position.y
		band.size.y += delta_top
	# 上勾拳这类"往上飞更高"：等比抬高行顶天花板，vy 由 headroom 自然变大，
	# _keep_in_row() 也就不会在第一帧把上抛速度清掉。
	if vertical_mult > 1.0 and band.size.y > 0.0:
		var extra: float = band.size.y * (vertical_mult - 1.0)
		band.position.y -= extra
		band.size.y += extra
	_apply_impulse(p_damage)
	_spawn_shadow()


## 初速：横向随伤害线性增长（崩多远）；纵向只给"本行还有多少头顶空间"那么多，
## 保证纵向不越行（横向不限制，可以飞出草坪）。
func _apply_impulse(p_damage: float) -> void:
	if _t == null:
		return
	var dir: float = _dir if not is_zero_approx(_dir) else (1.0 if randf() < 0.5 else -1.0)
	# **上限已解除**：只保留下限保底，再乘击杀类型倍率（灰烬 1.5）。
	var speed: float = maxf(_t.drop_vx_min,
		_t.drop_vx_base + _t.drop_vx_per_damage * maxf(0.0, p_damage)) * launch_mult
	var jitter: float = _t.drop_vx_jitter
	var vx: float = dir * speed * randf_range(1.0 - jitter, 1.0 + jitter)
	var headroom: float = 120.0
	if band.size.y > 0.0:
		headroom = maxf(40.0, global_position.y - band.position.y)
	var vy: float = -sqrt(2.0 * _t.drop_gravity * headroom * randf_range(0.55, 0.9))
	# **落点距离上限**（WOC 等价项）：它的飞行是"预计算落点表"，天然有界；
	# 我们的线性初速没有，1100 点爆炸会把碎片甩到屏幕外。按首次落地时间反解横向速度，
	# 让"崩多远"成为可设计量，而不是初速的副产品。0 = 不限制（旧行为）。
	if _t.drop_dist_max_px > 0.0:
		var g: float = _t.drop_gravity
		var h: float = maxf(1.0, _ground_y - global_position.y)
		var t_land: float = (-vy + sqrt(vy * vy + 2.0 * g * h)) / g
		if t_land > 0.0001:
			var vx_cap: float = _t.drop_dist_max_px / t_land
			if absf(vx) > vx_cap:
				vx = signf(vx) * vx_cap
	_velocity = Vector2(vx, vy)
	initial_speed = _velocity.length()
	initial_vx = vx
	# 转得快慢也跟着伤害走一点，大爆炸的碎片更狂
	var spin: float = clampf(p_damage * _t.drop_spin_per_damage, _t.drop_spin_min, _t.drop_spin_max)
	_angular_velocity = randf_range(-_t.drop_base_spin, _t.drop_base_spin) * spin


func _process(delta: float) -> void:
	# 暂停时不落、倍速时同步：只认 ctx 的时钟，不用 Engine.time_scale
	if _clock == null or _clock.paused or _t == null:
		return
	var dt := delta * maxf(0.1, _clock.speed)
	_life += dt
	_velocity.y += _t.drop_gravity * dt
	global_position += _velocity * dt
	rotation += _angular_velocity * dt

	_keep_in_row()

	if global_position.y >= _ground_y:
		global_position.y = _ground_y
		if _velocity.y > 0.0:
			_velocity.y = -_velocity.y * _t.drop_bounce
		_velocity.x *= _t.drop_friction
		_angular_velocity *= _t.drop_angular_damp
		if absf(_velocity.y) < _t.drop_min_bounce_speed:
			_settle()

	_update_shadow()
	if _fading:
		var alpha := 0.0
		for sp: Sprite2D in _sprites:
			sp.modulate.a = maxf(0.0, sp.modulate.a - dt / maxf(_t.drop_fade_time, 0.01))
			alpha = sp.modulate.a
		if alpha <= 0.0:
			queue_free()
	elif _settled or _life >= _t.drop_lifetime:
		_fading = true


## 只卡**纵向**：碰到行顶就把上抛速度清掉（不反弹，避免"乒乓"感）。
## 横向完全不管 —— 碎片可以飞出草坪落到人行道上（测试/观感都需要）。
func _keep_in_row() -> void:
	if band.size.y <= 0.0:
		return
	if global_position.y < band.position.y:
		global_position.y = band.position.y
		if _velocity.y < 0.0:
			_velocity.y = 0.0


## 建落地投影：尺寸按碎片包围盒的横向尺寸估（没有就用 0.5 倍），贴在 `_ground_y`。
func _spawn_shadow() -> void:
	if _shadow_tex == null:
		_shadow_tex = load("res://assets/art/Base/Shadow.png") as Texture2D
	if _shadow_tex == null:
		return
	var w: float = 0.0
	for sp: Sprite2D in _sprites:
		if sp.texture == null:
			continue
		var sz: Vector2 = sp.texture.get_size() * sp.global_transform.get_scale().abs()
		w = maxf(w, sz.x)
	var sh := Sprite2D.new()
	sh.texture = _shadow_tex
	sh.top_level = true
	sh.z_index = -1
	var s: float = clampf(w / _shadow_tex.get_width() * 0.6, 0.25, 1.2)
	sh.scale = Vector2(s, s * 0.6)
	sh.modulate = Color(1, 1, 1, 0.32)
	add_child(sh)
	_shadow = sh
	_update_shadow()


## 影子跟着**横向**走、贴地面；掉落件越高越淡越小（WOC 的 `UpdateShadow(worldX)` 同款语义）。
func _update_shadow() -> void:
	if _shadow == null or not is_instance_valid(_shadow):
		return
	_shadow.global_position = Vector2(global_position.x, _ground_y)
	var h: float = maxf(0.0, _ground_y - global_position.y)
	var k: float = clampf(1.0 - h / 260.0, 0.35, 1.0)
	var a: float = 0.32 * k
	if not _sprites.is_empty():
		a *= maxf(0.0, _sprites[0].modulate.a)
	_shadow.modulate.a = a
	_shadow.scale.y = _shadow.scale.x * 0.6 * k


func _settle() -> void:
	if _settled:
		return
	_settled = true
	_velocity = Vector2.ZERO
	_angular_velocity = 0.0
