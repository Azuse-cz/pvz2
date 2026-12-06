extends Node

## 关卡流程测试（headless，场景模式）：
##   godot --headless --path <项目> res://tests/flow_test.tscn
##
## 覆盖：选卡阶段（时钟暂停 / 面板可见 / 开始按钮门槛）→ 确认开打（卡槽填充 / 时钟恢复）
##       → 波次推进 → 卡槽选植物 → 胜利结算 → 重开 → 失败结算。
##
## 阶段值：0 = PICK，1 = BATTLE，2 = OVER（与 battle.gd 的 enum 顺序一致）。

var _battle: Node = null
var _ctx: BattleContext = null
var _hud: BattleHud = null
var _mower: LawnMower = null
var _fail: Array[String] = []
var _pass: Array[String] = []


func _ready() -> void:
	# 暂停测试会把整棵树 paused；测试自己必须能继续跑，才能再点一次恢复。
	process_mode = Node.PROCESS_MODE_ALWAYS
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_hud = _battle.hud
	_mower = _find_mower()
	await _run()


## 场上所有小推车（生成顺序 = 行 1..N）。
func _all_mowers() -> Array[LawnMower]:
	var out: Array[LawnMower] = []
	for c in _ctx.entity_root.get_children():
		if c is LawnMower:
			out.append(c as LawnMower)
	return out


## 取最后一行那辆：倒序入场时它第一个进，用它查"开打后是否入场"最稳。
func _find_mower() -> LawnMower:
	var all := _all_mowers()
	if all.is_empty():
		return null
	return all[all.size() - 1]


## 最后一行车已入场、且此刻正在播 attack（开车）动画。
## 占位贴图模式没有 AnimationPlayer（current_animation 为 &""），跳过动画检查。
func _mower_is_driving() -> bool:
	if _mower == null or not _mower.entry_started:
		return false
	var anim: StringName = _mower.skin_anim_name
	return anim == &"attack" or anim == &""


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass.append(label)
	else:
		_fail.append(label)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## 按**真实秒**轮询（tween/字幕都走真实时间，按帧数等会因 headless 帧率不同而不稳）。
func _wait_until_sec(pred: Callable, max_sec: float, label: String) -> bool:
	var t := 0.0
	while t < max_sec:
		if pred.call():
			return true
		await get_tree().create_timer(0.05).timeout
		t += 0.05
	print("  TIMEOUT ", label)
	return false


func _wait_until(pred: Callable, max_frames: int, label: String) -> bool:
	for i in max_frames:
		await get_tree().process_frame
		if pred.call():
			return true
	print("  TIMEOUT ", label)
	return false


func _run() -> void:
	await _test_pick_phase()
	await _test_confirm_and_battle()
	_test_seed_selection()
	_test_shovel_highlight()
	_test_wave_meter_end()
	await _test_win()
	await _test_restart()
	await _test_lose()
	_finish()


# 1. 选卡阶段：时钟停、面板开、开始按钮门槛
func _test_pick_phase() -> void:
	_check(_battle.level_modules != null
		and _battle.level_modules.count() == _battle.level.modules.size(),
		"关卡模块按 level.modules 实例化（实际 %d / 数据 %d）" % [
			_battle.level_modules.count() if _battle.level_modules else -1,
			_battle.level.modules.size()])
	_check(_ctx.sun_rain != null, "天降阳光由 sun_rain 模块提供（不再依赖场景节点）")
	_check(_ctx.sun_rain != null and _ctx.sun_rain.interval > 0.0,
		"sun_rain 参数默认值来自调参表（%.1f）" % (_ctx.sun_rain.interval if _ctx.sun_rain else -1.0))
	_check(_battle.level_modules.has_module(&"seed_bank"), "种子库模块启用")
	_check(_battle.level_modules.has_module(&"flag_zombie"), "旗帜波僵尸模块启用")
	var sb := _battle.level_modules.get_module(&"seed_bank") as SeedBankModule
	var sb_entry: LevelModuleEntry = _battle.level.module_entry(&"seed_bank")
	var configured_cap: int = int(sb_entry.params.get("max_pick", 0)) if sb_entry != null else -1
	_check(sb != null and sb.max_pick == configured_cap,
		"种子库上限来自关卡 modules 参数（%d）" % configured_cap)
	_check(_battle.phase == 0, "初始阶段 = PICK（实际 %d）" % _battle.phase)
	# PvZ 顺序：先摇镜头看"即将来袭"的僵尸，到位后才拉起种子库 + 选卡面板。
	_check(not _hud.panel.visible, "运镜期间选卡面板还没拉起")
	await get_tree().create_timer(1.6).timeout    # 摇镜 0.72 + 0.48 = 1.2s，留余量
	_check(_hud.panel.visible, "运镜到位后选卡面板拉起")
	# 小推车在 _ready 里就已生成，但入场必须等「开始游戏」；选卡阶段不能偷偷滑进来。
	# 顺带验证逐行错开：行 1 延迟最大，最后一行 = 0（倒序一个个进）。
	var mowers := _all_mowers()
	var none_entered: bool = not mowers.is_empty()
	var first_delay: float = 0.0
	var last_delay: float = 0.0
	for i in mowers.size():
		if mowers[i].entry_started:
			none_entered = false
		if i == 0:
			first_delay = mowers[i].entry_delay
		if i == mowers.size() - 1:
			last_delay = mowers[i].entry_delay
	var staggered: bool = mowers.size() > 1 and first_delay > last_delay and is_zero_approx(last_delay)
	_check(_ctx.clock.paused and none_entered and staggered,
		"选卡阶段时钟暂停、%d 辆小推车未入场且按行错开（首/末延迟 %.2f/%.2f）" % [
			mowers.size(), first_delay, last_delay])
	_check(_hud.panel.visible, "选卡面板可见")
	_check(not mowers.is_empty() and not mowers[0].visible, "选卡阶段小推车隐藏（开打才显形）")
	_check(_hud.wave_meter != null and not _hud.wave_meter.visible, "选卡阶段不显示波次进度条")
	_check(_hud.bank.visible and _hud.bank.count() == 0, "卡槽在选卡阶段可见且为空")
	_check(_hud.panel._cards.size() == 7, "可选植物 7 种（实际 %d）" % _hud.panel._cards.size())

	# ---- 选卡交互：上限、点槽取消、取消后不跳格 ----
	# 回归的是曾经的真 bug：取消时槽位要等飞回动画播完才释放，
	# 这 0.28 秒里新选的卡会按更大的 size 算槽位（第 3 格空着、卡跑到第 4 格）。
	var pool_ids: Array = _hud.panel._cards.keys()
	# 上限来自关卡数据（level_1 目前配 6；卡池只有 5 张时取 5），测试不写死 3。
	var cap: int = mini(sb.max_pick, pool_ids.size())
	# 假槽：数量 = 上限，位置/缩放与真卡一致（不是缩小版、也不是另起一套坐标）
	var slots_aligned: bool = _hud.bank._slots.size() == cap
	for i in _hud.bank._slots.size():
		var slot: Node2D = _hud.bank._slots[i]
		if not slot.visible \
			or not is_equal_approx(slot.scale.x, _hud.bank.card_scale) \
			or not is_equal_approx(slot.position.y, _hud.bank.slot_step.y * float(i)):
			slots_aligned = false
	_check(slots_aligned,
		"选卡阶段铺 %d 个假槽且对齐卡槽（实际 %d）" % [cap, _hud.bank._slots.size()])
	for i in cap:
		_hud.panel._toggle(pool_ids[i])
	_check(_hud.bank.count() == cap and _hud.panel.picked().size() == cap,
		"选满上限 %d 张 → 卡槽 %d 格（槽 %d / 记录 %d）" % [
			cap, cap, _hud.bank.count(), _hud.panel.picked().size()])
	_check(_hud.bank.on_press.is_valid(),
		"选卡阶段点出战卡槽有回调接管（可取消，不用回卡池找）")
	if cap < pool_ids.size():
		_hud.panel._toggle(pool_ids[cap])
		_check(_hud.bank.count() == cap and _hud.panel.picked().size() == cap,
			"超过上限的第 %d 张被拒（槽 %d）" % [cap + 1, _hud.bank.count()])
	else:
		_check(_hud.bank.count() == cap,
			"卡池 %d 张全部在上限内（上限 %d）" % [pool_ids.size(), cap])

	# 点「出战卡槽」里的卡 = 取消，不用回卡池里找
	_hud.panel._on_bank_card_pressed(pool_ids[0])
	_check(_hud.bank.count() == cap - 1 and not _hud.panel.picked().has(pool_ids[0]),
		"点出战卡槽里的卡可直接取消（槽 %d）" % _hud.bank.count())
	_check(_hud.bank.card_of(pool_ids[1]).position.y == 0.0,
		"取消后剩余卡立刻重排到第 1 格（y=%.0f）" % _hud.bank.card_of(pool_ids[1]).position.y)
	# 快速连点回归：取消时其它卡可能还在飞入。它们的 tween 目标在创建时已固定，
	# 重排后如果继续跑会把卡拖回旧槽位（第 3 格空着 / 两张卡叠在一格）。
	await get_tree().create_timer(0.35).timeout
	var seen_y: Dictionary[float, bool] = {}
	var slots_ok: bool = true
	for id in _hud.bank.ids():
		var y: float = _hud.bank.card_of(id).position.y
		if seen_y.has(y):
			slots_ok = false
		seen_y[y] = true
	_check(_hud.bank.count() == cap - 1 and slots_ok,
		"取消时仍在飞入的卡收口到新槽位、互不重叠（槽 %d）" % _hud.bank.count())
	_check(_visible_slots() == 1,
		"取消后空出的槽露出假卡、其余仍被真卡盖住（可见 %d）" % _visible_slots())
	# 取消后卡还在飞回动画里（_flying），同一张卡要等落地才能再选。
	var readd_id: StringName = pool_ids[cap] if cap < pool_ids.size() else pool_ids[0]
	_hud.panel._toggle(readd_id)
	await get_tree().create_timer(0.35).timeout   # 等飞入动画落位
	_check(_hud.bank.count() == cap and is_equal_approx(_hud.bank.card_of(readd_id).position.y,
		_hud.bank.slot_step.y * float(cap - 1)),
		"取消后新选的卡落在第 %d 格、不跳格（y=%.0f，期望 %.0f）" % [
			cap, _hud.bank.card_of(readd_id).position.y, _hud.bank.slot_step.y * float(cap - 1)])
	_check(_visible_slots() == 0,
		"真卡落位后假槽被释放但节点保留（可见 %d / 共 %d）" % [
			_visible_slots(), _hud.bank._slots.size()])

	# 复原成空卡槽，后面的"开始游戏"流程照旧（遍历副本，_toggle 会改 _picked）
	for id in _hud.panel.picked().duplicate():
		_hud.panel._toggle(id)
	_check(_hud.bank.count() == 0, "复原：卡槽清空（实际 %d）" % _hud.bank.count())
	_check(_visible_slots() == cap,
		"全部取消后假槽重新露满（可见 %d / 共 %d）" % [_visible_slots(), _hud.bank._slots.size()])
	_check(_hud.start_button.visible and _hud.start_button.disabled, "右下开始按钮在选卡阶段禁用")
	_check(not _hud.speed_group.visible, "选卡阶段加速按钮隐藏（开打才出现）")
	_check(_hud.pause_button.visible, "选卡阶段暂停按钮可见")
	_check(_hud.observe_button != null and _hud.observe_button.visible, "选卡时「观察场景」按钮可见")

	# 观察场景：先等卡槽库下拉完再摇镜头；回来则先等镜头归位再拉起卡槽库。
	var cam: Camera2D = _battle.stage_view.camera
	var pick_cam_x: float = cam.position.x
	var obs_panel: SeedPanel = _hud.panel
	var panel_rest_y: float = obs_panel.position.y
	var home_x: float = _battle._cam_home.x
	_hud.observe_button.pressed.emit()
	await get_tree().create_timer(0.25).timeout
	_check(obs_panel.position.y > panel_rest_y + 1.0 and absf(cam.position.x - pick_cam_x) < 2.0,
		"看战场：卡槽库先下拉、镜头未动（面板 y=%.0f→%.0f，镜头 x=%.0f）" % [
			panel_rest_y, obs_panel.position.y, cam.position.x])
	await get_tree().create_timer(2.0).timeout
	_check(_battle.observing and absf(cam.position.x - home_x) < 24.0,
		"观察场景：镜头摇回草坪（x=%.0f / 原位 %.0f）" % [cam.position.x, home_x])
	_check(obs_panel.position.y > panel_rest_y + 100.0,
		"看战场完成时卡槽库已下拉（y=%.0f）" % obs_panel.position.y)

	_hud.observe_button.pressed.emit()
	await get_tree().create_timer(0.4).timeout
	_check(obs_panel.position.y > panel_rest_y + 100.0 \
		and absf(cam.position.x - home_x) < absf(pick_cam_x - home_x) * 0.5,
		"回选卡：镜头先归位、卡槽库仍下拉（镜头 x=%.0f，面板 y=%.0f）" % [
			cam.position.x, obs_panel.position.y])
	await get_tree().create_timer(2.0).timeout
	_check(not _battle.observing, "再点一次退出观察（镜头回右侧）")
	_check(is_equal_approx(obs_panel.position.y, panel_rest_y),
		"回到选卡完成时卡槽库已拉起（y=%.0f / 原位 %.0f）" % [
			obs_panel.position.y, panel_rest_y])

	# 选卡运镜的"即将来袭"预览：草坪右侧摆僵尸，**不进注册表**（不 tick、不动）
	var previews: Array[ZombieBase] = []
	for c in _ctx.entity_root.get_children():
		if c is ZombieBase:
			previews.append(c as ZombieBase)
	_check(previews.size() >= 1, "选卡阶段右侧有僵尸预览（%d 只）" % previews.size())
	_check(_ctx.registry.count_kind(GameEnums.KIND_ZOMBIE) == 0,
		"预览僵尸不注册（场上僵尸数 %d）" % _ctx.registry.count_kind(GameEnums.KIND_ZOMBIE))
	if not previews.is_empty() and previews[0].visual != null:
		_check(previews[0].visual.sprite != null and previews[0].visual.sprite.visible,
			"预览僵尸美术已绑定（可见）")

	# 卡片切割：图标容器开了 clip_contents，且图标确实比裁切框高（所以才需要裁）
	var sample: PlantCard = null
	for id in _hud.panel._cards:
		sample = _hud.panel._cards[id]
		break
	if sample != null:
		_check(sample.icon_clip.clip_contents, "卡片图标容器开启 clip_contents")
		var icon_h: float = sample.icon.texture.get_height() * sample.icon.scale.y
		_check(icon_h > sample.icon_clip.size.y,
			"图标比裁切框高（%.0f > %.0f，会被裁）" % [icon_h, sample.icon_clip.size.y])
		_check(sample.packet.texture != null, "卡面底图已按世界取到（%s）" % sample.world_id)
		# 点击热区必须可见，否则 Button 收不到输入（曾经因为 visible=false 点不动）
		_check(sample.click.is_visible_in_tree(), "卡片点击热区可见（可点）")
		_check(sample.click.mouse_filter == Control.MOUSE_FILTER_STOP,
			"点击热区参与命中（mouse_filter=%d）" % sample.click.mouse_filter)
		# 图标构图由卡场景决定，代码不再覆盖
		_check(is_equal_approx(sample.icon.scale.x, 0.5),
			"图标缩放沿用卡场景（%.2f）" % sample.icon.scale.x)
		# 整卡动效：放大 / 闪光都收在 `Zoom` 一层，底图+边框+图标+价格+冷却遮罩一起动。
		# 老实现只缩放 CardBG，视觉上"只有卡背变大"（用户实测提过）。
		sample.set_held(true)
		await get_tree().create_timer(0.3).timeout
		var zoomed: float = sample.zoom.scale.x
		var whole_card: bool = sample.packet.get_parent().get_parent() == sample.zoom \
			and sample.frame.get_parent() == sample.zoom \
			and sample.icon_clip.get_parent() == sample.zoom \
			and sample.cost_label.get_parent() == sample.zoom \
			and sample.cooldown.get_parent() == sample.zoom
		_check(whole_card and zoomed > 1.01,
			"手持时整卡一起放大（各部分同属 Zoom，scale=%.2f）" % zoomed)
		sample.set_held(false)
		await get_tree().create_timer(0.2).timeout


# 选卡时时间不能走（否则波次/阳光会在面板后面偷跑）
func _test_clock_frozen() -> void:
	var t0 := _ctx.clock.time
	await _frames(12)
	var ms := _all_mowers()
	var all_waiting: bool = not ms.is_empty()
	for m in ms:
		if m.entry_started:
			all_waiting = false
	_check(is_equal_approx(_ctx.clock.time, t0) and all_waiting,
		"选卡期间逻辑时间不推进（%.2f）且所有小推车仍未入场" % _ctx.clock.time)


# 2. 选两张卡 → 开始 → 卡槽填充、时钟恢复、波次推进
func _test_confirm_and_battle() -> void:
	await _test_clock_frozen()
	_hud.panel._toggle(&"peashooter")
	_hud.panel._toggle(&"sunflower")
	_check(_hud.panel.picked().size() == 2, "已选 2 张（实际 %d）" % _hud.panel.picked().size())
	_check(not _hud.start_button.disabled, "选卡后开始按钮可用")
	_check(_hud.bank.count() == 2, "选中的卡实时进了出战卡槽（%d）" % _hud.bank.count())

	# 飞入动画：起始为选卡池大小，线性缩到出战卡片大小（1.0）
	var flying: PlantCard = _hud.bank.card_of(&"peashooter")
	_check(flying != null, "出战卡已生成（飞入动画中）")
	if flying != null:
		_check(is_equal_approx(flying.scale.x, _hud.panel.pool_card_scale),
			"飞入起点 = 选卡池大小（%.2f）" % flying.scale.x)
		_check(flying.z_index >= 100, "飞行中卡片置顶（z=%d）" % flying.z_index)
		await get_tree().create_timer(0.5).timeout
		_check(is_equal_approx(flying.scale.x, _hud.bank.card_scale),
			"飞入结束 = 出战大小（%.2f）" % flying.scale.x)
		_check(flying.z_index == 0, "落地后 z 复原（%d）" % flying.z_index)

	_hud.start_button.pressed.emit()
	# 种子库（选卡面板）不是原地消失：先往下钻、钻完才隐藏
	var panel: SeedPanel = _hud.panel
	var rest_y: float = panel.position.y
	await get_tree().create_timer(0.15).timeout
	var sink_y: float = panel.position.y
	var sinking: bool = panel.visible and sink_y > rest_y + 2.0
	# 开战演出：摇回镜头 1.2s + 开场字幕三段约 2.1s；等"阶段变 BATTLE"那一刻再查小推车
	var entered := await _wait_until_sec(func() -> bool: return _battle.phase == 1, 8.0, "battle_start")
	_check(entered, "开战演出结束后进入 BATTLE（实际 %d）" % _battle.phase)
	_check(sinking and not panel.visible,
		"选卡面板往下钻后收起（y %.0f → %.0f → 隐藏）" % [rest_y, sink_y])
	# 入场挂在 ctx 的第一次实体 tick 上，滑入期间短暂切 attack（开车）动画。
	# physics_frame 信号早于节点 _physics_process，用轮询避免依赖帧序。
	var driving := await _wait_until_sec(_mower_is_driving, 2.0, "mower_driving")
	_check(_battle.phase == 1, "确认后阶段 = BATTLE（实际 %d）" % _battle.phase)
	_check(not _hud.panel.visible, "选卡面板关闭")
	_check(_hud.bank._slots.is_empty(),
		"开战后假槽全部释放（残留 %d）" % _hud.bank._slots.size())
	_check(_hud.bank.visible, "卡槽保持显示")
	_check(not _hud.start_button.visible, "开打后开始按钮隐藏")
	_check(_hud.speed_group.visible, "开打后加速按钮显示")
	# 加速：toggle 下拉图 = 2×；取消回 1×。逻辑走 ctx.clock，不碰 Engine.time_scale。
	_hud.speed_button.set_pressed_no_signal(true)
	_hud.speed_button.toggled.emit(true)
	_check(is_equal_approx(_ctx.clock.speed, 2.0) and _hud.speed_button.button_pressed,
		"加速按钮生效：时钟 2× 且显示 down 纹理（%.1f）" % _ctx.clock.speed)
	_hud.speed_button.set_pressed_no_signal(false)
	_hud.speed_button.toggled.emit(false)
	_check(is_equal_approx(_ctx.clock.speed, 1.0) and not _hud.speed_button.button_pressed,
		"取消加速回 1×（%.1f）" % _ctx.clock.speed)
	# 暂停：只停逻辑时钟（ctx.clock），和空格同一条语义；表现层照常跑。
	_hud.pause_button.set_pressed_no_signal(true)
	_hud.pause_button.toggled.emit(true)
	_check(_ctx.clock.paused, "暂停按钮停逻辑时钟（ctx.clock.paused）")
	_hud.pause_button.set_pressed_no_signal(false)
	_hud.pause_button.toggled.emit(false)
	_check(not _ctx.clock.paused, "再点暂停恢复运行")
	_check(_mower != null and _mower.visible, "小推车在本行入场时显形")
	_check(_hud.food_button != null and _hud.food_button.visible,
		"叶绿素按钮在 HUD 场景里（开打显示，不是代码建）")
	_check(_hud.wave_meter != null and _hud.wave_meter.visible, "开打后显示波次进度条")
	_check(_hud.wave_meter != null and _hud.wave_meter.get_child_count() >= 4,
		"波次条是独立场景（Frame/FillClip/Flags/Head 都在）")
	# 旗子：编辑器里摆好的旗位 + 本局按大波数启用（level_1：5 波、flag_wave_interval=3 → 2 个大波）
	var meter: WaveMeter = _hud.wave_meter
	_check(meter != null and meter.flag_slot_count() >= 1,
		"场景里有旗位模板可复制（%d 个）" % (meter.flag_slot_count() if meter else -1))
	var armed: bool = await _wait_until_sec(func() -> bool: return meter != null and meter.active_flag_count() == 2,
		1.5, "flags_armed")
	_check(armed, "本局启用 2 面旗（= 大波数，实际 %d）" % (meter.active_flag_count() if meter else -1))
	if meter != null:
		var hidden: bool = true
		for f in meter._active:
			if f.is_raised():
				hidden = false
		_check(hidden, "开局启用的旗都还没升（头没走到旗位）")
		# 旗位由代码按大波数等分：第 1 面 0.5、第 2 面 1.0（level_1 两个大波）
		var even: bool = meter._active.size() == 2 \
			and absf(meter._active[0].progress - 0.5) < 0.01 \
			and absf(meter._active[1].progress - 1.0) < 0.01
		_check(even, "旗位按大波数等分（0.5 / 1.0）")

	_check(not _ctx.clock.paused and driving,
		"开打后时钟恢复、小推车入场并短暂播开车动画（anim=%s）" % (
			_mower.skin_anim_name if _mower != null else "无车"))

	_ctx.set_speed(4.0)
	var advanced := await _wait_until(func() -> bool: return _ctx.clock.time > 0.5, 600, "clock_running")
	_check(advanced, "开打后逻辑时间推进（%.2f）" % _ctx.clock.time)

	var wave := await _wait_until(func() -> bool: return _ctx.wave_index >= 1, 1200, "wave_1")
	_check(wave, "波次开始出怪（wave_index=%d）" % _ctx.wave_index)


# 3. 卡槽选植物：选中态与手持联动
func _test_seed_selection() -> void:
	_battle.select_seed(&"sunflower")
	var pv: PlantPreview = _battle.plant_preview
	var pv_node: PlantBase = pv.preview_node if pv != null else null
	var snap_node: PlantBase = pv.snap_node if pv != null else null
	var lawn_node: BattleLawn = _battle.lawn
	var bands: Array[Rect2] = lawn_node.crosshair_rects(Vector2i(2, 3))
	# 手头虚影始终显示；吸附虚影只在合法空格额外出现
	var hand_always := false
	var snap_hidden_on_invalid := false
	var shown_on_valid := false
	if pv != null:
		pv.follow(Vector2.ZERO, Vector2i(-1, -1), false)   # 草坪外
		var outside_hand: bool = pv_node != null and pv_node.visible
		var outside_snap_hidden: bool = snap_node != null and not snap_node.visible
		pv.follow(Vector2.ZERO, Vector2i(2, 3), false)     # 格内但被占用
		var occupied_hand: bool = pv_node != null and pv_node.visible
		var occupied_snap_hidden: bool = snap_node != null and not snap_node.visible
		hand_always = outside_hand and occupied_hand
		snap_hidden_on_invalid = outside_snap_hidden and occupied_snap_hidden
		pv.follow(Vector2.ZERO, Vector2i(2, 3), true)      # 合法空格
		shown_on_valid = snap_node != null and snap_node.visible
	_check(_battle.hand == 2
		and pv != null and pv.current_id == &"sunflower"
		and pv_node != null and pv_node.is_preview() \
			and pv_node.z_index == BattleGrid.Z_CURSOR_FIXED
		and is_equal_approx(pv_node.modulate.a, 1.0)
		and snap_node != null and snap_node.is_preview() \
			and snap_node.z_index == PlantPreview.SNAP_PREVIEW_Z \
			and snap_node.z_index < pv_node.z_index
		and is_equal_approx(snap_node.modulate.a, 0.35)
		and bands.size() == 2
		and is_equal_approx(bands[0].size.x, float(lawn_node.columns) * lawn_node.cell_size.x)
		and is_equal_approx(bands[1].size.y, float(lawn_node.rows) * lawn_node.cell_size.y)
		and hand_always and snap_hidden_on_invalid and shown_on_valid,
		"点卡后手持 = SEED，手头虚影常驻 + 合法格额外吸附虚影（%s）" % [
			pv.current_id if pv != null else "无预览"])
	_check(_battle.seed_id == &"sunflower", "手持 id = sunflower（实际 %s）" % _battle.seed_id)
	_check(_hud.bank.selected_id() == &"sunflower", "卡槽高亮同步")

	# 再点一次 = 取消（预览也应清掉）
	_battle.select_seed(&"sunflower")
	_check(_battle.hand == 0 and _hud.bank.selected_id() == &""
		and pv != null and pv.current_id == &"", "再点一次取消手持并清除植物预览")


## 铲子手持：普通格显示高亮；墓碑/弹坑且无植物、草坪外不显示，图标同步隐藏。
func _test_shovel_highlight() -> void:
	var empty := Vector2i(-1, -1)
	for y in range(1, _ctx.grid.rows + 1):
		for x in range(1, _ctx.grid.columns + 1):
			var c := Vector2i(x, y)
			if not _ctx.board.has_plant(c) and not _ctx.board.has_grid_item(c):
				empty = c
				break
		if empty.x > 0:
			break
	var normal_show: bool = _battle._shovel_target_visible(empty)
	_ctx.board.set_grid_item(empty, &"tombstone")
	var tomb_hidden: bool = not _battle._shovel_target_visible(empty)
	var outside_hidden: bool = not _battle._shovel_target_visible(Vector2i(-1, -1))
	# 铲子高亮走种植物同款十字带（旧的 highlight_cell 单格黄框已删）
	var lawn_node: BattleLawn = _battle.lawn
	lawn_node.crosshair_cell = Vector2i(2, 3)
	var shovel_bands: Array[Rect2] = lawn_node.crosshair_rects()
	lawn_node.crosshair_cell = Vector2i(-1, -1)
	var bands_ok: bool = shovel_bands.size() == 2 \
		and is_equal_approx(shovel_bands[0].size.x, float(lawn_node.columns) * lawn_node.cell_size.x)
	var sc: ShovelCursor = _battle.shovel_cursor
	var icon_follows := false
	var icon_hidden_off := false
	if sc != null:
		sc.sync(true)
		# 全局跟随鼠标 + 固定偏移（参考 dream RealShovel），不吸附格子
		sc.follow(Vector2(123.0, 456.0))
		icon_follows = sc.icon_node != null and sc.icon_node.visible \
			and is_equal_approx(sc.icon_node.global_position.x, 123.0 + ShovelCursor.CURSOR_OFFSET.x) \
			and is_equal_approx(sc.icon_node.global_position.y, 456.0 + ShovelCursor.CURSOR_OFFSET.y)
		sc.sync(false)
		icon_hidden_off = sc.icon_node != null and not sc.icon_node.visible
	# 回归：铲子模式下十字带不再被植物段的清理分支每帧清空（截图实测的"没东西"）
	_battle.shovel_mode = true
	_battle._update_crosshair(Vector2i(2, 3))
	var cross_on_shovel: bool = _battle.lawn.crosshair_cell == Vector2i(2, 3)
	_battle.shovel_mode = false
	_battle.hand = 0
	_battle._update_crosshair(Vector2i(2, 3))
	var cross_cleared: bool = _battle.lawn.crosshair_cell == Vector2i(-1, -1)
	_check(normal_show and tomb_hidden and outside_hidden and icon_follows and icon_hidden_off
		and bands_ok and cross_on_shovel and cross_cleared,
		"铲子：普通格显示十字高亮；墓碑且无植物 / 草坪外不显示；图标全局跟随；十字带不被其它手持清空")
	_ctx.board.clear_grid_item(empty)


# 3.6 波次条：最后一面旗必须真的升起来。
# 回归：僵尸头按"剩余距离 / 时长"逐步逼近终点，末段旧写法 `if absf(dist) > 0.5`
# 会在距终点 0.48~0.5px 处直接停住 → 进度只有 ≈0.9989，比最后一格旗的 1.0 差 0.001，
# 于是最后一面旗永远不升（用户实测）。这里用不进场景树的 BattleContext 当数据源，
# 单独驱动一个波次条实例把 5 波走完。
func _test_wave_meter_end() -> void:
	var level := LevelDefinition.new()
	level.wave_count = 5
	level.flag_wave_interval = 3
	var waves: Array[WaveEntry] = []
	for i in 5:
		var w := WaveEntry.new()
		w.wave_index = i
		w.at = float(i) * 10.0
		waves.append(w)
	level.waves = waves

	var fake := BattleContext.new()          # 只被读 wave_index，不进树（不会 tick）
	var meter: WaveMeter = load("res://scenes/ui/wave_meter.tscn").instantiate()
	add_child(meter)
	meter.setup(fake, level)
	meter.set_active(true)
	for wave in range(1, 6):
		fake.wave_index = wave
		for i in 180:                        # 3 秒/波，够僵尸头收敛到目标位
			meter.tick(1.0 / 60.0)
	var flags: int = meter.active_flag_count()
	_check(flags == 2, "波次条：5 波 / 每 3 波一面 → 2 面旗（实际 %d）" % flags)
	var last_up: bool = flags == 2 and meter._active[1].is_raised()
	_check(last_up, "波次条：走完最后一波时最后一面旗升起（头在 x=%.2f，进度 %.4f，旗位 %.2f）"
		% [meter._head_x, meter._progress_at_x(meter._head_x),
			meter._active[1].progress if flags == 2 else -1.0])
	meter.queue_free()
	fake.free()


# 4. 胜利：波次清空 → 结算面板
func _test_win() -> void:
	_ctx.on_all_waves_cleared()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(_battle.phase == 2, "胜利后阶段 = OVER（实际 %d）" % _battle.phase)
	_check(_hud.result_panel.visible, "结算面板显示")
	_check(_hud.result_title.text.contains("胜"), "标题为胜利（实际 %s）" % _hud.result_title.text)


# 5. 重开：回到战斗、波次归零、面板隐藏
func _test_restart() -> void:
	_battle._restart()
	await get_tree().process_frame
	_check(_battle.phase == 1, "重开后阶段 = BATTLE（实际 %d）" % _battle.phase)
	_check(not _hud.result_panel.visible, "重开后结算面板隐藏")
	_check(_ctx.wave_index == 0, "重开后波次归零（实际 %d）" % _ctx.wave_index)
	_check(_ctx.clock.time < 0.5, "重开后逻辑时间接近 0（%.2f）" % _ctx.clock.time)
	_check(_hud.bank.ids().size() == 2, "重开后卡槽保留上次选择")


# 6. 失败：僵尸进屋 → 结算面板
func _test_lose() -> void:
	var z: ZombieBase = _ctx.spawn_zombie(&"zombie_basic", 1)
	_check(z != null, "失败样本僵尸已生成")
	if z == null:
		return
	# 本行推车还在场：这一下应该被兜底（不判负），并顺手把推车启动。
	_ctx.on_zombie_reached_home(z)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(_battle.phase != 2 and _ctx.result == GameEnums.MatchResult.ONGOING,
		"本行推车还在场时不判负（推车兜底，阶段 %d）" % _battle.phase)
	# 推车用掉之后（这里直接拆掉兜底来模拟），才真的判负。
	_ctx.defense_guard = null
	_ctx.on_zombie_reached_home(z)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(_battle.phase == 2, "推车离场后判负 → 阶段 OVER（实际 %d）" % _battle.phase)
	_check(_hud.result_panel.visible and _hud.result_title.text.contains("脑子"),
		"标题为失败（实际 %s）" % _hud.result_title.text)


func _visible_slots() -> int:
	var n: int = 0
	for slot in _hud.bank._slots:
		if slot.visible:
			n += 1
	return n


func _finish() -> void:
	print("=== 关卡流程测试 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	get_tree().quit(0 if _fail.is_empty() else 1)
