extends Node

## 全局服务定位器（autoload 名：Services）。
##
## 目的不是“再造一堆单例”，而是把真正的全局依赖收敛到**一处显式注册**：
##   - 注册和获取都带 StringName key，拼错会在这一个文件里被集中发现；
##   - 服务以 Object 形式存放，替换实现（测试替身、空实现）只改注册处；
##   - 想审计“谁依赖了全局”，只需要看这一个文件的 register 列表。
##
## 纪律（见 docs/架构设计说明.md）：
##   1. 只放**跨场景存活**的东西：设置、存档、音频、平台能力。
##   2. 战斗内的东西（BattleContext、实体、棋盘）不要放进来，由场景显式注入。
##   3. 禁止在 _ready 里靠 Services 互相取服务形成隐式依赖环，
##      取服务要么在 setup() 里显式传入，要么在真正用到时再取。

var _services: Dictionary[StringName, Object] = {}


func register(id: StringName, service: Object) -> void:
	assert(service != null, "不能注册空服务：%s" % id)
	if _services.has(id):
		push_warning("服务 %s 被重复注册，后者覆盖前者" % id)
	_services[id] = service


func unregister(id: StringName) -> void:
	_services.erase(id)


func has(id: StringName) -> bool:
	return _services.has(id)


## 未注册时返回 null，由调用方决定降级策略（而不是直接崩）。
func get_service(id: StringName) -> Object:
	return _services.get(id)


## 强类型取服务，缺失时 assert。
func require(id: StringName) -> Object:
	var s: Object = _services.get(id)
	assert(s != null, "必需的服务未注册：%s" % id)
	return s


## 已注册的服务名，调试面板用。
func list_services() -> Array[StringName]:
	var out: Array[StringName] = []
	for k in _services.keys():
		out.append(k)
	return out


func clear() -> void:
	_services.clear()
