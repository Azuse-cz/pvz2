class_name SeedPanel
extends Control

## 开局选卡界面（整块，不再有额外的 SeedPicker 包装）：
##   - 上方信息卡：植物名字 + 介绍，绿色草皮上站当前选中的植物预览；
##   - 下方 SeedBank（Control + clip_contents）是卡片网格：从它的左上角开始排，
##     满了换行，超出矩形的部分被裁掉（滚轮暂时不做）；
##   - 点卡 = 选中（同步进战斗用的左侧种子栏），再点一次 = 取消；
##   - 「开始游戏」按钮在 HUD 右下，由 Battle 控制，不在这里。

const CARD_SCENE := preload("res://scenes/ui/card/card_base.tscn")

## 卡片网格间距：120 = 卡宽 93 + 间隔 27，一行 5 张落在木板内缘之内。
@export var grid_step: Vector2 = Vector2(120.0, 76.0)
## 选卡界面里卡片的缩放（略小于出战大小 1.0，飞入时线性放大到 1.0）。
@export var pool_card_scale: float = 0.78
## 入场动画：单张时长 / 逐张错开（参考"超级对决"：0.35s cubic + 0.08s 错开）。
const INTRO_TIME := 0.32
const INTRO_STAGGER := 0.06

## 飞入/飞回动画时长（线性）。
@export var fly_time: float = 0.28
## 预览植物缩放与相对 PlantDisplayPos 的偏移。
@export var preview_scale: float = 0.55
@export var preview_offset: Vector2 = Vector2(0.0, 0.0)

var _bank: SeedBank = null
var _on_count_changed: Callable = Callable()
var _max: int = 3
var _world: StringName = &"modernday"
var _picked: Array[StringName] = []
var _cards: Dictionary[StringName, PlantCard] = {}
## 入场 tween（关面板时要 kill，否则会往已释放的卡上写属性）。
var _intro_tweens: Array[Tween] = []
## 面板原位（第一次 open 时记下；观察场景要往下沉，之后要能回来）。
var _rest_pos: Vector2 = Vector2.ZERO
var _pos_ready: bool = false
var _panel_tw: Tween = null
## 观察场景：面板**整块沉出屏幕**（高度 + 余量），不留残条 —— 否则标题和提示行
## 还挂在屏幕底部，看着像没沉完。
const OBSERVE_SINK_MARGIN := 40.0
## 开战收面板：种子库往下钻的时长（比开场的摇镜 0.72s 短，两段同时进行）。
const SINK_CLOSE_TIME := 0.4
var _preview: Node2D = null
## 战斗上下文（由 battle 在 `open()` 之前注入）：选卡展示台的植物预览需要它
## 来解析烘焙数据 / 变体位，并挂在面板自己的本地 GPU 图层上。
var battle_ctx: BattleContext = null
## 正在飞的卡（飞行中忽略重复点击）
var _flying: Dictionary[StringName, bool] = {}
## 飞行 tween（取消时要能立刻打断，否则"飞入中取消"点不动）
var _fly_tweens: Dictionary[StringName, Tween] = {}

@onready var name_label: Label = $Art/BankBG/PlantName
@onready var info_label: Label = $Art/BankBG/PlantIntro
@onready var display: Marker2D = $Art/PlantDisplayPos
## 卡片网格的裁剪容器
@onready var card_clip: Control = $Art/SeedBank


func _ready() -> void:
	visible = false


# ------------------------------------------------------------------
# 打开 / 关闭
# ------------------------------------------------------------------

## ids 可选植物；world 决定卡面底图；bank 是战斗用的左侧种子栏（选卡时实时同步）。
func open(ids: Array[StringName], max_pick: int, bank: SeedBank, world: StringName,
		on_count_changed: Callable) -> void:
	_bank = bank
	_world = world if world != &"" else &"modernday"
	_on_count_changed = on_count_changed
	_max = maxi(1, max_pick)
	_picked.clear()
	_clear_cards()

	var columns: int = maxi(1, int(floor(card_clip.size.x / grid_step.x)))
	# 起点 = 卡池内水平居中：首尾留白自动对称，卡片再多也不会贴边被裁
	var row_width: float = (mini(ids.size(), columns) - 1) * grid_step.x \
		+ PlantCard.CARD_SIZE.x * pool_card_scale
	var start_x: float = maxf(0.0, (card_clip.size.x - row_width) * 0.5)
	for i in ids.size():
		var card: PlantCard = CARD_SCENE.instantiate()
		# 先入树再 setup：卡里的 @onready 引用此时才存在
		card_clip.add_child(card)
		card.setup(ids[i], _world)
		card.set_on_press(_toggle)
		card.scale = Vector2(pool_card_scale, pool_card_scale)
		var target := Vector2(start_x + float(i % columns) * grid_step.x,
			float(i / columns) * grid_step.y)
		card.position = target
		_cards[ids[i]] = card
		_play_card_intro(card, target, i)

	if not ids.is_empty():
		show_plant(ids[0])
	# 选卡阶段点"出战卡槽"里的卡也能取消（不用回右上角卡池里慢慢找）。
	# 开战时 `bank.fill(ids, select_seed)` 会把它换成战斗用的手持回调。
	_bank.set_on_press(_on_bank_card_pressed)
	# 假槽铺在左侧出战栏：选中一张、真卡飞落进去才隐藏对应那格。
	_bank.show_slots(_max)
	visible = true
	_play_panel_intro()


## 立刻收起（重开 / 换关 / 游戏里没有种子库的关卡用）。
## **开战不走这里**——见 `sink_and_close()`。
func close() -> void:
	if _panel_tw != null and _panel_tw.is_valid():
		_panel_tw.kill()
	_panel_tw = null
	modulate.a = 1.0
	if _pos_ready:
		position = _rest_pos
	if _bank != null:
		_bank.set_on_press(Callable())
		_bank.release_slots()
	visible = false
	_clear_cards()


## 开战：种子库**往下钻**再消失（参考 PvZ2 收起选卡界面），不是原地蒸发。
##
## 三条约束：
##   - 下沉期间保持 `visible`，结束后才隐藏，所以看起来是"钻下去"而不是"闪没"；
##   - 一进下沉就断开交互（卡池里的按钮全部放行鼠标），否则那 0.4 秒里还能点卡、
##     而卡会往已经填好的出战卡槽里塞；
##   - 已经沉下去（观察场景）时不再重复播，直接收尾。
##
## 返回 tween 供调用方 await；不关心进度时忽略返回值即可（摇镜会同时进行）。
func sink_and_close() -> Tween:
	if not visible:
		close()
		return null
	_ensure_rest_pos()
	if _panel_tw != null and _panel_tw.is_valid():
		_panel_tw.kill()
	_panel_tw = null
	modulate.a = 1.0
	for key in _cards:
		var card: PlantCard = _cards[key]
		if is_instance_valid(card):
			card.click.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _bank != null:
		_bank.set_on_press(Callable())
	var target: Vector2 = _rest_pos + Vector2(0, size.y + OBSERVE_SINK_MARGIN)
	if position.y >= target.y - 1.0:
		_finish_sink()
		return null
	_panel_tw = create_tween()
	_panel_tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_panel_tw.tween_property(self, "position", target, SINK_CLOSE_TIME)
	_panel_tw.tween_callback(_finish_sink)
	return _panel_tw


## 下沉结束：坐标复位（下次 open 的入场动画从原位算）+ 真正隐藏 + 清空卡池。
func _finish_sink() -> void:
	_panel_tw = null
	modulate.a = 1.0
	position = _rest_pos
	visible = false
	if _bank != null:
		_bank.release_slots()
	_clear_cards()


## 面板整体入场：从下方 26px 淡入滑上（不要"啪一下显现"，要看到它浮上来）。
func _play_panel_intro() -> void:
	_ensure_rest_pos()
	if _panel_tw != null and _panel_tw.is_valid():
		_panel_tw.kill()
	modulate.a = 0.0
	position = _rest_pos + Vector2(0, 26.0)
	_panel_tw = create_tween().set_parallel()
	_panel_tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_panel_tw.tween_property(self, "position", _rest_pos, 0.34)
	_panel_tw.tween_property(self, "modulate:a", 1.0, 0.26)


## 观察场景：面板往下沉，露出草坪（再点一次复原）。
## 返回 tween 供上层串行编排：观察战场必须先等面板下拉完再动镜头；
## 回到选卡必须先等镜头回位再拉起面板。调用方 await `finished` 即可。
func set_observe(on: bool) -> Tween:
	_ensure_rest_pos()
	if _panel_tw != null and _panel_tw.is_valid():
		_panel_tw.kill()
	modulate.a = 1.0
	var sink: float = size.y + OBSERVE_SINK_MARGIN
	var target: Vector2 = _rest_pos + Vector2(0, sink) if on else _rest_pos
	_panel_tw = create_tween()
	_panel_tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN if on else Tween.EASE_OUT)
	_panel_tw.tween_property(self, "position", target, 0.5)
	return _panel_tw


func _ensure_rest_pos() -> void:
	if _pos_ready:
		return
	_rest_pos = position
	_pos_ready = true


func picked() -> Array[StringName]:
	return _picked.duplicate()

# ------------------------------------------------------------------
# 预览
# ------------------------------------------------------------------

func show_plant(plant_id: StringName) -> void:
	var d: PlantDefinition = GameData.get_plant(plant_id)
	if d == null:
		return
	name_label.text = d.display_name
	# 价格 / 冷却是卡片属性
	var card: CardDefinition = GameData.get_card_for_plant(plant_id)
	if card != null:
		info_label.text = "阳光 %d · 冷却 %.0f 秒" % [card.sun_cost, card.recharge]
	else:
		info_label.text = ""
	_clear_preview()
	if d.prefab == null:
		return
	var p := d.prefab.instantiate() as PlantBase
	if p == null:
		return
	p.set_meta("is_preview", true)
	# 展示台在 **HUD 画布**里，不是草坪世界坐标。给预览注入战斗 ctx（变体 / 数据表要用）
	# 并让它挂在本面板自己的本地 GPU 图层上（见 `_preview_layer()`）。
	if battle_ctx != null:
		p.ctx = battle_ctx
	p.position = preview_offset
	display.scale = Vector2.ONE
	display.add_child(p)
	_preview = p
	# GPU 单位不读节点 scale（缩放写在 MultiMesh 实例上）：统一走 `visual_scale`。
	# 这对还没切独立 GPU 的植物同样成立 —— `_apply_art_scale()` 会把 Point 缩到同一个倍率。
	var v := p.get_component(&"visual") as VisualComponent
	if v != null:
		v.visual_scale = preview_scale
		v.preview_layer = _preview_layer()
		# bind_for_preview 会按数据决定独立模式并立刻画一帧；CPU 美术已删的植物
		# （向日葵）就靠它显示，而且之后由图层的渲染帧推进，待机会一直动。
		v.bind_for_preview()


## 选卡面板的预览图层（HUD 画布坐标系，跟着面板一起移动 / 下沉）。
func _preview_layer() -> GpuUnitAnim:
	var layer := GpuUnitAnim.ensure_local(display, "SeedPanelGpuPreview")
	if layer == null:
		return null
	# 展示台里的实例要压在面板底图之上、卡片之下：槽位 z 就是宿主 z，这里给 1。
	if layer.z_index != 1:
		layer.z_index = 1
	return layer


# ------------------------------------------------------------------
# 内部
# ------------------------------------------------------------------

func _toggle(id: StringName) -> void:
	var pool_card: PlantCard = _cards.get(id)
	var t: TuningDefinition = GameData.get_tuning()
	if _picked.has(id):
		# **取消优先，且能打断正在飞的动画**：飞入的那 0.28 秒里点它也得立刻生效，
		# 否则玩家会连点几下都没反应（卡槽还停在上一次的状态）。
		_stop_fly(id)
		_picked.erase(id)
		_fly_back(id, pool_card)
		if t != null:
			AudioManager.play(t.card_off_sfx)
	elif _picked.size() < _max:
		# 正在飞回的卡要等落地再选（否则会同时存在新旧两份节点）
		if _flying.has(id):
			return
		_picked.append(id)
		_fly_in(id, pool_card)
		if t != null:
			AudioManager.play(t.card_on_sfx)
	else:
		# 选卡阶段没有阳光/冷却，唯一的失败是「已经选满上限」。
		if t != null:
			AudioManager.play(t.card_fail_sfx)
		return
	show_plant(id)
	_refresh()


## 打断某张卡的飞行动画并收尾（z 层复位、飞行标记清除）。
func _stop_fly(id: StringName) -> void:
	var tw: Tween = _fly_tweens.get(id)
	if tw != null and tw.is_valid():
		tw.kill()
	_fly_tweens.erase(id)
	_flying.erase(id)
	if _bank != null:
		var card: PlantCard = _bank.card_of(id)
		if card != null and is_instance_valid(card):
			card.z_index = 0


## 选卡阶段点"出战卡槽"里的卡 = 取消它（等价于点卡池里那张）。
func _on_bank_card_pressed(id: StringName) -> void:
	if _picked.has(id):
		_toggle(id)


## 从选卡池飞进出战卡槽：位置线性移动 + 大小线性缩到出战卡片的大小。
##
## 目标位置用**卡槽局部坐标**（slot_position），不用创建 tween 时抓的全局坐标：
## 卡是 SeedBank 的子节点，槽位只由 `_cards` 的顺序决定；取消别的卡会立刻重排，
## 观察场景还会整条平移卡槽 —— 绝对坐标目标都会在飞行途中过期。
## Gardendless 同样是「先把卡挂进槽、位置动画归零」，不追绝对坐标。
func _fly_in(id: StringName, pool_card: PlantCard) -> void:
	if _bank == null:
		return
	var bank_card: PlantCard = _bank.add(id)
	if bank_card == null or pool_card == null:
		# 加不进卡槽（不该发生）：撤销选中，别让"选中数 +1 但槽里没卡"。
		_picked.erase(id)
		_refresh()
		return
	var target_pos: Vector2 = _bank.slot_position(id)
	var target_scale: Vector2 = Vector2(_bank.card_scale, _bank.card_scale)
	bank_card.position = _bank.to_local(pool_card.global_position)
	bank_card.scale = pool_card.scale
	# 飞行中压在选卡面板之上（否则会被面板盖住）
	bank_card.z_index = 100
	_flying[id] = true
	var tw := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_fly_tweens[id] = tw
	tw.tween_property(bank_card, "position", target_pos, fly_time)
	tw.parallel().tween_property(bank_card, "scale", target_scale, fly_time)
	tw.finished.connect(func() -> void:
		if is_instance_valid(bank_card):
			bank_card.position = _bank.slot_position(id)
			bank_card.scale = target_scale
			bank_card.z_index = 0
		# 真卡确实落进槽了才释放占位：只隐藏节点，取消时还能露出来。
		_bank.set_slot_filled(id, true)
		_flying.erase(id)
		_fly_tweens.erase(id))


## 取消选择：**先摘记录**（槽位立刻空出来，新选的卡不会蹦到后面的格子），
## 再让这张卡飞回卡池原位、播完释放。
func _fly_back(id: StringName, pool_card: PlantCard) -> void:
	if _bank == null:
		return
	var bank_card: PlantCard = _bank.detach(id)
	if bank_card == null:
		return
	# detach 已经让后面的卡立刻重排；还在飞入的卡必须先收口，
	# 否则它们的 tween 仍会朝"旧槽位"写位置（第 3 格空着、卡落回第 4 格）。
	_settle_flying()
	if pool_card == null or not is_instance_valid(pool_card):
		bank_card.queue_free()
		return
	_flying[id] = true
	bank_card.z_index = 100
	var target_pos: Vector2 = _bank.to_local(pool_card.global_position)
	var target_scale: Vector2 = pool_card.scale
	var tw := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_fly_tweens[id] = tw
	tw.tween_property(bank_card, "position", target_pos, fly_time)
	tw.parallel().tween_property(bank_card, "scale", target_scale, fly_time)
	tw.finished.connect(func() -> void:
		if is_instance_valid(bank_card):
			bank_card.queue_free()
		_flying.erase(id)
		_fly_tweens.erase(id))


## 卡槽重排后，把仍在"飞入"的卡立刻收口到新槽位。
##
## 飞入 tween 的目标在创建时就固定了；重排（取消中间的卡）之后它已经过期，
## 继续跑会把卡拖回旧槽位，而新选的卡又按 `_cards.size()` 占了同一格 ——
## 表现就是"空一格 / 两张卡叠在一格"。这里杀掉动画并直接对齐逻辑槽位，
## 位置以 `_cards` 的顺序为唯一权威（与 Gardendless 的 CFs + 槽节点同思路）。
func _settle_flying() -> void:
	for id in _flying.keys():
		if not _bank.has(id):
			continue  # 正在飞回卡池的那张，已经不归卡槽管
		var card: PlantCard = _bank.card_of(id)
		if card == null or not is_instance_valid(card):
			continue
		var tw: Tween = _fly_tweens.get(id)
		if tw != null and tw.is_valid():
			tw.kill()
		_fly_tweens.erase(id)
		_flying.erase(id)
		card.position = _bank.slot_position(id)
		card.scale = Vector2(_bank.card_scale, _bank.card_scale)
		card.z_index = 0
		# 收口 = 落位：占位假卡也要同步释放，否则取消重排后会露出多余的空槽。
		_bank.set_slot_filled(id, true)


## 清掉所有飞行 tween 与标记（关面板 / 重开时用）。
## 不清的话 `_flying` 会跨局残留，下一局同一张卡会被"飞行中"永久挡住。
func _clear_fly_state() -> void:
	for tw in _fly_tweens.values():
		if tw != null and tw.is_valid():
			tw.kill()
	_fly_tweens.clear()
	_flying.clear()


## 单张卡的入场：从左 60px 外滑入 + 淡入，逐张错开 0.06s（参考"超级对决"
## 的 0.08s 逐张进场）。**只动 position 和 modulate** —— scale 是"卡池大小"，
## 飞入动画和布局都靠它，入场不能碰。
func _play_card_intro(card: PlantCard, target: Vector2, index: int) -> void:
	card.modulate.a = 0.0
	card.position = target + Vector2(-60.0, 0.0)
	var tw := create_tween().set_parallel()
	tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "position", target, INTRO_TIME).set_delay(float(index) * INTRO_STAGGER)
	tw.tween_property(card, "modulate:a", 1.0, INTRO_TIME * 0.8).set_delay(float(index) * INTRO_STAGGER)
	_intro_tweens.append(tw)


func _refresh() -> void:
	for key in _cards:
		_cards[key].set_picked(_picked.has(key))
	if _on_count_changed.is_valid():
		_on_count_changed.call(_picked.size())


func _clear_cards() -> void:
	_clear_fly_state()
	for tw in _intro_tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	_intro_tweens.clear()
	for key in _cards:
		var card: PlantCard = _cards[key]
		if is_instance_valid(card):
			card.queue_free()
	_cards.clear()


func _clear_preview() -> void:
	if _preview != null and is_instance_valid(_preview):
		_preview.queue_free()
	_preview = null
