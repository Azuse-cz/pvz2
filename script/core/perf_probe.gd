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
