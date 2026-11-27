class_name SeedBank
extends Node2D

## 左侧种子栏：纵向排列已选植物卡（PvZ2 手机版版式）。
##
## 与选卡面板共用同一张卡（card_base.tscn），只是缩小、竖排。
## 选卡阶段由 SeedPanel 往里加/删；战斗阶段点卡选中，冷却用逻辑时间推进。

const CARD_SCENE := preload("res://scenes/ui/card/card_base.tscn")
## 选卡阶段的占位假卡：半透明 ready.png，尺寸与卡面贴图同为 238×151。
## 数量随关卡 max_pick 变化，由这个模板场景实例化；不在代码里 new Sprite2D。
const SLOT_SCENE := preload("res://scenes/ui/card/slot_placeholder.tscn")

## 卡间距：竖向。
@export var slot_step: Vector2 = Vector2(0.0, 64.0)
## 卡在种子栏里的缩放。
@export var card_scale: float = 1.0
## 卡面底图的世界（与选卡面板一致）。
@export var world_id: StringName = &"modernday"

var on_press: Callable = Callable()

var _cards: Dictionary[StringName, PlantCard] = {}
## 选卡阶段的假卡节点：真卡落位后只是隐藏（visible=false），取消时再露出来；
## 开战后整体释放（remove_child + queue_free）。索引 = 卡槽序号。
var _slots: Array[Node2D] = []
## 观察场景时卡槽左移的距离。
const OBSERVE_SHIFT := 180.0
var _rest_pos: Vector2 = Vector2.ZERO
var _pos_ready: bool = false
var _observe_tw: Tween = null

var _selected: StringName = &""


func set_world(world: StringName) -> void:
	world_id = world if world != &"" else &"modernday"


# ------------------------------------------------------------------
# 选卡阶段：加 / 删
# ------------------------------------------------------------------

## 加一张出战卡，返回这张卡（供上层做飞入动画）。
func add(id: StringName) -> PlantCard:
	if _cards.has(id):
		return _cards[id]
	var card: PlantCard = CARD_SCENE.instantiate()
	card.scale = Vector2(card_scale, card_scale)
	add_child(card)
	card.setup(id, world_id)
	card.set_on_press(_on_card_pressed)
	card.position = slot_step * float(_cards.size())
	_cards[id] = card
	return card


func card_of(id: StringName) -> PlantCard:
	return _cards.get(id)


## 这张卡当前所在槽位的局部坐标（槽位只由 `_cards` 的插入顺序决定）。
## 飞入动画的目标必须用它，而不是创建 tween 时抓的全局坐标 ——
## 重排 / 卡槽平移之后旧坐标就过期了。
func slot_position(id: StringName) -> Vector2:
	var i: int = 0
	for key in _cards:
		if key == id:
			return slot_step * float(i)
		i += 1
	return slot_step * float(_cards.size())


## 从卡槽摘掉一张卡：**只改逻辑记录 + 重排位置**，卡片节点原样返回给调用方。
##
## 为什么必须"先摘记录、后播动画"：`add()` 的槽位 = `_cards.size()`。
## 如果等飞回动画（0.28 秒）播完再删，这段时间里新加的卡会按更大的 size 算槽位 ——
## 表现就是"第 3 格空着，卡跑到第 4 格去"。视觉上的飞回由 SeedPanel 用返回的节点播。
func detach(id: StringName) -> PlantCard:
	if not _cards.has(id):
		return null
	var card: PlantCard = _cards[id]
	_cards.erase(id)
	if _selected == id:
		_selected = &""
	_reflow()
	# 取消 = 槽位立刻空出来：对应假卡马上露出来（真卡还在飞回动画里）。
	_sync_slots_after_remove()
	return card


func remove(id: StringName) -> void:
	var card: PlantCard = detach(id)
	if card != null and is_instance_valid(card):
		card.queue_free()


# ------------------------------------------------------------------
# 选卡阶段：预览假槽（真卡落位后才隐藏，取消时再露出；开战后彻底释放）
# ------------------------------------------------------------------

## 按 max_pick 摆出空槽。位置 / 缩放与 add() 里的真卡完全一致：
## 根 position = slot_step * 序号，根 scale = card_scale，精灵在卡中心 (59.5, 37.5)。
func show_slots(count: int) -> void:
	release_slots()
	for i in maxi(0, count):
		var slot: Node2D = SLOT_SCENE.instantiate()
		slot.scale = Vector2(card_scale, card_scale)
		add_child(slot)
		slot.position = slot_step * float(i)
		_slots.append(slot)


## 真卡落位后把对应假槽藏起来（**保留节点**，取消时还要用）。
func set_slot_filled(id: StringName, filled: bool) -> void:
	var index: int = _card_index(id)
	if index < 0 or index >= _slots.size():
		return
	var slot: Node2D = _slots[index]
	if is_instance_valid(slot):
		slot.visible = not filled


## 开战 / 重开：假槽不再需要，节点全部释放（不是隐藏）。
func release_slots() -> void:
	for slot in _slots:
		if is_instance_valid(slot):
			remove_child(slot)
			slot.queue_free()
	_slots.clear()


## 摘卡后重排：前 n 格有真卡（假槽藏），后面的假槽重新露出。
func _sync_slots_after_remove() -> void:
	var filled: int = _cards.size()
	for i in _slots.size():
		var slot: Node2D = _slots[i]
		if is_instance_valid(slot):
			slot.visible = i >= filled


func _card_index(id: StringName) -> int:
	var i: int = 0
	for key in _cards:
		if key == id:
			return i
		i += 1
	return -1


# ------------------------------------------------------------------
# 战斗阶段
# ------------------------------------------------------------------

func set_on_press(callable: Callable) -> void:
	on_press = callable


func fill(ids: Array[StringName], press_callable: Callable) -> void:
	# 立刻清空：同一帧下面就会 add 新卡，淡出的旧卡会和它们叠在同一格。
	clear(true)
	on_press = press_callable
	for id in ids:
		add(id)
	# 开局冷却是**卡片数据**的一部分，和"种完后的冷却"分开：
	# starting_cooldown > 0 表示这局开局要先用这么久才能选它。
	for id in ids:
		var c: PlantCard = _cards.get(id)
		var card_def: CardDefinition = GameData.get_card_for_plant(id)
		if c != null and card_def != null and card_def.starting_cooldown > 0.0:
			c.start_cooldown(card_def.starting_cooldown)


func tick(dt: float, sun: int) -> void:
	for id in _cards:
		var c: PlantCard = _cards[id]
		if is_instance_valid(c):
			c.tick(dt, sun)


func start_cooldown(id: StringName) -> void:
	var c: PlantCard = _cards.get(id)
	if c == null:
		return
	var card: CardDefinition = GameData.get_card_for_plant(id)
	c.start_cooldown(card.recharge if card != null else 5.0)
	if _selected == id:
		set_selected(&"")


func is_cooling(id: StringName) -> bool:
	var c: PlantCard = _cards.get(id)
	return c != null and c.is_cooling()


## 所有卡立即转好（调试指令 `cd` 用）。
func clear_cooldowns() -> void:
	for id in _cards:
		var c: PlantCard = _cards[id]
		if is_instance_valid(c):
			c.clear_cooldown()


func has(id: StringName) -> bool:
	return _cards.has(id)


func count() -> int:
	return _cards.size()


func ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id in _cards:
		out.append(id)
	return out


## 设置"手持"的卡：当前拿着准备种的那一张（会显示绿色边框）。
## 注意：这是**手持**语义，不是"已加入卡槽"（那个由 SeedPanel 的 set_picked 负责）。
func set_selected(id: StringName) -> void:
	_selected = id
	for key in _cards:
		var c: PlantCard = _cards[key]
		if is_instance_valid(c):
			c.set_held(key == id)


func selected_id() -> StringName:
	return _selected


## 清空卡槽（重开 / 换关）。**先移除记录再播退场**：
## 逻辑上立刻为空（测试与输入分发都读 _cards），视觉上淡出上移一点再释放。
## 观察场景：整个卡槽向左让开（参考超级对决 种植容器 x → -200），再点复原。
## 返回 tween 供上层与选卡面板的下拉/拉起并行、但整体串在镜头之前/之后。
func set_observe(on: bool) -> Tween:
	if not _pos_ready:
		_rest_pos = position
		_pos_ready = true
	if _observe_tw != null and _observe_tw.is_valid():
		_observe_tw.kill()
	var target: Vector2 = _rest_pos + Vector2(-OBSERVE_SHIFT, 0) if on else _rest_pos
	_observe_tw = create_tween()
	_observe_tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN if on else Tween.EASE_OUT)
	_observe_tw.tween_property(self, "position", target, 0.3)
	return _observe_tw


func clear(instant: bool = false) -> void:
	var left: Array[PlantCard] = []
	for id in _cards:
		var c: PlantCard = _cards[id]
		if is_instance_valid(c):
			left.append(c)
	_cards.clear()
	_selected = &""
	release_slots()
	for c in left:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if instant:
			c.visible = false
			c.queue_free()
			continue
		var tw := create_tween().set_parallel()
		tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		tw.tween_property(c, "modulate:a", 0.0, 0.12)
		tw.tween_property(c, "position:y", c.position.y + 10.0, 0.12)
		tw.chain().tween_callback(c.queue_free)


# ------------------------------------------------------------------
# 内部
# ------------------------------------------------------------------

func _reflow() -> void:
	var i: int = 0
	for id in _cards:
		var c: PlantCard = _cards[id]
		if is_instance_valid(c):
			c.position = slot_step * float(i)
		i += 1


func _on_card_pressed(id: StringName) -> void:
	if on_press.is_valid():
		on_press.call(id)
