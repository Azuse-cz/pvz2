extends Node2D

## 战斗场景控制器：**选卡 → 开始 → 战斗 → 结算**。
##
## 只做四件事：接线（ctx / hud / overlay）、阶段门（PICK / BATTLE / OVER）、
## 按关卡时间轴放僵尸、把输入分发给当前手持。
##
## 阶段门的价值：读场景时战斗时钟是暂停的，波次、阳光、卡槽冷却都不动；
## 玩家在选卡面板点「开始游戏」后才真正开打（原版 Let's Rock 的语义）。

## 关卡 ID（对应 GameData 里 LevelDefinition.id，数据在 script/data/levels/）。
@export var level_id: StringName = &"level_1"

## 运行时解析出的关卡定义。由 GameData 统一提供，场景里不直连任何数据文件。
var level: LevelDefinition = null

## 关卡模块运行器：按 level.modules 实例化常驻系统（天降阳光 / 种子库 / 小推车开关）。
## **启用哪些系统由关卡 JSON 决定**，不再由战斗场景里挂什么节点决定。
var level_modules: LevelModuleRunner = null

## 关卡事件运行器：按 level.events 的时间轴实例化独立事件（沙尘暴等）。
## 事件不绑定舞台背景；tick / reset 由 ctx 统一驱动。
var level_events: LevelEventRunner = null

## 已触发过 on_wave_started 的波次下标（0 起）。同一波只在第一条出场时触发一次。
var _last_wave_index: int = -1
## 只读游标：波号推进用（和 ctx.wave_index 解耦 —— 那个管"放到第几个僵尸"）。
var _wave_scan: int = 0
var _event_scan: int = 0
## 预置植物里标了 plantfood 的：等真正开打后再开大（选卡阶段时钟暂停）。
var _opening_food: Array[PlantBase] = []

## 阶段：选卡 / 战斗 / 结算。PICK 时时钟暂停且输入不落子。
enum Phase { PICK, BATTLE, OVER }
var phase: Phase = Phase.PICK

## 本局选中的植物（选卡确认后填入卡槽，重开时沿用）。
var picked: Array[StringName] = []

## 手持状态：决定鼠标点击格位时发生什么。
enum Hand { NONE, SHOVEL, SEED, FOOD }

## 手持逻辑在 BattleHand（见 script/ui/battle_hand.gd）。
## hand / seed_id / shovel_mode 的**实际持有者**是它，这里用同名属性转发，
## 所以外部（指令栏、测试、草坪高亮）看到的还是 `battle.hand` / `battle.seed_id`。
var hand: int:
	get:
		return _hand.hand if _hand != null else Hand.NONE
	set(value):
		if _hand != null:
			_hand.hand = value
var seed_id: StringName:
	get:
		return _hand.seed_id if _hand != null else &""
	set(value):
		if _hand != null:
			_hand.seed_id = value
## 兼容字段：铲子模式开关（hand == SHOVEL 时为 true）。Lawn 高亮等仍引用它。
var shovel_mode: bool:
	get:
		return _hand.shovel_mode if _hand != null else false
	set(value):
		if _hand != null:
			_hand.shovel_mode = value
## 手持模块（空手 / 铲子 / 种子卡 / 叶绿素）。
var _hand: BattleHand = null
## 舞台呈现模块（贴图 / 相机 / 网格 / 小推车 / 运镜 / 预览）。
var _stage: BattleStagePresenter = null
## 渲染调试覆盖层（指令栏 `debug` 控制：关闭 / 格子地面失败区 / 碰撞盒 / 阳光区域 /
## 生成点待命位 / 全部）。
var debug_overlay: DebugOverlay = null
## 指令栏（T 开关）：只在做关卡/数值调试时用，不参与战斗逻辑。
var debug_console: DebugConsole = null
## 手持植物卡时的半透明预览（代码创建，不改 .tscn；见 script/ui/plant_preview.gd）。
var plant_preview: PlantPreview = null
## 铲子手持图标（代码创建，见 script/ui/shovel_cursor.gd）。
var shovel_cursor: ShovelCursor = null

@onready var stage_view: StageView = $Stage
@onready var lawn: BattleLawn = $Lawn
@onready var entity_root: Node2D = $Entities
@onready var ctx: BattleContext = $BattleContext
@onready var hud: BattleHud = $Hud

var _started: bool = false
var _result_shown: bool = false


## 本关 BGM：关卡 JSON 的 `music` > 舞台表的 `music`（地图背景音乐）
## > `(地图, normal)` 分层曲目 > `<map_id>_battle`。
## 三处都只填注册表的语义 id，这里不写死任何曲目名。
func _music_id_for(lv: LevelDefinition) -> StringName:
	if lv == null:
		return &""
	var stage_music: StringName = &""
	if lv.map_id != &"":
		var stage: StageDefinition = GameData.get_stage(lv.map_id)
		if stage != null:
			stage_music = stage.music
	return MusicDirector.battle_music_id(lv.music, lv.map_id, stage_music)


## 按战斗状态切音乐：有对应分层曲目就播，没有就回退到本关 BGM。
## `AudioManager.play_music` 对同一个 id 不会重启，所以未接曲目时听感完全不变；
## 以后往 `music_all.gd` 补 `(world, state)` 行即可自动生效，不用再改战斗代码。
func _play_state_music(state: StringName) -> void:
	AudioManager.play_music(
		MusicDirector.resolve_or(level.map_id, state, _music_id_for(level)))


func _ready() -> void:
	# 手持模块先建：它要读 hud / lawn（@onready 已就绪），_process 与输入都靠它。
	_hand = BattleHand.new(self)
	_stage = BattleStagePresenter.new(self)
	# 判负前先问舞台"本行推车还在不在"：物理触发区会漏高速僵尸，这里兜底。
	ctx.defense_guard = _stage
	# 兜底解冻：场景可能从"指令栏冻结"状态重开（map 指令重载场景时，
	# 旧场景的指令栏已被销毁、来不及 close()）——进场先清掉残留暂停，
	# 否则整局输入/_process 全死，表现为"卡住啥也干不了"。
	get_tree().paused = false
	# 世界地图选关传参（唯一允许的跨场景传参通道）：读一次就清空，
	# 否则下一次直接进战斗还会沿用上一关。
	if GameProgress.selected_level != &"":
		level_id = GameProgress.selected_level
		GameProgress.selected_level = &""
	level = GameData.get_level(level_id)
	assert(level != null, "找不到关卡：%s（检查 DataPacks.LEVEL_FILES 与 data/levels/）" % level_id)
	_apply_stage()
	_play_state_music(MusicDirector.STATE_CYS)

	# 网格参数只有一个来源：舞台数据 → Lawn（Lawn 是渲染器 + 唯一真相）。
	ctx.setup(entity_root, level, lawn.columns, lawn.rows, lawn.cell_size, lawn.origin)
	ctx.grid.defeat_offset_cells = lawn.defeat_offset_cells
	ctx.grid.stand_ratio = lawn.stand_ratio
	# 僵尸进门位置：优先舞台数据的**第一行基准点**（代码按行距递推，行数跟
	# 网格走，加行不用摆场景）；舞台没配再回退场景 ZombieSpawnPoint/Marker*。
	ctx.zombie_spawn_points = _collect_zombie_spawn_points()

	# 关卡里的格上物件（墓碑 / 弹坑）：位置由关卡数据给，board 是唯一持有者。
	# 铲子手持高亮、以后的种植/铲除判定都读 board.has_grid_item()。
	for item in level.grid_items:
		if item is Array and item.size() >= 3:
			ctx.board.set_grid_item(Vector2i(int(item[1]), int(item[2])), StringName(item[0]))

	# 关卡事件时间轴：事件实现是独立场景，挂在这个运行器下；ctx 统一 tick / reset。
	level_events = LevelEventRunner.new()
	level_events.name = "LevelEvents"
	add_child(level_events)
	level_events.setup(ctx, level.events)
	ctx.level_events = level_events

	# 手持植物预览：代码创建挂在战斗场景根下（不是实体，不进注册表）
	plant_preview = PlantPreview.new()
	plant_preview.name = "PlantPreview"
	add_child(plant_preview)
	plant_preview.setup(ctx.grid, ctx)

	shovel_cursor = ShovelCursor.new()
	shovel_cursor.name = "ShovelCursor"
	add_child(shovel_cursor)

	_plant_starting_defense()

	hud.setup(ctx, level)
	ctx.hud = hud
	hud.shovel_button.pressed.connect(func() -> void: set_shovel_mode(not shovel_mode))
	if hud.food_button != null:
		hud.food_button.pressed.connect(_on_food_pressed)
	hud.start_button.pressed.connect(_on_start_pressed)
	# 暂停 = 停逻辑时钟（ctx.clock）；加速 = 1× / 2× 切换。
	hud.pause_button.toggled.connect(_on_pause_toggled)
	hud.speed_button.toggled.connect(_on_speed_toggled)

	# 关卡模块：由 level.modules 决定本关启用哪些常驻系统。
	# 模块只从数据拿参数，不依赖场景节点 —— 加/删系统不用改 battle.tscn。
	level_modules = LevelModuleRunner.new()
	level_modules.name = "LevelModules"
	add_child(level_modules)
	level_modules.setup(ctx, level.modules)
	ctx.level_modules = level_modules
	# 小推车是关卡可选系统（舞台数据只提供皮肤与待命位）。
	if _has_module(&"lawn_mowers"):
		_spawn_lawn_movers()

	_refresh_sun_target()
	hud.observe_pressed.connect(_on_observe_pressed)
	debug_overlay = get_node_or_null("DebugOverlay") as DebugOverlay
	if debug_overlay != null:
		debug_overlay.setup(ctx, lawn)
		# 布局点喂给调试层（F4 的 SPAWN 档画出来）：小推车待命位按行递推，
		# 僵尸生成点用实际生效的那份（数据或 Marker 兜底）。
		if ctx.grid != null:
			var mower_pts := PackedVector2Array()
			for line in range(1, ctx.grid.rows + 1):
				mower_pts.append(_mower_point(line))
			debug_overlay.set_layout_points(mower_pts,
				PackedVector2Array(ctx.zombie_spawn_points))
	# 指令栏：节点在代码里建（不进场景树文件，转换/重导出场景也不会被冲掉）
	debug_console = DebugConsole.new()
	add_child(debug_console)
	debug_console.setup(self)
	hud.show_level_intro(level.level_name)
	_started = true

	if _seed_bank_module() != null:
		_enter_pick()
	else:
		# 没有种子库的关卡：跳过选卡，直接开打（预置植物 / 事件照常生效）。
		hud.set_start_visible(false)
		hud.set_observe_visible(false)
		start_battle([])


## 舞台（这个世界长什么样）全部来自数据：`level.map_id` → `StageDefinition`。
## 指令栏 `map <stage_id>` 可临时覆盖（GameData.debug_map_override，重开场景生效）。
## 场景里只留空壳节点（Background / LawnTiles / Camera2D），
## 这里把贴图、取景、草坪网格灌进去 —— 换世界 = 改数据表一行。
## 关卡玩法系统（天降阳光 / 种子库 / 小推车）由 level.modules 决定，见 LevelModuleRunner。
## 舞台呈现（贴图 / 相机 / 网格 / 小推车皮肤）在 BattleStagePresenter。
func _apply_stage() -> void:
	_stage.apply_stage()


# ------------------------------------------------------------------
# 阶段
# ------------------------------------------------------------------

## 选卡阶段：时钟暂停，等玩家在面板上选卡、点右下「开始游戏」。
func _enter_pick() -> void:
	if _seed_bank_module() == null:
		start_battle([])
		return
	phase = Phase.PICK
	ctx.set_paused(true)
	hud.shovel_button.visible = false
	hud.set_wave_meter_visible(false)      # 选卡阶段不显示波次条
	# PvZ 顺序：**先摇镜头**（看右侧"即将来袭"的僵尸），到位后才拉起种子库 + 选卡面板。
	hud.set_start_visible(false)
	var ids := _pickable_ids()
	_spawn_preview_zombies()
	await _camera_pan_to(_cam_home + Vector2(BattleStagePresenter.PICK_PAN_PX, 0.0))
	if not is_inside_tree() or phase != Phase.PICK:
		return                    # 运镜期间被重开/切走了，别再弹 UI
	_open_pick_ui(ids)


## 运镜到位后拉起选卡 UI（种子库 + 选卡面板 + 开始按钮）。
func _open_pick_ui(ids: Array[StringName]) -> void:
	var world := _world_id()
	hud.enter_pick()
	hud.set_start_visible(true)
	hud.set_start_enabled(false)
	hud.bank.set_world(world)
	var sb := _seed_bank_module()
	var max_pick: int = sb.max_pick if sb != null else 0
	# 选卡展示台的植物预览要挂到 GPU（向日葵这类美术纹理已清的单位没有 CPU 图可画），
	# 上下文必须在 `open()` 之前注入 —— 它会在 open 里就 `show_plant(ids[0])`。
	hud.panel.battle_ctx = ctx
	hud.panel.open(ids, mini(max_pick, ids.size()), hud.bank, world, _on_pick_count_changed)
	hud.set_observe_visible(true)
	observing = false
	_observe_busy = false


## 卡面底图用的世界：来自关卡数据的 map_id（front_yard_day 会映射成 modernday）。
func _world_id() -> StringName:
	return level.map_id if level != null and level.map_id != &"" else &"modernday"


## 本关启用的模块查询（系统开关只由关卡数据决定）。
func _has_module(id: StringName) -> bool:
	return level_modules != null and level_modules.has_module(id)


## 本关的种子库模块；null = 这关没有选卡（直接开打）。
func _seed_bank_module() -> SeedBankModule:
	if level_modules == null:
		return null
	return level_modules.get_module(&"seed_bank") as SeedBankModule


## 可选的植物：Catalog 里配了 prefab 的条目（没美术的先不出现在选卡里），
## 再按本关 `seed_bank` 模块的白名单 / 黑名单过滤。
func _pickable_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	var sb := _seed_bank_module()
	for d in GameData.get_all_plants():
		if d == null or d.prefab == null:
			continue
		if sb == null or sb.allows(d.id):
			out.append(d.id)
	return out


## 选卡数量变化：至少 1 张才能点开始。
func _on_pick_count_changed(n: int) -> void:
	hud.set_start_enabled(n >= 1)


## 右下「开始游戏」：把种子栏里已有的卡带进战斗。
## 相机两段式摇镜（PvZ 式）：先 0.72s 加速到目标前 120px，再 0.48s 滑到位。
## 只动 position，**不动 zoom** —— 缩放推近不是原版做法。
## 两段式摇镜（实现在 BattleStagePresenter；await 语义不变）。
func _camera_pan_to(target: Vector2) -> void:
	await _stage.pan_to(target)


func _spawn_preview_zombies() -> void:
	_stage.spawn_preview_zombies()


func _clear_preview_zombies() -> void:
	_stage.clear_preview()


func _on_start_pressed() -> void:
	if phase != Phase.PICK or observing or _observe_busy:
		return
	var ids: Array[StringName] = hud.bank.ids()
	if ids.is_empty():
		return
	# 选卡界面的「开始游戏」按钮；空选卡不播（上面已经 return）。
	var t: TuningDefinition = GameData.get_tuning()
	if t != null:
		AudioManager.play(t.start_game_sfx)
	_begin_battle(ids)


## 开战前的完整序列（PvZ 顺序）：收起选卡 UI → 镜头摇回草坪 → 「好…准备…开始！」
## → 真正进入战斗。测试入口 `start_battle()` 仍是不带演出的直达入口。
func _begin_battle(ids: Array[StringName]) -> void:
	hud.set_start_enabled(false)
	hud.set_start_visible(false)
	hud.set_observe_visible(false)
	# 种子库往下钻出屏幕再收起（0.4s，和摇回草坪同时进行）；不是原地消失。
	hud.panel.sink_and_close()
	await _camera_pan_to(_cam_home)
	if not is_inside_tree() or phase != Phase.PICK:
		return
	await hud.play_center_sequence(["好…", "准备…", "开始！"], 0.4,
		func(index: int) -> void:
			# 三段字幕各触发一次；id 全部来自调参表 `intro_sfx`（audio 注册表语义 id）。
			# 旧实现把「准备」漏掉、还给「开始」填了不存在的 &"plant"，两段都静默。
			var t: TuningDefinition = GameData.get_tuning()
			if t == null or index >= t.intro_sfx.size():
				return
			AudioManager.play(t.intro_sfx[index]))
	if not is_inside_tree() or phase != Phase.PICK:
		return
	start_battle(ids)


## 「观察场景」：选卡时把镜头摇回草坪看战场，再点一次回去。
## 两段顺序不能反：
##   看战场 = 先等种子库下拉完 → 再摇镜头（否则镜头先走，面板还挡在战场上）；
##   回选卡 = 先等镜头回原位   → 再拉起种子库（否则面板在镜头还在路上就挡住草坪）。
func _on_observe_pressed() -> void:
	if phase != Phase.PICK or _observe_busy:
		return
	_observe_busy = true
	observing = not observing
	hud.set_observe_visible(false)          # 演出期间先禁掉，防连点
	hud.set_start_visible(not observing)
	var target: Vector2 = _cam_home if observing else _cam_home + Vector2(BattleStagePresenter.PICK_PAN_PX, 0.0)
	if observing:
		# 面板 0.5s / 卡槽左移 0.3s，两个一起动；等较长的面板收完再动镜头。
		var sink_tw: Tween = hud.panel.set_observe(true)
		hud.bank.set_observe(true)
		if sink_tw != null and sink_tw.is_valid():
			await sink_tw.finished
		if not is_inside_tree() or phase != Phase.PICK:
			_observe_busy = false
			return
		await _camera_pan_to(target)
	else:
		await _camera_pan_to(target)
		if not is_inside_tree() or phase != Phase.PICK:
			_observe_busy = false
			return
		var raise_tw: Tween = hud.panel.set_observe(false)
		hud.bank.set_observe(false)
		if raise_tw != null and raise_tw.is_valid():
			await raise_tw.finished
	if not is_inside_tree() or phase != Phase.PICK:
		_observe_busy = false
		return
	hud.set_observe_visible(true)
	_observe_busy = false


## 开打。选卡阶段卡槽已实时填好；从这个入口进来时若不一致则补齐。
## 也是测试与调试的入口：直接给一组 id 即可跳过面板。
func start_battle(ids: Array[StringName]) -> void:
	picked = ids
	phase = Phase.BATTLE
	_play_state_music(MusicDirector.STATE_NORMAL)
	hud.set_wave_meter_visible(true)      # 开打才显示波次进度条（并从头开始）
	# 清掉预览僵尸；镜头回位只在"绕过演出直连开战"时补一次（正常流程已在 _begin_battle 里摇回）。
	_clear_preview_zombies()
	if absf(stage_view.camera.position.x - _cam_home.x) > 1.0:
		_camera_pan_to(_cam_home)
	_result_shown = false
	hud.shovel_button.visible = true
	hud.set_start_visible(false)
	if hud.bank.ids() != ids:
		hud.bank.fill(ids, select_seed)
	hud.enter_battle(select_seed)
	# 没有种子库的关卡：开打后种子栏/选卡面板仍保持隐藏。
	hud.set_seed_ui_visible(_seed_bank_module() != null)
	ctx.set_paused(false)
	_trigger_opening_plantfood()


func _plant_starting_defense() -> void:
	_opening_food.clear()
	for entry in level.pre_plants:
		if entry == null:
			continue
		var p := ctx.spawn_plant(entry.plant_id, entry.cell, false)  # false：预置，不扣阳光
		if p != null and entry.plantfood:
			_opening_food.append(p)


## 开局预置植物的大招：不消耗库存，等时钟恢复后才触发，避免选卡阶段提前开打。
func _trigger_opening_plantfood() -> void:
	for p in _opening_food:
		if is_instance_valid(p):
			p.activate_plantfood()
	_opening_food.clear()


## 小推车 / 出生点 / 运镜常量全在 BattleStagePresenter。
## observing / _observe_busy / _cam_home 用属性转发：flow_test 直接读
## `battle.observing` 与 `battle._cam_home`，内部逻辑写法也不变。
var observing: bool:
	get:
		return _stage.observing if _stage != null else false
	set(value):
		if _stage != null:
			_stage.observing = value
var _observe_busy: bool:
	get:
		return _stage.observe_busy if _stage != null else false
	set(value):
		if _stage != null:
			_stage.observe_busy = value
var _cam_home: Vector2:
	get:
		return _stage.cam_home if _stage != null else Vector2.ZERO


## 在指定行生成一辆小推车（调试指令 `mower on|off` 用）。
func spawn_mower_at(line: int, active: bool = true) -> LawnMower:
	return _stage.spawn_mower_at(line, active)


func _spawn_lawn_movers() -> void:
	_stage.spawn_all_mowers()


func _mower_point(line: int) -> Vector2:
	return _stage.mower_point(line)


func _collect_zombie_spawn_points() -> Array[Vector2]:
	return _stage.collect_spawn_points()


# ------------------------------------------------------------------
# 每帧
# ------------------------------------------------------------------

func _process(_delta: float) -> void:
	if not _started or ctx == null or phase == Phase.PICK:
		return

	# 手持那一摊（铲子图标跟随 / 十字带 / 植物虚影）全在 BattleHand。
	_hand.tick()
	_refresh_sun_target()

	if phase != Phase.BATTLE:
		return

	var t := ctx.clock.time

	# ① 波号推进：僵尸条目和**事件条目**都带 wave_index。
	# 只按 `level.waves`（僵尸）推进时，纯事件波（有 events 没有僵尸）永远不会"开始"，
	# 它的旗帜波逻辑（旗帜僵尸 / 波次条插旗）就整波丢掉。所以两条时间轴各自扫一遍，
	# 取到达的最大波号，再逐波通知。
	var reached: int = _last_wave_index
	while _wave_scan < level.waves.size() and level.waves[_wave_scan].at <= t:
		reached = maxi(reached, level.waves[_wave_scan].wave_index)
		_wave_scan += 1
	while _event_scan < level.events.size() and level.events[_event_scan].at <= t:
		reached = maxi(reached, level.events[_event_scan].wave_index)
		_event_scan += 1
	while _last_wave_index < reached:
		_last_wave_index += 1
		var wave_number: int = _last_wave_index + 1
		if level_modules != null:
			level_modules.on_wave_started(wave_number,
				level.is_flag_wave(wave_number), level.is_last_flag_wave(wave_number))

	# ② 出怪：与波号推进解耦，按时间轴把到点的僵尸放出去。
	#
	# **一帧最多放一只**（2026-12-05 修）：同一 `at` 的整波原来会在同一帧全部实例化，
	# 实测 5 只挤一帧 = 40 ms 尖峰（玩家侧就是"莫名其妙掉一下帧"）。分摊到相邻帧后
	# 每帧只有一只；出场时刻最多晚 N 帧（N = 这一波同时到点的只数），肉眼无感。
	if ctx.wave_index < level.waves.size() and t >= level.waves[ctx.wave_index].at:
		var w := level.waves[ctx.wave_index]
		ctx.spawn_zombie(w.zombie_id, w.line, NAN, w.carries_plantfood)
		ctx.wave_index += 1

	if ctx.is_over():
		phase = Phase.OVER
		_show_result()
		return

	# 波次出完且场上清空 -> 胜利。僵尸在"死亡表现"期间仍在注册表里，
	# 所以这里天然会等到彻底清零才判定。未触发 / 进行中的事件也算战斗内容
	# （沙尘暴还会继续送僵尸），不能让玩家在事件中途提前结算。
	if ctx.wave_index >= level.waves.size() and t > 3.0:
		if ctx.registry.count_kind(GameEnums.KIND_ZOMBIE) == 0 \
				and (level_events == null or not level_events.blocks_victory()):
			ctx.on_all_waves_cleared()


## HUD（CanvasLayer / 屏幕坐标）→ 战斗世界坐标。相机 zoom / 取景变化后每帧现算。
func _screen_to_world(screen: Vector2) -> Vector2:
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return screen
	var center := cam.get_screen_center_position()
	var half: Vector2 = get_viewport().get_visible_rect().size * 0.5
	return center + (screen - half) / cam.zoom


## 来源卡片在**世界坐标**里的矩形，供手持虚影算"离卡多近"。
## 卡槽在 HUD 的屏幕坐标里，而鼠标 / 预览在世界坐标里，不做换算会缩错一整个 zoom。
## 空矩形 = 取不到卡（无卡槽关卡 / 节点已释放），调用方据此跳过渐隐。
func seed_card_world_rect(id: StringName) -> Rect2:
	if hud == null:
		return Rect2()
	var card: PlantCard = hud.bank.card_of(id)
	if card == null or not is_instance_valid(card):
		return Rect2()
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return Rect2()
	var size_world: Vector2 = PlantCard.CARD_SIZE * card.scale / cam.zoom
	var center_world: Vector2 = _screen_to_world(
		card.global_position + PlantCard.CARD_SIZE * 0.5 * card.scale)
	return Rect2(center_world - size_world * 0.5, size_world)


## 收集飞行目标：HUD 阳光图标 / 叶绿素槽位的屏幕位置 → 世界坐标
## （布局变化后每帧都正确）。两类掉落物共用 DropFieldBase 的收集链，目标分开算。
func _refresh_sun_target() -> void:
	if get_viewport().get_camera_2d() == null:
		return
	ctx.sun_target_world = _screen_to_world(hud.sun_icon_screen_pos())
	var food_pos: Vector2 = hud.food_button_screen_pos()
	if food_pos != Vector2.ZERO:
		ctx.plantfood_target_world = _screen_to_world(food_pos)


func _show_result() -> void:
	# 胜利即记录进度（解锁下一关 / 下个世界）；输赢都允许重开。
	if ctx != null and ctx.result == GameEnums.MatchResult.WIN:
		GameProgress.mark_cleared(level_id)
	if _result_shown:
		return
	_result_shown = true
	_play_state_music(MusicDirector.STATE_VICTORY
		if ctx.result == GameEnums.MatchResult.WIN else MusicDirector.STATE_LOSE)
	set_shovel_mode(false)
	_hand.clear()
	hud.show_result_panel(ctx.result == GameEnums.MatchResult.WIN, _restart, _to_menu)


func _to_menu() -> void:
	# 暂停是整棵场景树级别的，切场景前必须解开，否则下一个场景一进来就是冻结的。
	get_tree().paused = false
	# 从世界地图进来的就回世界地图；从战斗直接起的（测试/调试）仍回主菜单。
	await SceneSwitch.change(get_tree(), "res://scenes/world_map.tscn")


# ------------------------------------------------------------------
# 暂停 / 加速
# ------------------------------------------------------------------

## 暂停按钮：**只停逻辑时钟**（`ctx.clock`），和空格键完全同一条语义。
##
## 以前这里用 `get_tree().paused`，空格用 `ctx.clock` —— 两套暂停并存：
## 空格暂停时死亡淡出 / 阳光飞行 / 推车入场仍在动，按钮暂停时又冻住了 UI 动画，
## 混着按还会互相覆盖导致恢复不回来。项目规则本来就是"暂停/倍速只走 ctx.clock"，
## 表现层永远按真实时间跑（见 game_clock.gd 顶部说明）。
func _on_pause_toggled(active: bool) -> void:
	if phase == Phase.OVER or (debug_console != null and debug_console.is_open()):
		hud.set_pause_active(false)
		return
	ctx.clock.paused = active


## 加速按钮：下拉图 = 2×。逻辑走 ctx.clock，**不用 Engine.time_scale**。
## 参考《超级对决》的点击反馈：切一次全屏闪白（开 2× 更亮，关 1× 轻一点）。
func _on_speed_toggled(active: bool) -> void:
	if phase != Phase.BATTLE:
		hud.set_speed_active(false)
		return
	var t: TuningDefinition = GameData.get_tuning()
	if t != null:
		AudioManager.play(t.speed_on_sfx if active else t.speed_off_sfx)
	ctx.set_speed(2.0 if active else 1.0)
	hud.flash_white(0.75 if active else 0.45)


# ------------------------------------------------------------------
# 手持 / 选择
# ------------------------------------------------------------------

## 手持逻辑都在 BattleHand（script/ui/battle_hand.gd）；
## 这里保留入口，外部（HUD 按钮 / 指令栏 / 测试）调用方式不变。
func set_shovel_mode(on: bool) -> void:
	_hand.set_shovel_mode(on)


func set_food_mode(on: bool) -> void:
	_hand.set_food_mode(on)


func select_seed(id: StringName) -> void:
	_hand.select_seed(id)


func _on_food_pressed() -> void:
	_hand.on_food_pressed()


## 铲子的格子高亮规则（纯函数，无头测试直接用；实现见 BattleHand）。
func _shovel_target_visible(cell: Vector2i) -> bool:
	return _hand.shovel_target_visible(cell)


## 十字带写入点（测试直接调用；实现见 BattleHand）。
func _update_crosshair(hover: Vector2i) -> void:
	_hand.update_crosshair(hover)




# ------------------------------------------------------------------
# 输入
# ------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if ctx == null:
		return
	# 指令栏开着时，键盘归它（否则在输入框里按 R 会把关卡重开）
	if debug_console != null and debug_console.is_open():
		return

	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_ESCAPE:
				_to_menu()
			KEY_R:
				if phase != Phase.PICK:
					_restart()
			KEY_SPACE:
				if phase == Phase.BATTLE:
					ctx.toggle_pause()
					# 键盘暂停也要让按钮的下拉图跟着变，否则两处状态会不一致。
					hud.set_pause_active(ctx.clock.paused)
			KEY_1:
				ctx.set_speed(1.0)
			KEY_2:
				ctx.set_speed(2.0)
			KEY_3:
				ctx.set_speed(0.5)
		return

	# 鼠标落子（铲子 / 种子卡 / 叶绿素 / 收集）全在 BattleHand。
	# 暂停只停时钟，输入不会像 get_tree().paused 那样被引擎挡住 —— 这里显式拦掉。
	if ctx.clock.paused:
		return
	_hand.handle_pointer(event)


# ------------------------------------------------------------------
# 重开
# ------------------------------------------------------------------

func _restart() -> void:
	# 重开先解冻：暂停按钮冻结的是整棵树，不解开 ctx.reset 也不会跑。
	get_tree().paused = false
	hud.set_pause_active(false)
	hud.set_speed_active(false)
	hud.hide_result_panel()
	set_shovel_mode(false)
	_hand.clear()
	_last_wave_index = -1
	_wave_scan = 0
	_event_scan = 0
	ctx.reset()
	# 重开后数值直接对齐，避免 HUD 从上一局的阳光/叶绿素一路滚下来。
	hud.snap_values()
	_result_shown = false
	phase = Phase.BATTLE
	_play_state_music(MusicDirector.STATE_NORMAL)
	hud.set_wave_meter_visible(true)      # 重开：波次条从头开始
	ctx.set_paused(false)
	_plant_starting_defense()
	_trigger_opening_plantfood()
	# 重开后 ctx.reset 已清掉场上实体（含小推车），按关卡模块重新铺。
	if _has_module(&"lawn_mowers"):
		_spawn_lawn_movers()
	# 重建卡槽以清掉冷却
	if not picked.is_empty():
		hud.bank.fill(picked, select_seed)
	hud.set_seed_ui_visible(_seed_bank_module() != null)
	hud.show_level_intro(level.level_name)
