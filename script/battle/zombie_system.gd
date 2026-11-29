class_name ZombieSystem
extends RefCounted

## 集中式僵尸执行路径（T22 原型，**默认走原组件分发**）。
##
## 目的：量出"取消通用组件分发"本身值多少，而不是它的存储形式值多少。
## 上一阶段（T44）已经证明：**操作码 + 类型化强制转换更慢 9~13%**，
## 因为 GDScript 的 `match` + `as` 比引擎自身的动态方法派发还贵。
## 所以这里换一个前提：**类型化引用在登记时一次性缓存**（`CharacterBase.visual` /
## `ZombieBase.move` / `CharacterBase.buffs` 本来就是强类型字段），热路径上
## **没有强制转换、没有字典查找、没有 match**，只有按原顺序的三次直调 + `_on_tick`。
##
## 顺序契约（与 `EntityBase.tick` 完全一致，见 T20 时序表）：
##   visual → buff（默认 disabled，跳过）→ move → `_on_tick`（状态机）
## 也就是说本类**只替换"谁来遍历/谁来判断 enabled"，不改变任何一步的先后关系**。
##
## 安全边界：
## - 只在 `mode == MODE_ENTITY_MAJOR` 且**名单与注册表数量一致**时接管；
##   数量不一致（名单未同步）立刻退回 `ctx._tick_kind()` 原路径，不会两边都跑。
## - 执行记录里出现 `visual/buff/move` 之外的组件（特殊僵尸）时，该单位
##   **逐个退回** `EntityBase.tick()`，因此特殊行为不受影响。
## - `alive` / `is_removed` / `enabled` 的判断语义与原路径逐一对应。
## - 本 tick 新增的僵尸不进本 tick（先取 count 再循环，与桶遍历语义一致）。

const MODE_COMPONENT := 0
## 集中直调：名单内遍历，按缓存引用直调。
const MODE_ENTITY_MAJOR := 1

## 生产默认：原组件分发（`ctx._tick_kind`）。
static var mode: int = MODE_COMPONENT

var _ctx: BattleContext = null
var _roster: ZombieRoster = null

## 诊断：上一 tick 直调 / 退回的僵尸数。
var fast_last: int = 0
var slow_last: int = 0


func setup(ctx: BattleContext, roster: ZombieRoster) -> void:
	_ctx = ctx
	_roster = roster


## 名单与注册表是否一致（不一致就退回原路径，绝不两边都跑）。
func in_sync() -> bool:
	if _ctx == null or _roster == null or _ctx.registry == null:
		return false
	return _roster.count == _ctx.registry.count_kind(GameEnums.KIND_ZOMBIE)


func active() -> bool:
	return mode == MODE_ENTITY_MAJOR and in_sync()


func tick(delta: float) -> void:
	if not active():
		return
	PerfProbe.begin(&"zombie")
	var units := _roster.entities()
	var n: int = _roster.count
	var fast := 0
	var slow := 0
	for i in n:
		var z: ZombieBase = units[i]
		if z == null:
			continue
		if not z.alive or z.is_removed:
			continue
		if not z.em_fast:
			# 特殊僵尸（执行记录里有别的组件）：走完整通用路径，语义零改动。
			z.tick(delta)
			slow += 1
			continue
		var v: VisualComponent = z.visual
		if v != null and v.enabled:
			v.tick(delta)
		var b: BuffComponent = z.buffs
		if b != null and b.enabled:
			b.tick(delta)
		var m: MoveComponent = z.move
		if m != null and m.enabled:
			m.tick(delta)
		z._on_tick(delta)
		fast += 1
	PerfProbe.end()
	fast_last = fast
	slow_last = slow
