extends Control

## 主菜单（PvZ2 原版布局）。
##
## 背景就是原版那张主菜单图（`assets/art/ui/menu/main_bg.png`，从参考截图中裁出），
## **按钮不自己画**：在图上 New Player / Play / 左下 X 的位置叠 `flat = true` 的透明热区，
## 视觉 100% 保持原版，热区只负责点击。想换按钮美术时替换热区样式即可，不用动布局。
##
## 入场：整层从透明淡入（虚 → 实），与 `Boot` 的"sin 图标从实到虚退出"接上。
## 按钮回调走 tscn 里的 [connection]（Godot 原生 UI 信号，是这里唯一允许的信号来源）。

const FADE_IN_TIME := 0.5

@onready var _hint: Label = %Hint

var _hint_tween: Tween = null


func _ready() -> void:
	modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 1.0, FADE_IN_TIME)
	var t: TuningDefinition = GameData.get_tuning()
	AudioManager.play_music(t.menu_music if t != null else &"")


func _on_start_pressed() -> void:
	await SceneSwitch.change(get_tree(), "res://scenes/ui/world_select/world_select.tscn")


## 原版的 "New Player" 是新建存档；本作存档还没接 UI，先给一句明确提示，
## 不做静默失败，也不误清玩家进度。
func _on_new_player_pressed() -> void:
	_show_hint("新建存档功能还没接，先用 Play 继续")


func _on_quit_pressed() -> void:
	get_tree().quit()


func _show_hint(text: String) -> void:
	_hint.text = text
	if _hint_tween != null:
		_hint_tween.kill()
	_hint.modulate.a = 1.0
	_hint_tween = create_tween()
	_hint_tween.tween_interval(1.6)
	_hint_tween.tween_property(_hint, "modulate:a", 0.0, 0.5)
