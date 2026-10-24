class_name VisualComponent
extends ComponentBase

## 视觉组件。
##
## 两种形态，共享同一套接口（play_action / flash / punch / play_death）：
##   1. 无美术（纯色块）：默认。用 ColorRect 画一个占位方块 + 血条 + 名字，
##      动画用一小段 Tween 模拟"动作播到事件帧"。这是最小运行方式。
##   2. 有美术：把美术场景的根节点（含 AnimationPlayer）实例到实体下作为
##      Art 子节点，再把那个节点拖进下面的 sprite 槽位 —— 有 sprite 就不再
##      画占位方块，play_action 改为驱动真实动画。
##
## 动画事件（如"出膛"）不在这层检测：美术素材的转换场景里，攻击动画自带
## 一条 Godot 原生 Call Method 轨道，在出膛帧直接调宿主 on_animation_event(满意"fire")。
## 这与参考项目 PvZ_HE 的 AnimeEvent("fire") 是同一机制，不引入任何桥接层。
##
## 参考项目把视觉和逻辑焊死在 TowerDefenseCharacter（770 行）里，
## 想换一套美术表现几乎等于重写角色；这里两套形态只差一个 sprite 槽位。

## 占位方块的颜色与尺寸（脚底为原点，向上绘制）。
@export var body_color: Color = Color(0.36, 0.73, 0.35)
@export var body_size: Vector2 = Vector2(64, 76)
## 是否显示头顶血条。
@export var show_hp_bar: bool = true
## 美术场景根节点（拖进来后，占位方块不再创建，动画走下面的 AnimationPlayer）。
## 美术场景的转换产物结构固定：root(PeashooterReusePool) 下直接挂 AnimationPlayer。
## 用 NodePath 而不是节点引用：@export 节点引用在 .tscn 里不被解析，NodePath 可靠。
@export var sprite: CanvasItem = null
## 备选：通过相对路径指向美术节点（相对 host）。与 sprite 二选一，优先 sprite。
@export var art_path: NodePath = NodePath()

## 实体动作名 -> 美术动画名。只映射动作/动画不同名的素材；同名的可以不写。
const ART_ANIMS := {&"attack": &"attack", &"plantfood": &"plantfood"}
const ART_IDLE := &"idle"

var _flash_time: float = 0.0
var _body: ColorRect = null
var _hp_bg: ColorRect = null
var _hp_fill: ColorRect = null
var _label: Label = null
var _font: SystemFont = null
## 美术场景的 AnimationPlayer（sprite 非空时在 _on_bind 里找到）。
var _art_ap: AnimationPlayer = null


func _init() -> void:
	component_id = &"visual"


func _on_bind() -> void:
	# art_path 优先兜底：@export 节点引用在 .tscn 里不被解析，
	# 从节点路径取到美术根再放进 sprite。
	if sprite == null and art_path != NodePath():
		var art_node := host.get_node_or_null(art_path) as CanvasItem
		if art_node != null:
			sprite = art_node

	_build()
	if sprite != null:
		sprite.visible = true
		var art := sprite.get_node_or_null("AnimationPlayer") as AnimationPlayer
		if art != null:
			_art_ap = art
			_art_ap.animation_finished.connect(_on_art_anim_finished)
			_art_ap.speed_scale = _current_speed()
		# spawn 即进入 idle。必须由动画轨道接管显隐：转换器导出的美术场景里，
		# 所有皮肤变体 / 备用部件（custom_02~04、gatlingpea_*）初始都是可见的，
		# 不播 idle 就会“一排豌豆”全部站出来。
		_play_art_anim(ART_IDLE)


func _build() -> void:
	if _body != null or _hp_bg != null:
		return

	# 只有没接美术时画占位方块；HUD（血条/名字）不管哪种形态都画。
	if sprite == null:
		_font = SystemFont.new()
		_font.font_names = PackedStringArray(["Microsoft YaHei", "SimHei", "Arial"])

		_body = ColorRect.new()
		_body.name = "PlaceholderBody"
		_body.color = body_color
		_body.size = body_size
		# 锚点在脚底：向上长高，水平居中
		_body.position = Vector2(-body_size.x * 0.5, -body_size.y)
		host.add_child(_body)

	if show_hp_bar:
		if _font == null:
			_font = SystemFont.new()
			_font.font_names = PackedStringArray(["Microsoft YaHei", "SimHei", "Arial"])
		var bar_w := body_size.x * 0.9
		_hp_bg = ColorRect.new()
		_hp_bg.name = "HpBarBg"
		_hp_bg.color = Color(0.12, 0.12, 0.12, 0.85)
		_hp_bg.size = Vector2(bar_w, 6.0)
		_hp_bg.position = Vector2(-bar_w * 0.5, -body_size.y - 12.0)
		host.add_child(_hp_bg)

		_hp_fill = ColorRect.new()
		_hp_fill.name = "HpBarFill"
		_hp_fill.color = Color(0.32, 0.86, 0.36)
		_hp_fill.size = Vector2(bar_w, 6.0)
		_hp_fill.position = _hp_bg.position
		host.add_child(_hp_fill)

	_label = Label.new()
	_label.name = "NameLabel"
	_label.add_theme_font_override("font", _font)
	_label.add_theme_font_size_override("font_size", 12)
	_label.add_theme_color_override("font_color", Color(1, 1, 1))
	_label.position = Vector2(-body_size.x * 0.5, -body_size.y - 34.0)
	_label.size = Vector2(body_size.x, 20.0)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	host.add_child(_label)


## 由 CharacterBase 在 spawn 时设置（名字来自数据，不写在预制体里）。
func set_label(text: String) -> void:
	if _label != null:
		_label.text = text


func tick(delta: float) -> void:
	if _art_ap != null:
		# 倍速同步到动画（与占位 Tween 的 set_speed_scale 语义一致）。
		var want := _current_speed()
		if not is_equal_approx(_art_ap.speed_scale, want):
			_art_ap.speed_scale = want

	if _body == null and _hp_fill == null:
		return

	# 受击闪白按逻辑时间衰减。色块直接换色，美术整体提亮 modulate。
	if _flash_time > 0.0:
		_flash_time = maxf(0.0, _flash_time - delta)
		var k := _flash_time / 0.12
		if _body != null:
			_body.color = body_color.lerp(Color.WHITE, k)
		elif sprite != null:
			(sprite as CanvasItem).modulate = Color(1.0 + k * 1.0, 1.0 + k * 1.0, 1.0 + k * 1.0)
	else:
		if _body != null:
			_body.color = body_color
		elif sprite != null:
			sprite.modulate = Color.WHITE

	var health := host.get_component(&"health") as HealthComponent
	if health != null and _hp_fill != null:
		_hp_fill.size.x = _hp_bg.size.x * health.ratio()
		var r := health.ratio()
		if r > 0.5:
			_hp_fill.color = Color(0.32, 0.86, 0.36)
		elif r > 0.25:
			_hp_fill.color = Color(0.95, 0.78, 0.25)
		else:
			_hp_fill.color = Color(0.92, 0.28, 0.24)


## 受击反馈。由伤害结算方显式调用（不是信号）。
func flash(duration: float = 0.12) -> void:
	_flash_time = duration


## 状态视觉：轻微缩放（产出 / 受击等一次性反馈）。
func punch(strength: float = 0.18) -> void:
	var target := _body if _body != null else sprite
	if target == null:
		return
	var tw := host.create_tween()
	tw.tween_property(target, "scale", Vector2.ONE * (1.0 + strength), 0.06)
	tw.tween_property(target, "scale", Vector2.ONE, 0.1)


## 播放动作。
##
## 接了美术（sprite 槽位有效）就**只**播真动画，绝不再走测试用的 Tween；
## 色块 Tween 那段只有没接美术的实体（僵尸等占位角色）才用得上，
## 对豌豆射手这条路径是死代码、根本不会执行。
func play_action(action: StringName) -> void:
	if _play_art_anim(action) or _art_ap != null:
		return

	var target := _body if _body != null else sprite
	if target == null:
		return

	match action:
		&"attack":
			var tw := host.create_tween()
			if host.ctx != null:
				tw.set_speed_scale(maxf(0.1, host.ctx.clock.speed))
			# 前半段：蓄力（嘴张开）
			tw.tween_property(target, "scale", Vector2(1.14, 0.9), 0.07)
			# 事件帧 —— 视觉与逻辑在这一点对齐
			tw.tween_callback(func() -> void: host.on_animation_event(&"fire"))
			# 后半段：回弹
			tw.tween_property(target, "scale", Vector2.ONE, 0.09)
		&"eat":
			var tw2 := host.create_tween()
			if host.ctx != null:
				tw2.set_speed_scale(maxf(0.1, host.ctx.clock.speed))
			tw2.tween_property(target, "scale", Vector2(1.08, 0.95), 0.1)
			tw2.tween_property(target, "scale", Vector2.ONE, 0.12)
		_:
			punch(0.1)


## 有美术时把动作切到真动画。返回是否真的播了。
## 动作名先查映射表（动作/动画不同名的素材），查不到就用动作名本身当动画名。
func _play_art_anim(action: StringName) -> bool:
	if _art_ap == null or sprite == null:
		return false
	var anim: StringName = action
	if ART_ANIMS.has(action):
		anim = ART_ANIMS[action]
	if not _art_ap.has_animation(anim):
		return false
	_art_ap.speed_scale = _current_speed()
	_art_ap.play(anim)
	return true


## 动作播完的回调。idle 若已标循环就让它自然循环（避免每圈重播跳帧）；
## 非循环动作（attack/plantfood）播完手册回 idle。
func _on_art_anim_finished(name: StringName) -> void:
	if _art_ap == null:
		return

	# 状态机驱动：宿主当前状态声明了动画（StateNode.anim）时以它为准。
	var chart: StateChart = host.get("chart") if host != null else null
	if chart != null and chart.current != &"":
		var node := chart.state_node(chart.current)
		if node != null and node.anim != &"":
			if node.anim == name:
				if node.loop:
					# 循环状态（walk/eat/idle）：无缝重播
					_art_ap.speed_scale = _current_speed()
					_art_ap.play(name)
				# 非循环（die）：停在末帧，等待移除
				return
			# 状态已切走（竞态）：立刻切到新状态的动画
			if _play_art_anim(node.anim):
				return

	# 兜底（状态没声明动画的素材，如豌豆的 attack）：非循环动作播完回 idle。
	if name == ART_IDLE:
		return
	if _art_ap.has_animation(ART_IDLE):
		var idle_anim := _art_ap.get_animation(ART_IDLE) as Animation
		if idle_anim.loop_mode != Animation.LOOP_LINEAR:
			_art_ap.speed_scale = _current_speed()
			_art_ap.play(ART_IDLE)


func _current_speed() -> float:
	if host.ctx != null:
		return maxf(0.1, host.ctx.clock.speed)
	return 1.0


## 死亡表现：缩小淡出。返回时长，调用方按这个时长安排回收。
func play_death() -> float:
	var target := _body if _body != null else sprite
	if target == null:
		return 0.0
	var tw := host.create_tween()
	tw.set_parallel(true)
	tw.tween_property(target, "modulate:a", 0.0, 0.35)
	tw.tween_property(target, "scale", Vector2(1.0, 0.2), 0.35)
	if _hp_bg != null:
		tw.tween_property(_hp_bg, "modulate:a", 0.0, 0.2)
	if _hp_fill != null:
		tw.tween_property(_hp_fill, "modulate:a", 0.0, 0.2)
	if _label != null:
		tw.tween_property(_label, "modulate:a", 0.0, 0.2)
	return 0.35
