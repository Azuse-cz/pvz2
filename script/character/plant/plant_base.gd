class_name PlantBase
extends CharacterBase

## 植物：站桩单位。
##
## 能力（开火 / 产出）由**预制体**决定挂没挂对应组件：
##   peashooter.tscn   -> Health + Visual + Buff + Fire + StateChart(idle, attack, die)
##   sunflower.tscn    -> Health + Visual + Buff + Produce + StateChart(idle, produce)
##
## 全部状态逻辑就是下面三个 match，能一屏读完：
##   idle   --能开火--> attack
##   attack --播动作--> 动画的 method 轨道在"出膛"帧直接调 Fire.launch()
##             --> 自动回 idle（StateNode.auto_after）
##   die
##
## 这里**不再有** on_animation_event 之类的统一事件分发：动画播放器原生
## method 轨道直接指向具体组件（`Fire` / `Produce`）的方法，少一层转发。
## 唯一例外是叶绿素大招（见下），按 PvZ2 官方做法内联输出。

## 可选能力组件（预制体里没有就是 null）。
var fire: FireComponent = null
var produce: ProduceComponent = null

# ------------------------------------------------------------------
# 叶绿素大招（PvZ2 官方 Gardendless 同款）
#
# 【例外标记 · 经项目所有者确认】PvZ2 官方（含 Gardendless 同人逆向）本来就是
#   **「大招内联写、普攻有指令」**：
#     - 普攻：动画 Call Method 轨道在出膛帧调 Fire.launch / Produce.emit（本项目不变）；
#     - 大招：Plant.food() → specialPlantFood() 内联输出，期间 shootCD / lobCD = Infinity
#       禁普通攻击。Peashooter.ts 的 foodShooting() 用 tween 把 PlantfoodPeaCount
#       60→0，setter 每减 1 直接 _shoot() 一发；CabbagePult 同样先 lobCD=Infinity。
#       本项目按逆向结论复刻：豌豆 2 秒内一颗一颗撒完 60 颗（每颗纵向 ±0.22 格、
#       速度 ±19% 随机）；卷心菜对**全场每个僵尸各投一颗 300 伤害的巨型卷心菜**；
#       向日葵每次只从一个头出一颗（双子交替）。
#   所以这里的内联输出是**有官方依据、且已获确认的有意例外**，不是绕过动画帧偷懒：
#   例外集中在 _fire_plantfood_shot() 一处，普攻链路一行未动。
#   见 AGENTS.md §1 设计约束 / docs/WORKFLOW.md §7 不变量第 4 条。
#
# 完整闭环（Gardendless `实现逻辑/`）：掉落物 → 库存(maxCount=3) → 手持 → Plant.food()
#   → 吃叶光芒 + 立即回满血 + fooding=true → 子类专属大招 → foodEnd() 复原。
# 本项目已对齐：库存上限、foodable、回满血、fooding(plantfood_active)、plantfood 动画、
#   计数内联爆发、期间禁普攻、到期/计数完/死亡复原。
#
# **与官方的一点差异（刻意更稳）**：官方用引擎 tween 驱动计数（暂停/倍速不跟随），
# 这里用 ctx.clock 的**逻辑 delta** 推进（暂停冻结、倍速同步），次数与时长按植物
# 放在 plants_all.gd（对应官方 PlantProps.Plantfood* 的数据分层）。
#
# **输出窗口 = plantfood 阶段（PfPhase.FOOD）**：
#   大招美术分三段 `plantfood_on` → `plantfood`（循环）→ `plantfood_off`，
#   只有中间那段是"正在打/正在出东西"的正片；on 是起手、off 是收招，两段都是纯演出，
#   **不推进输出计时、不产生任何伤害/产出**（用户 2026-11-15 明确要求：
#   "plantfood on / off 状态下不造成伤害，所有这类大招只在 plantfood 才触发行为"）。
#   时长语义因此是：`plantfood_time` = **plantfood 阶段**时长（不含 on / off）。
# ------------------------------------------------------------------
## 能否被喂叶绿素（PvZ2 `Plant.foodable`）。目前所有植物都可喂；
## 将来一次性植物 / 不可喂单位置 false，输入分发会自动跳过（不消耗资源）。
var foodable: bool = true
var _pf_active: bool = false
## 正片（plantfood 阶段）剩余时间 / 剩余内联输出次数 / 已输出次数
var _pf_left: float = 0.0
var _pf_shots_left: int = 0
var _pf_shot_timer: float = 0.0
var _pf_shot_interval: float = 0.0
var _pf_shots_fired: int = 0
## ProduceComponent.tick() 自己会切 produce 状态，大招期间必须停用，结束按原值恢复。
var _produce_was_enabled: bool = true
## 大招期间临时放大的阳光落点散布（结束恢复）。
var _produce_scatter_was: float = 0.0
## 大招动画阶段：on → food → off（没有 on/off 的植物直接 food）。
enum PfPhase { ON, FOOD, OFF }
var _pf_phase: int = PfPhase.FOOD
var _pf_has_on: bool = false
var _pf_has_off: bool = false
## ON 阶段的兜底计时（逻辑秒）：on 片段播完本该回调 `_on_pf_on_finished`，
## 万一回调不来（片段缺失 / 美术改名 / 播放被打断），到点强制进入 FOOD，
## 不让大招卡在 on 里永远不结束（on 阶段不再推进 `_pf_left`，没有别的出口）。
var _pf_on_guard_left: float = -1.0
## 只有 plantfood 的植物：特效固定 on 的剩余时间（逻辑秒）；-1 = 不用计时。
var _pf_fx_on_left: float = -1.0
## 大招特效（预制在植物场景里的 PlantFoodFx；没有就是 null）。
var _pf_fx: PlantFoodFx = null

## 是否正处于大招状态（测试 / 调试用）。
var plantfood_active: bool:
	get:
		return _pf_active

## 大招剩余时间（测试 / 调试用）。
var plantfood_left: float:
	get:
		return _pf_left

## 已内联输出几次（测试 / 调试用）。
var plantfood_shots_fired: int:
	get:
		return _pf_shots_fired


var plant_data: PlantDefinition:
	get:
		return data as PlantDefinition


func _on_spawn() -> void:
	kind_tag = GameEnums.KIND_PLANT
	super._on_spawn()


func _on_character_spawn() -> void:
	fire = get_component(&"fire") as FireComponent
	produce = get_component(&"produce") as ProduceComponent
	# 植物美术本身偏亮，闪光强度调低，避免整块过曝（僵尸保持默认）
	if visual != null:
		visual.flash_strength = 0.35
	# 大招特效是植物场景里的子节点（没有就跳过，不报错）。
	_pf_fx = get_node_or_null("PlantFoodFx") as PlantFoodFx

	# 抢格。抢占失败说明这一格已经有植物，直接交给 ctx 丢弃。
	if not ctx.board.place_plant(grid_pos, self):
		push_warning("格位 %s 已被占用，植物 %s 未落位" % [grid_pos, plant_data.id])
		ctx.request_remove(self)


## 施加叶绿素（对应 PvZ2 `Plant.food()` 统一入口）。
## **资源消耗由调用方**（battle 输入分发）负责；不满足条件返回 false，不消耗。
## 次数 / 时长来自植物自己的数据行（plants_all.gd 的 plantfood_count / plantfood_time）。
func activate_plantfood() -> bool:
	if _pf_active or not foodable or not alive or ctx == null:
		return false
	var pd: PlantDefinition = plant_data
	if pd == null:
		return false
	# 合法大招：有输出组件（开火/产出）、全场目标投手、"只给自己装装甲"（坚果）、
	# 或者"发数自己实现"的近战连打（菜问：没有 fire/produce，靠子类覆写输出）。
	if fire == null and produce == null and not pd.armor_on_food and pd.plantfood_count <= 0:
		return false
	# 计数型大招必须有数量；全场目标型（卷心菜）数量由现场目标决定，允许 count = 0。
	if pd.plantfood_count <= 0 and not pd.plantfood_all_targets and not pd.armor_on_food:
		return false
	# 先把状态拉回 idle：若正在 attack / produce，直接切动画会掐掉未播完的出膛帧。
	if chart != null and chart.has_state(&"idle"):
		chart.change(&"idle", true)
	_pf_active = true
	# 叶绿素开始音效（参考 Plant.soundRes.playFood()）。键名来自数据表，空 = 静默。
	AudioManager.play(pd.food_sfx)
	# PvZ2 Plant.food(): this.health = this.toughness —— 吃叶立刻回满血
	if health != null:
		health.heal(health.max_hp)
	# 子类的大招自身效果（坚果：装上 3000 铁甲）。放在回血之后，装完再选循环动画。
	_on_plantfood_started()
	# 正片时长：默认取数据表的 plantfood_time；子类可以按实际片段长度重算（坚果）。
	# **只覆盖 FOOD 阶段**：on 阶段冻结本计时，off 在这段之后另播。
	_pf_left = maxf(0.05, _plantfood_duration())
	_pf_shots_fired = 0
	if pd.plantfood_all_targets:
		# 发数 = 场上目标数，激活瞬间一次分配完；镜头/光环继续播 plantfood_time。
		_pf_shots_left = 0
		_pf_shot_interval = 0.0
		_pf_shot_timer = 0.0
	else:
		# 计数内联爆发：总共 count 个单位，按 per_shot 一组在 time 内均匀打完。
		# 豌豆 = 60 颗 / 每组 1 颗 = 60 次；向日葵 = 3 颗 / 每组 1 颗 = 3 次。
		# **没有输出的植物（坚果）count = 0**：一次都不发，只播演出。
		_pf_shots_left = maxi(0, pd.plantfood_count)
		var per: int = maxi(1, pd.plantfood_per_shot)
		var volleys: int = maxi(1, int(ceil(float(_pf_shots_left) / float(per))))
		_pf_shot_interval = maxf(_pf_left / float(volleys), 0.001)
		_pf_shot_timer = _pf_shot_interval
	# 产出组件的 tick 会自己切 produce 状态打断大招动画，期间先停用，结束恢复。
	# 大招的太阳落点比平时更散（PvZ2 向日葵光柱里会迸出好几颗）。
	if produce != null:
		_produce_was_enabled = produce.enabled
		produce.enabled = false
		_produce_scatter_was = produce.scatter
		if ctx != null and ctx.grid != null and pd.plantfood_spread_cells > 0.0:
			produce.scatter = maxf(produce.scatter,
				ctx.grid.cells_to_px(pd.plantfood_spread_cells))
	_pf_has_on = visual != null and visual.has_action(&"plantfood_on")
	_pf_has_off = visual != null and visual.has_action(&"plantfood_off") \
		and _wants_plantfood_off()
	_pf_phase = PfPhase.ON if _pf_has_on else PfPhase.FOOD
	_pf_on_guard_left = -1.0
	if visual != null:
		if _pf_has_on:
			# 有 on 的植物：先播 on（纯起手表演，不出伤害），播完回调里接 plantfood 循环。
			var on_rate := _pf_on_rate()
			visual.play_action_once(&"plantfood_on", _on_pf_on_finished)
			visual.set_action_rate(on_rate)
			# 兜底出口：on 片段长度（按倍率换算） + 0.5 秒。on 阶段不再推进 `_pf_left`，
			# 回调若丢失就只能靠这个计时把大招推进到 FOOD。
			_pf_on_guard_left = maxf(0.2, visual.action_length(&"plantfood_on")
				/ maxf(on_rate, 0.01)) + 0.5
		else:
			# 只有 plantfood：动画本身循环到大招结束（片段长度由烘焙数据给出，
			# 只含真正有动作的帧，静态尾帧已在数据里裁掉）。
			visual.play_action_loop(_pf_loop_anim())
	_show_plantfood_fx()
	# 正片立刻开打（官方 food() 不等一个间隔）；有 on 的植物等 on 播完（进 FOOD）再打。
	if _pf_phase == PfPhase.FOOD:
		_fire_plantfood_shot()
	return true


## 大招期间的内联输出：**唯一的有意例外**（官方 Plant.food() 同款）。
##
## 按组件类型分三种表现（PvZ2 对齐）：
##   - 直线射手（豌豆/寒冰）：每次 1 颗、2 秒内撒完 60 颗，每颗纵向 ±0.22 格、速度 ±19% 随机；
##   - 抛投（卷心菜）：对**全场每个目标各投一颗** 300 伤害巨型弹（跨行）；
##   - 产出（向日葵）：每次只从**一个**产出口出一颗（双子两个头交替出）。
func _fire_plantfood_shot() -> void:
	# 输出窗口 = plantfood 阶段：on（起手）与 off（收招）都不打、也不出阳光。
	# 这是唯一的伤害/产出闸门，子类覆写本函数时必须自己保证同样的阶段判断。
	if _pf_phase != PfPhase.FOOD:
		return
	var pd: PlantDefinition = plant_data
	# 全场目标型（卷心菜）：一次给每个可打目标各投一颗，发数 = 目标数。
	# 对应 Gardendless `CabbagePult.foodLob()` 遍历 ZombiePool / TombPool 的写法。
	if pd.plantfood_all_targets:
		_fire_plantfood_lob_all()
		return
	if _pf_shots_left <= 0:
		return
	var per: int = maxi(1, pd.plantfood_per_shot)
	var count: int = mini(per, _pf_shots_left)

	if fire != null:
		if fire.motion == ProjectileDefinition.Motion.ARC:
			_fire_plantfood_lob(count)
		else:
			var spread_px: float = 0.0
			if pd.plantfood_spread_cells > 0.0 and ctx != null and ctx.grid != null:
				spread_px = ctx.grid.cells_to_px(pd.plantfood_spread_cells)
			fire.begin_cycle()
			# 每颗独立随机纵向位置 + 随机速度（原版 _shoot 的两条随机都在这）
			fire.launch_plantfood(count, spread_px, pd.plantfood_speed_jitter, 0)
	elif produce != null:
		var points: int = maxi(produce.point_count(), 1)
		for i in count:
			var point: int = (_pf_shots_fired + i) % points
			produce.emit(point)

	_pf_shots_left -= count
	_pf_shots_fired += count


## 抛投全场大招：遍历所有可打僵尸（跨 5 行），每个目标各投一颗巨型弹。
## 参考实现 `foodLob` 目标池为空时什么也不投 —— 这里保持一致（不做空抛兜底）。
func _fire_plantfood_lob_all() -> void:
	var targets: Array[ZombieBase] = _plantfood_targets()
	for target in targets:
		fire.begin_cycle()
		fire.launch_plantfood_lob_at(target, 0)
	_pf_shots_left = 0
	_pf_shots_fired = targets.size()


## 计数型抛投（当前没有植物用它；留给将来的“固定发数”投手）。
## 把这一组的每一发分给一个可打目标（按行/列排序后轮转）。
## 没有目标时退回本行空抛，至少不会一颗都不出。
func _fire_plantfood_lob(count: int) -> void:
	var targets: Array[ZombieBase] = _plantfood_targets()
	for i in count:
		if targets.is_empty():
			fire.begin_cycle()
			fire.launch_plantfood_forward(0)
			continue
		var target: ZombieBase = targets[(_pf_shots_fired + i) % targets.size()]
		fire.begin_cycle()
		if is_instance_valid(target) and target.is_targetable():
			fire.launch_plantfood_lob_at(target, 0)
		else:
			fire.launch_plantfood_forward(0)


func _plantfood_targets() -> Array[ZombieBase]:
	var out: Array[ZombieBase] = []
	if ctx == null or ctx.registry == null:
		return out
	for e in ctx.registry.of_kind(GameEnums.KIND_ZOMBIE):
		var z := e as ZombieBase
		if z != null and is_instance_valid(z) and z.is_targetable():
			out.append(z)
	out.sort_custom(func(a: ZombieBase, b: ZombieBase) -> bool:
		if a.line != b.line:
			return a.line < b.line
		return a.global_position.x < b.global_position.x)
	return out


## 大招期间无敌（PvZ2 `Plant.invincible` 包含 `fooding`）：
## 啃食 / 子弹 / 雪球等所有伤害都走 DamageSystem → check_hit，这里直接拦下。
## 铲除不走伤害流程，另有 `BattleContext.shovel_plant` 的保护。
func check_hit(_hit: HitInfo) -> bool:
	if _pf_active:
		return false
	return super.check_hit(_hit)


## 对应 PvZ2 `foodEnd()`：复原普攻组件、动画与大招状态。
## force = true（死亡 / 铲除）：立刻收起大招特效，不再等 off 动画。
func _finish_plantfood(force: bool = false) -> void:
	if not _pf_active:
		return
	_pf_active = false
	_pf_phase = PfPhase.FOOD
	_pf_on_guard_left = -1.0
	_pf_fx_on_left = -1.0
	_pf_left = 0.0
	_pf_shots_left = 0
	_pf_shot_timer = 0.0
	if fire != null:
		fire.reset_cooldown()
	if produce != null:
		produce.enabled = _produce_was_enabled
		produce.scatter = _produce_scatter_was
	if force and _pf_fx != null:
		_pf_fx.hide_fx()
	# 有 plantfood_off 的植物：off 播完就等于大招视觉结束，特效在这里精确对齐收起；
	# 只有 plantfood 的植物不在这里收，让特效 off 按固定时间独立播完。
	if _pf_has_off and _pf_fx != null:
		_pf_fx.hide_fx()
	# plantfood 是单次动画，播完会停末帧；显式回 idle 让普攻动画接管
	if visual != null:
		visual.play_action(&"idle")


## 植物 on → food 的切换（on 动画播完 / 兜底计时到点）。
## **正片的第一次输出在这里**：on 阶段一次都不打，进 FOOD 才打第一发。
## 子类若覆写这里接自己的循环（土豆雷：plantfood 只播一遍 + 延迟丢分身），
## 必须自己保证"进 FOOD 之后才开始输出"。
func _on_pf_on_finished() -> void:
	if not _pf_active or _pf_phase != PfPhase.ON:
		return
	_pf_phase = PfPhase.FOOD
	_pf_on_guard_left = -1.0
	if visual != null:
		visual.play_action_loop(_pf_loop_anim())
	if _pf_fx != null:
		_pf_fx.play_food()
	# on 已经占掉了起手表演，进 FOOD 立刻打第一发，不等一个间隔。
	_fire_plantfood_shot()


## 逻辑到时：有 plantfood_off 的植物先播 off，播完才真正收尾；
## 只有 plantfood 的植物直接收尾，特效 off 用固定时间独立播完。
func _begin_pf_off() -> void:
	if _pf_phase == PfPhase.OFF:
		return
	_pf_phase = PfPhase.OFF
	_pf_on_guard_left = -1.0
	_pf_fx_on_left = -1.0
	if _pf_has_off and visual != null:
		var off_len := visual.action_length(&"plantfood_off")
		visual.play_action_once(&"plantfood_off", _on_pf_off_finished)
		visual.set_action_rate(_pf_transition_rate())
		# 特效的 off 也按同一个倍率放慢，光和演出一起收，不会"动画还在、光没了"。
		off_len /= maxf(_pf_transition_rate(), 0.01)
		if _pf_fx != null:
			_pf_fx.play_off(off_len)
	else:
		if _pf_fx != null:
			var t := GameData.get_tuning()
			_pf_fx.play_off(t.plantfood_fx_off_time if t != null else 0.27)
		_finish_plantfood()


## 植物 off 播完：大招真正结束。
func _on_pf_off_finished() -> void:
	if not _pf_active or _pf_phase != PfPhase.OFF:
		return
	_finish_plantfood()


## on / off 演出片段的倍率（<1 放慢，让起手/收招有存在感）。
func _pf_transition_rate() -> float:
	var t := GameData.get_tuning()
	return clampf(t.plantfood_transition_rate, 0.25, 1.0) if t != null else 0.7


## `plantfood_on` 段**实际**用的倍率：把片段塞进 [min_time, max_time] 这个时长窗口。
##
## 为什么不能只乘一个固定倍率：烘焙出来的 on 片段长度因单位而异，而且两个极端都出过问题 ——
##
## - **太短**（菜问、双子 prefab 采样只有 7 帧 = 0.233 s）：0.7 倍速下只有 0.33 s，
##   起手几乎看不见，玩家报"on 缺失、直接进正片"。→ `plantfood_on_min_time` 兜底放慢。
## - **太长**（菜问 XFL 直烘是 30 帧 = 1.0 s）：0.7 倍速会演成 1.44 s，起手比正片还拖。
##   → `plantfood_on_max_time` 封顶（此时倍率 >1，属于"按总时长控节奏"而不是"加速剪辑"）。
##
## 它不改变任何玩法语义：on 仍然不出伤害、不推进 `_pf_left`，出口仍然是"on 播完的回调"
## （`_pf_on_guard_left` 用同一个倍率换算，不会错位）。
func _pf_on_rate() -> float:
	var rate := _pf_transition_rate()
	var t := GameData.get_tuning()
	if t == null or visual == null:
		return rate
	var clip: float = visual.action_length(&"plantfood_on")
	if clip <= 0.0:
		return rate
	var min_time: float = maxf(0.0, t.plantfood_on_min_time)
	var max_time: float = maxf(0.0, t.plantfood_on_max_time)
	if min_time <= 0.0 and max_time <= 0.0:
		return rate
	var want: float = clip / maxf(rate, 0.01)
	if min_time > 0.0:
		want = maxf(want, min_time)
	if max_time > 0.0:
		want = minf(want, max_time)
	return clip / maxf(want, 0.01)


## 大招**正片时长**（秒）= `plantfood`（循环片段）那一段的长度。默认取数据表的 `plantfood_time`。
##
## **只算 FOOD 阶段**：`plantfood_on`（起手）与 `plantfood_off`（收招）都不含在内，
## 所以玩家看到的总时长 = on 片段 + 本时长 + off 片段。
## 没有输出、纯演出的大招（坚果装装甲）按**实际片段**算，见 `Wallnut._plantfood_duration()`。
func _plantfood_duration() -> float:
	var pd: PlantDefinition = plant_data
	return pd.plantfood_time if pd != null else 2.0


## 收尾是否播 `plantfood_off`。默认播（有该片段就播）。
##
## 坚果要返回 false：它的 off 片段把头盔精灵的 `:visible` 写成 false，
## 而装甲在大招结束后要**留着**，于是会出现 0.27 秒"没装甲的坚果"再弹回来。
## 这种"片段与持久表现冲突"的植物，宁可不要 off 演出（直接回 idle，装甲不闪）。
func _wants_plantfood_off() -> bool:
	return true


## 大招循环动画名（默认 `plantfood`）。
## 坚果按**装甲档位**换成 plantfood / plantfood2 / plantfood3（三档头盔各有一套循环）。
func _pf_loop_anim() -> StringName:
	return &"plantfood"


## 大招自身效果（默认没有）。坚果在这里把 3000 铁甲装上
## （`PlantDefinition.armor_on_food` 的植物出生不穿甲，开大才穿）。
func _on_plantfood_started() -> void:
	pass


## 显示大招特效，缩放跟随植物**实际美术缩放**。
## 注意不能只用 visual_scale：所有植物数据里它都是 1.0，
## 真正的场景缩放来自 Point 的原生 1.4 / 1.42（见 VisualComponent.art_scale）。
## 有 plantfood_on 的植物：特效 on 会等到植物 on 播完再切 food；
## 只有 plantfood 的植物：用调参表的固定 on 时长（待调试）。
func _show_plantfood_fx() -> void:
	if _pf_fx == null:
		return
	var s: float = visual.art_scale() if visual != null else 1.0
	_pf_fx.show_fx(s)
	_pf_fx.play_on()
	if _pf_has_on:
		_pf_fx_on_left = -1.0
	else:
		var t := GameData.get_tuning()
		_pf_fx_on_left = t.plantfood_fx_on_time if t != null else 0.23


# ------------------------------------------------------------------
# 状态逻辑
# ------------------------------------------------------------------

func state_enter(state: StringName) -> void:
	match state:
		&"idle":
			pass
		&"attack":
			# 这一轮开始：重置冷却（于是 interval 就是真实的两发间隔）。
			# 然后只播动作 —— 真正发射由该动画的 method 轨道直调 Fire.launch(口位)。
			if fire != null:
				fire.begin_cycle()
			visual.play_action(&"attack")
		&"produce":
			# 这一轮开始：重置冷却。真正出阳光由 special 的 method 轨道调
			# Produce.emit(口位) —— 和开火完全同一套机制，角色代码不自己出手。
			if produce != null:
				produce.begin_cycle()
		&"die":
			_finish_plantfood(true)
			if fire != null:
				fire.enabled = false
			if produce != null:
				produce.enabled = false


func state_update(state: StringName, delta: float) -> void:
	# 大招：内联计数爆发，走 ctx 逻辑时间（暂停冻结、倍速同步，不用引擎 tween）。
	# 期间直接 return，普攻（attack / produce 状态）一律不进 —— 对齐官方 fooding。
	if _pf_active:
		# off 阶段只等动画回调，不再推进逻辑（避免每帧重复触发 _begin_pf_off）。
		if _pf_phase == PfPhase.OFF:
			return
		# on 阶段：纯起手表演 —— **不推进输出计时、不产生任何伤害/产出**。
		# 这里只走兜底计时（正常出口是 on 动画播完的回调 `_on_pf_on_finished`）。
		if _pf_phase == PfPhase.ON:
			if _pf_on_guard_left > 0.0:
				_pf_on_guard_left -= delta
				if _pf_on_guard_left <= 0.0:
					push_warning("%s: plantfood_on 播完没有回调，按兜底计时进入 plantfood" % name)
					_on_pf_on_finished()
			return
		# 没有 plantfood_on 的植物：特效固定 on 时长，到点切到循环。
		if _pf_fx_on_left > 0.0:
			_pf_fx_on_left -= delta
			if _pf_fx_on_left <= 0.0 and _pf_fx != null:
				_pf_fx.play_food()
		_pf_left -= delta
		_pf_shot_timer -= delta
		# while 而不是 if：低帧率 / 大 delta 时一帧补上欠的几次，不会少发
		while _pf_shots_left > 0 and _pf_shot_timer <= 0.0:
			_fire_plantfood_shot()
			_pf_shot_timer += _pf_shot_interval
		# 只按时间结束：弹数提前打完时，光效/动画仍播满时长（PvZ2 的 Food 动作）。
		if _pf_left <= 0.0:
			_begin_pf_off()
		return
	match state:
		&"idle":
			if fire != null and fire.can_fire() and fire.has_target():
				chart.change(&"attack")


func state_exit(_state: StringName) -> void:
	pass


## 动画事件分发已移除：动画的 method 轨道直接调用组件方法
## （`Fire.launch(口位)` / `Produce.emit(口位)`），不再经过宿主转发。
func _on_death() -> void:
	if _pf_fx != null:
		_pf_fx.hide_fx()
	ctx.board.remove_plant(grid_pos)
