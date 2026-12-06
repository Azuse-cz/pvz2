extends Control

## 世界选关界面（PvZ2 风格悬浮岛地图）。
##
## 数据只读 `GameData.get_all_worlds()` / `GameProgress`：
## 世界顺序、关卡顺序、节点坐标全部来自 WorldDefinition，界面不维护第二份。
## 视觉：
##   - 深空星云背景（自绘 + 世界地图漩涡）；
##   - 原版世界地图图集里切出的悬浮岛，按关卡坐标摆放；
##   - 关卡节点 = 自绘圆形徽标（已通关/当前/锁定/Boss 四态）；
##   - 节点之间用弧形虚线连接，节点旁挂世界植物奖励卡；
##   - 顶部标题牌 + 资源栏（资源数值暂无系统，占位 0）。
## 音效取原版 WorldMapChooser 的按下 / 抬起两声，音乐走 AudioManager 的 world_map。

const BATTLE_SCENE := "res://scenes/battle.tscn"
const MAIN_MENU_SCENE := "res://scenes/main_menu.tscn"
const NODE_SCENE := preload("res://scenes/ui/world_select/world_select_node.tscn")
const SFX_PRESS := preload("res://assets/audios/ui/world_map_press.mp3")
const SFX_RELEASE := preload("res://assets/audios/ui/world_map_release.mp3")
const PLANT_ICON := "res://assets/art/ui/plant_icon/%s.png"
const REWARD_ICON_FALLBACKS := {
	&"ice_cabbagepult": "res://assets/art/bullet/ice_cabbage.png",
}

const TEX_EGYPT_TOMB := preload("res://assets/art/ui/world_select/island_egypt_tomb.png")
const TEX_EGYPT_SPHINX := preload("res://assets/art/ui/world_select/island_egypt_sphinx.png")
const TEX_MODERN_MECH := preload("res://assets/art/ui/world_select/island_modern_mech.png")
const TEX_MODERN_TREE := preload("res://assets/art/ui/world_select/island_modern_tree.png")

const COLOR_MUTED := Color(0.68, 0.72, 0.66)
const COLOR_GREEN := Color(0.38, 0.70, 0.33)
const COLOR_GREEN_DARK := Color(0.18, 0.34, 0.17)
const COLOR_PATH := Color(1.0, 0.92, 0.66)

var _worlds: Array[WorldDefinition] = []
var _world_index: int = 0
var _world_id: StringName = &""
var _level_id: StringName = &""

var _nodes: Array[WorldSelectNode] = []
var _node_ids: Array[StringName] = []
var _node_states: Array[int] = []
var _node_centers: Array[Vector2] = []
var _rewards: Array[Control] = []
var _island_items: Array[Dictionary] = []

@onready var _islands_root: Control = $Islands
@onready var _path: WorldSelectPath = $Path
@onready var _nodes_root: Control = $Nodes

@onready var _back_button: Button = $TopBar/Back
@onready var _title_plaque: PanelContainer = $TopBar/TitlePlaque
@onready var _world_name_label: Label = $TopBar/TitlePlaque/Margin/VBox/WorldName
@onready var _world_meta_label: Label = $TopBar/TitlePlaque/Margin/VBox/WorldMeta
@onready var _world_intro_label: Label = $TopBar/TitlePlaque/Margin/VBox/WorldIntro
@onready var _resources: PanelContainer = $TopBar/Resources
@onready var _prev_button: Button = $NavLeft
@onready var _next_button: Button = $NavRight
@onready var _hint_label: Label = $Hint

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
@onready var _popup_world_desc: Label = $PopupLayer/Popup/Margin/VBox/WorldDesc
@onready var _world_plants_box: VBoxContainer = $PopupLayer/Popup/Margin/VBox/WorldPlantsBox
@onready var _world_plants: HBoxContainer = $PopupLayer/Popup/Margin/VBox/WorldPlantsBox/WorldPlants
@onready var _plants: HBoxContainer = $PopupLayer/Popup/Margin/VBox/PlantsBox/Plants
@onready var _slots: HBoxContainer = $PopupLayer/Popup/Margin/VBox/ZombiesBox/Slots
@onready var _start_button: Button = $PopupLayer/Popup/Margin/VBox/Footer/Start

@onready var _sfx: AudioStreamPlayer = $Sfx


func _ready() -> void:
	var t: TuningDefinition = GameData.get_tuning()
	AudioManager.play_music(t.world_map_music if t != null else &"")

	_back_button.pressed.connect(_to_menu)
	_prev_button.pressed.connect(_on_prev_world)
	_next_button.pressed.connect(_on_next_world)
	_start_button.pressed.connect(_start_battle)
	_close_button.pressed.connect(_hide_popup)
	_dim.gui_input.connect(_on_dim_gui_input)

	_style_popup_buttons()
	_style_start_button()

	_worlds = GameData.get_all_worlds()
	if _worlds.is_empty():
		_hide_popup()
		_hint_label.text = "还没有登记任何世界"
		return

	resized.connect(_relayout)
	_select_world(_initial_world_index())
	call_deferred("_relayout")


func _initial_world_index() -> int:
	var index: int = 0
	for i in _worlds.size():
		if GameProgress.is_world_unlocked(_worlds[i].id):
			index = i
	return index


# ------------------------------------------------------------------
# 世界
# ------------------------------------------------------------------

func _select_world(index: int) -> void:
	if index < 0 or index >= _worlds.size():
		return
	var w: WorldDefinition = _worlds[index]
	if not GameProgress.is_world_unlocked(w.id):
		var prev_name: String = _worlds[index - 1].display_name if index > 0 else "前置世界"
		_flash_hint("通关「%s」后才能进入这里" % prev_name)
		return

	_world_index = index
	_world_id = w.id
	_level_id = &""
	_hide_popup()

	_build_islands(w)
	_build_nodes(w)
	_update_top_bar(w)
	_style_title_plaque(w)
	_style_resources(w)
	_style_nav_buttons(w)
	_style_back_button(w)
	_apply_popup_theme(w)
	_relayout()
	_animate_world_in()


func _on_prev_world() -> void:
	if _world_index <= 0:
		return
	_play_sfx(SFX_PRESS)
	_select_world(_world_index - 1)


func _on_next_world() -> void:
	if _world_index + 1 >= _worlds.size():
		return
	if not GameProgress.is_world_unlocked(_worlds[_world_index + 1].id):
		_play_sfx(SFX_PRESS)
		_flash_hint("通关当前世界的最后一关后解锁")
		return
	_play_sfx(SFX_PRESS)
	_select_world(_world_index + 1)


func _update_top_bar(w: WorldDefinition) -> void:
	var cleared: int = _cleared_count(w)
	_world_name_label.text = w.display_name
	_world_meta_label.text = "难度 %s · 世界 %d / %d · 已通关 %d / %d" % [
		_difficulty_stars(w.difficulty), _world_index + 1, _worlds.size(),
		cleared, w.level_ids.size()
	]
	_world_intro_label.text = w.intro if w.intro != "" else w.description
	_world_intro_label.visible = _world_intro_label.text != ""

	_prev_button.disabled = _world_index <= 0
	var next_index: int = _world_index + 1
	var next_unlocked: bool = next_index < _worlds.size() \
		and GameProgress.is_world_unlocked(_worlds[next_index].id)
	_next_button.disabled = next_index >= _worlds.size() or not next_unlocked
	_next_button.tooltip_text = "" if next_unlocked or next_index >= _worlds.size() \
		else "通关前置世界后解锁"


func _animate_world_in() -> void:
	for item: Dictionary in _island_items:
		(item["main"] as Control).modulate.a = 0.0
		(item["shadow"] as Control).modulate.a = 0.0
	_nodes_root.modulate.a = 0.0
	_path.modulate.a = 0.0

	var tw := create_tween().set_parallel(true)
	for item: Dictionary in _island_items:
		var alpha: float = float(item["alpha"])
		tw.tween_property(item["main"], "modulate:a", alpha, 0.36)
		if bool(item["has_shadow"]):
			tw.tween_property(item["shadow"], "modulate:a", 0.55 * alpha, 0.36)
	tw.tween_property(_nodes_root, "modulate:a", 1.0, 0.26).set_delay(0.08)
	tw.tween_property(_path, "modulate:a", 1.0, 0.30).set_delay(0.04)


# ------------------------------------------------------------------
# 悬浮岛
# ------------------------------------------------------------------

## 每个世界的悬浮岛布局。level_index 表示“第几关的节点落在该岛上”，
## anchor 是岛屿贴图内与节点中心对齐的归一化位置；decor 只做背景。
##
## 有原版图集的世界（埃及）走 `WorldMapLayout` 的完整分层表；
## 没有的（现代，尚未接入原版资产）继续用下面的临时表。
func _layout_for(world_id: StringName) -> Dictionary:
	var original: Dictionary = WorldMapLayout.for_world(world_id)
	if not original.is_empty():
		return original
	if world_id == &"modern":
		return {
			"spread": 0.78,
			"level": [
				{"tex": TEX_MODERN_MECH, "width": 390.0, "anchor": Vector2(0.5, 0.50),
					"level_index": 0},
				{"tex": TEX_MODERN_TREE, "width": 470.0, "anchor": Vector2(0.5, 0.82),
					"level_index": 1},
			],
		}
	return {
		"spread": 0.76,
		"level": [
			{"tex": TEX_EGYPT_TOMB, "width": 400.0, "anchor": Vector2(0.5, 0.43),
				"level_index": 0},
			{"tex": TEX_EGYPT_SPHINX, "width": 310.0, "anchor": Vector2(0.5, 0.70),
				"level_index": 1},
		],
	}


func _build_islands(w: WorldDefinition) -> void:
	_clear_children(_islands_root)
	_island_items.clear()
	var layout: Dictionary = _layout_for(w.id)
	if layout.has("islands") or layout.has("layers"):
		for item: Dictionary in layout.get("layers", []):
			_add_island(item, false)
		for item: Dictionary in layout.get("islands", []):
			_add_island(item, true)
		return
	for item: Dictionary in layout.get("level", []):
		_add_island(item, true)
	for item: Dictionary in layout.get("decor", []):
		_add_island(item, false)


## `tex` 既可以是 Texture2D（主岛预加载），也可以是图集切片的名字。
func _resolve_tex(source: Variant) -> Texture2D:
	if source is Texture2D:
		return source as Texture2D
	var path: String = WorldMapLayout.EGYPT_ART % String(source)
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func _add_island(item: Dictionary, carries_node: bool) -> void:
	var tex: Texture2D = _resolve_tex(item.get("tex"))
	if tex == null:
		return
	var alpha: float = float(item.get("alpha", 1.0))
	var z: int = int(item.get("z", 0))
	var tint: Color = item.get("tint", Color.WHITE)

	var shadow: TextureRect = TextureRect.new()
	shadow.texture = tex
	shadow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shadow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	shadow.modulate = Color(0.0, 0.0, 0.0, 0.55 if item.get("shadow", carries_node) else 0.0)
	shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shadow.z_index = z - 1
	_islands_root.add_child(shadow)

	var main: TextureRect = TextureRect.new()
	main.texture = tex
	main.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	main.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	main.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main.z_index = z
	main.modulate = Color(tint.r, tint.g, tint.b, 0.0)
	_islands_root.add_child(main)

	_island_items.append({
		"main": main,
		"shadow": shadow,
		"tex": tex,
		"width": float(item["width"]),
		"anchor": item.get("node_anchor", item.get("anchor", Vector2(0.5, 0.5))),
		"level_index": int(item.get("level_index", -1)),
		"pos": item.get("pos", Vector2.ZERO),
		"offset": item.get("offset", Vector2.ZERO),
		"alpha": alpha,
		"rot": float(item.get("rot", 0.0)),
		"has_shadow": bool(item.get("shadow", carries_node)),
	})


# ------------------------------------------------------------------
# 关卡节点 / 路径 / 奖励卡
# ------------------------------------------------------------------

func _build_nodes(w: WorldDefinition) -> void:
	_clear_children(_nodes_root)
	_nodes.clear()
	_node_ids.clear()
	_node_states.clear()
	_node_centers.clear()
	_rewards.clear()

	var idx: int = 0
	for lid: StringName in w.level_ids:
		var lv: LevelDefinition = GameData.get_level(lid)
		if lv == null:
			continue
		idx += 1
		var state: int = WorldSelectNode.State.LOCKED
		if GameProgress.cleared.has(lid):
			state = WorldSelectNode.State.CLEARED
		elif GameProgress.is_level_unlocked(lid):
			state = WorldSelectNode.State.CURRENT

		var node := NODE_SCENE.instantiate() as WorldSelectNode
		_nodes_root.add_child(node)
		node.configure(idx, state, w.theme_accent, lv.level_name,
			lid == w.epic_target, w.starting_levels.has(lid))
		node.set_on_press(_on_node_pressed.bind(lid))
		node.set_on_hover(_on_node_hover)
		_nodes.append(node)
		_node_ids.append(lid)
		_node_states.append(state)
		_node_centers.append(Vector2.ZERO)

		var reward := _reward_card_for(w, idx - 1, state)
		if reward != null:
			_nodes_root.add_child(reward)
		_rewards.append(reward)


func _reward_card_for(w: WorldDefinition, level_index: int, state: int) -> Control:
	if w.plants.is_empty():
		return null
	var plant_id: StringName = w.plants[level_index % w.plants.size()]
	return _make_reward_card(plant_id, w.theme_accent, state)


## 原版奖励卡样式：白卡框 + 植物图标 + “奖励”。数据没有逐关植物奖励字段，
## 暂按 WorldDefinition.plants 顺序对应关卡；后续数据补字段后替换。
func _make_reward_card(plant_id: StringName, accent: Color, state: int) -> Control:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(92.0, 112.0)
	card.size = Vector2(92.0, 112.0)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.98, 0.96, 0.87)
	s.border_color = Color(0.55, 0.39, 0.16)
	s.set_border_width_all(3)
	s.set_corner_radius_all(8)
	s.shadow_color = Color(0.0, 0.0, 0.0, 0.50)
	s.shadow_size = 7
	card.add_theme_stylebox_override("panel", s)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 6)
	margin.add_theme_constant_override("margin_right", 6)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 4)
	card.add_child(margin)

	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 1)
	margin.add_child(box)

	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(60.0, 60.0)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var path := PLANT_ICON % String(plant_id)
	if not ResourceLoader.exists(path) and REWARD_ICON_FALLBACKS.has(plant_id):
		path = REWARD_ICON_FALLBACKS[plant_id]
	if ResourceLoader.exists(path):
		icon.texture = load(path) as Texture2D
	else:
		var pd: PlantDefinition = GameData.get_plant(plant_id)
		var fallback := _muted_label(pd.display_name if pd != null else String(plant_id))
		fallback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		fallback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		fallback.size_flags_vertical = Control.SIZE_EXPAND_FILL
		box.add_child(fallback)
	if icon.texture != null:
		box.add_child(icon)

	var tag := Label.new()
	tag.text = "奖励"
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.add_theme_font_size_override("font_size", 11)
	tag.add_theme_color_override("font_color", Color(0.36, 0.26, 0.10))
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(tag)

	if state == WorldSelectNode.State.LOCKED:
		card.modulate = Color(1.0, 1.0, 1.0, 0.55)
	return card


func _relayout() -> void:
	if _nodes.is_empty():
		_path.set_points(PackedVector2Array(), COLOR_PATH)
		return

	var rect: Rect2 = Rect2(Vector2.ZERO, size)
	var layout: Dictionary = _layout_for(_world_id)
	if layout.has("islands"):
		_relayout_original(layout, rect)
	else:
		_relayout_legacy(layout, rect)

	_relayout_rewards()
	_relayout_path()


## 原版分层布局：环境层按归一化位置钉死，主岛承载关卡节点。
func _relayout_original(layout: Dictionary, rect: Rect2) -> void:
	for item: Dictionary in _island_items:
		if int(item["level_index"]) >= 0:
			continue
		var center: Vector2 = rect.position + rect.size * (item["pos"] as Vector2)
		var isize: Vector2 = _island_size(item)
		_place_island(item, center, isize)

	for item: Dictionary in _island_items:
		var index: int = int(item["level_index"])
		if index < 0 or index >= _node_centers.size():
			continue
		var center: Vector2 = rect.position + rect.size * (item["pos"] as Vector2)
		var isize: Vector2 = _island_size(item)
		_place_island(item, center, isize)
		var anchor: Vector2 = item["anchor"]
		var node_center: Vector2 = center + (anchor - Vector2(0.5, 0.5)) * isize
		node_center.x = clampf(node_center.x, 78.0, size.x - 78.0)
		node_center.y = clampf(node_center.y, 154.0, size.y - 76.0)
		_node_centers[index] = node_center
		_nodes[index].position = node_center - WorldSelectNode.CENTER


## 没有原版布局表的世界（现代）：沿数据给的归一化坐标收紧排布。
func _relayout_legacy(layout: Dictionary, rect: Rect2) -> void:
	var world: WorldDefinition = GameData.get_world(_world_id)
	var spread: float = float(layout.get("spread", 1.0))

	for i in _nodes.size():
		var lid: StringName = _node_ids[i]
		var pos: Vector2 = _fallback_pos(i, _nodes.size())
		if world != null and world.level_map_pos.has(lid):
			pos = world.level_map_pos[lid]
		pos = (pos - Vector2(0.5, 0.5)) * spread + Vector2(0.5, 0.5)
		var center: Vector2 = rect.position + rect.size * pos
		center.x = clampf(center.x, 78.0, size.x - 78.0)
		center.y = clampf(center.y, 154.0, size.y - 76.0)
		_node_centers[i] = center
		_nodes[i].position = center - WorldSelectNode.CENTER

	for item: Dictionary in _island_items:
		var index: int = int(item["level_index"])
		if index >= 0 and index < _node_centers.size():
			var isize: Vector2 = _island_size(item)
			var anchor: Vector2 = item["anchor"]
			var top_left: Vector2 = _node_centers[index] \
				- Vector2(anchor.x * isize.x, anchor.y * isize.y) + (item["offset"] as Vector2)
			_place_island(item, top_left + isize * 0.5, isize)
		else:
			var center: Vector2 = rect.position + rect.size * (item["pos"] as Vector2)
			_place_island(item, center, _island_size(item))


func _island_size(item: Dictionary) -> Vector2:
	var tex: Texture2D = item["tex"]
	var ts: Vector2 = Vector2(tex.get_size())
	var w: float = float(item["width"])
	return Vector2(w, w * ts.y / maxf(ts.x, 1.0))


func _place_island(item: Dictionary, center: Vector2, isize: Vector2) -> void:
	var top_left: Vector2 = center - isize * 0.5
	var main: Control = item["main"]
	main.position = top_left
	main.size = isize
	main.pivot_offset = isize * 0.5
	main.rotation = deg_to_rad(float(item["rot"]))

	var shadow: Control = item["shadow"]
	shadow.position = top_left + Vector2(10.0, 14.0)
	shadow.size = isize
	shadow.pivot_offset = isize * 0.5
	shadow.rotation = main.rotation
	shadow.visible = bool(item["has_shadow"])


func _relayout_rewards() -> void:
	for i in _rewards.size():
		var card: Control = _rewards[i]
		if card == null:
			continue
		var center: Vector2 = _node_centers[i]
		var gap := 10.0
		var to_right: bool = center.x + 46.0 + gap + card.size.x < size.x - 24.0
		var offset: Vector2 = Vector2(46.0 + gap, -card.size.y * 0.5) if to_right \
			else Vector2(-46.0 - gap - card.size.x, -card.size.y * 0.5)
		var p: Vector2 = center + offset
		p.x = clampf(p.x, 8.0, size.x - card.size.x - 8.0)
		p.y = clampf(p.y, 132.0, size.y - card.size.y - 8.0)
		card.position = p


func _relayout_path() -> void:
	var pts := PackedVector2Array()
	for c: Vector2 in _node_centers:
		pts.append(c)
	_path.set_points(pts, COLOR_PATH)


## 数据只给部分关卡坐标时的兜底：每行 5 个、蛇形折返，避免关卡变多后重叠。
func _fallback_pos(index: int, count: int) -> Vector2:
	const PER_ROW := 5
	var rows: int = int(ceil(float(count) / PER_ROW))
	var row: int = index / PER_ROW
	var col: int = index % PER_ROW
	var cols: int = mini(PER_ROW, count - row * PER_ROW)
	var span: float = 0.0 if cols <= 1 else float(col) / float(cols - 1)
	if row % 2 == 1:
		span = 1.0 - span
	var x: float = 0.14 + 0.72 * span
	var y: float = 0.60 if rows <= 1 else 0.24 + 0.52 * float(row) / float(rows - 1)
	return Vector2(x, y)


func _on_node_hover() -> void:
	_play_sfx(SFX_PRESS)


func _on_node_pressed(lid: StringName) -> void:
	if not GameProgress.is_level_unlocked(lid):
		return
	var lv: LevelDefinition = GameData.get_level(lid)
	if lv == null:
		return
	_play_sfx(SFX_RELEASE)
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
	var unique_plants: Dictionary[StringName, bool] = {}
	for entry: PlantEntry in lv.pre_plants:
		if entry != null:
			unique_plants[entry.plant_id] = true
	_win_hint.text = "胜利条件：%s" % (lv.win_hint if lv.win_hint != "" else "撑过全部波次")
	_meta_label.text = "初始阳光 %d · 波次 %d · 预置植物 %d 种" % [
		lv.initial_sun, lv.wave_count, unique_plants.size()
	]
	_start_button.text = "再玩一次" if cleared else "开始游戏"

	var desc: String = ""
	if w != null:
		desc = w.description if w.description != "" else w.intro
	_popup_world_desc.text = desc
	_popup_world_desc.visible = desc != ""
	_populate_world_plants(w)
	_populate_plants(lv)
	_populate_zombies(lv)


func _populate_world_plants(w: WorldDefinition) -> void:
	_clear_children(_world_plants)
	_world_plants_box.visible = w != null and not w.plants.is_empty()
	if not _world_plants_box.visible:
		return
	var shown: int = 0
	for pid: StringName in w.plants:
		if shown >= 9:
			break
		_world_plants.add_child(_plant_icon(pid, 48.0))
		shown += 1
	if w.plants.size() > shown:
		_world_plants.add_child(_muted_label("+%d 种" % (w.plants.size() - shown)))


func _populate_plants(lv: LevelDefinition) -> void:
	_clear_children(_plants)
	var seen: Dictionary[StringName, bool] = {}
	var shown: int = 0
	for entry: PlantEntry in lv.pre_plants:
		if entry == null or seen.has(entry.plant_id):
			continue
		seen[entry.plant_id] = true
		if shown >= 4:
			continue
		_plants.add_child(_plant_icon(entry.plant_id))
		shown += 1
	if shown == 0:
		_plants.add_child(_muted_label("（本关无预置植物）"))


func _plant_icon(plant_id: StringName, px := 70.0) -> Control:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(px, px)
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.12, 0.16, 0.13)
	s.border_color = Color(1.0, 1.0, 1.0, 0.10)
	s.set_border_width_all(1)
	s.set_corner_radius_all(12 if px >= 60.0 else 8)
	card.add_theme_stylebox_override("panel", s)

	var path := PLANT_ICON % String(plant_id)
	if ResourceLoader.exists(path):
		var tex := load(path) as Texture2D
		var icon := TextureRect.new()
		icon.texture = tex
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(icon)
	else:
		var pd: PlantDefinition = GameData.get_plant(plant_id)
		var label := _muted_label(pd.display_name if pd != null else String(plant_id))
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		card.add_child(label)
	return card


func _populate_zombies(lv: LevelDefinition) -> void:
	_clear_children(_slots)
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
		_slots.add_child(_muted_label("（无）"))
	elif unique > shown:
		_slots.add_child(_muted_label("+%d 种" % (unique - shown)))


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
	_play_sfx(SFX_RELEASE)
	GameProgress.selected_level = _level_id
	await SceneSwitch.change(get_tree(), BATTLE_SCENE)


func _to_menu() -> void:
	_play_sfx(SFX_PRESS)
	await SceneSwitch.change(get_tree(), MAIN_MENU_SCENE)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _popup_layer.visible:
			_hide_popup()
		else:
			_to_menu()
		return
	if _popup_layer.visible:
		return
	if event.is_action_pressed("ui_left"):
		_on_prev_world()
	elif event.is_action_pressed("ui_right"):
		_on_next_world()


# ------------------------------------------------------------------
# 反馈 / 样式
# ------------------------------------------------------------------

func _play_sfx(stream: AudioStream) -> void:
	if _sfx == null or stream == null:
		return
	_sfx.stream = stream
	_sfx.play()


func _flash_hint(text: String) -> void:
	_hint_label.text = text
	_hint_label.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(1.4)
	tw.tween_property(_hint_label, "modulate:a", 0.55, 0.5)


func _style_popup_buttons() -> void:
	_close_button.add_theme_stylebox_override("normal",
		UiStyle.flat(Color(1.0, 1.0, 1.0, 0.07), Color(0.0, 0.0, 0.0, 0.0), 0, 12))
	_close_button.add_theme_stylebox_override("hover",
		UiStyle.flat(Color(1.0, 1.0, 1.0, 0.16), Color(0.0, 0.0, 0.0, 0.0), 0, 12))
	_close_button.add_theme_stylebox_override("pressed",
		UiStyle.flat(Color(1.0, 1.0, 1.0, 0.05), Color(0.0, 0.0, 0.0, 0.0), 0, 12))
	_close_button.add_theme_stylebox_override("focus", UiStyle.focus(12))
	_close_button.add_theme_color_override("font_color", Color(0.90, 0.93, 0.88))
	_close_button.add_theme_color_override("font_hover_color", Color.WHITE)


func _style_start_button() -> void:
	_start_button.add_theme_stylebox_override("normal",
		UiStyle.flat(COLOR_GREEN, COLOR_GREEN_DARK, 4, 12))
	_start_button.add_theme_stylebox_override("hover",
		UiStyle.flat(COLOR_GREEN.lightened(0.10), COLOR_GREEN_DARK, 4, 12))
	_start_button.add_theme_stylebox_override("pressed",
		UiStyle.flat(COLOR_GREEN.darkened(0.10), COLOR_GREEN_DARK, 2, 12))
	_start_button.add_theme_stylebox_override("focus", UiStyle.focus(12))
	_start_button.add_theme_color_override("font_color", Color(0.98, 1.0, 0.96))
	_start_button.add_theme_color_override("font_hover_color", Color.WHITE)


func _style_title_plaque(w: WorldDefinition) -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.035, 0.05, 0.08, 0.88)
	s.border_color = w.theme_accent
	s.set_border_width_all(2)
	s.set_corner_radius_all(18)
	s.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	s.shadow_size = 18
	_title_plaque.add_theme_stylebox_override("panel", s)
	_world_name_label.add_theme_color_override("font_color", Color(1.0, 0.98, 0.90))


func _style_resources(w: WorldDefinition) -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.035, 0.05, 0.08, 0.90)
	s.border_color = Color(w.theme_accent, 0.75)
	s.set_border_width_all(2)
	s.set_corner_radius_all(16)
	s.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	s.shadow_size = 12
	_resources.add_theme_stylebox_override("panel", s)


func _style_nav_buttons(w: WorldDefinition) -> void:
	var buttons: Array[Button] = [_prev_button, _next_button]
	for b: Button in buttons:
		b.add_theme_font_size_override("font_size", 40)
		b.add_theme_stylebox_override("normal",
			UiStyle.flat(Color(0.07, 0.09, 0.13, 0.96), Color(w.theme_accent, 0.95), 3, 36))
		b.add_theme_stylebox_override("hover",
			UiStyle.flat(Color(0.16, 0.18, 0.22, 0.98), w.theme_accent, 3, 36))
		b.add_theme_stylebox_override("pressed",
			UiStyle.flat(Color(0.03, 0.04, 0.06, 0.98), w.theme_accent.darkened(0.2), 3, 36))
		b.add_theme_stylebox_override("disabled",
			UiStyle.flat(Color(0.04, 0.04, 0.05, 0.55), Color(0.30, 0.32, 0.34, 0.55), 3, 36))
		b.add_theme_stylebox_override("focus", UiStyle.focus(36))
		b.add_theme_color_override("font_color", w.theme_accent.lightened(0.55))
		b.add_theme_color_override("font_hover_color", Color.WHITE)
		b.add_theme_color_override("font_disabled_color", Color(0.36, 0.38, 0.40))


func _style_back_button(w: WorldDefinition) -> void:
	_back_button.add_theme_stylebox_override("normal",
		UiStyle.flat(Color(0.07, 0.09, 0.13, 0.96), Color(w.theme_accent, 0.95), 3, 28))
	_back_button.add_theme_stylebox_override("hover",
		UiStyle.flat(Color(0.16, 0.18, 0.22, 0.98), w.theme_accent, 3, 28))
	_back_button.add_theme_stylebox_override("pressed",
		UiStyle.flat(Color(0.03, 0.04, 0.06, 0.98), w.theme_accent.darkened(0.2), 3, 28))
	_back_button.add_theme_stylebox_override("focus", UiStyle.focus(28))
	_back_button.add_theme_color_override("font_color", w.theme_accent.lightened(0.55))
	_back_button.add_theme_color_override("font_hover_color", Color.WHITE)


func _apply_popup_theme(w: WorldDefinition) -> void:
	var popup_style := StyleBoxFlat.new()
	popup_style.bg_color = Color(0.07, 0.10, 0.08, 0.98)
	popup_style.border_color = w.theme_accent
	popup_style.set_border_width_all(2)
	popup_style.set_corner_radius_all(20)
	popup_style.shadow_color = Color(0.0, 0.0, 0.0, 0.50)
	popup_style.shadow_size = 24
	_popup.add_theme_stylebox_override("panel", popup_style)

	var badge_style := StyleBoxFlat.new()
	badge_style.bg_color = w.theme_accent
	badge_style.border_color = w.theme_accent.darkened(0.35)
	badge_style.set_border_width_all(2)
	badge_style.set_corner_radius_all(14)
	_badge.add_theme_stylebox_override("panel", badge_style)
	_badge_label.add_theme_color_override("font_color", UiStyle.ink_on(w.theme_accent))
	_popup_world_label.add_theme_color_override("font_color", w.theme_accent.lightened(0.20))


func _clear_children(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


func _muted_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", COLOR_MUTED)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _difficulty_stars(level: int) -> String:
	if level <= 0:
		return "—"
	var filled: int = clampi(level, 0, 5)
	var stars: String = ""
	for i in 5:
		stars += "★" if i < filled else "☆"
	return stars


func _cleared_count(w: WorldDefinition) -> int:
	var done: int = 0
	for lid: StringName in w.level_ids:
		if GameProgress.cleared.has(lid):
			done += 1
	return done
