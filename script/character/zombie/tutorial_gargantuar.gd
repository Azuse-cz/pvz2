extends ZombieBase

## 巨人僵尸（Tutorial Gargantuar）—— **只负责状态机与动画**。
##
## 动画分段（长度来自 `animations.json` 实测值，不是估的）：
##   idle        2.0333  站立待机（与普通僵尸的 idle 同义）
##   walk        2.3667  循环
##   eat         1.2667  **抬手**：一次砸击的前半
##   smash_left  1.7667  **砸下去**：后半 —— eat + smash_left 才是一次完整砸击
##   fire        0.9667  **投掷抬手**：扔小鬼的前半
##   cannon_fire 0.5667  **投掷后半**：fire + cannon_fire 才是一次完整投掷
##   die         2.6333  停末帧
##
## 状态流转（`StateNode.auto_after` 由 `_calibrate_auto_after()` 按原动画长度校准）：
##
##   walk --(发现目标)--> eat --> smash_left --> walk
##   walk --(满足投掷条件)--> fire --> cannon_fire --> walk
##   任意 --(站着不动)--> idle
##   任意 --> die
##
## 两次"两段式"动作都靠 auto_to 串联，不能并列：`smash_left.previous == eat`、
## `cannon_fire.previous == fire`，测试逐条守着。
##
## **本类只做状态机**。砸击伤害在 `Attack.smash_cell()`、投掷在 `Throw.emit_at()`，
## 两者都由动画 method 轨道直接调组件（见下方"动画 method 轨道接口"一节）。
## 扔谁/扔多远、砸多少伤害都来自数据表，不在动画资源里写魔数。

## 背上的小鬼（场景里的 `Point/anim/imp` 容器）。小鬼一旦扔出去就不再显示。
##
## **不用 `@onready`**：独立 GPU 模式下整棵精灵树会被删（`strip_tree` / 容器回收），
## 节点可能不存在；这里在 spawn 时用 `get_node_or_null` 解析，缺了就是 null。
var imp_root: Node2D = null

## 半血投掷只触发一次。
var _thrown: bool = false


func _on_character_spawn() -> void:
	super._on_character_spawn()
	imp_root = get_node_or_null("Point/anim/imp") as Node2D
	# 巨人按“播放速率 1”设计：不要生成时的 0.95~1.05 个体抖动，
	# 否则 auto_after（按原动画长度校准）会和动画实际播完时间错开，动作之间出现停顿。
	rate = 1.0
	if visual != null:
		visual.time_scale = 1.0
	_thrown = false
	var thr := get_node_or_null("Throw") as ThrowComponent
	if thr != null and not thr.thrown.is_connected(_on_imp_thrown):
		thr.thrown.connect(_on_imp_thrown)


## 状态 → 动画。走路/待机**循环**播（否则走一步就定格），
## 其余是一次性动作，播完停末帧等 auto_to 切走。
func on_state_anim(anim_name: StringName) -> void:
	if visual == null:
		return
	if anim_name == &"walk" or anim_name == &"idle":
		visual.play_action_loop(anim_name)
	else:
		visual.play_action(anim_name)


func state_enter(state: StringName) -> void:
	match state:
		# 走路 / 死亡沿用父类（位移启停、隐藏黄油墨水、死亡音效）
		&"walk", &"die":
			super.state_enter(state)
		# 其余状态一律站定：砸击两段、投掷两段、待机
		_:
			if move != null:
				move.stop()


func state_update(state: StringName, _delta: float) -> void:
	# 与普通僵尸同一条临界结算；巨人的数据里 bleeds=false，所以永远不流血。
	_tick_critical_bleed(_delta)
	# 半血血线：在走路/待机时自动投掷一次（不打断正在进行的砸击）。
	if _try_auto_throw(state):
		return
	# 只有走路时做"发现目标 → 抬手"。砸击伤害不在这里结算（还没实现）。
	# 不调 super：父类 eat 分支会走啃咬 strike，巨人不是啃咬型。
	if state == &"walk" and attack != null and attack.scan():
		chart.change(&"eat")


## 小鬼脱手：背上的容器整体隐藏（动画的 visible 轨道回到 walk 时会把精灵画回来，
## 所以必须隐藏**容器**；容器本身不在任何轨道里）。
func _on_imp_thrown(_at: Vector2) -> void:
	if imp_root != null and is_instance_valid(imp_root):
		imp_root.visible = false
	# 独立 GPU：精灵树已删（容器只是空壳），显隐要落到**数据组变体**上，
	# GPU mesh 换档后小鬼才真的消失（imp 是烘焙数据里的一个组）。
	if visual != null:
		visual.set_part_visible(&"imp", false)


## 本体血量降到数据里的 `throw_bloodline` 时投一次小鬼。返回是否触发了投掷。
func _try_auto_throw(state: StringName) -> bool:
	# **先判状态**：砸击 / 投掷两段占巨人在场时间的一大半，这几帧不该去读数据表 getter
	# （`zombie_data` 每次访问都是一次 `as` 转换）。判定顺序不影响结果。
	if state != &"walk" and state != &"idle":
		return false
	if _thrown or zombie_data == null or health == null or health.max_hp <= 0.0:
		return false
	if zombie_data.throw_bloodline <= 0.0 or zombie_data.throw_zombie_id == &"":
		return false
	if health.hp / health.max_hp > zombie_data.throw_bloodline:
		return false
	# 参考原版：太靠近房子（col 不够大）不扔，避免小鬼直接落在家里。
	if zombie_data.throw_min_column > 0 and ctx != null and ctx.grid != null:
		var col: int = ctx.grid.cell_at(global_position).x
		if col < zombie_data.throw_min_column:
			return false
	_thrown = true
	chart.change(&"fire", true)
	return true


func state_exit(state: StringName) -> void:
	super.state_exit(state)


# ------------------------------------------------------------------
# 动画 method 轨道接口 —— **不在本类**，在组件上
#
# 两条轨道都直接指向组件节点（与植物 `Fire.launch` / `Produce.emit` 同一约定，
# 省掉宿主转发层）：
#
#   砸击命中  → path = "Attack"，方法 `smash_cell()`，**放在 `smash_left` 里**
#              （`eat` 只是抬手，打不到东西；伤害值来自数据表 `smash_damage`）
#   小鬼脱手  → path = "Throw"，方法 `emit_at()`，**放在 `fire` 或 `cannon_fire` 里**
#              （扔谁来自数据表 `throw_zombie_id`；落点列来自 `throw_target_column`）
#
# 为什么是组件而不是这里的薄方法：砸击是"近战一次结算"、投掷是"从口里扔出活物"，
# 两者都会在别的僵尸身上复用（章鱼、巫师…），放组件才不用复制。
# 本类只保留状态机（什么时候切 eat / fire）与 auto_after 校准。
# ------------------------------------------------------------------

## 外部入口：完整砸一次（eat 抬手 + smash_left 砸下）。测试也用它。
func smash_once() -> void:
	chart.change(&"eat", true)


## 外部入口：投一次小鬼（fire 抬手 + cannon_fire 后半）。
func fire_once() -> void:
	_thrown = true
	chart.change(&"fire", true)


## 外部入口：回到站立待机（与普通僵尸的 idle 同义）。
func idle() -> void:
	chart.change(&"idle", true)
