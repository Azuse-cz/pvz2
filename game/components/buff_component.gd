class_name BuffComponent
extends ComponentBase

## 增益/减益容器。
##
## 参考项目的 buff 是“发给角色的一组信号 + 到处 if buff.BuffHas("RedHeat")”，
## 判断散落在 Instance、Plant、Zombie 各处。
##
## 这里把 buff 收敛成纯数据 + 明确的查询接口：
##   - move_multiplier() / damage_multiplier() / modify_incoming()
##   - 实体/伤害系统只问这几个问题，不关心具体是哪个 buff

class Buff extends RefCounted:
	var id: StringName = &""
	var duration: float = 0.0
	var remaining: float = 0.0
	var move_mult: float = 1.0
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
func apply(id: StringName, duration: float = 0.0, p_move_mult: float = 1.0, p_incoming_mult: float = 1.0) -> void:
	var b: Buff = _buffs.get(id)
	if b == null:
		b = Buff.new()
		b.id = id
		_buffs[id] = b
	b.duration = duration
	b.remaining = duration
	b.move_mult = p_move_mult
	b.incoming_mult = p_incoming_mult
	enabled = true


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


func move_multiplier() -> float:
	var m := 1.0
	for b in _buffs.values():
		m *= b.move_mult
	return m


func incoming_multiplier() -> float:
	var m := 1.0
	for b in _buffs.values():
		m *= b.incoming_mult
	return m


func describe() -> String:
	var out: PackedStringArray = []
	for b in _buffs.values():
		out.append("%s(%.1fs)" % [b.id, b.remaining])
	return ", ".join(out)
