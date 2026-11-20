class_name LevelModuleRunner
extends Node

## 关卡模块运行器：按 `LevelDefinition.modules` 实例化常驻模块。
##
## 归属：`battle.gd` 在 ctx.setup 之后创建，挂在战斗根下，并把引用交给
## `BattleContext.level_modules` —— tick / reset 都跟随战斗时钟，
## 暂停、倍速、重开不需要模块自己操心。
##
## 与 `LevelEventRunner` 同构，区别是事件按时间轴触发、模块在关卡加载时
## 一次性启用。模块实现不读场景节点，所以"关卡启用哪些系统"只由关卡 JSON 决定。

## 战斗上下文（模块通过它生成阳光 / 查询状态）。
var ctx: BattleContext = null

## 关卡启用的模块条目（按 JSON 顺序，也是 tick 顺序）。
var _entries: Array[LevelModuleEntry] = []
## 已实例化的模块（按启用顺序）。
var _modules: Array[LevelModule] = []
## id → 模块（战斗侧按 id 查询参数，如 seed_bank.max_pick）。
var _by_id: Dictionary[StringName, LevelModule] = {}


## battle 在 ctx.setup 之后调用。entries 是关卡局部记录，这里拷一份。
func setup(p_ctx: BattleContext, entries: Array[LevelModuleEntry]) -> void:
	ctx = p_ctx
	_entries.clear()
	_entries.assign(entries)
	_clear_modules()
	for entry in _entries:
		_spawn(entry)


## 由 BattleContext 按逻辑帧驱动（dt 已含暂停 / 倍速）。
func tick(dt: float) -> void:
	for module in _modules:
		if is_instance_valid(module):
			module.tick(dt)


## 重开：让模块把自己的计时 / 状态归零（实体回收由 ctx 负责）。
func reset() -> void:
	for module in _modules:
		if is_instance_valid(module):
			module.reset()


## battle 推进到新的一波时调用（同一波只调一次）。
func on_wave_started(wave_number: int, is_flag_wave: bool, is_last_flag_wave: bool) -> void:
	for module in _modules:
		if is_instance_valid(module):
			module.on_wave_started(wave_number, is_flag_wave, is_last_flag_wave)


func has_module(id: StringName) -> bool:
	return _by_id.has(id)


func get_module(id: StringName) -> LevelModule:
	return _by_id.get(id)


func count() -> int:
	return _modules.size()


func module_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	out.assign(_by_id.keys())
	return out


# ------------------------------------------------------------------
# 内部
# ------------------------------------------------------------------

func _spawn(entry: LevelModuleEntry) -> void:
	if entry == null or entry.module_id == &"":
		return
	if _by_id.has(entry.module_id):
		push_error("关卡模块重复启用：%s" % entry.module_id)
		return
	var definition: LevelModuleDefinition = GameData.get_module(entry.module_id)
	if definition == null or definition.module_script == null:
		push_error("关卡模块 %s 没有实现脚本（检查 data/modules/modules_all.gd）" % entry.module_id)
		return
	var raw: Variant = definition.module_script.new()
	var module := raw as LevelModule
	if module == null:
		push_error("关卡模块 %s 的脚本根类不是 LevelModule" % entry.module_id)
		return
	module.name = "Module_%s" % String(entry.module_id)
	add_child(module)
	module.setup(ctx, definition, entry)
	module.start()
	_modules.append(module)
	_by_id[entry.module_id] = module


func _clear_modules() -> void:
	for module in _modules:
		if is_instance_valid(module):
			module.finish()
			module.queue_free()
	_modules.clear()
	_by_id.clear()
