class_name LevelModule
extends Node

## 关卡模块基类：整局常驻、由关卡数据启用的玩法系统。
##
## 生命周期（由 `LevelModuleRunner` 驱动，模块自己不开计时器）：
##   setup(ctx, definition, entry) → start() → tick(dt)… → reset() / finish()
## 暂停 / 倍速统一跟随战斗时钟；重开由 ctx.reset() 调 reset()。
##
## 与 `LevelEvent` 的分工：
##   - 事件是一次性玩法（沙尘暴），到点实例化、结束回收；
##   - 模块是常驻系统（天降阳光、种子库、小推车开关），关卡加载时实例化一次。
##
## **模块只从关卡数据拿参数**（`params`），不去场景里找节点；
## 默认值只写在 `script/data/modules/modules_all.gd`，脚本里只允许 0 / 空兜底。

## 本场战斗的上下文（Runner 注入）。
var ctx: BattleContext = null
## 模块定义（实现脚本 / 默认参数）。
var definition: LevelModuleDefinition = null
## 本关的启用条目（覆盖参数）。
var entry: LevelModuleEntry = null
## 合并后的参数（定义默认值 + 关卡覆盖）。
var params: Dictionary = {}
## 是否已结束（Runner 不再 tick）。
var finished: bool = false


## 由 Runner 在 add_child 之后调用（@onready 已就绪）。
func setup(p_ctx: BattleContext, p_definition: LevelModuleDefinition,
		p_entry: LevelModuleEntry) -> void:
	ctx = p_ctx
	definition = p_definition
	entry = p_entry
	params = {}
	if definition != null:
		params.merge(definition.params, true)
	if entry != null:
		params.merge(entry.params, true)
	_on_setup()


func start() -> void:
	finished = false
	_on_start()


## 由 Runner 按逻辑帧驱动（dt 已含暂停 / 倍速）。
func tick(dt: float) -> void:
	if finished:
		return
	_on_tick(dt)


## 战斗推进到新的一波时由 Runner 调用（波内多条出场只触发一次）。
## `wave_number` 1 起；`is_flag_wave` / `is_last_flag_wave` 由关卡数据算好。
func on_wave_started(wave_number: int, is_flag_wave: bool, is_last_flag_wave: bool) -> void:
	if finished:
		return
	_on_wave_started(wave_number, is_flag_wave, is_last_flag_wave)


## 重开 / 换关：把模块自己的计时 / 状态归零（由 ctx.reset 统一调用）。
func reset() -> void:
	_on_reset()


func finish() -> void:
	if finished:
		return
	finished = true
	_on_finish()


# ------------------------------------------------------------------
# 子类钩子
# ------------------------------------------------------------------

func _on_setup() -> void:
	pass


func _on_start() -> void:
	pass


func _on_tick(_dt: float) -> void:
	pass


func _on_wave_started(_wave_number: int, _is_flag_wave: bool, _is_last_flag_wave: bool) -> void:
	pass


func _on_reset() -> void:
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


func param_stringname_array(key: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	var v: Variant = params.get(key)
	if v is Array:
		for raw in v:
			var text: String = str(raw)
			if not text.is_empty():
				out.append(StringName(text))
	return out
