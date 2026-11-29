class_name PerfProbe
extends RefCounted

## 开发期分段计时（**默认关闭**，对正常运行零影响）。
##
## 用途：排查"一场战斗里 100+ 单位时帧时间花在哪"。开启方式（只给压测脚本用）：
##
##     PerfProbe.enabled = true
##
## 采样点是 few 个**每帧一次**的粗粒度阶段 + 少量每单位一次的细粒度阶段，
## 全部用 `Time.get_ticks_usec()` 差值累计。不要拿它当火焰图：
## 它只回答"哪一段占得多"，精确到函数是需要 profiler 的事，而正式版没有 profiler。
##
## 约定：
## - `begin` / `end` 必须成对（栈式嵌套，允许交叉调用其它 section）；
## - 统计是**包含式**（父段含子段），报告时按名字看占比，别把父子相加；
## - `snapshot()` 取走并清空本帧累计，由采样脚本每帧调一次。

static var enabled: bool = false

## name -> 累计微秒
static var _sum: Dictionary = {}
## name -> 调用次数
static var _cnt: Dictionary = {}
## 栈：[name, start_usec] 对。用两个平行数组避免每个 begin/end 都分配小数组。
static var _stack_name: Array = []
static var _stack_at: PackedInt64Array = PackedInt64Array()


static func begin(section: StringName) -> void:
	if not enabled:
		return
	_stack_name.append(section)
	_stack_at.append(Time.get_ticks_usec())


static func end() -> void:
	if not enabled or _stack_name.is_empty():
		return
	var section: StringName = _stack_name.pop_back()
	var at: int = _stack_at[_stack_at.size() - 1]
	_stack_at.resize(_stack_at.size() - 1)
	var key := String(section)
	_sum[key] = int(_sum.get(key, 0)) + (Time.get_ticks_usec() - at)
	_cnt[key] = int(_cnt.get(key, 0)) + 1


## 取走本帧累计：返回 {name: [usec, calls]}，并清零。
static func snapshot() -> Dictionary:
	var out := {}
	for k in _sum.keys():
		out[k] = [_sum[k], _cnt.get(k, 0)]
	_sum.clear()
	_cnt.clear()
	_stack_name.clear()
	_stack_at.clear()
	return out


static func reset() -> void:
	_sum.clear()
	_cnt.clear()
	_stack_name.clear()
	_stack_at.clear()


# ------------------------------------------------------------------
# 组件级剖析（T42）：按 `component_id` 分桶累计**单个组件 tick 的函数体成本**
# ------------------------------------------------------------------
#
# 与上面的分段计时分开：
# - 分段计时是"包含式段落"，按名字走 Dictionary；
# - 这里是"每组件每 tick 一次"的最细粒度，键在**登记时**解析成整数槽位，
#   热路径只做 `PackedInt64Array[slot] += usec`，不拼字符串、不查字典。
#
# 默认关闭。关闭时生产路径只多一次 `static bool` 读（见 `EntityBase.tick`）。
# 打开后计时器自身有开销，报告必须给出"空组件（Health）"的 µs/次作为下限，
# 并从其它组件的读数里扣掉它，否则会把计时器成本当组件逻辑（见 T42 报告）。

static var comp_profiling: bool = false
static var _comp_index: Dictionary = {}
static var _comp_names: PackedStringArray = PackedStringArray()
static var _comp_us: PackedInt64Array = PackedInt64Array()
static var _comp_calls: PackedInt64Array = PackedInt64Array()
static var _comp_skips: PackedInt64Array = PackedInt64Array()


## 组件 id → 整数槽位。**只在组件首次被计时时调用**（每个组件实例一次），
## 不在热路径的每 tick 路径上。
static func comp_slot(id: StringName) -> int:
	var idx: int = int(_comp_index.get(id, -1))
	if idx >= 0:
		return idx
	idx = _comp_names.size()
	_comp_index[id] = idx
	_comp_names.append(String(id))
	_comp_us.append(0)
	_comp_calls.append(0)
	_comp_skips.append(0)
	return idx


## 记一次组件 tick 的耗时。`usec` 由调用方用 `Time.get_ticks_usec()` 差值给出。
static func comp_add(slot: int, usec: int) -> void:
	_comp_us[slot] = _comp_us[slot] + usec
	_comp_calls[slot] = _comp_calls[slot] + 1


## 记一次"组件存在但 enabled=false，未执行 tick"。
static func comp_skip(slot: int) -> void:
	_comp_skips[slot] = _comp_skips[slot] + 1


## 返回 {component_id: [usec, calls, skips]}，不清零。
static func comp_snapshot() -> Dictionary:
	var out := {}
	for i in _comp_names.size():
		out[_comp_names[i]] = [_comp_us[i], _comp_calls[i], _comp_skips[i]]
	return out


static func comp_reset() -> void:
	for i in _comp_us.size():
		_comp_us[i] = 0
		_comp_calls[i] = 0
		_comp_skips[i] = 0
