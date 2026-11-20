class_name LevelEvent
extends Node2D

## 关卡事件基类：**独立于世界 / 背景的可复用玩法**。
##
## 一个事件 = 一个独立场景 + 一份参数表：
##   - 数据：`LevelEventDefinition`（id / scene / 默认 params）；
##   - 调用：`LevelDefinition.events`（[事件 id, 触发秒, 覆盖参数]）；
##   - 运行时：`LevelEventRunner` 到点实例化、按 `ctx.clock` 统一 tick。
##
## 生命周期：
##   setup() → start() → tick(dt)… → finish()
## 子类只实现 `_on_start` / `_on_tick` / `_on_finish`，不要自己开计时器：
## 暂停 / 倍速必须跟随战斗时钟（见 AGENTS 的帧序约定）。
##
## 参数读取走 param_*，默认值只写在 `script/data/events/events_all.gd`，
## 这里只传 0 / 空作兜底。

## 本场战斗的上下文（Runner 注入）。
var ctx: BattleContext = null
## 事件定义（scene / 默认参数）。
var definition: LevelEventDefinition = null
## 本次调用（触发时间 / 覆盖参数）。
var entry: LevelEventEntry = null
## 合并后的参数（定义默认值 + 关卡覆盖）。
var params: Dictionary = {}
## 有效时长（秒；0 = 不自动结束）。
var duration: float = 0.0
## 事件已运行时间（逻辑秒）。
var elapsed: float = 0.0
## 是否已结束（Runner 据此回收节点）。
var finished: bool = false
## 是否阻塞胜利判定（默认 true）。限时事件结束后自然解除；
## 常驻演出类事件请在数据里显式写 `blocks_victory: false`，否则永远等不到胜利。
var blocks_victory: bool = true


## 由 Runner 在 add_child 之后调用（@onready 已就绪）。
func setup(p_ctx: BattleContext, p_definition: LevelEventDefinition,
		p_entry: LevelEventEntry) -> void:
	ctx = p_ctx
	definition = p_definition
	entry = p_entry
	params = {}
	if definition != null:
		params.merge(definition.params, true)
	if entry != null:
		params.merge(entry.params, true)
	duration = param_float(&"duration", 0.0)
	blocks_victory = param_bool(&"blocks_victory", true)


func start() -> void:
	elapsed = 0.0
	finished = false
	_on_start()


func tick(dt: float) -> void:
	if finished:
		return
	elapsed += dt
	_on_tick(dt)
	if not finished and duration > 0.0 and elapsed >= duration:
		finish()


func finish() -> void:
	if finished:
		return
	finished = true
	_on_finish()


# ------------------------------------------------------------------
# 子类钩子
# ------------------------------------------------------------------

func _on_start() -> void:
	pass


func _on_tick(_dt: float) -> void:
	pass


func _on_finish() -> void:
	pass


# ------------------------------------------------------------------
# 参数读取（显式类型，避免 Variant 推断）
# ------------------------------------------------------------------

func param_float(key: StringName, fallback: float = 0.0) -> float:
	var v: Variant = params.get(key)
	if v == null:
		return fallback
	return float(v)


func param_int(key: StringName, fallback: int = 0) -> int:
	var v: Variant = params.get(key)
	if v == null:
		return fallback
	return int(v)


func param_bool(key: StringName, fallback: bool = false) -> bool:
	var v: Variant = params.get(key)
	if v == null:
		return fallback
	return bool(v)


func param_string(key: StringName, fallback: String = "") -> String:
	var v: Variant = params.get(key)
	if v == null:
		return fallback
	return str(v)


func param_stringname(key: StringName, fallback: StringName = &"") -> StringName:
	var v: Variant = params.get(key)
	if v == null:
		return fallback
	return StringName(str(v))
