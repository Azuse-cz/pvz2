class_name SunField
extends DropFieldBase

## 阳光系统：入场（下落 / 弹出）、落地等待、过期淡出都在这里；
## **收集链**（点选 → 飞向 HUD → 到达加值 → 回收）由 DropFieldBase 统一实现，
## 叶绿素掉落物用的是同一条链，不在这里再写第二份。
##
## 阳光节点（SunDrop）只是被驱动的表现：系统算好位置 / 透明度再写进去。
##
## 阶段：FALLING / POPPING ──落地──> LANDED ──超时──> FADING ──> 回收
##                                    │
##                               点击 ──> 基类 collecting（飞行）──> 加值回收
## LANDED 的剩余时间进入警示窗口后会闪烁，越接近过期闪得越快。
## tick 由 BattleContext 驱动（ctx._tick_sun_drops），暂停/倍速统一。

## FLYING 只用于 phase_of / debug 展示：实际飞行由基类 Entry.collecting 驱动。
enum Phase {
	FALLING,
	POPPING,
	LANDED,
	FLYING,
	FADING,
}

const PHASE_NAMES: Array[StringName] = [&"falling", &"popping", &"landed", &"flying", &"fading"]

## 落地后能待多久（秒，逻辑时间）。初值来自 tuning_all.gd 的 sun_lifetime。
var expire_time: float = 8.0
## 过期淡出时长（秒）。
var fade_time: float = 0.6
## 阳光场景路径（一般是 res://scenes/drop/sun.tscn）。
@export_file("*.tscn") var sun_scene_path: String = "res://scenes/drop/sun.tscn"


func _ready() -> void:
	_apply_tuning()


## 时间参数只有一个来源：全局调参表。运行时可写（测试用短时间跑过期流程）。
func _apply_tuning() -> void:
	var t := GameData.get_tuning()
	if t == null:
		return
	expire_time = t.sun_lifetime
	fade_time = t.sun_fade_time
	fly_duration = t.sun_fly_duration
	warn_time = t.drop_warn_time
	blink_hz_min = t.drop_blink_hz_min
	blink_hz_max = t.drop_blink_hz_max


# ------------------------------------------------------------------
# DropFieldBase 钩子
# ------------------------------------------------------------------

func _collect_target() -> Vector2:
	return ctx.sun_target_world if ctx != null else Vector2.ZERO


## 拾取阳光：点击 / 自动收集**真正开始飞行**时播一次。
## 键名来自调参表；几个变体由注册表决定，调用点不需要知道。
func begin_collect(e: Entry) -> void:
	super(e)
	if e != null and e.collecting:
		var t: TuningDefinition = GameData.get_tuning()
		if t != null:
			AudioManager.play(t.sun_collect_sfx)


func _grant(e: Entry) -> void:
	if ctx == null:
		return
	var n: SunDrop = e.node as SunDrop
	if n == null:
		return
	ctx.wallet.add_sun(n.sun_value)
	if ctx.hud != null:
		ctx.hud.flash_sun()


## 只处理阳光自己的阶段；收集飞行由基类 tick 分发，不在这里写。
func _tick_own(e: Entry, delta: float) -> void:
	match e.phase:
		Phase.FALLING, Phase.POPPING:
			if e.motion != null and e.motion.step(delta):
				_land(e)
			if is_instance_valid(e.node) and e.motion != null:
				e.node.place_at(e.motion.position)
		Phase.LANDED:
			e.timer -= delta
			# 剩余时间进入警示窗口后开始闪，越接近过期闪得越快。
			e.node.set_alpha(blink_alpha(e, e.timer, delta))
			if e.timer <= 0.0:
				_begin_fade(e)
		Phase.FADING:
			e.timer -= delta
			e.node.set_alpha(e.timer / maxf(fade_time, 0.01))
			if e.timer <= 0.0:
				_remove(e)


## 淡出中的阳光不能再被点选。
func _can_collect(e: Entry) -> bool:
	return e.phase != Phase.FADING


# ------------------------------------------------------------------
# 生成
# ------------------------------------------------------------------

## 生成一颗阳光。生成方只给描述，怎么演、活多久由本系统决定。
func spawn(spec: SunSpawn) -> SunDrop:
	if ctx == null or spec == null or ctx.is_over() or ctx.entity_root == null:
		return null
	var scene: PackedScene = load(sun_scene_path)
	if scene == null:
		push_error("SunField: 无法加载阳光场景 %s" % sun_scene_path)
		return null

	var node := scene.instantiate() as SunDrop
	ctx.entity_root.add_child(node)

	var e := Entry.new()
	e.node = node
	e.motion = SunMotion.new()
	node.setup(spec.value, _on_hotspot_pressed.bind(e))
	node.place_at(spec.from)

	if spec.mode == SunSpawn.Mode.POP:
		e.phase = Phase.POPPING
		e.motion.begin_pop(spec.from, spec.to, spec.pop_height, spec.pop_duration)
	else:
		e.phase = Phase.FALLING
		e.motion.begin_fall(spec.from, spec.to.y, spec.fall_speed)

	_entries.append(e)
	return node


func _land(e: Entry) -> void:
	e.phase = Phase.LANDED
	e.timer = expire_time
	e.node.set_interactive(true)


func _begin_fade(e: Entry) -> void:
	e.phase = Phase.FADING
	e.timer = fade_time
	e.node.set_interactive(false)


## 收集请求（热区点击 / 自动收集走同一个入口）。
func _on_hotspot_pressed(e: Entry) -> void:
	if not _entries.has(e):
		return
	if e.phase != Phase.FALLING and e.phase != Phase.POPPING and e.phase != Phase.LANDED:
		return
	begin_collect(e)


# ------------------------------------------------------------------
# 对外查询（战斗输入 / 调试 / 测试）—— 接口与改动前一致
# ------------------------------------------------------------------

## 请求收集某颗阳光（等价于点它一下）。
func collect(sun: SunDrop) -> void:
	if not is_instance_valid(sun):
		return
	request_collect(sun)


## 返回点击半径内最靠近的阳光（没有则 null）。
func sun_at(pos: Vector2, radius: float = 70.0) -> SunDrop:
	return drop_at(pos, radius) as SunDrop


func suns() -> Array[SunDrop]:
	var out: Array[SunDrop] = []
	for e in entries():
		if not is_instance_valid(e.node):
			continue
		var n: SunDrop = e.node as SunDrop
		if n != null:
			out.append(n)
	return out


## 当前阶段名（调试 / 测试用）：falling / popping / landed / flying / fading。
func phase_of(sun: SunDrop) -> StringName:
	if not is_instance_valid(sun):
		return &""
	for e in entries():
		if e.node == sun:
			return &"flying" if e.collecting else PHASE_NAMES[e.phase]
	return &""


## 调试渲染用的快照（不把内部 Entry 暴露出去）。
func debug_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in entries():
		if not is_instance_valid(e.node):
			continue
		var remain: float = 1.0
		if e.phase == Phase.LANDED and not e.collecting and expire_time > 0.0:
			remain = clampf(e.timer / expire_time, 0.0, 1.0)
		elif e.phase == Phase.FADING or e.collecting:
			remain = 0.0
		var n: SunDrop = e.node as SunDrop
		out.append({
			"position": e.node.global_position,
			"value": n.sun_value if n != null else 0,
			"radius": e.node.collect_radius(),
			"phase": &"flying" if e.collecting else PHASE_NAMES[e.phase],
			"remain": remain,
		})
	return out
