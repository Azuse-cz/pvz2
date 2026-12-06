class_name BattleHand
extends RefCounted

## 战斗里的"手持"：空手 / 铲子 / 种子卡 / 叶绿素。
##
## 从 `battle.gd` 拆出来的一块 —— 原来它和"阶段门 / 波次 / 运镜"挤在同一个 760 行文件里。
## 这里只做**手持这件事**：状态互斥、格子高亮、点击落子、右键取消、指针跟随。
##
## 边界：
##   - **不持有** phase / ctx / hud / lawn —— 它们属于战斗场景，通过 `_battle` 读；
##   - **持有** hand / seed_id / shovel_mode 三个字段，`battle.gd` 用同名属性转发，
##     所以外部（草坪高亮、HUD、测试）看到的还是 `battle.hand` / `battle.shovel_mode`；
##   - **不改** 阶段（phase）、不推进波次、不碰相机 —— 那些留在 battle。

## 手持状态。与 `battle.gd` 的 Hand 枚举同值（那边已改成这里的转发属性）。
const NONE := 0
const SHOVEL := 1
const SEED := 2
const FOOD := 3

var hand: int = NONE
## 手持的植物卡 id（hand == SEED 时种植它）。
var seed_id: StringName = &""
## 铲子模式开关（hand == SHOVEL 的兼容字段，Lawn 高亮仍在读它）。
var shovel_mode: bool = false

var _battle: Node2D = null


func _init(p_battle: Node2D) -> void:
	_battle = p_battle


# ------------------------------------------------------------------
# 每帧
# ------------------------------------------------------------------

## 由 battle._process 每帧调用：铲子图标跟随、十字带、植物预览。
func tick() -> void:
	if _battle == null:
		return
	var ctx: BattleContext = _battle.ctx
	if ctx == null or ctx.grid == null:
		return

	# 铲子手持图标全局跟随鼠标（参考 dream RealShovel：不吸附、不限草坪）
	var cursor: ShovelCursor = _battle.shovel_cursor
	if cursor != null:
		cursor.sync(shovel_mode)
		if shovel_mode:
			cursor.follow(_battle.get_global_mouse_position())

	var hover: Vector2i = ctx.grid.cell_at(_battle.get_global_mouse_position())
	# 十字带的唯一写入点（铲子 / 手持种子 / 空手，三态只留一个说话）
	update_crosshair(hover)

	# 手持植物卡的半透明虚影：每帧把"期望 id"交给 sync()，
	# 取消手持 / 种下 / 切铲子 / 结算等切换都自动收敛，不怕漏清理。
	var preview: PlantPreview = _battle.plant_preview
	if preview != null:
		var want: StringName = seed_id if hand == SEED else &""
		preview.sync(want)
		if want != &"":
			var free_cell: bool = ctx.grid.is_inside(hover) and not ctx.board.has_plant(hover)
			preview.follow(_battle.get_global_mouse_position(), hover, free_cell,
				_battle.seed_card_world_rect(seed_id))


# ------------------------------------------------------------------
# 状态切换（互斥）
# ------------------------------------------------------------------

func set_shovel_mode(on: bool) -> void:
	var changed: bool = shovel_mode != on
	var hud: BattleHud = _battle.hud
	shovel_mode = on
	# 只在真正切换时播：初始化 / 每帧同步都会调 false->false，不能每次都响。
	# 拿起和放下目前共用调参表里的同一个槽位。
	if changed:
		var t: TuningDefinition = GameData.get_tuning()
		if t != null:
			AudioManager.play(t.shovel_pick_sfx)
	hud.set_shovel_active(on)
	var cursor: ShovelCursor = _battle.shovel_cursor
	if cursor != null:
		cursor.sync(on)
	if on and hand == FOOD:
		hand = NONE
		hud.set_food_active(false)
	# 手持互斥（参考 dream HandManager：Null/Character/Item 三态只留一个），
	# 否则铲子开着时植物预览/十字带还会跟过来
	if on and hand == SEED:
		hand = NONE
		hud.bank.set_selected(&"")
	if not on:
		_battle.lawn.crosshair_cell = Vector2i(-1, -1)


func set_food_mode(on: bool) -> void:
	if shovel_mode:
		set_shovel_mode(false)
	if on:
		hand = FOOD
		_battle.hud.bank.set_selected(&"")
	elif hand == FOOD:
		hand = NONE
	_battle.hud.set_food_active(on)


## 点叶绿素色块：进/出手持。数量由 wallet 管，这里只切交互状态。
func on_food_pressed() -> void:
	var ctx: BattleContext = _battle.ctx
	if _battle.phase != _battle.Phase.BATTLE or not ctx.wallet.can_use_plantfood():
		set_food_mode(false)
		return
	set_food_mode(hand != FOOD)


## 点卡槽：选中/取消一张植物卡（这里才检查冷却与阳光）。
func select_seed(id: StringName) -> void:
	if _battle.phase != _battle.Phase.BATTLE:
		return
	var t: TuningDefinition = GameData.get_tuning()
	if shovel_mode:
		set_shovel_mode(false)
	if hand == FOOD:
		_battle.hud.set_food_active(false)
	if hand == SEED and seed_id == id:
		hand = NONE
		_battle.hud.bank.set_selected(&"")
		sync_preview()
		if t != null:
			AudioManager.play(t.card_off_sfx)
		return
	# 冷却中 / 阳光不足：直接不进入手持（不弹提示，卡槽本身会显示冷却与价格）
	if _battle.hud.bank.is_cooling(id):
		if t != null:
			AudioManager.play(t.card_fail_sfx)
		return
	var card: CardDefinition = GameData.get_card_for_plant(id)
	if card == null:
		return
	if not _battle.ctx.wallet.can_afford(card.sun_cost):
		if t != null:
			AudioManager.play(t.card_fail_sfx)
		return
	seed_id = id
	hand = SEED
	_battle.hud.bank.set_selected(id)
	sync_preview()
	if t != null:
		AudioManager.play(t.card_on_sfx)


## 点卡 / 取消时立刻同步预览，不用等下一帧（tick 里的 sync 是幂等兜底）。
func sync_preview() -> void:
	var preview: PlantPreview = _battle.plant_preview
	if preview != null:
		preview.sync(seed_id if hand == SEED else &"")


## 结算 / 重开 / 右键取消时清空手持。
func clear() -> void:
	hand = NONE
	if _battle != null and _battle.hud != null:
		_battle.hud.bank.set_selected(&"")
		_battle.hud.set_food_active(false)


# ------------------------------------------------------------------
# 十字带
# ------------------------------------------------------------------

## 十字带的**唯一写入点**：铲子 / 手持种子 / 空手，三态只留一个说话。
## 之前铲子段和植物段各写一份，植物段的清理分支会在铲子模式下每帧把
## 十字带清回 -1，表现为"铲子手持时草坪上什么高亮都没有"（用户截图实测）。
func update_crosshair(hover: Vector2i) -> void:
	var lawn: BattleLawn = _battle.lawn
	if shovel_mode:
		lawn.crosshair_cell = hover if shovel_target_visible(hover) else Vector2i(-1, -1)
	elif hand == SEED:
		var free_cell: bool = _battle.ctx.grid.is_inside(hover) \
			and not _battle.ctx.board.has_plant(hover)
		lawn.crosshair_cell = hover if free_cell else Vector2i(-1, -1)
	elif lawn.crosshair_cell != Vector2i(-1, -1):
		lawn.crosshair_cell = Vector2i(-1, -1)


## 铲子的**格子高亮**是否显示（手持图标不受它管——图标是全局跟随鼠标的）。
## **只有**「格上物件（墓碑 / 弹坑）且该格没有植物」才不显示；草坪外也不显示。
## 抽成纯函数便于无头测试，也给以后的墓碑/弹坑模块一个明确的接入点。
func shovel_target_visible(cell: Vector2i) -> bool:
	var ctx: BattleContext = _battle.ctx
	if ctx == null or ctx.grid == null or not ctx.grid.is_inside(cell):
		return false
	if ctx.board.has_grid_item(cell) and not ctx.board.has_plant(cell):
		return false
	return true


# ------------------------------------------------------------------
# 输入（只处理鼠标落子；键盘在 battle 那边）
# ------------------------------------------------------------------

func handle_pointer(event: InputEvent) -> void:
	if _battle == null or _battle.phase != _battle.Phase.BATTLE:
		return                    # 选卡阶段不落子（面板自己处理点击）
	if not (event is InputEventMouseButton and (event as InputEventMouseButton).pressed):
		return

	var ctx: BattleContext = _battle.ctx
	var mb := event as InputEventMouseButton
	var cell: Vector2i = ctx.grid.cell_at(_battle.get_global_mouse_position())

	# 叶绿素掉落物：左键点到就收集（库存满则原地保留）。
	# 优先于铲子/种植，避免点掉落物时误操作。
	if mb.button_index == MOUSE_BUTTON_LEFT \
			and ctx.collect_plant_food_at(_battle.get_global_mouse_position()):
		return

	if shovel_mode:
		# 左键点空白（草坪外）= 取消手持
		if not ctx.grid.is_inside(cell):
			if mb.button_index == MOUSE_BUTTON_LEFT:
				set_shovel_mode(false)
			return
		# 左键铲除，之后无条件回空手；成功时补一段弧线挥铲演出（一次性、自毁）
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if ctx.shovel_plant(cell):
				ShovelSwing.spawn(_battle, _battle.get_global_mouse_position())
			set_shovel_mode(false)
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			set_shovel_mode(false)
		return

	# 手持叶绿素：点有植物的格子放大招，一次手持只做一件事
	if hand == FOOD:
		if mb.button_index == MOUSE_BUTTON_RIGHT or not ctx.grid.is_inside(cell):
			set_food_mode(false)
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			var target: PlantBase = ctx.board.plant_at(cell)
			# 先让植物真的进入大招，再扣资源；点空 / 已在大招中都不消耗
			if target != null and target.activate_plantfood():
				ctx.wallet.spend_plantfood()
			set_food_mode(false)
		return

	# 右键：取消手持与选中
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		clear()
		return

	if hand != SEED:
		return

	# 手持植物卡：预检查只为挡掉无效尝试，权威判定仍在 ctx.spawn_plant。
	# 失败一律**静默**（不弹大字幕），成功与否由场景本身和卡槽冷却表达。
	if not ctx.grid.is_inside(cell):
		return
	if not GameData.has_plant(seed_id):
		return
	var card: CardDefinition = GameData.get_card_for_plant(seed_id)
	if card == null:
		return
	if ctx.board.has_plant(cell):
		return
	if not ctx.wallet.can_afford(card.sun_cost):
		# 选卡时够、下种时被别的植物花掉了：同样属于「阳光不足」。
		var t: TuningDefinition = GameData.get_tuning()
		if t != null:
			AudioManager.play(t.card_fail_sfx)
		return

	var planted: PlantBase = ctx.spawn_plant(seed_id, cell, true)
	if planted != null:
		_battle.hud.bank.start_cooldown(seed_id)
	# 一次手持只做一件事：无论成败都回空手（与原版一致）
	clear()
