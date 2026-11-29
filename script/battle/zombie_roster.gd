class_name ZombieRoster
extends RefCounted

## 僵尸影子名单（T21）：注册表的**紧凑只读镜像**，不接管任何玩法逻辑。
##
## 为什么要有它：
## `EntityRegistry` 按 kind 分桶、按行分桶，桶里是 `Array`（无类型、含植物/投射物），
## 而且 `of_kind()` 每次都 `duplicate()` 一份。集中调度（`ZombieSystem`）想按
## "紧凑下标"遍历僵尸，就必须有一份**连续、无 null、无类型丢失**的名单。
##
## 所有权（**这是本文件最重要的一段**）：
## - 玩法的唯一权威仍是 `EntityRegistry` + 实体自身字段；本名单只回答"现在有哪些僵尸、在第几号槽"。
## - 名单里的元素是 `ZombieBase` 引用，**不复制任何字段**（血量/位置/状态都不在这里）。
##   因此不存在"两份可写玩法状态"。
## - 生命周期由 `BattleContext` 持有；`registry.on_add/on_remove` 是唯一同步入口，
##   所以"出生后立刻同步"与"帧末移除后完全一致"都是结构性成立的，不靠轮询。
##
## 存储与身份：
## - `_units` 紧凑（0..count-1），删除用 **swap-remove**（O(1)），
##   被搬到空位的那只僵尸的反向索引当场更新。
## - 实体身份用 **Handle = (generation << 20) | slot**，`generation` 在**槽位换住户**时自增
##   （swap-remove 搬入、以及复用槽位追加）。旧 Handle 因此永远不会指向新单位。
## - 反向索引是 `instance_id -> slot` 的 Dictionary，**只在出生 / 移除时写**，
##   热路径（每 tick 遍历）不查字典、不拼字符串、不复制数组。
##
## 已知限制：
## - swap-remove 会让**被搬动的那只**换 Handle。不要把 Handle 当长期主键持久化
##   （当前阶段它只服务于名单自检与将来的外部句柄实验）。
## - 僵尸不是对象池对象（只有投射物进池），所以"池复用继承旧身份"这条在这里表现为
##   "槽位 ordinal 被复用"，由 generation 覆盖。

## Handle 里槽位占低 20 位（100 万槽上限，远超本项目规模），高位是 generation。
const SLOT_BITS := 20
const SLOT_MASK := (1 << SLOT_BITS) - 1

## slot -> 僵尸（紧凑，index == slot）
var _units: Array[ZombieBase] = []
## slot -> 该槽当前住户的 generation（长度 = 历史最高水位，只增不减）
var _gen: PackedInt32Array = PackedInt32Array()
## slot -> 当前住户的 Handle（与 _gen 同长）
var _handle: PackedInt64Array = PackedInt64Array()
## instance_id -> slot
var _slot_of: Dictionary = {}

## 当前名单长度（== `_units.size()`）。
var count: int = 0
## 历史最高并发数（诊断 / 预分配参考）。
var peak: int = 0

## 诊断计数：只增，供自检工具核对"没有漏同步"。
var added_total: int = 0
var removed_total: int = 0


## 登记一只僵尸。已登记则返回原 Handle（幂等）。
func add(z: ZombieBase) -> int:
	if z == null:
		return 0
	var iid: int = z.get_instance_id()
	var known: int = int(_slot_of.get(iid, -1))
	if known >= 0 and known < count and _units[known] == z:
		return _handle[known]
	var slot: int = count
	if slot < _gen.size():
		# 复用历史槽位：换住户 → 旧 Handle 立即失效。
		_gen[slot] = _gen[slot] + 1
		_handle[slot] = _make_handle(slot, _gen[slot])
	else:
		_gen.append(1)
		_handle.append(_make_handle(slot, 1))
	_units.append(z)
	count += 1
	_slot_of[iid] = slot
	added_total += 1
	if count > peak:
		peak = count
	return _handle[slot]


## 注销（swap-remove）。未登记返回 false。
func remove(z: ZombieBase) -> bool:
	if z == null:
		return false
	var iid: int = z.get_instance_id()
	var slot: int = int(_slot_of.get(iid, -1))
	if slot < 0 or slot >= count or _units[slot] != z:
		return false
	_slot_of.erase(iid)
	var last: int = count - 1
	if slot != last:
		var moved: ZombieBase = _units[last]
		_units[slot] = moved
		_slot_of[moved.get_instance_id()] = slot
		# 搬进槽位 = 换住户：generation 自增，被搬动的那只重发 Handle。
		_gen[slot] = _gen[slot] + 1
		_handle[slot] = _make_handle(slot, _gen[slot])
	_units.resize(last)
	count = last
	removed_total += 1
	return true


func clear() -> void:
	_units.clear()
	_gen.clear()
	_handle.clear()
	_slot_of.clear()
	count = 0


## 紧凑名单本体。**只读**：调用方不得修改、不得持有跨帧引用。
func entities() -> Array[ZombieBase]:
	return _units


func entity_of(slot: int) -> ZombieBase:
	if slot < 0 or slot >= count:
		return null
	return _units[slot]


func slot_of(z: ZombieBase) -> int:
	if z == null:
		return -1
	var slot: int = int(_slot_of.get(z.get_instance_id(), -1))
	if slot < 0 or slot >= count or _units[slot] != z:
		return -1
	return slot


func handle_of(z: ZombieBase) -> int:
	var slot := slot_of(z)
	return 0 if slot < 0 else _handle[slot]


func generation_of(slot: int) -> int:
	if slot < 0 or slot >= count:
		return 0
	return _gen[slot]


## Handle 是否仍然指向同一个住户（旧 Handle 在单位被移除 / 槽位被复用后失效）。
func is_handle_valid(handle: int) -> bool:
	var slot: int = handle & SLOT_MASK
	if slot < 0 or slot >= count:
		return false
	return _handle[slot] == handle


func entity_of_handle(handle: int) -> ZombieBase:
	if not is_handle_valid(handle):
		return null
	return _units[handle & SLOT_MASK]


func _make_handle(slot: int, gen: int) -> int:
	return (int(gen) << SLOT_BITS) | int(slot)
