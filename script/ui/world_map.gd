extends Control

## 世界 / 关卡选择（PvZ2 式地图）。
##
## 一屏一张世界地图：关卡节点按 `WorldDefinition.level_map_pos` 摆在图上，节点之间用虚线小径连接；
## 点节点弹出关卡信息（PvZ2 的关卡弹窗：名称 / 胜利条件 / 僵尸预览 / 开始游戏）。
## 左右箭头切换世界（未解锁的世界不可切）。
##
## 视觉**全部是色块占位**，没有引用任何外部美术：
##   - Backdrop（WorldMapBackdrop）：纸质地图 + 等高线 + 沙丘 + 太阳；
##   - 节点（scenes/ui/world/level_node.tscn）：石环 + 圆顶 + 数字 / 锁 / 对勾；
##   - 路径（WorldPath）：虚线。
## 以后接 PvZ2 美术时按槽位替换：
##   - 地图底图 → 给 Backdrop 换 TextureRect / Sprite2D；
##   - 节点 → 在 level_node.tscn 里给 Pedestal 加 Sprite2D；
##   - 路径 → 用美术里的路替换 WorldPath 的虚线；
##   - 弹窗 → 给 Popup 的 StyleBoxFlat 换成九宫格贴图。
## 地图逻辑只依赖：WorldDefinition.level_map_pos、node 的 Button/Number/StartTag 节点名。

const BATTLE_SCENE := "res://scenes/battle.tscn"
const MAIN_MENU_SCENE := "res://scenes/main_menu.tscn"
const NODE_SCENE := preload("res://scenes/ui/world/level_node.tscn")

const COLOR_TEXT := Color(0.96, 0.97, 0.92)
const COLOR_MUTED := Color(0.62, 0.68, 0.61)
const COLOR_GREEN := Color(0.38, 0.70, 0.33)
const COLOR_GREEN_DARK := Color(0.18, 0.34, 0.17)
const COLOR_LOCK_BG := Color(0.15, 0.18, 0.16)
const COLOR_LOCK_EDGE := Color(0.29, 0.33, 0.30)

var _worlds: Array[WorldDefinition] = []
var _world_index: int = 0
var _world_id: StringName = &""
var _level_id: StringName = &""

var _nodes: Array[WorldLevelNode] = []
var _node_ids: Array[StringName] = []

@onready var _backdrop: WorldMapBackdrop = $Backdrop
@onready var _path: WorldPath = $Path
@onready var _nodes_root: Control = $Nodes

@onready var _top_bar: PanelContainer = $TopBar
@onready var _back_button: Button = $TopBar/Margin/HBox/Back
@onready var _prev_button: Button = $TopBar/Margin/HBox/WorldSwitch/Prev
@onready var _next_button: Button = $TopBar/Margin/HBox/WorldSwitch/Next
@onready var _world_name_label: Label = $TopBar/Margin/HBox/WorldSwitch/WorldBox/WorldName
@onready var _world_meta_label: Label = $TopBar/Margin/HBox/WorldSwitch/WorldBox/WorldMeta
@onready var _progress_label: Label = $TopBar/Margin/HBox/Progress

@onready var _popup_layer: Control = $PopupLayer
@onready var _dim: ColorRect = $PopupLayer/Dim
@onready var _popup: PanelContainer = $PopupLayer/Popup
@onready var _badge: PanelContainer = $PopupLayer/Popup/Margin/VBox/Header/Badge
@onready var _badge_label: Label = $PopupLayer/Popup/Margin/VBox/Header/Badge/BadgeLabel
@onready var _popup_world_label: Label = $PopupLayer/Popup/Margin/VBox/Header/TitleBox/WorldLabel
@onready var _popup_level_name: Label = $PopupLayer/Popup/Margin/VBox/Header/TitleBox/LevelName
@onready var _close_button: Button = $PopupLayer/Popup/Margin/VBox/Header/Close
@onready var _win_hint: Label = $PopupLayer/Popup/Margin/VBox/WinHint
@onready var _meta_label: Label = $PopupLayer/Popup/Margin/VBox/Meta
@onready var _slots: HBoxContainer = $PopupLayer/Popup/Margin/VBox/Zombies/Slots
@onready var _start_button: Button = $PopupLayer/Popup/Margin/VBox/Footer/Start


func _ready() -> void:
	var t: TuningDefinition = GameData.get_tuning()
	AudioManager.play_music(t.world_map_music if t != null else &"")
	_back_button.pressed.connect(_to_menu)
	_prev_button.pressed.connect(_on_prev_world)
	_next_button.pressed.connect(_on_next_world)
	_start_button.pressed.connect(_start_battle)
	_close_button.pressed.connect(_hide_popup)
	_dim.gui_input.connect(_on_dim_gui_input)

	_style_top_bar()
	_style_ghost_buttons()
	_style_start_button()

	_worlds = GameData.get_all_worlds()
	if _worlds.is_empty():
		_hide_popup()
		return

	resized.connect(_relayout_nodes)

	var start_index: int = 0
	for i in _worlds.size():
		if GameProgress.is_world_unlocked(_worlds[i].id):
			start_index = i
			break
	_select_world(start_index)


# ------------------------------------------------------------------
# 世界
# ------------------------------------------------------------------

func _select_world(index: int) -> void:
	if index < 0 or index >= _worlds.size():
		return
	var w: WorldDefinition = _worlds[index]
	if not GameProgress.is_world_unlocked(w.id):
		return

	_world_index = index
	_world_id = w.id
	_level_id = &""
	_hide_popup()

	_backdrop.configure(w.theme_sky, w.theme_ground, w.theme_accent)
	_backdrop.set_map_image(w.map_background)
	_build_nodes(w)
	_update_top_bar(w)
	_apply_popup_theme(w)
	_relayout_nodes()


func _on_prev_world() -> void:
	_select_world(_world_index - 1)


func _on_next_world() -> void:
	_select_world(_world_index + 1)


func _update_top_bar(w: WorldDefinition) -> void:
	_world_name_label.text = w.display_name
	var cleared: int = _cleared_count(w)
	_world_meta_label.text = "世界 %d / %d · %d 个关卡" % [
		_world_index + 1, _worlds.size(), w.level_ids.size()
	]
	_progress_label.text = "已通关 %d / %d" % [cleared, w.level_ids.size()]
	_prev_button.disabled = _world_index <= 0

	var next_index: int = _world_index + 1
	var next_unlocked: bool = next_index < _worlds.size() \
		and GameProgress.is_world_unlocked(_worlds[next_index].id)
	_next_button.disabled = not next_unlocked
	if next_index < _worlds.size() and not next_unlocked:
		_next_button.tooltip_text = "通关前置世界后解锁"
	else:
		_next_button.tooltip_text = ""


# ------------------------------------------------------------------
# 关卡节点
# ------------------------------------------------------------------

func _build_nodes(w: WorldDefinition) -> void:
	for child in _nodes_root.get_children():
		child.queue_free()
	_nodes.clear()
	_node_ids.clear()

	var idx: int = 0
	for lid: StringName in w.level_ids:
		idx += 1
		var lv: LevelDefinition = GameData.get_level(lid)
		if lv == null:
			continue

		var state: int = WorldLevelNode.State.LOCKED
		if GameProgress.cleared.has(lid):
			state = WorldLevelNode.State.CLEARED
		elif GameProgress.is_level_unlocked(lid):
			state = WorldLevelNode.State.CURRENT

		var node := NODE_SCENE.instantiate() as WorldLevelNode
		_nodes_root.add_child(node)
		node.configure(idx, state, w.theme_accent, lv.level_name)
		node.set_on_press(_on_node_pressed.bind(lid))
		_nodes.append(node)
		_node_ids.append(lid)


## 节点位置来自**世界地图布局**（`WorldDefinition.level_map_pos`），不是关卡数据。
## 换地图美术时只改 `worlds_all.gd` 里的坐标，关卡 JSON 不动。
func _relayout_nodes() -> void:
	var points := PackedVector2Array()
	var world: WorldDefinition = GameData.get_world(_world_id)
	# 小径从玩家小屋出发，穿过关卡节点，最后到下一世界的门。
	points.append(Vector2(
		size.x * WorldMapBackdrop.START_POINT.x,
		size.y * WorldMapBackdrop.START_POINT.y))

	for i in _nodes.size():
		var lid: StringName = _node_ids[i]
		# 没配坐标时按顺序在屏幕中段均匀铺开，避免全部叠在中心。
		var span: float = float(i) / maxf(1.0, float(_nodes.size() - 1))
		var pos := Vector2(0.20 + 0.60 * span, 0.55)
		if world != null and world.level_map_pos.has(lid):
			pos = world.level_map_pos[lid]
		var cx: float = clampf(size.x * pos.x, 80.0, size.x - 80.0)
		# 顶部要给 TopBar 和「开始」小牌留位置，所以节点中心不高于 170px。
		var cy: float = clampf(size.y * pos.y, 170.0, size.y - 70.0)
		var center := Vector2(cx, cy)
		_nodes[i].position = center - WorldLevelNode.CENTER
		points.append(center)

	points.append(Vector2(
		size.x * WorldMapBackdrop.END_POINT.x,
		size.y * WorldMapBackdrop.END_POINT.y))
	_path.set_points(points, Color(_backdrop.ink_color(), 0.50))


func _on_node_pressed(_number: int, lid: StringName) -> void:
	if not GameProgress.is_level_unlocked(lid):
		return
	var lv: LevelDefinition = GameData.get_level(lid)
	if lv == null:
		return
	_level_id = lid
	_populate_popup(lv)
	_show_popup()


# ------------------------------------------------------------------
# 关卡弹窗
# ------------------------------------------------------------------

func _populate_popup(lv: LevelDefinition) -> void:
	var w: WorldDefinition = GameData.get_world(_world_id)
	var index: int = 1
	if w != null:
		index = w.level_ids.find(lv.id) + 1
	_badge_label.text = str(index)
	_popup_world_label.text = w.display_name if w != null else ""
	_popup_level_name.text = lv.level_name

	var cleared: bool = GameProgress.cleared.has(lv.id)
	_win_hint.text = "胜利条件：%s" % (lv.win_hint if lv.win_hint != "" else "撑过全部波次")
	_meta_label.text = "初始阳光 %d · 波次 %d · 预置植物 %d" % [
		lv.initial_sun, lv.wave_count, lv.pre_plants.size()
	]
	_start_button.text = "再玩一次" if cleared else "开始游戏"

	for child in _slots.get_children():
		child.queue_free()
	var seen: Dictionary[StringName, bool] = {}
	var unique: int = 0
	var shown: int = 0
	for wave: WaveEntry in lv.waves:
		if seen.has(wave.zombie_id):
			continue
		seen[wave.zombie_id] = true
		unique += 1
		if shown >= 4:
			continue
		var zd: ZombieDefinition = GameData.get_zombie(wave.zombie_id)
		var label_text: String = zd.display_name if zd != null else String(wave.zombie_id)
		_slots.add_child(ZombieSlot.build(zd, label_text))
		shown += 1
	if unique == 0:
		var none := Label.new()
		none.text = "（无）"
		none.add_theme_font_size_override("font_size", 13)
		none.add_theme_color_override("font_color", COLOR_MUTED)
		_slots.add_child(none)
	elif unique > shown:
		var more := Label.new()
		more.text = "+%d 种" % (unique - shown)
		more.add_theme_font_size_override("font_size", 13)
		more.add_theme_color_override("font_color", COLOR_MUTED)
		_slots.add_child(more)


func _show_popup() -> void:
	_popup_layer.visible = true
	_popup_layer.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_popup.scale = Vector2(0.96, 0.96)
	call_deferred("_animate_popup")


func _animate_popup() -> void:
	if not _popup_layer.visible:
		return
	_popup.pivot_offset = _popup.size * 0.5
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_popup_layer, "modulate", Color.WHITE, 0.12)
	tw.tween_property(_popup, "scale", Vector2.ONE, 0.18) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _hide_popup() -> void:
	_popup_layer.visible = false
	_popup_layer.modulate = Color.WHITE
	_popup.scale = Vector2.ONE
	_level_id = &""


func _on_dim_gui_input(event: InputEvent) -> void:
	var mouse := event as InputEventMouseButton
	if mouse != null and mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT:
		_hide_popup()


# ------------------------------------------------------------------
# 跳转
# ------------------------------------------------------------------

func _start_battle() -> void:
	if _level_id == &"" or not GameProgress.is_level_unlocked(_level_id):
		return
	GameProgress.selected_level = _level_id
	await SceneSwitch.change(get_tree(), BATTLE_SCENE)


func _to_menu() -> void:
	await SceneSwitch.change(get_tree(), MAIN_MENU_SCENE)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _popup_layer.visible:
			_hide_popup()
		else:
			_to_menu()


# ------------------------------------------------------------------
# 样式
# ------------------------------------------------------------------

func _style_top_bar() -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.07, 0.09, 0.08, 0.84)
	s.border_color = Color(1.0, 1.0, 1.0, 0.10)
	s.set_border_width_all(1)
	s.set_corner_radius_all(16)
	_top_bar.add_theme_stylebox_override("panel", s)


func _style_ghost_buttons() -> void:
	var ghost_buttons: Array[Button] = [_back_button, _prev_button, _next_button, _close_button]
	for button: Button in ghost_buttons:
		button.add_theme_stylebox_override("normal",
			UiStyle.flat(Color(1.0, 1.0, 1.0, 0.06), Color(0.0, 0.0, 0.0, 0.0), 0, 10))
		button.add_theme_stylebox_override("hover",
			UiStyle.flat(Color(1.0, 1.0, 1.0, 0.14), Color(0.0, 0.0, 0.0, 0.0), 0, 10))
		button.add_theme_stylebox_override("pressed",
			UiStyle.flat(Color(1.0, 1.0, 1.0, 0.04), Color(0.0, 0.0, 0.0, 0.0), 0, 10))
		button.add_theme_stylebox_override("disabled",
			UiStyle.flat(Color(1.0, 1.0, 1.0, 0.02), Color(0.0, 0.0, 0.0, 0.0), 0, 10))
		button.add_theme_stylebox_override("focus", UiStyle.focus(10))
		button.add_theme_color_override("font_color", Color(0.88, 0.91, 0.85))
		button.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
		button.add_theme_color_override("font_pressed_color", Color(0.76, 0.80, 0.74))
		button.add_theme_color_override("font_disabled_color", Color(0.40, 0.44, 0.40))


func _style_start_button() -> void:
	_start_button.add_theme_stylebox_override("normal",
		UiStyle.flat(COLOR_GREEN, COLOR_GREEN_DARK, 4, 10))
	_start_button.add_theme_stylebox_override("hover",
		UiStyle.flat(COLOR_GREEN.lightened(0.10), COLOR_GREEN_DARK, 4, 10))
	_start_button.add_theme_stylebox_override("pressed",
		UiStyle.flat(COLOR_GREEN.darkened(0.10), COLOR_GREEN_DARK, 2, 10))
	_start_button.add_theme_stylebox_override("disabled",
		UiStyle.flat(COLOR_LOCK_BG, COLOR_LOCK_EDGE, 2, 10))
	_start_button.add_theme_stylebox_override("focus", UiStyle.focus(10))
	_start_button.add_theme_color_override("font_color", Color(0.98, 1.0, 0.96))
	_start_button.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	_start_button.add_theme_color_override("font_pressed_color", Color(0.90, 0.95, 0.88))
	_start_button.add_theme_color_override("font_disabled_color", COLOR_MUTED)


func _apply_popup_theme(w: WorldDefinition) -> void:
	var popup_style := StyleBoxFlat.new()
	popup_style.bg_color = Color(0.09, 0.12, 0.10, 0.98)
	popup_style.border_color = w.theme_accent
	popup_style.set_border_width_all(2)
	popup_style.set_corner_radius_all(18)
	popup_style.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	popup_style.shadow_size = 20
	_popup.add_theme_stylebox_override("panel", popup_style)

	var badge_style := StyleBoxFlat.new()
	badge_style.bg_color = w.theme_accent
	badge_style.border_color = w.theme_accent.darkened(0.35)
	badge_style.set_border_width_all(2)
	badge_style.set_corner_radius_all(14)
	_badge.add_theme_stylebox_override("panel", badge_style)
	_badge_label.add_theme_color_override("font_color", UiStyle.ink_on(w.theme_accent))
	_popup_world_label.add_theme_color_override("font_color", w.theme_accent.lightened(0.20))





func _cleared_count(w: WorldDefinition) -> int:
	var done: int = 0
	for lid: StringName in w.level_ids:
		if GameProgress.cleared.has(lid):
			done += 1
	return done
