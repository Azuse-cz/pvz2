class_name BuffComponent
extends ComponentBase

## 增益/减益容器。
##
## 参考项目的 buff 是“发给角色的一组信号 + 到处 if buff.BuffHas("RedHeat")”，
## 判断散落在 Instance、Plant、Zombie 各处。
##
## 这里把 buff 收敛成纯数据 + 明确的查询接口：
##   - move_multiplier()      → 表观速率（动画 + 位移），减速/冰冻走这条
##   - logic_multiplier()     → 逻辑节奏（开火 / 产出冷却）
##   - incoming_multiplier()  → 受到伤害的倍率
## 实体只问这三个问题，不关心具体是哪个 buff。
##
## **谁读这些倍率**：只有两个口子，业务代码不要绕过它们去乘：
##   `EntityBase.motion_rate()`  = 1 × move_multiplier()
##   `EntityBase.action_rate()`  = rate × logic_multiplier()
## 也就是说：加一个"减速"不需要改任何单位，调 `apply_slow()` 就够了。

class Buff extends RefCounted:
	var id: StringName = &""
	var duration: float = 0.0
	var remaining: float = 0.0
	var move_mult: float = 1.0
	var logic_mult: float = 1.0
	var incoming_mult: float = 1.0

	func expired() -> bool:
		return remaining <= 0.0

var _buffs: Dictionary[StringName, Buff] = {}


func _init() -> void:
	component_id = &"buff"


func _on_bind() -> void:
	# 默认无 buff 时不参与 tick，省掉一次空循环。
	enabled = false


## 添加/刷新一个 buff。duration <= 0 表示永久。
func apply(id: StringName, duration: float = 0.0, p_move_mult: float = 1.0,
		p_incoming_mult: float = 1.0, p_logic_mult: float = 1.0) -> void:
	var b: Buff = _buffs.get(id)
	if b == null:
		b = Buff.new()
		b.id = id
		_buffs[id] = b
	b.duration = duration
	b.remaining = duration
	b.move_mult = p_move_mult
	b.logic_mult = p_logic_mult
	b.incoming_mult = p_incoming_mult
	enabled = true


## 减速（冰冻 / 泥浆 / 蛛网都是这一条）。
## `factor` 是**乘上去的倍率**：0.5 = 半速、0.25 = 四分之一速、0 = 完全定住。
## 位移、动画、啃咬 DPS 一起吃（都走 motion_rate）；开火/产出冷却也跟着慢（logic_rate）。
## 同一个 id 再调一次就是刷新时长，不会叠加成 0.25。
func apply_slow(factor: float = 0.5, duration: float = 0.0, id: StringName = &"slow") -> void:
	var f := clampf(factor, 0.0, 4.0)
	apply(id, duration, f, 1.0, f)


## 定住（黄油 / 冰冻子弹的"停下"档）：位移与动作全停，时长到点自动恢复。
func apply_freeze(duration: float = 1.0, id: StringName = &"frozen") -> void:
	apply(id, duration, 0.0, 1.0, 0.0)


## 冰冻减速（寒冰豌豆 / 冰卷心菜命中后挂的 buff）。
## 用**独立的 `chill` id**，而不是走 `apply_slow` 的默认 id：
## 视觉层靠"有没有 chill buff"决定要不要把单位染蓝（PvZ_HE 的 iceSpeedDown shader 同思路）。
## 重复命中按 PvZ_HE 的 Refresh 语义取**较长者**，不会因为连续命中变成永久。
func apply_chill(duration: float = 10.0, move_mult: float = 0.5) -> void:
	var b: Buff = _buffs.get(&"chill")
	var remain: float = duration
	if b != null and b.duration > 0.0:
		remain = maxf(b.remaining, duration)
	apply(&"chill", remain, clampf(move_mult, 0.0, 4.0), 1.0, clampf(move_mult, 0.0, 4.0))


func remove(id: StringName) -> void:
	_buffs.erase(id)
	if _buffs.is_empty():
		enabled = false


func has(id: StringName) -> bool:
	return _buffs.has(id)


func tick(delta: float) -> void:
	var expired: Array[StringName] = []
	for id in _buffs.keys():
		var b: Buff = _buffs[id]
		if b.duration <= 0.0:
			continue
		b.remaining -= delta
		if b.remaining <= 0.0:
			expired.append(id)
	for id in expired:
		_buffs.erase(id)
	if _buffs.is_empty():
		enabled = false


## 表观速率倍率（动画 + 位移）。
##
## **同类不叠加**：冰冻（`chill`）和减速（`slow`）是两个不同的 id，
## 以前对所有 buff 连乘 —— 两者并存就是 0.5 × 0.5 = 0.25 倍，僵尸几乎定住。
## 原版是"最强制约"：减速取最小、加速取最大，两类各自只有一个生效，再相乘。
##
## **空表快路**：`move_multiplier()` 每单位每 tick 至少被问两次（状态机时钟一次、
## 视觉层表观倍率一次）。原来即使一个 buff 都没有，也要构造一个 lambda `Callable`
## 再 `_buffs.values()` 拷贝一次数组 —— 实测 0.75µs/次（零 buff 情况下纯属浪费）。
## 绝大多数单位常态就是无 buff，这里直接短路。
func move_multiplier() -> float:
	if _buffs.is_empty():
		return 1.0
	var slow := 1.0
	var fast := 1.0
	for b in _buffs.values():
		var v: float = float(b.move_mult)
		if v < 1.0:
			slow = minf(slow, v)
		else:
			fast = maxf(fast, v)
	return slow * fast


## 逻辑节奏倍率（开火 / 产出冷却推进）。减速时和生产节奏一起慢，叠加规则同上。
func logic_multiplier() -> float:
	if _buffs.is_empty():
		return 1.0
	var slow := 1.0
	var fast := 1.0
	for b in _buffs.values():
		var v: float = float(b.logic_mult)
		if v < 1.0:
			slow = minf(slow, v)
		else:
			fast = maxf(fast, v)
	return slow * fast


func incoming_multiplier() -> float:
	if _buffs.is_empty():
		return 1.0
	var m := 1.0
	for b in _buffs.values():
		m *= b.incoming_mult
	return m


func describe() -> String:
	var out: PackedStringArray = []
	for b in _buffs.values():
		out.append("%s(%.1fs)" % [b.id, b.remaining])
	return ", ".join(out)
