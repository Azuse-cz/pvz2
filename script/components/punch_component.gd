class_name PunchComponent
extends EmitComponent

## 近战直拳 / 上勾拳（菜问）。
##
## 和远程最大的区别：**没有弹体、没有出口点**，命中范围就是预制体里
## `HitBox/CollisionShape2D` 那个矩形 —— 想打多远、打多高，在编辑器里拖它，
## 代码里不存第二份"格"数值（`HitBox` 的形状归使用者，见 `hit_box.gd`）。
##
## 一次出手（`start()`）做三件事：
##   1. 用判定矩形扫两侧目标，按 PvZ2 的规则挑招式（招式名是美术契约，见下）；
##   2. 播片段，并记下命中时刻 = 片段长度 × `impact_ratio`；
##   3. 到点统一结算（前 / 后 / 两侧），重拳把目标推开（击退）。
##
## 招式（对应 PvZ2 的 5 个攻击片段）：
##   只有前方 → `anim_front`（右直拳）；前方目标**残血 < 重拳伤害** → `anim_front_heavy`（右上勾）
##   只有后方 → `anim_back`（左直拳）；同上 → `anim_back_heavy`（左上勾）
##   两侧都有 → `anim_both`（前后各一拳，两边都吃轻拳伤害）
##
## 节奏复用 `EmitComponent`（interval / 冷却 / action_rate），但**不使用出口点**：
## 什么时候出手由状态机决定（idle 问 `can_punch() and has_target()` → 切 attack），
## 本组件只回答"能不能打"、"打哪边"、"什么时候结算"。
##
## 判定为什么用数学而不是 Area2D overlap：近战是每 0.3 秒问一次的**低频**判定，
## 而 Area2D 的 overlap 至少要一个物理帧才建立（`BOX_WARMUP` 那套兜底），
## 刚种下 / 刚被推开的僵尸第一帧会漏。形状仍然是唯一权威 —— 只是把它当矩形算。

@export_group("数值（由数据表灌入）")
## 轻拳伤害。0 = 未配置。
@export var damage: float = 0.0
## 重拳伤害（上勾拳）。目标剩余血 < 这个值才用上勾拳收尾。
@export var damage_heavy: float = 0.0
## 重拳击退距离（格）。0 = 不击退。
@export var knockback_cells: float = 0.0

@export_group("动画（美术契约）")
@export var anim_front: StringName = &"attack"
@export var anim_back: StringName = &"attack2"
@export var anim_both: StringName = &"attack3"
@export var anim_front_heavy: StringName = &"attack4"
@export var anim_back_heavy: StringName = &"attack5"
## 命中时刻占片段长度的比例（0.45 ≈ 拳头顶出去那一下）。
## 动画没有 method 轨道，近战的"出拳帧"用比例表达；改美术后按需微调。
@export_range(0.05, 0.95, 0.01) var impact_ratio: float = 0.45

## 这一拳还没打完（用来让状态机判断什么时候回 idle）。
var _swing_left: float = 0.0
## 距离结算还有多久；< 0 = 没有待结算的一拳。
var _impact_left: float = -1.0
## 本次出手锁定的目标与结算方式。
var _front: ZombieBase = null
var _back: ZombieBase = null
var _heavy: bool = false

## 最近一次出手用的片段 / 击退次数（调试与测试用）。
var last_anim: StringName = &""
var pushes: int = 0

## 只打一次告警：HitBox 形状配错时不刷屏。
var _warned_shape: bool = false


func _init() -> void:
	component_id = &"punch"


# ------------------------------------------------------------------
# 查询（状态机用）
# ------------------------------------------------------------------

## 能不能起手（冷却走完、上一拳打完、不在开大）。
func can_punch() -> bool:
	var plant := host as PlantBase
	if plant != null and plant.plantfood_active:
		return false
	return is_ready() and not is_busy()


## 判定矩形里有没有可打的目标（前后都算）。
func has_target() -> bool:
	_scan()
	return _front != null or _back != null


## 这一拳是否还没播完。
func is_busy() -> bool:
	return _swing_left > 0.0


## 丢掉手里还没落的那一拳（开大 / 死亡 / 铲除时用）。
##
## 起手后到命中帧之间有一段延迟（`impact_ratio`），这期间如果切进大招，
## `tick()` 仍会照常倒计时并 `_resolve()` —— 那就是"plantfood_on 阶段凭空掉血"。
## 大招开始前必须先 cancel，伤害只在 plantfood 正片里出现。
func cancel() -> void:
	_impact_left = -1.0
	_swing_left = 0.0
	_front = null
	_back = null
	_heavy = false


# ------------------------------------------------------------------
# 出手
# ------------------------------------------------------------------

## 起手：锁目标 → 挑招式 → 播动画 → 记命中时刻。没有目标返回 false（不播）。
func start() -> bool:
	if host == null or host.visual == null:
		return false
	_scan()
	if _front == null and _back == null:
		return false
	var anim: StringName = _pick_anim()
	last_anim = anim
	_heavy = anim == anim_front_heavy or anim == anim_back_heavy
	host.visual.play_action(anim)
	_play_punch_sfx()
	var clip: float = host.visual.action_length(anim)
	# **挥拳时长 = 片段长度（不小于攻击间隔）**（2026-12-06）：
	# 原来写死 `interval`（0.3s），而 `attack3`（前后各一拳）是 0.667s、
	# `attack4/5`（上勾拳）是 0.5s —— 动画只演到 45%，剩下的收招/收拳被硬切，
	# 玩家看到的就是"打一下卡一下"。现在让片段演完再算打完；短片段仍受 interval 约束。
	_swing_left = maxf(maxf(0.05, interval), clip)
	_impact_left = maxf(0.02, clip * impact_ratio)
	return true


## 出拳音效：直拳 / 上勾拳各一条，键名来自数据表（中央注册表，缺省静默）。
## 只在这里播一次 —— 开大 25 连拳不逐拳播，和开火音效同一口径。
func _play_punch_sfx() -> void:
	var plant := host as PlantBase
	if plant == null:
		return
	var pd: PlantDefinition = plant.plant_data
	if pd == null:
		return
	AudioManager.play(pd.punch_sfx_heavy if _heavy else pd.punch_sfx)


func tick(delta: float) -> void:
	super(delta)
	if _impact_left >= 0.0:
		# 命中帧跟着**动画**走：动画被减速时拳头也晚一点落（用 motion_scale，不用 action_rate）。
		var rate: float = 1.0
		if host != null and host.visual != null:
			rate = maxf(0.01, host.visual.motion_scale())
		_impact_left -= delta * rate
		if _impact_left <= 0.0:
			_impact_left = -1.0
			_resolve()
	if _swing_left > 0.0:
		_swing_left = maxf(0.0, _swing_left - delta)


# ------------------------------------------------------------------
# 开大：范围连打（25 拳 × 60）
# ------------------------------------------------------------------

## 一拳打**范围**内所有僵尸：横向沿用 HitBox 的矩形，纵向 = 本行 + 上下各 `rows` 行。
## 返回打到的目标数（调试 / 测试用）。
func punch_area(amount: float, rows: int = 1) -> int:
	if host == null or host.ctx == null:
		return 0
	var rect := attack_rect()
	if rect.size.x <= 0.0:
		return 0
	var count: int = 0
	for e in host.ctx.registry.of_kind(GameEnums.KIND_ZOMBIE):
		var z := e as ZombieBase
		if z == null or not is_instance_valid(z) or not z.is_targetable():
			continue
		if absi(z.line - host.line) > rows:
			continue
		var x: float = z.global_position.x
		if x < rect.position.x or x > rect.end.x:
			continue
		host.ctx.deal_damage(z, HitInfo.make(amount, GameEnums.DamageKind.NORMAL, host))
		count += 1
	return count


# ------------------------------------------------------------------
# 判定
# ------------------------------------------------------------------

## 判定矩形（**世界坐标**）：直接读 `HitBox/CollisionShape2D` 的矩形尺寸与位置。
## 想改范围就在编辑器里拖，这里不存第二份数值。
func attack_rect() -> Rect2:
	if host == null:
		return Rect2()
	var cs := host.get_node_or_null("HitBox/CollisionShape2D") as CollisionShape2D
	if cs == null:
		return Rect2()
	var shape := cs.shape as RectangleShape2D
	if shape == null:
		if not _warned_shape:
			_warned_shape = true
			push_warning("PunchComponent: %s 的 HitBox 不是 RectangleShape2D，近战打不到人" % host.name)
		return Rect2()
	var size: Vector2 = shape.size * cs.get_global_transform().get_scale().abs()
	return Rect2(cs.global_position - size * 0.5, size)


## 扫两侧最近的目标：前方取最靠左（离植物最近），后方取最靠右。
## 只认同行的僵尸（PvZ2 的 detector 也是一行高）。
func _scan() -> void:
	_front = null
	_back = null
	if host == null or host.ctx == null:
		return
	var rect := attack_rect()
	if rect.size.x <= 0.0:
		return
	var plant_x: float = host.global_position.x
	for e in host.ctx.registry.of_kind(GameEnums.KIND_ZOMBIE):
		var z := e as ZombieBase
		if z == null or not is_instance_valid(z) or not z.is_targetable():
			continue
		if z.line != host.line:
			continue
		var x: float = z.global_position.x
		if x < rect.position.x or x > rect.end.x:
			continue
		if x >= plant_x:
			if _front == null or x < _front.global_position.x:
				_front = z
		else:
			if _back == null or x > _back.global_position.x:
				_back = z


func _pick_anim() -> StringName:
	if _front != null and _back != null:
		return anim_both
	if _front != null:
		return anim_front_heavy if _is_finisher(_front) else anim_front
	if _back != null:
		return anim_back_heavy if _is_finisher(_back) else anim_back
	return anim_front


## 这一拳能不能直接打死（对齐 PvZ2：`leftHealthForBonkChoy() < DamageHeavy` 才换上勾拳）。
## 剩余血 = 本体 + 所有防具层（戴帽子的僵尸不该在帽子上半截就吃上勾拳）。
func _is_finisher(z: ZombieBase) -> bool:
	if damage_heavy <= 0.0:
		return false
	return _remaining_hp(z) < damage_heavy


func _remaining_hp(z: ZombieBase) -> float:
	var hp: float = z.health.hp if z.health != null else 0.0
	if z.armor != null:
		for layer in z.armor.layers:
			hp += maxf(0.0, layer.hp)
	return hp


## 到点结算：两侧都打的招式两个目标各吃一发；上勾拳额外把目标推开。
func _resolve() -> void:
	var amount: float = damage_heavy if _heavy else damage
	if amount <= 0.0:
		return
	var targets: Array[ZombieBase] = []
	if _front != null and is_instance_valid(_front):
		targets.append(_front)
	if _back != null and is_instance_valid(_back):
		targets.append(_back)
	var hit := HitInfo.make(amount, GameEnums.DamageKind.NORMAL, host)
	if _heavy:
		hit.tag = &"uppercut"
	for z in targets:
		if not z.is_targetable():
			continue
		host.ctx.deal_damage(z, hit)
		if _heavy:
			_push_away(z)
	_front = null
	_back = null


## 击退：把目标沿"远离植物"的方向推开（重拳专有）。
func _push_away(z: ZombieBase) -> void:
	if knockback_cells <= 0.0 or z.move == null or host.ctx == null or host.ctx.grid == null:
		return
	var px: float = host.ctx.grid.cells_to_px(knockback_cells)
	var dir: float = signf(z.global_position.x - host.global_position.x)
	if is_zero_approx(dir):
		dir = 1.0
	z.move.push(dir * px)
	pushes += 1
