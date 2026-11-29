class_name ComponentBase
extends Node

## 组件基类。
##
## 设计约定（与参考项目 PvZ_HE 的差异，见 docs/架构设计说明.md）：
## 1. 宿主显式注入：通过 _bind() 注入 host，不使用 get_parent()。
##    => 组件可以挂到任何 EntityBase 上，也可以在运行时迁移/复用。
## 2. 组件不自己开 _process/_physics_process。
##    tick 由宿主统一驱动，更新顺序、暂停、倍速都收敛到一处。
## 3. 初始化写在 _on_bind()，不要写在 _ready()。
##    （_ready 的触发时机依赖节点入树顺序，组件拿不到确定的信息。）
## 4. 组件之间不互相直连。需要协作时通过 host 转接，或由 host 显式编排。
## 5. 组件不发射业务信号。需要“通知”时，直接调用 host/ctx 的显式方法。

## 组件在宿主上的唯一标识，用 StringName 而非枚举：
## 新增组件不需要改公共枚举，也不会因为枚举值写错而静默挂空。
var component_id: StringName = &""

## 宿主实体。绑定时注入，解绑后为 null。
var host: EntityBase = null

## 组件开关。等价于“这个组件参与 tick”，但比裸 bool 更早暴露误用：
## 宿主死亡时会被统一关闭，避免“宿主死了、组件还在跑”的非法状态。
var enabled: bool = true

var _bound: bool = false

## 组件级性能剖析用的整数槽位（`PerfProbe.comp_profiling` 打开时才写入）。
## -1 = 还没解析。放在组件上而不是每个 tick 查字典，见 `PerfProbe.comp_slot`。
var _perf_slot: int = -1


func _init(p_id: StringName = &"") -> void:
	component_id = p_id


## 由 EntityBase.add_component() 调用，业务代码不要手动调用。
func _bind(p_host: EntityBase) -> void:
	assert(p_host != null, "组件宿主不能为空")
	assert(not _bound, "组件 %s 已被绑定，不能重复绑定" % component_id)
	host = p_host
	_bound = true
	# 双保险：即使子类误开了 process，也强制关掉，保证 tick 只由宿主驱动。
	set_process(false)
	set_physics_process(false)
	_on_bind()


## 由 EntityBase 在移除时调用。
func _unbind() -> void:
	if not _bound:
		return
	_on_unbind()
	host = null
	_bound = false


func is_bound() -> bool:
	return _bound


# ------------------------------------------------------------------
# 子类扩展点
# ------------------------------------------------------------------

## 绑定完成后的初始化。此时 host 已可用，host.ctx 也已就绪。
func _on_bind() -> void:
	pass


## 解绑清理。用于断开外部引用、停止协程等。
func _on_unbind() -> void:
	pass


## 逻辑帧。只有 enabled 且宿主存活时才会被调用。
func tick(_delta: float) -> void:
	pass
