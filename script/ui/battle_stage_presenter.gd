class_name BattleStagePresenter
extends RefCounted

## 舞台呈现：这个世界长什么样、镜头怎么摇、右侧站哪些"即将来袭"、小推车停哪。
##
## 从 `battle.gd` 拆出（它原来和阶段门、波次、手持挤在同一个 760 行文件里）。
##
## 边界 —— **只管"摆"，不管"算"**：
##   - 读舞台数据 → 灌贴图 / 相机 / 草坪网格 / 小推车皮肤；
##   - 选卡时的两段式运镜（PICK 右移 ↔ 开战回位）；
##   - 右侧预览僵尸（不注册、不 tick，只摆姿势）；
##   - 小推车与僵尸出生点的位置（舞台基准点 + 行距递推）。
## **不推进波次、不判胜负、不碰手持** —— 那些留在 battle。
##
## 需要战斗上下文时读 `_battle.ctx`，需要节点时读 `_battle.stage_view / lawn / hud`。

## 小推车本体预制体（逻辑 + 碰撞盒；皮肤由舞台数据给）。
const LAWN_MOWER_SCENE := "res://scenes/mower/lawn_mower.tscn"

## PvZ 式运镜（参考"超级对决"的 核心模块激活.gd：镜头右移/镜头左移）：
##   选卡阶段：镜头**整段右移** 600px，去看草坪右侧站着的一排"即将来袭"的僵尸；
##   开战：镜头再滑回原位（不是缩放推近 —— 原版没有那种运镜）。
## 每段都是"先蓄力后滑行"两截：0.72s EASE_IN 到目标前 120px + 0.48s EASE_OUT 到位。
const PICK_PAN_PX := 600.0
const PAN_SPRINT_TIME := 0.72
const PAN_GLIDE_TIME := 0.48

## 舞台相机默认值（apply_stage 从数据记下，开战时回位用）。
var cam_home: Vector2 = Vector2.ZERO
var cam_home_zoom: float = 0.5
## 观察场景状态：true = 镜头在草坪（面板下沉）；false = 镜头在右侧看"即将来袭"。
var observing: bool = false
## 观察切换的演出锁（防连点把镜头甩来甩去）。
var observe_busy: bool = false

## 本世界的小推车皮肤（apply_stage 时从舞台数据读入）。
var mower_skin: PackedScene = null
## 第一行基准点（舞台数据；ZERO = 未配置走老算法）。
var mower_pos: Vector2 = Vector2.ZERO
var zombie_spawn_pos: Vector2 = Vector2.ZERO

var _cam_tween: Tween = null
## 选卡阶段摆在草坪右侧的"即将来袭"僵尸（不注册、不 tick）。
var _preview: Array[ZombieBase] = []

var _battle: Node2D = null


func _init(p_battle: Node2D) -> void:
	_battle = p_battle


# ------------------------------------------------------------------
# 舞台数据 → 场景
# ------------------------------------------------------------------

## 舞台（这个世界长什么样）全部来自数据：`level.map_id` → `StageDefinition`。
## 指令栏 `map <stage_id>` 可临时覆盖（GameData.debug_map_override，重开场景生效）。
func apply_stage() -> void:
	var level: LevelDefinition = _battle.level
	var map_id: StringName = level.map_id
	if GameData.debug_map_override != &"":
		if GameData.get_stage(GameData.debug_map_override) != null:
			map_id = GameData.debug_map_override
		else:
			push_warning("地图覆盖 %s 找不到舞台，回退关卡默认 %s"
				% [GameData.debug_map_override, level.map_id])
	var def: StageDefinition = GameData.get_stage(map_id)
	if def == null:
		# 数据缺失不该让游戏崩：场景保持空壳，至少还能看出是"没配舞台"
		push_error("关卡 %s 的 map_id=%s 找不到舞台（检查 script/data/stages/stages_all.gd）"
			% [level.id, map_id])
		return
	if _battle.stage_view != null:
		_battle.stage_view.apply(def)
	# 网格参数落到 Lawn：它是渲染器，也是 BattleGrid 唯一的数据来源
	var lawn = _battle.lawn
	lawn.columns = def.columns
	lawn.rows = def.rows
	lawn.cell_size = def.cell_size
	lawn.origin = def.origin
	lawn.stand_ratio = def.stand_ratio
	lawn.defeat_offset_cells = def.defeat_offset_cells
	# 运镜的"原位"：舞台数据的取景。选卡推近之后要能原样回去。
	cam_home = def.camera_position
	cam_home_zoom = def.camera_zoom
	# 小推车皮肤（换皮不换属性）：这个世界用哪种车由舞台数据决定
	mower_skin = def.mower_scene
	# 第一行基准点（小推车待命位 / 僵尸生成点），其余行由代码按行距递推
	mower_pos = def.mower_pos
	zombie_spawn_pos = def.zombie_spawn_pos
	# 卡片类 UI 的缩放跟相机 zoom 联动（zoom 变了，卡片按反比缩回去）
	_battle.hud.fit_to_camera_zoom(def.camera_zoom)


# ------------------------------------------------------------------
# 运镜
# ------------------------------------------------------------------

## 相机两段式摇镜：先 0.72s 加速到目标前 120px，再 0.48s 滑到位。
## 只动 position，**不动 zoom** —— 缩放推近不是原版做法。
func pan_to(target: Vector2) -> void:
	var stage_view = _battle.stage_view
	if stage_view == null or stage_view.camera == null:
		return
	var cam: Camera2D = stage_view.camera
	if _cam_tween != null and _cam_tween.is_valid():
		_cam_tween.kill()
	var lead := Vector2(signf(cam.position.x - target.x) * 120.0, 0.0)
	var mid := target + lead
	_cam_tween = _battle.create_tween()
	_cam_tween.tween_property(cam, "position", mid, PAN_SPRINT_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_cam_tween.tween_property(cam, "position", target, PAN_GLIDE_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await _cam_tween.finished


# ------------------------------------------------------------------
# "即将来袭"预览
# ------------------------------------------------------------------

## 从关卡波次里取种类（首次出现顺序、最多 4 只），站在草坪右侧场外、按行纵向铺开。
## **不注册、不 tick**（只摆姿势），开战时清掉。
func spawn_preview_zombies() -> void:
	clear_preview()
	var ctx: BattleContext = _battle.ctx
	var level: LevelDefinition = _battle.level
	if ctx == null or ctx.grid == null or level == null:
		return
	var ids: Array[StringName] = []
	for w in level.waves:
		if not ids.has(w.zombie_id):
			ids.append(w.zombie_id)
		if ids.size() >= 4:
			break
	if ids.is_empty():
		return
	var base_x: float = ctx.grid.lawn_right() + 320.0
	var rows: int = maxi(1, ctx.grid.rows)
	for i in ids.size():
		var z := ctx.factory.create_zombie_preview(ids[i])
		if z == null:
			continue
		ctx.entity_root.add_child(z)
		# 纵向均匀铺开（1..rows 行），每只往右错开一点，避免完全重叠
		var line: int = 1 + int(round(float(i) * float(rows - 1) / float(maxi(1, ids.size() - 1))))
		line = clampi(line, 1, rows)
		z.global_position = Vector2(base_x + float(i) * 46.0, ctx.grid.line_stand_y(line))
		z.z_index = ctx.grid.z_row_top(line)
		z.pose_for_preview()
		_preview.append(z)


func clear_preview() -> void:
	for z in _preview:
		if is_instance_valid(z):
			z.queue_free()
	_preview.clear()


# ------------------------------------------------------------------
# 小推车 / 出生点
# ------------------------------------------------------------------

## 每行的推车（line -> 实体）。用于判负前的"本行还能不能救"兜底查询。
var _mowers: Dictionary[int, LawnMower] = {}


## 在指定行生成一辆小推车（调试指令 `mower on|off` 用；开局那一批走 spawn_all_mowers）。
## `active = false`：生成后不响应触发区（停着不动），只能被显式 force_start 驱动。
func spawn_mower_at(line: int, active: bool = true) -> LawnMower:
	var ctx: BattleContext = _battle.ctx
	if ctx == null or ctx.grid == null:
		return null
	if line < 1 or line > ctx.grid.rows:
		return null
	var m := load(LAWN_MOWER_SCENE).instantiate() as LawnMower
	if m == null:
		return null
	ctx.entity_root.add_child(m)
	m.set_skin(mower_skin)
	m.trigger_enabled = active
	m.global_position = mower_point(line)
	m.spawn(ctx, Vector2i(1, line))
	ctx.registry.add(m)
	_mowers[line] = m
	return m


## 开局每行一辆。
func spawn_all_mowers() -> void:
	var ctx: BattleContext = _battle.ctx
	if ctx == null or ctx.grid == null:
		return
	for line in range(1, ctx.grid.rows + 1):
		var m := load(LAWN_MOWER_SCENE).instantiate() as LawnMower
		if m == null:
			continue
		ctx.entity_root.add_child(m)
		m.set_skin(mower_skin)
		m.global_position = mower_point(line)
		m.spawn(ctx, Vector2i(1, line))
		ctx.registry.add(m)
		_mowers[line] = m
		# 显形时机在 LawnMower 自己身上：**本行开始入场那一刻**才出现
		# （选卡/开场字幕/错开等待期间都不可见），这里不统一控制。


## 僵尸走到失败线时的最后兜底：本行推车**还在场**就兜得住，返回 true。
##
## 待命状态下顺手 `force_start()` —— 高速僵尸可能一帧跨过物理触发区
## （TriggerArea 的 area_entered 只在那一下检查），不补这一刀就会走到失败线判负。
## 推车已经离场（is_removed）才返回 false，交给 ctx 判负。
func try_lawn_mower_save(line: int) -> bool:
	var m: LawnMower = _mowers.get(line)
	if m == null or not is_instance_valid(m) or m.is_removed:
		_mowers.erase(line)
		return false
	if not m.is_running:
		m.force_start()
	return true


## 小推车待命位：舞台数据给了第一行基准点就按行距递推（加行/6 行只动数据）；
## 没配回退"草坪左缘 + 站立线"的老算法。
func mower_point(line: int) -> Vector2:
	var ctx: BattleContext = _battle.ctx
	if mower_pos != Vector2.ZERO and ctx.grid != null:
		return mower_pos + Vector2(0.0, float(line - 1) * ctx.grid.cell_size.y)
	return Vector2(ctx.grid.lawn_left(), ctx.grid.line_stand_y(line))


## 僵尸进场点：优先舞台数据的**第一行基准点**按行距递推（代码控制，加行
## 不用摆场景）；舞台没配回退场景 `ZombieSpawnPoint/Marker*`（按 y 排序 = 行）。
func collect_spawn_points() -> Array[Vector2]:
	var out: Array[Vector2] = []
	var ctx: BattleContext = _battle.ctx
	if zombie_spawn_pos != Vector2.ZERO and ctx.grid != null:
		for line in range(1, ctx.grid.rows + 1):
			out.append(zombie_spawn_pos + Vector2(0.0, float(line - 1) * ctx.grid.cell_size.y))
		return out
	var root := _battle.get_node_or_null("ZombieSpawnPoint")
	if root == null:
		return out
	var markers: Array[Node2D] = []
	for c in root.get_children():
		if c is Node2D:
			markers.append(c as Node2D)
	markers.sort_custom(func(a: Node2D, b: Node2D) -> bool:
		return a.global_position.y < b.global_position.y)
	for m in markers:
		out.append(m.global_position)
	return out
