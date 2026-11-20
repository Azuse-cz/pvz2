class_name ZombieSlot
extends RefCounted

## 世界地图弹窗里的"僵尸预览槽"：深色卡 + 色块剪影 + 名字。
##
## 从 `world_map.gd` 抽出来的 —— 那文件原来把"画一个僵尸剪影"的 80 行也塞在
## 选关/解锁/弹窗逻辑里。这里只负责搭控件，不碰任何数据或流程。
##
## `Art` 是以后接美术的槽位：把里面的色块子节点换成 Sprite2D / TextureRect 即可，
## 外层结构（卡 + 名字）不用动。

static func build(zd: ZombieDefinition, label_text: String) -> PanelContainer:
	var slot := PanelContainer.new()
	slot.custom_minimum_size = Vector2(160.0, 126.0)
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.12, 0.16, 0.13)
	s.border_color = Color(1.0, 1.0, 1.0, 0.10)
	s.set_border_width_all(1)
	s.set_corner_radius_all(12)
	slot.add_theme_stylebox_override("panel", s)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 0)
	slot.add_child(box)

	var art := Control.new()
	art.name = "Art"
	art.custom_minimum_size = Vector2(160.0, 88.0)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(art)

	var shadow := Panel.new()
	shadow.position = Vector2(48.0, 82.0)
	shadow.size = Vector2(64.0, 8.0)
	shadow.add_theme_stylebox_override("panel", UiStyle.round_block(Color(0.0, 0.0, 0.0, 0.25), 4))
	art.add_child(shadow)

	var arm_l := Panel.new()
	arm_l.position = Vector2(44.0, 34.0)
	arm_l.size = Vector2(12.0, 42.0)
	arm_l.add_theme_stylebox_override("panel", UiStyle.round_block(Color(0.35, 0.42, 0.33), 6))
	art.add_child(arm_l)

	var arm_r := Panel.new()
	arm_r.position = Vector2(104.0, 34.0)
	arm_r.size = Vector2(12.0, 42.0)
	arm_r.add_theme_stylebox_override("panel", UiStyle.round_block(Color(0.35, 0.42, 0.33), 6))
	art.add_child(arm_r)

	var body := Panel.new()
	body.position = Vector2(56.0, 30.0)
	body.size = Vector2(48.0, 54.0)
	body.add_theme_stylebox_override("panel", UiStyle.round_block(Color(0.40, 0.47, 0.37), 10))
	art.add_child(body)

	var head := Panel.new()
	head.position = Vector2(62.0, 2.0)
	head.size = Vector2(36.0, 36.0)
	head.add_theme_stylebox_override("panel", UiStyle.round_block(Color(0.55, 0.62, 0.49), 18))
	art.add_child(head)

	var eye_l := ColorRect.new()
	eye_l.position = Vector2(70.0, 14.0)
	eye_l.size = Vector2(3.0, 6.0)
	eye_l.color = Color(0.10, 0.12, 0.09)
	art.add_child(eye_l)
	var eye_r := ColorRect.new()
	eye_r.position = Vector2(83.0, 14.0)
	eye_r.size = Vector2(3.0, 6.0)
	eye_r.color = Color(0.10, 0.12, 0.09)
	art.add_child(eye_r)
	var mouth := ColorRect.new()
	mouth.position = Vector2(72.0, 25.0)
	mouth.size = Vector2(16.0, 3.0)
	mouth.color = Color(0.10, 0.12, 0.09)
	art.add_child(mouth)

	# 有防具的僵尸在头顶加一块护具色块（只是占位，不区分路障/铁桶）
	if zd != null and not zd.armors.is_empty():
		var armor := Panel.new()
		armor.position = Vector2(60.0, -2.0)
		armor.size = Vector2(40.0, 12.0)
		armor.add_theme_stylebox_override("panel", UiStyle.round_block(Color(0.72, 0.58, 0.32), 4))
		art.add_child(armor)

	var name_label := Label.new()
	name_label.text = label_text
	name_label.custom_minimum_size = Vector2(0.0, 24.0)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.add_theme_font_size_override("font_size", 13)
	name_label.add_theme_color_override("font_color", Color(0.84, 0.88, 0.81))
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(name_label)

	return slot
