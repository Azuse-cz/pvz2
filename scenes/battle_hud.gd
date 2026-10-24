class_name BattleHud
extends CanvasLayer

## 战斗 HUD：只读 BattleContext，每帧拉取数据。
##
## 节点结构在 battle_hud.tscn 里（SunValue / LevelName / WaveLabel / Hint / Banner），
## 这里只负责填值 —— 不订阅任何信号，也就不存在"漏接通知导致数字不动"的问题。
##
## 这也是"去信号化"的另一半：参考项目的 UI 靠全局 signal 推送（血量变了 emit、
## 阳光变了 emit），一旦某处忘了 emit，UI 就显示旧值且很难复现；
## 拉取式每帧算一次真值，不存在"漏接通知"这种状态。

## 关卡名停留时间（秒）。
const INTRO_TIME := 1.8

@onready var sun_value: Label = $Root/SunValue
@onready var level_name_label: Label = $Root/LevelName
@onready var wave_label: Label = $Root/WaveLabel
@onready var hint: Label = $Root/Hint
@onready var banner: Label = $Root/Banner
## 铲子开关按钮。battle 场景直接连它的 toggled 信号（原生 UI 信号）。
@onready var shovel_button: Button = $Root/ShovelButton

var ctx: BattleContext = null
var level: LevelConfig = null

var _banner_timer: float = 0.0
var _banner_sticky: bool = false


func setup(p_ctx: BattleContext, p_level: LevelConfig) -> void:
	ctx = p_ctx
	level = p_level
	level_name_label.text = p_level.level_name
	hint.text = "空格  暂停        1 / 2 / 3  倍速        左键  豌豆射手        右键  向日葵"


func show_level_intro(name: String) -> void:
	level_name_label.text = name
	_banner(name, false, INTRO_TIME)


## 短暂提示（种植 / 铲除反馈等），自动淡出。
func show_toast(text: String, duration: float = 1.4) -> void:
	_banner(text, false, duration)


## 铲子模式的按钮视觉同步（由 battle 在切换时调用，避免与用户点击互相触发）。
func set_shovel_active(active: bool) -> void:
	shovel_button.set_pressed_no_signal(active)


func show_result(text: String) -> void:
	_banner(text, true, 0.0)


func _banner(text: String, sticky: bool, duration: float) -> void:
	banner.text = text
	banner.modulate.a = 1.0
	_banner_sticky = sticky
	_banner_timer = duration


func _process(delta: float) -> void:
	if ctx == null:
		return

	sun_value.text = str(ctx.wallet.sun)

	var total := 0
	if level != null:
		total = level.waves.size()
	wave_label.text = "第 %d / %d 波" % [mini(ctx.wave_index, total), total]

	if ctx.clock.paused and not _banner_sticky:
		wave_label.text += "        已暂停"

	if not _banner_sticky and _banner_timer > 0.0:
		_banner_timer -= delta
		if _banner_timer < 0.6:
			banner.modulate.a = maxf(0.0, _banner_timer / 0.6)
		if _banner_timer <= 0.0:
			banner.text = ""
