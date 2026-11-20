class_name LevelEventRunner
extends Node2D

## 关卡事件运行器：按 `LevelDefinition.events` 的时间轴实例化事件场景。
##
## 归属：`battle.gd` 在 ctx.setup 之后创建，挂在战斗根下，并把引用交给
## `BattleContext.level_events` —— tick / reset 都跟随战斗时钟，
## 暂停、倍速、重开不需要事件自己操心。
##
## 事件实现不绑定世界 / 背景：Runner 只认 `LevelEventDefinition.scene` 与
## `LevelEventEntry`，同一个事件可以在任意关卡、任意舞台复用。

## 战斗上下文（事件通过它生成僵尸 / 写日志）。
var ctx: BattleContext = null

## 关卡事件表（按 at 升序，setup 时拷一份）。
var _entries: Array[LevelEventEntry] = []
## 下一条待触发的下标。
var _next: int = 0
## 正在运行的事件。
var _active: Array[LevelEvent] = []


## battle 在 ctx.setup 之后调用。entries 是关卡局部记录，这里拷一份再排序。
func setup(p_ctx: BattleContext, entries: Array[LevelEventEntry]) -> void:
	ctx = p_ctx
	_entries.clear()
	_entries.assign(entries)
	_entries.sort_custom(func(a: LevelEventEntry, b: LevelEventEntry) -> bool:
		return a.at < b.at)
	reset()


## 重开 / 换关：清掉活动事件并把时间轴归零（由 ctx.reset 统一调用）。
func reset() -> void:
	for ev in _active:
		if is_instance_valid(ev):
			ev.finish()
			ev.queue_free()
	_active.clear()
	_next = 0


## 由 BattleContext 按逻辑帧驱动（dt 已含暂停 / 倍速）。
func tick(dt: float) -> void:
	if ctx == null or ctx.clock == null or dt <= 0.0:
		return

	var t: float = ctx.clock.time
	while _next < _entries.size() and t >= _entries[_next].at:
		_spawn(_entries[_next])
		_next += 1

	var i: int = _active.size() - 1
	while i >= 0:
		var ev: LevelEvent = _active[i]
		if not is_instance_valid(ev):
			_active.remove_at(i)
		else:
			ev.tick(dt)
			if ev.finished:
				_active.remove_at(i)
				ev.queue_free()
		i -= 1


## 实例化事件场景并注入参数；根节点不是 LevelEvent 时直接报错丢弃。
func _spawn(entry: LevelEventEntry) -> void:
	if entry == null:
		return
	var definition: LevelEventDefinition = GameData.get_event(entry.event_id)
	if definition == null or definition.scene == null:
		return
	var node: Node = definition.scene.instantiate()
	var ev: LevelEvent = node as LevelEvent
	if ev == null:
		push_error("事件 %s 的场景根节点不是 LevelEvent：%s" % [
			entry.event_id, definition.scene.resource_path
		])
		node.queue_free()
		return
	add_child(ev)
	ev.setup(ctx, definition, entry)
	ev.start()
	_active.append(ev)


## 活动事件数（测试 / 调试用）。
func active_count() -> int:
	return _active.size()


## 时间轴总条数（测试 / 调试用）。
func total_count() -> int:
	return _entries.size()


## 胜利判定用：还有未触发的事件，或正在运行且声明会阻塞胜利的事件。
func blocks_victory() -> bool:
	if _next < _entries.size():
		return true
	for ev in _active:
		if is_instance_valid(ev) and ev.blocks_victory:
			return true
	return false
