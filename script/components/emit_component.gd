class_name EmitComponent
extends ComponentBase

## "有出口、有间隔、出手由动画帧调用"的组件基类（发射 / 生产共用）。
##
## 为什么需要这个基类：「从某个口吐出一个东西，两次之间隔一段时间」是这两类组件
## 唯一真正共享的东西。参考工程 PvZ_HE 没有这一层（它的 ComponentBase 只有
## `alive` 一个字段，Fire / Produce 各自写计时器），所以这里是自己抽的。
##
## ============ 职责划分（改动前先看） ============
##
## 本基类**拥有**（与具体玩法无关）：
##   1. 出口点：`emit_points` 数组、下标解析、越界回退；
##   2. 节奏：`interval` / 每轮随机附加 / 冷却计时 / 首次延迟；
##   3. 「一次出手 = 遍历生效出口」这个循环；
##   4. 按节点名前缀自动收集出口。
##
## 本基类**不拥有**（子类负责）：
##   5. 一次出手具体生成什么 —— 覆写 `_emit_one(at)`；
##   6. 额外的出手条件 —— 例：Fire 要"射程内有目标"，Produce 不要。
##
## 本基类**也不拥有**（调用者负责，这是关键的一条）：
##   7. **什么时候开始新一轮** —— 由状态机在 `state_enter` 里调 `begin_cycle()`。
##      因为"这一轮开始"是玩法语义（进入 attack / produce 状态），不是组件的知识。
##   8. **这一帧要不要真的出手** —— 由动画 method 轨道调 `emit_at()` / `launch()` /
##      `emit()`。组件的冷却和动画的帧各管一头，谁都不替对方做决定。
##
## 由此得到的两个澄清：
##   - 组件不再持有 Timer / Tween 去"到点自己出手"，它只回答 `is_ready()`；
##   - 冷却在 `begin_cycle()`（进入状态）时重置，而不是在出手时重置，
##     这样 `interval` 就是**真正的两次之间的间隔**，不会被动画时长悄悄拉长。
##
## 出口的自动收集按前缀走（`FireMarker*` / `ProduceMarker*`），
## 不再"任意 Marker2D 都收" —— 否则一株既有 Fire 又有 Produce 的植物
## 会把两种口混进同一个下标空间。

@export_group("节奏")
## 两次出手之间的间隔（逻辑秒）。这是**真实间隔**，不是"冷却剩余"。
## **由数据表灌入**（植物的 fire_interval / produce_interval）；0 = 未配置。
@export var interval: float = 0.0
## 每轮间隔的随机附加（0~该值，逻辑秒）。0 = 固定间隔。
## 对齐 Gardendless 的 `*IntervalAdditional`：
## 每轮实际间隔 = `interval + rand() * interval_extra`。
@export var interval_extra: float = 0.0
## 首次出手前的等待，按 interval 的比例（0 = 立刻，1 = 等满一个周期）。
## 只在 `first_delay` / `first_delay_extra` 都为 0 时生效（射手沿用它避免同帧齐射）。
@export var first_delay_ratio: float = 0.0
## 首次出手前的**绝对等待**（逻辑秒）。>0 时优先于 `first_delay_ratio`。
## 对齐 Gardendless `ProduceCountdownStart`（向日葵 5 秒）；由数据表灌入。
@export var first_delay: float = 0.0
## 首次等待的随机附加（0~该值，逻辑秒）。对齐 `ProduceCountdownStartAdditional`。
@export var first_delay_extra: float = 0.0

@export_group("出口")
## 出口点（场景里摆 Marker2D）。**顺序即口位下标**，动画 method 轨道的 args 按它取口。
## 留空则按 `_point_prefix` 自动收集 host 下的同名 Marker2D。
@export var emit_points: Array[Marker2D] = []

## 冷却剩余（秒）。由本基类唯一维护。
var _cooldown: float = 0.0
## 自动收集出口用的名字前缀。子类在 `_init()` 里设。
var _point_prefix: StringName = &""


func _on_bind() -> void:
	if emit_points.is_empty() and _point_prefix != &"":
		for c in host.get_children():
			if c is Marker2D and String(c.name).begins_with(String(_point_prefix)):
				emit_points.append(c)
	# 首次等待：数据给了绝对秒数就按它（+随机附加），否则退回「按 interval 比例」。
	if first_delay > 0.0 or first_delay_extra > 0.0:
		_cooldown = first_delay + _roll_extra(first_delay_extra)
	else:
		_cooldown = interval * first_delay_ratio


func tick(delta: float) -> void:
	if _cooldown <= 0.0:
		return
	# 逻辑速率收口：`host.action_rate()` = 生成抖动(rate) × buff 的逻辑倍率。
	# >1 时冷却走得快，实际周期 = interval / action_rate。
	# 不要在这里再单独乘 buff —— 减速已经包含在 action_rate 里了。
	var r: float = host.action_rate() if host != null else 1.0
	_cooldown = maxf(0.0, _cooldown - delta * r)


# ------------------------------------------------------------------
# 节奏
# ------------------------------------------------------------------

## 冷却是否已经走完（"可以开始新一轮"）。
func is_ready() -> bool:
	return _cooldown <= 0.0


## 立刻结束冷却（叶绿素大招结束时让普攻马上能接上，对应 PvZ2 foodEnd 的 shootCD=0）。
func reset_cooldown() -> void:
	_cooldown = 0.0


## 冷却剩余秒数（调试 / 测试用）。
func cooldown_left() -> float:
	return _cooldown


## 由调用者（状态机的 state_enter）声明"这一轮开始了"，重置冷却。
## 幂等：重复调用只是把冷却重新推满，不会产生副作用。
##
## 每轮都重新掷一次随机附加（对齐 Gardendless 的 `interval + rand*Additional`），
## 所以同一株植物的相邻两轮间隔不会完全相同。
## 注意：运行期改 `interval` **不会**影响已经开始的那一轮冷却 ——
## 想让它立刻按新值生效（比如测试里把产出静音），改完 interval 要再调一次本方法。
func begin_cycle() -> void:
	_cooldown = interval + _roll_extra(interval_extra)


## 掷 0~extra 的逻辑秒；extra <= 0 返回 0（不消耗随机数）。
func _roll_extra(extra: float) -> float:
	return randf() * extra if extra > 0.0 else 0.0


# ------------------------------------------------------------------
# 出口
# ------------------------------------------------------------------

## 口数：摆了 N 个就是 N 个；没摆视为 1 个"虚拟口"（身体中部）。
func point_count() -> int:
	return emit_points.size() if not emit_points.is_empty() else 1


## 第 i 个口的世界坐标。越界或没摆口时退回身体中部。
func point_position(index: int = 0) -> Vector2:
	if index >= 0 and index < emit_points.size() and emit_points[index] != null:
		return emit_points[index].global_position
	return host.global_position + Vector2(0.0, -host.body_height() * 0.5)


# ------------------------------------------------------------------
# 出手
# ------------------------------------------------------------------

## 出手。由动画 method 轨道调用；也可被状态机 / 测试直接调。
##   point_index = -1：遍历所有口，每个口各出手一次
##   point_index >= 0：只出指定口（越界则不做事）
## 注意：**不动冷却**。冷却由 `begin_cycle()` 负责，两者刻意分开。
func emit_at(point_index: int = -1) -> void:
	if host == null or host.ctx == null:
		return
	if point_index >= 0:
		if point_index < point_count():
			_emit_one(point_position(point_index))
		return
	for i in point_count():
		_emit_one(point_position(i))


## 子类实现：在某个世界坐标真正生成东西（投射物 / 阳光 / 其它）。
func _emit_one(_at: Vector2) -> void:
	pass
