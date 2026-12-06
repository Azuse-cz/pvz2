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

## 结算弹窗入场：压暗时长 + 两个按钮错开淡入（节奏同开场字幕，见 UiMotion）。
const RESULT_DIM_TIME := 0.25
const RESULT_BUTTON_DELAY := 0.10
const RESULT_BUTTON_STAGGER := 0.06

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
@onready var result_dim: ColorRect = $Root/Result/Dim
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
## ---------------- debug 帧率：动态上限 / 当前 + 毫秒 ----------------
##
## `帧 最高/当前 · 平均帧 ms（最差 ms）· tick ms · 单位 · draw`
##
## **最高 = 动态性能上限**（1000 / 每帧实际占用时间），不是"开一次显示测一次"的旧潜力值。
## 占用时间的测法（与 Unreal `stat unit` / Unity Stats 的 "CPU ms → 理论 FPS" 同一思路）：
##   - `SceneTree.process_frame` 记起点（它在本帧所有 `_process` 之前发出）；
##   - `RenderingServer.frame_post_draw` 记终点（渲染命令已提交、**vsync 等待还没发生**）；
##   - 间距里没算物理步，所以再加上本帧物理步数 × `ctx.last_step_usec`。
## 于是即使开着 vsync（帧被钳在 60/120），这个值也会随负载变化：
##   空闲时占用 2–4ms → 上限 250–500；1000 僵尸吃掉 10ms → 上限 ~100。
## **完全不动 vsync**，所以没有旧实现那种"关 vsync 采样"造成的 52–65ms 尖峰。
## 注意它量的是 **CPU + 提交**；GPU 成为瓶颈时这个上限会偏高（本项目瓶颈在 GDScript）。
##
## 另两个数：`当前` = 最近 `FPS_WINDOW` 帧的均值帧率（不用 1/delta 指数平滑，那个看不
## 出优化效果）；`tick` = 上一个物理 tick 的实际耗时（`ctx.last_step_usec`），这是
## "1000 单位"档的验收值。
const FPS_WINDOW := 240          ## 当前帧率的窗口（≈ 2 s @120fps / 4 s @60fps）
const FPS_REFRESH := 0.2         ## 文字刷新间隔（每帧重排几百个浮点没必要）
const BUSY_WINDOW := 90          ## 占用时间窗口（≈ 1.5 s @60fps）
var _frame_us: PackedFloat64Array = PackedFloat64Array()
var _frame_i: int = 0
var _frame_n: int = 0
var _fps_refresh: float = 0.0
var _tick_ms_smooth: float = 0.0
## 每帧"实际占用"窗口（微秒）：`process_frame` → `frame_post_draw` + 本轮物理步耗时。
var _busy_us: PackedFloat64Array = PackedFloat64Array()
var _busy_i: int = 0
var _busy_n: int = 0
var _frame_start_us: int = 0
var _phys_seen: int = 0
var _steps_this_frame: int = 0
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
## 结算压暗层的目标透明度：_ready 时从场景读，不在脚本里再写一份 0.55。
var _result_dim_alpha: float = 0.0



func _ready() -> void:
	restart_button.pressed.connect(_restart_pressed)
	menu_button.pressed.connect(_menu_pressed)
	_result_dim_alpha = result_dim.color.a
	result_panel.visible = false
	_apply_ui_scale()
	observe_button.pressed.connect(func() -> void: observe_pressed.emit())
	# 高频按钮的点击回弹（沿用 UiMotion 的 0.2s BACK，不另起风格）。
	var buttons: Array[BaseButton] = [shovel_button, pause_button, speed_button,
		start_button, food_button, observe_button, restart_button, menu_button]
	for b in buttons:
		UiMotion.bind_press(b)
	# "动态上限"的计时点：帧起点（所有 `_process` 之前）与渲染提交之后（vsync 等待之前）。
	get_tree().process_frame.connect(_on_frame_start)
	RenderingServer.frame_post_draw.connect(_on_frame_drawn)


## 帧起点：记时间戳，并数出本轮已经跑过的物理步（它们发生在 `process_frame` 之前）。
func _on_frame_start() -> void:
	if not _fps_on:
		return
	_frame_start_us = Time.get_ticks_usec()
	var pf := Engine.get_physics_frames()
	_steps_this_frame = maxi(0, pf - _phys_seen)
	_phys_seen = pf


## 渲染提交完成：`起点 → 这里` = 本帧 CPU 工作 + 提交（不含 vsync 等待）。
func _on_frame_drawn() -> void:
	if not _fps_on or _frame_start_us <= 0:
		return
	var busy := Time.get_ticks_usec() - _frame_start_us
	if ctx != null:
		# 物理步在 `process_frame` 之前，没落在这个区间里，补上。
		busy += _steps_this_frame * ctx.last_step_usec
	_push_busy_us(busy)


func _push_busy_us(us: int) -> void:
	if _busy_us.size() != BUSY_WINDOW:
		_busy_us.resize(BUSY_WINDOW)
	_busy_us[_busy_i] = float(us)
	_busy_i = (_busy_i + 1) % BUSY_WINDOW
	_busy_n = mini(_busy_n + 1, BUSY_WINDOW)


## 每帧占用时间的均值（微秒）。0 = 还没采到（headless 下 `frame_post_draw` 不来）。
func _busy_mean_us() -> float:
	if _busy_n <= 0:
		return 0.0
	var sum := 0.0
	for i in _busy_n:
		sum += _busy_us[i]
	return sum / float(_busy_n)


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


## 选卡阶段是否显示「观察场景」按钮（出现时回弹淡入，隐藏立即复位）。
func set_observe_visible(value: bool) -> void:
	if observe_button == null or observe_button.visible == value:
		return
	observe_button.visible = value
	if value:
		UiMotion.pop_in(observe_button)
	else:
		UiMotion.reset(observe_button)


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
## 选中态再叠一层轻微放大，和按下回弹区分开。
func set_shovel_active(active: bool) -> void:
	shovel_button.set_pressed_no_signal(active)
	UiMotion.set_selected(shovel_button, active)


## FPS 显示开关（F3 / 指令栏 `debug fps`）。
##
## 显示：`最高/当前` 帧率 + 平均/最差帧 ms + tick ms + 单位数 + 上一帧 draw_call。
func toggle_fps() -> void:
	_fps_on = not _fps_on
	fps_label.visible = _fps_on
	_frame_n = 0
	_frame_i = 0
	_busy_n = 0
	_busy_i = 0
	_frame_start_us = 0
	_fps_refresh = 0.0
	_tick_ms_smooth = 0.0
	if _fps_on:
		_update_fps_label()


## 每帧帧时间入窗口（"当前帧率 / 平均 / 最差"的数据源）。
func _tick_perf_sample(delta: float) -> void:
	if delta > 0.0:
		_push_frame_us(int(delta * 1000000.0))


## 离开场景时断开信号（节点销毁后信号回调会指向失效对象）。
func _exit_tree() -> void:
	if get_tree() != null and get_tree().process_frame.is_connected(_on_frame_start):
		get_tree().process_frame.disconnect(_on_frame_start)
	if RenderingServer.frame_post_draw.is_connected(_on_frame_drawn):
		RenderingServer.frame_post_draw.disconnect(_on_frame_drawn)


func _push_frame_us(us: int) -> void:
	if _frame_us.size() != FPS_WINDOW:
		_frame_us.resize(FPS_WINDOW)
	_frame_us[_frame_i] = float(us)
	_frame_i = (_frame_i + 1) % FPS_WINDOW
	_frame_n = mini(_frame_n + 1, FPS_WINDOW)


## 窗口统计：`{fps, mean_ms, worst_ms}`（平均 / 最差帧时间，毫秒）。
func _frame_stats() -> Dictionary:
	if _frame_n <= 0:
		return {"fps": 0.0, "mean_ms": 0.0, "worst_ms": 0.0}
	var n: int = _frame_n
	var sum := 0.0
	var worst := 0.0
	for i in n:
		var v: float = _frame_us[i]
		sum += v
		worst = maxf(worst, v)
	return {
		"fps": 1000000.0 / maxf(sum / float(n), 1.0),
		"mean_ms": sum / float(n) / 1000.0,
		"worst_ms": worst / 1000.0,
	}


## 帧率与单位统计。
##
## `帧 最高/当前`：最高 = **动态性能上限**（1000 / 每帧实际占用时间，见文件头说明），
## 当前 = 最近 240 帧的均值帧率。后面跟平均帧时间 / 最差帧、tick 耗时、单位数与
## 上一帧 draw_call（headless 下恒为 0，最高显示 `—`）。
func _update_fps_label() -> void:
	var plants: int = 0
	var zombies: int = 0
	if ctx != null:
		plants = ctx.registry.count_kind(GameEnums.KIND_PLANT)
		zombies = ctx.registry.count_kind(GameEnums.KIND_ZOMBIE)
	var draw_calls: int = int(RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	var st := _frame_stats()
	var tick_ms: float = 0.0
	if ctx != null:
		tick_ms = float(ctx.last_step_usec) / 1000.0
		_tick_ms_smooth = tick_ms if _tick_ms_smooth <= 0.0 \
			else lerpf(_tick_ms_smooth, tick_ms, 0.25)
	# 动态上限：1000 / 每帧实际占用。占用 < 0.2ms（暂停 / 空场景）时封顶 5000，避免显示爆表。
	var busy := _busy_mean_us()
	var top: String = "—" if busy <= 0.0 else "%d" % mini(5000, int(1000000.0 / maxf(busy, 200.0)))
	fps_label.text = "帧 %s/%.0f · %.1fms（最差 %.1fms）· tick %.2fms · 单位 %d（%d/%d）· draw %d" % [
		top, float(st["fps"]), float(st["mean_ms"]), float(st["worst_ms"]),
		_tick_ms_smooth, plants + zombies, plants, zombies, draw_calls]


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
## 出现时只回弹缩放、不动 modulate —— 禁用灰由 set_start_enabled 写在 modulate 上。
func set_start_visible(v: bool) -> void:
	if start_button.visible == v:
		return
	start_button.visible = v
	if v:
		UiMotion.pop_in(start_button, 0.0, false)
	else:
		UiMotion.reset(start_button)


func set_start_enabled(v: bool) -> void:
	start_button.disabled = not v
	# TextureButton 没有 disabled 贴图：用亮度/透明度给出"还不能点"的反馈，
	# 走 0.14s 淡入，和界面其它出现/消失节奏一致。
	UiMotion.tint(start_button, Color.WHITE if v else Color(0.62, 0.62, 0.68, 0.82))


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
		UiMotion.reset(food_button)


## 开打：关掉选卡面板，卡槽接管点击。
func enter_battle(on_packet_press: Callable) -> void:
	panel.close()
	bank.set_on_press(on_packet_press)
	bank.visible = true
	stop_group.visible = true
	speed_group.visible = true
	if food_button != null:
		food_button.visible = true
		UiMotion.pop_in(food_button)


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
	# 弹窗入场：压暗 → 标题回弹 → 两个按钮错开淡入（与开场字幕同一套节奏）。
	result_dim.color.a = 0.0
	UiMotion.fade_alpha(result_dim, _result_dim_alpha, RESULT_DIM_TIME)
	UiMotion.pop_in(result_title)
	UiMotion.pop_in(restart_button, RESULT_BUTTON_DELAY)
	UiMotion.pop_in(menu_button, RESULT_BUTTON_DELAY + RESULT_BUTTON_STAGGER)


## 隐藏立即生效（重开/换关不等待动画），并把入场动效留下的缩放复位。
func hide_result_panel() -> void:
	result_panel.visible = false
	UiMotion.reset(result_title)
	UiMotion.reset(restart_button)
	UiMotion.reset(menu_button)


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
		_fps_refresh += delta
		if _fps_refresh >= FPS_REFRESH:
			_fps_refresh = 0.0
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
