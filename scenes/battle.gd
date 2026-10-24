extends Node2D

## 战斗场景控制器。
##
## 玩法数据全部来自 `level`（LevelConfig 资源），换关卡只换资源，不改代码。
## 场景骨架都在 battle.tscn 里：Lawn / Entities / BattleContext / Hud。
## 这里只做三件事：接线、按时间轴放僵尸、处理输入。

@export var level: LevelConfig = null

@onready var lawn: BattleLawn = $Lawn
@onready var entity_root: Node2D = $Entities
@onready var ctx: BattleContext = $BattleContext
@onready var hud: BattleHud = $Hud

var _started: bool = false
var _result_shown: bool = false
## 铲子模式：开启后左键点格 = 铲除植物，右键 = 退出铲子。
var shovel_mode: bool = false


func _ready() -> void:
	assert(level != null, "battle.tscn 的根节点要指定 LevelConfig")

	# 网格参数只有一个来源：Lawn 节点的导出属性。
	ctx.setup(entity_root, level, lawn.columns, lawn.rows, lawn.cell_size, lawn.origin)

	_plant_starting_defense()

	hud.setup(ctx, level)
	hud.shovel_button.toggled.connect(func(on: bool) -> void: set_shovel_mode(on))
	hud.show_level_intro(level.level_name)
	_started = true


func _plant_starting_defense() -> void:
	for entry in level.pre_plants:
		if entry == null:
			continue
		ctx.spawn_plant(entry.plant_id, entry.cell, false)  # false：预置，不扣阳光


func _process(_delta: float) -> void:
	if not _started or ctx == null:
		return

	# 铲子模式：高亮鼠标所在格
	if shovel_mode:
		var hover := ctx.grid.cell_at(get_global_mouse_position())
		lawn.highlight_cell = hover if ctx.grid.is_inside(hover) else Vector2i(-1, -1)
	elif lawn.highlight_cell != Vector2i(-1, -1):
		lawn.highlight_cell = Vector2i(-1, -1)

	var t := ctx.clock.time

	# 按关卡时间轴放僵尸
	while ctx.wave_index < level.waves.size() and t >= level.waves[ctx.wave_index].at:
		var w := level.waves[ctx.wave_index]
		ctx.spawn_zombie(w.zombie_id, w.line)
		ctx.wave_index += 1

	if ctx.is_over():
		if not _result_shown:
			_result_shown = true
			hud.show_result("胜  利" if ctx.result == GameEnums.MatchResult.WIN else "僵尸吃掉了你的脑子")
		return

	# 波次出完且场上清空 -> 胜利。僵尸在"死亡表现"期间仍在注册表里，
	# 所以这里天然会等到彻底清零才判定。
	if ctx.wave_index >= level.waves.size() and t > 3.0:
		if ctx.registry.count_kind(GameEnums.KIND_ZOMBIE) == 0:
			ctx.on_all_waves_cleared()


func set_shovel_mode(on: bool) -> void:
	shovel_mode = on
	hud.set_shovel_active(on)
	if not on:
		lawn.highlight_cell = Vector2i(-1, -1)


func _unhandled_input(event: InputEvent) -> void:
	if ctx == null:
		return

	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_SPACE:
				ctx.toggle_pause()
			KEY_1:
				ctx.set_speed(1.0)
			KEY_2:
				ctx.set_speed(2.0)
			KEY_3:
				ctx.set_speed(0.5)
			KEY_R:
				_restart()
			KEY_ESCAPE:
				get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
		return

	# 种植 / 铲子：先反推格位，再按当前模式分发。
	# 手持语义学 PVZ-Godot_dream 的 HandManager：一次手持只做一件事，
	# 点击格子（无论成败）或点击空白后一律回空手，不残留手持状态。
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		var cell := ctx.grid.cell_at(get_global_mouse_position())

		if shovel_mode:
			# 左键点空白（草坪外）= 取消手持
			if not ctx.grid.is_inside(cell):
				if mb.button_index == MOUSE_BUTTON_LEFT:
					set_shovel_mode(false)
				return
			# 左键铲除（空格也视为一次操作），之后无条件回空手
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if ctx.shovel_plant(cell):
					hud.show_toast("已铲除")
				set_shovel_mode(false)
			elif mb.button_index == MOUSE_BUTTON_RIGHT:
				set_shovel_mode(false)
			return

		if mb.button_index == MOUSE_BUTTON_LEFT:
			ctx.spawn_plant(&"peashooter", cell)
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			ctx.spawn_plant(&"sunflower", cell)


func _restart() -> void:
	set_shovel_mode(false)
	ctx.reset()
	_result_shown = false
	_plant_starting_defense()
	hud.show_level_intro(level.level_name)
