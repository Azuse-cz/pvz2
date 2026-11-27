class_name LawnMower
extends EntityBase

## 小推车（割草机）。
##
## 参考 PVZ-Godot dream 的 lawn_mower.gd：触发与碾压**全走引擎物理** ——
## 预制体里摆两个 Area2D：
##   TriggerArea  触发范围：同行僵尸踩进来 → 启动；
##   HitArea      触碰范围：行驶中碰到僵尸 → 碾压（即死，无视护甲）。
## 位移是僵尸那种平移，tick 由 BattleContext
## 统一驱动（KIND_ITEM），可暂停/倍速，不走 Engine.time_scale。
## **入场也由这个 tick 门控**：选卡阶段时钟暂停 → 不 tick → 不滑入，
## 点「开始游戏」、clock 恢复后**逐行错开**入场（倒序，间隔 mower_entry_stagger），
## 滑入期间短暂播 attack（开车）动画，到位后回 idle。
## 参考：dream 的 lawn_mover_appear()（左侧滑入）+ plants-vs-zombies 的
## MoveLawnMovers() / LawnMower.MoveTo()（逐行 0.08s、入场即播开车动画）。
##
## **数值全部来自调参表（tuning_all.gd 的 mower_*），这里不留默认值** ——
## 玩法数值只写数据层（AGENTS §5），预制体导出参数不承载玩法数字。

## 下面这些是 _on_spawn 时从调参表读入的缓存（0 = 还没读）。
var _speed_cells: float = 0.0
var _despawn_pad_px: float = 0.0
var _entry_slide_px: float = 0.0
var _entry_time: float = 0.0
var _entry_stagger: float = 0.0
var _smash_damage: float = 0.0

var _running: bool = false
## 入场动画是否已启动（或被触发跳过）。选卡阶段（时钟暂停、实体不 tick）恒为 false。
## 与动画是否启用无关：entry_slide_px = 0 时没有滑入，但门照样会开；
## _start() 也会置位，表示"这次入场不必再补播"。
var _entry_started: bool = false
## 本行还要等多久才轮到入场（逻辑秒，由 _on_tick 扣减）。
var _entry_wait: float = 0.0
## 是否正处在"滑入中"：attack 只有 0.4s < 滑入 0.5s，这段时间要循环播它。
var _entering: bool = false
var _entry_tween: Tween = null
var _speed_px: float = 0.0
var _trigger_area: Area2D = null
var _hit_area: Area2D = null
var _despawn_x: float = 0.0
## 皮肤自带的 AnimationPlayer（换皮产物，三段动画：idle 停放 / transition
## 被触发时播一次 / attack 行驶中）。没有皮肤时为 null。
var _skin_anim: AnimationPlayer = null

## 是否响应触发区。调试指令 `mower off` 生成的车为 false：停着不动、僵尸踩线也不冲。
## `force_start()` 仍然无视它 —— 那是显式驱动（指令 `mower` / 测试）。
var trigger_enabled: bool = true

## 视觉根：皮肤挂在场景里预置的 `Mower` 容器下（编辑器里直接能看到车）。
const VISUAL_ROOT: String = "Mower"


## 是否已在行驶（指令栏 / 调试用）。
var is_running: bool:
	get:
		return _running


## 入场是否已触发（测试 / 调试用）：false = 还在等「开始游戏」或还没轮到本行。
var entry_started: bool:
	get:
		return _entry_started


## 本行剩余的入场等待（测试 / 调试用）；PICK 阶段是未扣减的初始值。
var entry_delay: float:
	get:
		return _entry_wait


## 当前皮肤动画名（测试 / 调试用）；无皮肤（占位贴图）时为 &""。
var skin_anim_name: StringName:
	get:
		return _skin_anim.current_animation if _skin_anim != null else &""


func _init() -> void:
	kind_tag = GameEnums.KIND_ITEM


func _on_spawn() -> void:
	var t := GameData.get_tuning()
	if t != null:
		_speed_cells = t.mower_speed_cells
		_despawn_pad_px = t.mower_despawn_pad_px
		_entry_slide_px = t.mower_entry_slide_px
		_entry_time = t.mower_entry_time
		_entry_stagger = t.mower_entry_stagger
		_smash_damage = t.mower_smash_damage
	_speed_px = ctx.grid.cells_to_px(_speed_cells) if ctx.grid != null else _speed_cells
	_despawn_x = ctx.field_right() + _despawn_pad_px
	# 逐行错开：与 plants-vs-zombies 的 MoveLawnMovers() 一样从最后一行开始
	# 倒序入场。序号由行号现算，加行 / 减行都不用改代码。
	var rows: int = ctx.grid.rows if ctx.grid != null else grid_pos.y
	_entry_wait = float(maxi(0, rows - grid_pos.y)) * maxf(0.0, _entry_stagger)
	# 不在这里播入场：_on_spawn 是 _ready 阶段，此时还没进 PICK 的门，
	# tween 会由 SceneTree 立刻驱动、不看 ctx.clock（选卡面板开着就滑完了）。
	# 改由 _on_tick 的首次调用触发，见 _play_entry 的说明。
	# 选卡 / 开场字幕期间不出现：等**本行**真正开始入场时再显形（见 _play_entry）。
	# 否则会在待命位干等一个错开间隔，看起来像"先站好再突然滑一下"。
	visible = false
	_trigger_area = get_node_or_null("TriggerArea") as Area2D
	_hit_area = get_node_or_null("HitArea") as Area2D
	for area: Area2D in [_trigger_area, _hit_area]:
		if area == null:
			continue
		area.collision_layer = 0
		area.collision_mask = GameEnums.L_ZOMBIE_HURT
		area.monitoring = true
		area.monitorable = false
	if _trigger_area != null:
		_trigger_area.area_entered.connect(_on_trigger_area_entered)
	if _hit_area != null:
		_hit_area.area_entered.connect(_on_hit_area_entered)
	# 场景里预挂的皮肤：先接管一次，保证 battle 没调 set_skin 时动画衔接也生效
	# （idle 靠皮肤自己的 autoplay，这里只接 animation_finished 做循环）。
	var visual := get_node_or_null(VISUAL_ROOT) as Node2D
	if visual != null and visual.get_child_count() > 0:
		_bind_skin(visual.get_child(0) as Node2D)


## 小推车恒定在**本行最上层**：停放与行驶都要压住植物和僵尸（清场道具，
## 不能被同行角色挡住）。层次按行算，见 BattleGrid.z_mower() —— 下一行仍
## 整体盖上一行；它也不参与僵尸的行内 x 排名，否则开到右侧会被反超。
func refresh_z() -> void:
	if ctx == null or ctx.grid == null:
		return
	z_index = ctx.grid.z_mower(grid_pos.y)


## 换皮（数据驱动，只换资源不换属性）。
##
## 场景里**预挂**了一份皮肤（`Mower/<皮肤场景根>`），运行期按舞台数据换：
##   - 目标与预挂的是同一个场景 → 直接接管，不再实例化第二份；
##   - 目标不同（如埃及车）→ 清掉旧视觉，把新皮肤挂进 `Mower`。
##
## 皮肤动画：idle 由皮肤自己的 `autoplay` 直接播（不需要这里额外 play）；
## 本节只接 `animation_finished` 做循环衔接（转换器产物不带 loop_mode）。
## 速度/触发/碾压范围全在调参表（tuning_all 的 mower_*），换皮不影响任何玩法数值。
func set_skin(scene: PackedScene) -> void:
	if scene == null:
		return
	var root := get_node_or_null(VISUAL_ROOT) as Node2D
	if root == null:
		push_warning("LawnMower: 场景缺少 %s 容器，换皮跳过" % VISUAL_ROOT)
		return
	for c in root.get_children():
		if c is Node2D and (c as Node2D).scene_file_path == scene.resource_path:
			_bind_skin(c as Node2D)
			return
	for c in root.get_children():
		root.remove_child(c)
		c.queue_free()
	var skin := scene.instantiate() as Node2D
	if skin == null:
		return
	root.add_child(skin)
	_bind_skin(skin)


## 接管一份皮肤实例：只接动画信号，不动它的结构（结构归美术场景）。
func _bind_skin(skin: Node2D) -> void:
	if skin == null:
		return
	_skin_anim = skin.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if _skin_anim != null \
			and not _skin_anim.animation_finished.is_connected(_on_skin_anim_finished):
		_skin_anim.animation_finished.connect(_on_skin_anim_finished)


## 皮肤动画播完的循环/衔接（转换器产物不带 loop_mode，循环由消费方重播 ——
## 与 VisualComponent._on_art_anim_finished 同一约定）：
##   未触发：idle 循环（停放）；
##   入场中：attack 循环（开车滑入），到位后由 _on_entry_finished 切回 idle；
##   触发后：transition（蓄力，播一次）→ attack 循环（行驶）。
func _on_skin_anim_finished(anim_name: StringName) -> void:
	# 滑入期间 attack 比滑入时长短，不重播会在半路定格。
	if _entering:
		if anim_name == &"attack":
			_play_skin_anim(&"attack")
		return
	if _running:
		if anim_name == &"transition":
			_play_skin_anim(&"attack")
		elif anim_name == &"attack":
			_play_skin_anim(&"attack")
	else:
		if anim_name == &"idle":
			_play_skin_anim(&"idle")


## 播皮肤动画；皮肤/动画缺失时静默跳过（占位贴图模式）。
func _play_skin_anim(anim: StringName) -> void:
	if _skin_anim == null or not _skin_anim.has_animation(anim):
		return
	_skin_anim.play(anim)


## 入场动画：从待命位左侧滑入（dream 的 lawn_mover_appear）+ 短暂切 attack
## 开车动画（plants-vs-zombies 的 MoveTo）。由 _on_tick 在轮到本行时触发：
## 同一物理帧内先左移再建 tween，渲染在帧末，不会看到"先站好再跳到左边"。
## tween 本身仍是引擎驱动的纯视觉表现（同死亡淡出/掉落物先例），门控的是
## **触发时机**而不是播放速度；入场只有 0.5s，不随倍速缩放。
func _play_entry() -> void:
	# 先置位：flag 反映的是"入场动画被启动了没有"（测试用它挡回归），
	# 而不是"tick 跑过没有"；entry_slide_px=0 关掉动画时门也算开过。
	_entry_started = true
	visible = true                 # 本行开始入场才显形（错开等待期间保持不可见）
	if _entry_slide_px <= 0.0 or _entry_time <= 0.0:
		return
	_entering = true
	_play_skin_anim(&"attack")
	var home_x := global_position.x
	global_position.x -= _entry_slide_px
	_entry_tween = create_tween()
	_entry_tween.tween_property(self, "global_position:x", home_x, _entry_time)
	_entry_tween.tween_callback(_on_entry_finished)


## 滑到位：结束开车动画，回 idle（idle 的循环由 _on_skin_anim_finished 接管）。
## 入场途中若已被触发，_start() 会 kill 掉 tween，这个回调不会执行。
func _on_entry_finished() -> void:
	_entering = false
	_entry_tween = null
	if not _running:
		_play_skin_anim(&"idle")


## 同行、还活着的僵尸（HurtBox 的 owner 反查）。
func _zombie_of(area: Area2D) -> ZombieBase:
	if area == null:
		return null
	var owner_node: Node = area.owner_entity
	if owner_node == null or not is_instance_valid(owner_node):
		return null
	var z := owner_node as ZombieBase
	if z == null or not z.is_targetable() or z.line != grid_pos.y:
		return null
	return z


func _on_trigger_area_entered(area: Area2D) -> void:
	if not trigger_enabled:
		return
	if _running or _zombie_of(area) == null:
		return
	_start()


## 启动：先把已经压在碾压区里的僵尸全碾了（物理 overlap 至少一帧才建立，
## 只靠信号会漏掉"启动瞬间就贴脸"的）—— dream 同款防漏判。
## 皮肤表现：触发 → transition 播一次 → 接 attack 行驶循环（没 transition 的
## 皮肤直接进 attack）。
func _start() -> void:
	_running = true
	visible = true                 # 被僵尸踩线直接触发时（入场还没轮到）也要显形
	# 入场途中被触发（僵尸踩线 / mower 指令）：先中止滑入 tween，否则它会继续
	# 把车往回拉到待命位；同时退出"入场中"，让行驶动画链接管。
	if _entry_tween != null and _entry_tween.is_running():
		_entry_tween.kill()
	_entry_tween = null
	_entering = false
	# 若还没轮到本行入场，直接跳过，不要让 _on_tick 之后又补播一次滑入。
	_entry_started = true
	_mow_overlapping()
	if _skin_anim != null and _skin_anim.has_animation(&"transition"):
		_play_skin_anim(&"transition")
	else:
		_play_skin_anim(&"attack")


## 调试/指令触发：无视触发区立即启动（mower 指令走这里）。
func force_start() -> void:
	if _running:
		return
	_start()


func _on_hit_area_entered(area: Area2D) -> void:
	if not _running:
		return
	_mow(_zombie_of(area))


func _mow_overlapping() -> void:
	if _hit_area == null:
		return
	for a in _hit_area.get_overlapping_areas():
		_mow(_zombie_of(a))


## 碾压 = 无视护甲的即死伤害（伤害值来自调参表 mower_smash_damage；
## 压扁/掉部件动画后面补，先走正常死亡链路）。
func _mow(z: ZombieBase) -> void:
	if z == null or not z.is_targetable():
		return
	var hit := HitInfo.make(_smash_damage, GameEnums.DamageKind.NORMAL, self)
	hit.pierce = true
	ctx.deal_damage(z, hit)


func _on_tick(delta: float) -> void:
	# ctx 只在 clock 推进时才 tick 实体（PICK 阶段 _physics_process 直接 return），
	# 所以"第一次走到这里" == 玩家点了「开始游戏」。行间等待用 dt（逻辑秒）扣，
	# 暂停会冻结、倍速会同步；不用 SceneTreeTimer，那会在暂停时偷跑。
	if not _entry_started:
		_entry_wait -= delta
		if _entry_wait <= 0.0:
			_play_entry()  # 内部置位：flag 表示"入场已启动"，不是"tick 跑过"
	if _running:
		global_position.x += _speed_px * delta
		# 行驶中每帧补查一次重叠：信号只在"进入瞬间"发，停着啃植物的僵尸
		# 会被追上，补查保证碾压区里的必被碾（同行最多几只，开销可忽略）。
		_mow_overlapping()
		if global_position.x > _despawn_x:
			ctx.request_remove(self)
