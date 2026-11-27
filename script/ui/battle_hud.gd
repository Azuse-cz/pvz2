class_name BattleHud
extends CanvasLayer

## 战斗 HUD：只读 BattleContext，每帧拉取数据（拉取式，不订阅信号）。
##
## 版式：
##   Sun 组（阳光计数条）    —— **常显**；收集到阳光时 SunDown（高亮图）
##                              显示 0.5 秒，然后切回普通图；
##   Shovel 组（铲子按钮）   —— TextureButton，toggle：手持铲子 = pressed（down 图）；
##   LevelName / WaveLabel / Hint / Result 面板。
##
## **唯一的居中大字幕是开场倒数**（「好…准备…开始！」，参考 PvZ / 超级对决的显示字幕）；
## 其余操作反馈一律不弹屏：种植 / 铲除 / 阳光不足这些靠场景本身表达 —
## 成功与否靠场景本身（植物出现、阳光数字变化）和按钮可用性表达；
## 胜负由 Result 面板负责。**除开场倒数外**不要再加居中大字。

## 收集到阳光时，SunDown 高亮图的显示时长（秒）。
const SUN_HIGHLIGHT_TIME := 0.5

## 阳光 / 叶绿素等**文本数值**的滚动速度（单位 / 秒）。
## 参考《超级对决》：数值变化不是瞬间跳变，而是从旧值**线性**追到新值，
## 加阳光 / 扣阳光都能看清差了多少（不是缓动，速度恒定）。
const VALUE_TICK_PER_SEC := 120.0

## UI 缩放（卡片类界面）。
## stage 相机的 zoom 从 0.47 改成 0.5 之后，画面里的世界大了 0.5/0.47 倍，
## 卡片按**反比** 0.47/0.5 ≈ 0.94 缩回去，人才不会显得"变小了"。
## 只缩卡片类 UI（战斗卡槽 + 选卡面板），文字标签/按钮不动 —— 它们和世界的比例不重要，
## 缩了反而影响阅读。
@export var ui_scale: float = 0.94

## 卡片不缩的"参考 zoom"。舞台数据的 `camera_zoom` 一变，ui_scale 按
## `REF_ZOOM / zoom` 反算（见 `fit_to_camera_zoom`），卡片在世界里的视觉大小保持不变。
const REF_ZOOM := 0.47

@onready var sun_group: Node2D = $Root/Select/SunBar
@onready var sun_icon: Sprite2D = $Root/Select/SunBar/Sun
@onready var sun_down: Sprite2D = $Root/Select/SunBar/SunDown
@onready var sun_value: Label = $Root/Select/SunBar/SunValue
@onready var shovel_button: TextureButton = $Root/Shovel/ShovelButton
@onready var level_name_label: Label = $Root/LevelName
@onready var wave_label: Label = $Root/WaveLabel
@onready var fps_label: Label = $Root/FpsLabel
@onready var bank: SeedBank = $Root/Select/SeedSelect
@onready var panel: SeedPanel = $Root/SeedPanel
@onready var result_panel: Control = $Root/Result
@onready var result_title: Label = $Root/Result/Title
@onready var restart_button: Button = $Root/Result/Restart
@onready var menu_button: Button = $Root/Result/Menu
@onready var start_button: TextureButton = $Root/StartButton/Start
## 暂停 / 加速：都是 toggle TextureButton，pressed 纹理 = 触发后的 down 图。
## 暂停在选卡阶段就显示；加速只在开打后显示（由 enter_pick / enter_battle 切）。
@onready var stop_group: Node2D = $Root/Stop
@onready var pause_button: TextureButton = $Root/Stop/PauseButton
@onready var speed_group: Node2D = $Root/Speed
@onready var speed_button: TextureButton = $Root/Speed/SpeedButton
## 全屏闪白（加速反馈，参考超级对决）：常驻节点，只切可见性与透明度。
@onready var flash: ColorRect = $Root/Flash

var ctx: BattleContext = null
var level: LevelDefinition = null

var _sun_highlight: float = 0.0
var _fps_on: bool = false
## 性能采样：无限制帧率只能"临时关 vsync 跑一小段"实测出来，
## 所以显示 FPS 期间每隔 PERF_SAMPLE_EVERY 秒偷偷开一个 PERF_SAMPLE_WINDOW 秒的窗口。
const PERF_SAMPLE_EVERY := 1.0
const PERF_SAMPLE_WINDOW := 0.25
var _sampling: bool = false
var _sample_elapsed: float = 0.0
var _sample_frames: int = 0
var _sample_timer: float = 0.0
## 最近一次无限制采样测到的帧率（0 = 还没测出来）。
var _unlimited_fps: int = 0
## 当前帧率的平滑值。**自己算**而不是读 Engine.get_frames_per_second()：
## 后者是 1 秒滑动平均，会把采样窗口里的高帧混进来（采样一结束就显示 253/179 这种假峰值）。
## 采样期间也冻结不更新 —— "当前帧率"要反映的是正常游玩时的数值。
var _current_fps: float = 0.0
## 采样期间被临时清零的帧率上限，采样结束必须还原。
var _saved_max_fps: int = 0
## 文本数值的"当前显示值"：每帧向真实值线性逼近（见 VALUE_TICK_PER_SEC）。
var _sun_shown: float = 0.0
var _sun_shown_valid: bool = false
var _food_shown: float = 0.0
var _food_shown_valid: bool = false
## 叶绿素槽位（MVP：没有正式图标资源，场景里是纯色块按钮占位）。
## 正式资源到位后把 tscn 里的 Button 换成 TextureButton 即可，逻辑不动。
## 叶绿素按钮 / 开场字幕 / 观察场景按钮 —— **都在 battle_hud.tscn 里**，
## 这里只持引用；结构、位置、样式一律在场景里改（AGENTS：结构在预制体）。
@onready var food_button: Button = $Root/PlantfoodButton
@onready var center_text: Label = $Root/CenterText
@onready var observe_button: Button = $Root/ObserveButton
## 观察按钮被按下（battle 负责真正切镜头 + 移面板）。
signal observe_pressed
var _on_restart: Callable = Callable()
var _on_menu: Callable = Callable()
var _flash_tw: Tween = null



func _ready() -> void:
	restart_button.pressed.connect(_restart_pressed)
	menu_button.pressed.connect(_menu_pressed)
	result_panel.visible = false
	_apply_ui_scale()
	observe_button.pressed.connect(func() -> void: observe_pressed.emit())


## 手持叶绿素时提亮色块（没有正式资源时的最小反馈）。
## 依次播一段居中字幕（每段：淡入缩放 → 停留 → 淡出），**可供 await**。
## `on_step` 在每段字幕出现前回调（参数 = 段下标），用于把音效卡在字幕节拍上。
## 只有开场倒数用；不要拿它做玩法反馈（HUD 的约定）。
func play_center_sequence(texts: Array[String], hold: float = 0.45,
		on_step: Callable = Callable()) -> void:
	if center_text == null or texts.is_empty():
		return
	center_text.visible = true
	center_text.pivot_offset = center_text.size * 0.5
	for i in texts.size():
		if on_step.is_valid():
			on_step.call(i)
		center_text.text = texts[i]
		center_text.add_theme_font_size_override("font_size", 88 + i * 16)
		center_text.modulate.a = 0.0
		center_text.scale = Vector2(0.86, 0.86)
		var tw := create_tween().set_parallel()
		tw.tween_property(center_text, "modulate:a", 1.0, 0.14)
		tw.tween_property(center_text, "scale", Vector2.ONE, 0.2) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		await tw.finished
		await get_tree().create_timer(hold).timeout
		if i < texts.size() - 1:
			var out := create_tween()
			out.tween_property(center_text, "modulate:a", 0.0, 0.16)
			await out.finished
	center_text.visible = false
	center_text.scale = Vector2.ONE
	center_text.modulate.a = 1.0


## 选卡阶段是否显示「观察场景」按钮。
func set_observe_visible(value: bool) -> void:
	if observe_button != null:
		observe_button.visible = value


func set_food_active(active: bool) -> void:
	if food_button == null:
		return
	food_button.modulate = Color(1.25, 1.25, 1.25) if active else Color.WHITE


## 卡片缩放跟随舞台相机的 zoom：相机拉远/拉近，卡片按反比缩回去。
## battle.gd 在应用舞台数据后调用（zoom 由数据表决定，不再写死在 HUD 上）。
func fit_to_camera_zoom(zoom: float) -> void:
	ui_scale = REF_ZOOM / maxf(0.01, zoom)
	_apply_ui_scale()


## 卡片类 UI 按 ui_scale 缩放：战斗卡槽是 Node2D（按原点缩），
## 选卡面板缩它的 Art 锚点（面板内容都以那个点为中心排布）。
func _apply_ui_scale() -> void:
	var k := clampf(ui_scale, 0.5, 1.5)
	var select := get_node_or_null("Root/Select") as Node2D
	if select != null:
		select.scale = Vector2(k, k)
	var art := get_node_or_null("Root/SeedPanel/Art") as Control
	if art != null:
		art.scale = Vector2(k, k)


func setup(p_ctx: BattleContext, p_level: LevelDefinition) -> void:
	ctx = p_ctx
	level = p_level
	level_name_label.text = p_level.level_name
	if wave_meter != null:
		wave_meter.setup(p_ctx, p_level)


## 关卡名只写左上角标签，不再弹出居中大字幕。
func show_level_intro(name: String) -> void:
	level_name_label.text = name


## 铲子模式的按钮视觉同步（TextureButton toggle：pressed = down 图）。
func set_shovel_active(active: bool) -> void:
	shovel_button.set_pressed_no_signal(active)


## FPS 显示开关（F3 / 指令栏 `debug fps`）。
##
## 显示：**无限制帧率 / 当前帧率**，后面跟单位数与上一帧 draw_call。
## 例：这台机器关掉 vsync 能跑 200，但显示器只有 120Hz → `200/120`。
## 前者是"性能潜力"，后者是"现在真正在跑多少"。
##
## 前者只能**实测**：显示期间每隔几秒悄悄关一次 vsync（约 0.5s）测一窗，
## 测完立刻恢复，所以正常游玩仍然受 vsync 保护，不会长期撕裂。
func toggle_fps() -> void:
	_fps_on = not _fps_on
	fps_label.visible = _fps_on
	if not _fps_on:
		_end_perf_sample(false)
		_unlimited_fps = 0
		return
	# 打开后马上测一次潜力值，不用干等一个采样周期。
	_sample_timer = PERF_SAMPLE_EVERY
	_update_fps_label()


## 采样窗口：关掉 vsync + 上限，量这 0.5s 实际能画多少帧。
func _begin_perf_sample() -> void:
	if _sampling:
		return
	_sampling = true
	_sample_elapsed = 0.0
	_sample_frames = 0
	_saved_max_fps = Engine.max_fps
	Engine.max_fps = 0
	_apply_vsync(false)


func _end_perf_sample(keep_value: bool) -> void:
	if not _sampling:
		return
	_sampling = false
	Engine.max_fps = _saved_max_fps
	_apply_vsync(true)
	if not keep_value:
		_sample_frames = 0


## 只在有窗口的环境里切 vsync（headless / 服务器没有 DisplayServer 可切）。
func _apply_vsync(enabled: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if enabled else DisplayServer.VSYNC_DISABLED)


## 离开场景时把 vsync / 帧率上限还原：否则"开着 FPS 回主菜单"会让整个游戏一直撕裂。
func _exit_tree() -> void:
	if _fps_on:
		_fps_on = false
		_end_perf_sample(false)


## 采样节奏：窗口内自己数帧数（Engine.get_frames_per_second 是 1s 滑动平均，
## 0.5s 的窗口里反映不出来，会一直读到旧值）。
func _tick_perf_sample(delta: float) -> void:
	if not _sampling and delta > 0.0:
		var instant: float = 1.0 / delta
		_current_fps = instant if _current_fps <= 0.0 else lerpf(_current_fps, instant, 0.2)
	if _sampling:
		_sample_elapsed += delta
		_sample_frames += 1
		if _sample_elapsed >= PERF_SAMPLE_WINDOW:
			var fps: int = roundi(float(_sample_frames) / _sample_elapsed)
			if fps > 0:
				_unlimited_fps = fps
			_end_perf_sample(true)
		return
	_sample_timer += delta
	if _sample_timer >= PERF_SAMPLE_EVERY:
		_sample_timer = 0.0
		_begin_perf_sample()


## 帧率与单位统计：`无限制帧率/当前帧率 · 单位 N（植物 a / 僵尸 b） · draw_call D`。
##
## 「无限制帧率」是采样窗口里自己数的帧数（不用 `Engine.get_frames_per_second()`，
## 那个是 1 秒滑动平均，0.5s 的窗口里根本反映不出来）。
## 还没测出来时显示 `—`。
##
## 单位数走注册表的 `count_kind`（不复制数组），每帧调用也不分配内存。
##
## `draw_call` 是**上一帧**提交的绘制批次数（`RenderingServer.get_rendering_info`），
## 不取平均、不取峰值：调性能时看的就是这一帧到底画了多少批。headless 下恒为 0。
func _update_fps_label() -> void:
	var plants: int = 0
	var zombies: int = 0
	if ctx != null:
		plants = ctx.registry.count_kind(GameEnums.KIND_PLANT)
		zombies = ctx.registry.count_kind(GameEnums.KIND_ZOMBIE)
	var unlimited: String = "—" if _unlimited_fps <= 0 else str(_unlimited_fps)
	var draw_calls: int = int(RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	fps_label.text = "帧率 %s/%d · 单位 %d（植物 %d / 僵尸 %d） · draw_call %d" % [
		unlimited, roundi(_current_fps),
		plants + zombies, plants, zombies, draw_calls]


## 收集到阳光：SunDown 高亮图显示 0.5 秒，然后切回普通图。
func flash_sun() -> void:
	_sun_highlight = SUN_HIGHLIGHT_TIME


## 重开 / 换关：文本数值直接对齐真实值，避免 800 → 50 这种长距离滚动。
func snap_values() -> void:
	if ctx == null:
		return
	_sun_shown = float(ctx.wallet.sun)
	_sun_shown_valid = true
	_food_shown = float(ctx.wallet.plantfood)
	_food_shown_valid = true


## 阳光图标的**屏幕坐标**（收集飞行的目标点由 battle 换算成世界坐标，每帧更新）。
func sun_icon_screen_pos() -> Vector2:
	return sun_icon.get_global_transform_with_canvas().origin


## 叶绿素槽位的屏幕坐标（收集飞行目标），与 sun_icon_screen_pos 同机制。
func food_button_screen_pos() -> Vector2:
	if food_button == null:
		return Vector2.ZERO
	return food_button.get_global_transform_with_canvas().origin


# ------------------------------------------------------------------
# 开局选卡 / 卡槽
# ------------------------------------------------------------------

# ------------------------------------------------------------------
# 波次进度条（独立场景 scenes/ui/wave_meter.tscn，逻辑在 wave_meter.gd）
# ------------------------------------------------------------------
@onready var wave_meter: WaveMeter = $Root/WaveMeter


## 显示/隐藏波次条（选卡隐藏；开打/重开显示并重置进度）。
func set_wave_meter_visible(value: bool) -> void:
	if wave_meter != null:
		wave_meter.set_active(value)


## 选卡阶段：显示「开始游戏」按钮（由 Battle 控制可用状态）。
func set_start_visible(v: bool) -> void:
	start_button.visible = v


func set_start_enabled(v: bool) -> void:
	start_button.disabled = not v
	# TextureButton 没有 disabled 贴图：用亮度/透明度给出"还不能点"的反馈。
	start_button.modulate = Color.WHITE if v else Color(0.62, 0.62, 0.68, 0.82)


## 加速按钮状态（下拉图 = 2× 生效）。只切视觉，不碰时钟。
func set_speed_active(value: bool) -> void:
	if speed_button != null:
		speed_button.set_pressed_no_signal(value)


## 暂停按钮状态（下拉图 = 全屏冻结生效）。只切视觉，不碰 get_tree().paused。
func set_pause_active(value: bool) -> void:
	if pause_button != null:
		pause_button.set_pressed_no_signal(value)


## 全屏闪白：加速开关的点击反馈（参考《超级对决》的 _播放点击反馈）。
## 只在 HUD 层画一下，不影响输入；tween 忽略 time_scale，倍速下也是固定 0.3s。
func flash_white(strength: float = 0.75) -> void:
	if flash == null:
		return
	if _flash_tw != null and _flash_tw.is_valid():
		_flash_tw.kill()
	flash.visible = true
	flash.modulate.a = clampf(strength, 0.0, 1.0)
	_flash_tw = create_tween()
	_flash_tw.set_ignore_time_scale(true)
	_flash_tw.tween_property(flash, "modulate:a", 0.0, 0.3)
	_flash_tw.tween_callback(func() -> void: flash.visible = false)


## 进入选卡阶段：卡槽清空但仍显示（选中的卡会实时飞进左侧栏）。
func enter_pick() -> void:
	bank.clear()
	bank.visible = true
	# 选卡：暂停可用；加速要等真正开打。
	stop_group.visible = true
	speed_group.visible = false
	speed_button.set_pressed_no_signal(false)
	if food_button != null:
		food_button.visible = false


## 开打：关掉选卡面板，卡槽接管点击。
func enter_battle(on_packet_press: Callable) -> void:
	panel.close()
	bank.set_on_press(on_packet_press)
	bank.visible = true
	stop_group.visible = true
	speed_group.visible = true
	if food_button != null:
		food_button.visible = true


## 种子库 UI 总开关：没有 seed_bank 模块的关卡把卡槽 / 选卡面板一起收起。
## 「这关有没有种子库」由关卡数据决定，HUD 只执行可见性。
func set_seed_ui_visible(value: bool) -> void:
	bank.visible = value
	if not value:
		panel.close()


## 结算面板：胜利 / 失败 + 两个按钮（回调由 battle 注入，不订阅信号）。
func show_result_panel(win: bool, on_restart: Callable, on_menu: Callable) -> void:
	_on_restart = on_restart
	_on_menu = on_menu
	result_title.text = "胜  利" if win else "僵尸吃掉了你的脑子"
	result_title.modulate = Color(1, 0.93, 0.55) if win else Color(1, 0.6, 0.5)
	result_panel.visible = true


func hide_result_panel() -> void:
	result_panel.visible = false


func _restart_pressed() -> void:
	hide_result_panel()
	if _on_restart.is_valid():
		_on_restart.call()


func _menu_pressed() -> void:
	if _on_menu.is_valid():
		_on_menu.call()


func _process(delta: float) -> void:
	if ctx == null:
		return

	# 加速按钮只 pull 时钟：键盘 1/2/3 或其它入口改了倍速，下拉图自动跟上。
	if speed_button != null:
		var want_fast: bool = ctx.clock.speed >= 1.5
		if speed_button.button_pressed != want_fast:
			speed_button.set_pressed_no_signal(want_fast)

	# 文本数值：旧值 → 新值线性滚动，避免"瞬间跳数"看不出变化。
	var sun_target := float(ctx.wallet.sun)
	if not _sun_shown_valid:
		_sun_shown = sun_target
		_sun_shown_valid = true
	_sun_shown = move_toward(_sun_shown, sun_target, VALUE_TICK_PER_SEC * delta)
	sun_value.text = str(roundi(_sun_shown))
	# UI 只 pull：叶绿素数量归 PlayerWallet 管，HUD 不反向持有。
	if food_button != null:
		var food_target := float(ctx.wallet.plantfood)
		if not _food_shown_valid:
			_food_shown = food_target
			_food_shown_valid = true
		_food_shown = move_toward(_food_shown, food_target, VALUE_TICK_PER_SEC * delta)
		food_button.text = "叶绿素 ×%d/%d" % [roundi(_food_shown), ctx.wallet.plantfood_max]
		food_button.disabled = ctx.wallet.plantfood <= 0

	var total := 0
	var current := 0
	if level != null:
		total = level.wave_count
		current = level.wave_number_for_spawn(ctx.wave_index)
	wave_label.text = "第 %d / %d 波" % [current, total]

	if wave_meter != null:
		wave_meter.tick(delta)

	if _fps_on:
		_tick_perf_sample(delta)
		_update_fps_label()

	if ctx.clock.paused and not ctx.is_over():
		wave_label.text += "        已暂停"

	# 收集到阳光：SunDown 高亮 0.5 秒后切回普通图
	if _sun_highlight > 0.0:
		_sun_highlight -= delta
	sun_down.visible = _sun_highlight > 0.0
	sun_icon.visible = not sun_down.visible

	# 卡槽冷却：用逻辑时间推进，暂停/倍速与战斗一致
	if bank.visible and not ctx.clock.paused and not ctx.is_over():
		bank.tick(delta * ctx.clock.speed, ctx.wallet.sun)
