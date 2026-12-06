class_name PlantCard
extends Control

## 唯一的一张卡（seed_panel 的卡行、左侧种子栏都用它）：
## 只换属性 —— 植物 id、世界底图、价格、状态。
##
## 结构（card_base.tscn）：
##   Zoom              整卡动效容器（放大 / 上浮 / 闪光都作用在它身上）
##     CardBG/Packet   世界底图（modernday / egypt / pirate ... 由 world_id 决定）
##     Frame           边框：悬停 / 手持共用**同一个节点**，靠缩放+透明度区分
##     IconClip/IconPos 植物图标；IconClip 开了 clip_contents，图标超出卡面会被裁掉
##     Cost            阳光价格
##     Cooldown        冷却遮罩（ColorRect，从下往上退）—— 全项目唯一的"整卡遮罩"
##     Ready/Boost     状态贴图（预留）
##   Click             点击热区（**在 Zoom 外**：命中区始终是整卡原尺寸）
##
## 为什么要有 `Zoom`：根节点的 `scale` 是"选卡池大小 / 卡槽大小"，飞入动画和网格
## 布局都在写它，卡片自己的动效不能碰。所以动效收在 `Zoom` 这一层，
## 放大/闪光一次作用到**整张卡**（底图 + 边框 + 图标 + 价格 + 冷却遮罩），
## 而不是只放大一块卡背。
##
## 节点不重复：边框只有一个节点（不再分 Select/Selected），整卡遮罩只有一个
## （Cooldown；"已选中"的变灰走根节点 modulate，不再叠第二张满卡贴图）。
##
## 注意：图标"切割"靠 IconClip 的 clip_contents = true，
## 所以图标可以比卡面大、往上顶，父容器会把它裁在卡框内。

const CARD_SIZE := Vector2(119.0, 75.0)

@export var plant_id: StringName = &"peashooter"
@export var world_id: StringName = &"modernday"
## 手动指定底图；留空则按 world_id 从 CardArt 注册表取。
@export var custom_background: Texture2D = null

var sun_cost: int = 0

var _card: CardDefinition = null
var _on_press: Callable = Callable()
var _cool_left: float = 0.0
var _cool_total: float = 1.0

@onready var zoom: Control = $Zoom
@onready var packet: Sprite2D = $Zoom/CardBG/Packet
@onready var icon_clip: Control = $Zoom/IconClip
@onready var icon: Sprite2D = $Zoom/IconClip/IconPos/Icon
@onready var cost_label: Label = $Zoom/Cost
@onready var cooldown: ColorRect = $Zoom/Cooldown
@onready var frame: Sprite2D = $Zoom/Frame
@onready var ready_overlay: Sprite2D = $Zoom/CardBG/Ready
@onready var boost_overlay: Sprite2D = $Zoom/CardBG/Boost
@onready var click: Button = $Click


func _ready() -> void:
	# 卡背与装饰贴图统一从 CardArt 图集取（场景不再存独立 png 引用）。
	packet.texture = CardArt.back_for(world_id)
	ready_overlay.texture = CardArt.slice_of(&"ready")
	boost_overlay.texture = CardArt.slice_of(&"boost")
	frame.texture = CardArt.slice_of(&"select")
	if not click.pressed.is_connected(_pressed):
		click.pressed.connect(_pressed)
	# 按下/松开反馈作用在 Zoom（整卡），Click 只是热区、本身不可见。
	if not click.button_down.is_connected(_on_click_down):
		click.button_down.connect(_on_click_down)
		click.button_up.connect(_on_click_up)
	if plant_id != &"":
		setup(plant_id, world_id)


## 换属性：植物、世界底图、价格、状态全部按数据来。
## 价格 / 冷却是**卡片**属性（CardDefinition），不是植物实体的属性。
##
## 卡背优先级：卡片的 `world_id`（非空时）> 调用方传进来的关卡世界 > modernday。
## 这样"某张卡指定用埃及卡背"不会被关卡的世界覆盖掉。
func setup(id: StringName, world: StringName = &"") -> void:
	plant_id = id
	_card = GameData.get_card_for_plant(id)
	if _card != null:
		sun_cost = _card.sun_cost
		cost_label.text = str(_card.sun_cost)
	var w: StringName = world
	if _card != null and _card.world_id != &"":
		w = _card.world_id
	world_id = w if w != &"" else &"modernday"
	_apply_background()
	_apply_icon()
	set_cooldown(0.0)
	set_picked(false)
	set_held(false)
	set_hover(false)


func set_on_press(callable: Callable) -> void:
	_on_press = callable


## 三个状态共用一个边框节点（`Frame`），互斥且优先级明确：
##   手持（战斗卡槽里正拿着这张卡要种）→ **绿色边框**，比卡面大一圈
##   悬停                              → 同款边框的淡淡一层
##   被选中（选卡面板里已加入卡槽）    → **不带边框、整卡压暗**（按下 / 已收纳的质感）
##
## 边框和压暗都不盖住卡面：边框本身是空心素材（select.png 中心 alpha = 0），
## 压暗走 modulate，所以卡背的世界底图和植物图标始终看得见。
const FRAME_HOVER := Color(1.0, 1.0, 1.0, 0.35)
const FRAME_HELD := Color(1.0, 1.0, 1.0, 1.0)
const SCALE_HOVER := 0.5
const SCALE_HELD := 0.55
const CARD_DIMMED := Color(0.70, 0.70, 0.70, 1.0)

## 卡片动效（全部作用在 `Zoom` 上，**不动 Control 根的 scale/position**：
## 根节点的 scale 是"选卡池大小 / 卡槽大小"，飞行动画和布局都在用它）。
## 缩放绕**卡片中心**（不是左上角），所以整卡放大时不会往右下角"跑"。
const ZOOM_HOVER_SCALE := 1.07
const ZOOM_HELD_SCALE := 1.05
const ZOOM_PICKED_SCALE := 0.96
const ZOOM_HOVER_LIFT := -3.0
const ANIM_TIME := 0.14
## 按下反馈：整卡压到 0.94，松开回到当前状态（0.2s BACK，与 UiMotion 同节奏）。
const ZOOM_PRESS_SCALE := 0.94
const PRESS_TIME := 0.2

var _held: bool = false
var _hover: bool = false
var _picked: bool = false
## 卡片自身的 Zoom tween：悬停 / 按下 / 选中互相打断，避免两个动画抢 scale。
var _zoom_tw: Tween = null
var _pressing: bool = false


## 手持：绿色边框（优先级最高）。
func set_held(value: bool) -> void:
	_held = value
	_refresh_frame()
	_animate_card()


## 被选中（已进卡槽）：整卡压暗并撤掉边框，做出"按下去 / 已收纳"的质感。
func set_picked(value: bool) -> void:
	_picked = value
	modulate = CARD_DIMMED if value else Color.WHITE
	_refresh_frame()
	_animate_card()


func set_hover(value: bool) -> void:
	_hover = value
	_refresh_frame()
	_animate_card()


## 只有一个边框节点，按优先级决定显示什么。
func _refresh_frame() -> void:
	if _held and not _picked:
		frame.visible = true
		frame.modulate = FRAME_HELD
		frame.scale = Vector2(SCALE_HELD, SCALE_HELD)
	elif _hover and not _picked:
		frame.visible = true
		frame.modulate = FRAME_HOVER
		frame.scale = Vector2(SCALE_HOVER, SCALE_HOVER)
	else:
		frame.visible = false


## 卡片状态动效（参考"超级对决"的卡槽：悬停有反馈、选中"按下去"）：
##   悬停 → 放大 1.07 + 上浮 3px；手持 → 1.05；已选 → 0.96（按下感）。
## 缩放与位移都落在 `Zoom`（整卡），根节点的 scale 是飞行/布局在用，不能碰。
## 位置补偿 = 中心 × (1 - 缩放)，等价于绕卡片中心缩放。
## 按住不放时先不打状态动画；松开再按当前状态收口（见 `_on_click_up`）。
func _animate_card() -> void:
	if zoom == null or _pressing:
		return
	var target_scale := 1.0
	var target_lift := 0.0
	if _picked:
		target_scale = ZOOM_PICKED_SCALE
	elif _held:
		target_scale = ZOOM_HELD_SCALE
		target_lift = ZOOM_HOVER_LIFT * 0.6
	elif _hover:
		target_scale = ZOOM_HOVER_SCALE
		target_lift = ZOOM_HOVER_LIFT
	_tween_zoom(target_scale, target_lift, ANIM_TIME, Tween.TRANS_CUBIC)


## 点击反馈：按下整卡压到 0.94，松开回到当前状态。
func _on_click_down() -> void:
	_pressing = true
	_tween_zoom(ZOOM_PRESS_SCALE, 0.0, PRESS_TIME, Tween.TRANS_BACK)


func _on_click_up() -> void:
	_pressing = false
	_animate_card()


## 缩放 + 位置补偿的唯一写入点；新动画会先杀掉上一条，防止抢 transform。
func _tween_zoom(target_scale: float, target_lift: float, time: float,
		trans: Tween.TransitionType) -> void:
	if _zoom_tw != null and _zoom_tw.is_valid():
		_zoom_tw.kill()
	var pivot: Vector2 = CARD_SIZE * 0.5
	var target_pos: Vector2 = pivot * (1.0 - target_scale) + Vector2(0.0, target_lift)
	_zoom_tw = create_tween().set_parallel()
	_zoom_tw.set_trans(trans).set_ease(Tween.EASE_OUT)
	_zoom_tw.tween_property(zoom, "scale", Vector2(target_scale, target_scale), time)
	_zoom_tw.tween_property(zoom, "position", target_pos, time)


## 冷却转好时闪一下（可用的正反馈，不改变任何状态）。
## 闪的是 **Zoom**（整卡：底图 + 边框 + 图标 + 价格 + 冷却遮罩一起亮），
## 不是只亮卡背；根节点 modulate 留给"已选压暗"，两者互不覆盖。
func _flash_ready() -> void:
	if zoom == null:
		return
	zoom.modulate = Color(1.45, 1.45, 1.25, 1.0)
	var tw := create_tween()
	tw.tween_property(zoom, "modulate", Color.WHITE, 0.28).set_trans(Tween.TRANS_QUAD)


## ratio: 剩余冷却比例（1 = 刚进冷却，0 = 可用）。
func set_cooldown(ratio: float) -> void:
	var r: float = clampf(ratio, 0.0, 1.0)
	cooldown.visible = r > 0.001
	cooldown.size = Vector2(CARD_SIZE.x, CARD_SIZE.y * r)
	cooldown.position = Vector2(0.0, CARD_SIZE.y * (1.0 - r))


func start_cooldown(seconds: float) -> void:
	_cool_total = maxf(seconds, 0.01)
	_cool_left = _cool_total
	set_cooldown(1.0)


## 立即转好（调试指令 `cd` 用）。冷却总量归零，避免 tick 用旧分母算出怪比例。
func clear_cooldown() -> void:
	_cool_total = 0.01
	_cool_left = 0.0
	set_cooldown(0.0)


func tick(dt: float, sun: int) -> void:
	if _cool_left > 0.0:
		_cool_left = maxf(0.0, _cool_left - dt)
		set_cooldown(_cool_left / maxf(_cool_total, 0.01))
		if _cool_left <= 0.0:
			_flash_ready()
	cost_label.modulate = Color.WHITE if sun >= sun_cost else Color(1.0, 0.45, 0.4)


func is_cooling() -> bool:
	return _cool_left > 0.0


func _apply_background() -> void:
	if custom_background != null:
		packet.texture = custom_background
		return
	# 全部卡背在 CardArt 里统一登记；这里不做路径拼接、不查磁盘。
	packet.texture = CardArt.back_for(world_id)


func _apply_icon() -> void:
	# 1) 卡片自带图标优先；2) 否则查 CardArt 注册表；3) 都没登记就隐藏图标。
	var tex: Texture2D = null
	if _card != null:
		tex = _card.icon
	if tex == null:
		tex = CardArt.icon_for(plant_id)
	if tex == null:
		icon.visible = false
		return
	icon.visible = true
	icon.texture = tex
	# 图标的位置/缩放/偏移完全由卡场景决定（编辑器所见即所得）；
	# 超出 IconClip 的部分由 clip_contents 裁掉。


func _pressed() -> void:
	if _on_press.is_valid():
		_on_press.call(plant_id)
