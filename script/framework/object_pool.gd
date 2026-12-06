class_name ObjectPool
extends Node

## 类型安全的对象池。
##
## 参考项目的 ObjectManager 用「一个 1000 项的枚举 + 定长数组 + 两个反射字符串
## (popCallable/pushCallable) + await physics_frame 异步回收」：
##   - 枚举手写易冲突，新增对象必须改公共枚举；
##   - 反射字符串拼错静默失效；
##   - 回收是异步的（await 一帧），期间对象还挂在树上，容易和遍历/碰撞打架；
##   - 回收前会 call("Recycle")，但调用方可能已经 queue_free 了它。
##
## 这里：
##   - key 用 StringName（"pea" / "sun" ...），新增对象不改任何公共枚举；
##   - 同步回收，同一帧内完成摘树，语义确定；
##   - 用可选方法约定 on_pool_get / on_pool_release，而不是字符串参数，
##     调用方一眼能看出池会给对象什么回调；
##   - 加双重入池保护，避免同一个节点被回收两次。

const META_POOLED := &"__pool_kind"
const META_IN_POOL := &"__pool_in_pool"

## 每个 kind 的桶。
var _buckets: Dictionary[StringName, Dictionary] = {}

## 全局统计，便于在调试面板里看池的命中情况。
var stat_created: int = 0
var stat_reused: int = 0


## 注册一个可池化的场景。prewarm 会在注册时预先实例化若干个。
func register(kind: StringName, scene: PackedScene, prewarm: int = 0, max_idle: int = 64) -> void:
	assert(scene != null, "池 %s 的场景为空" % kind)
	# **free 列表不定成 `Array[Node]`**：它会长期持有"摘树待复用"的节点，
	# 节点被外部 `queue_free` 之后引用失效；TypedArray 在赋值时做继承校验，
	# debug 构建只警告，**release 构建直接拒绝赋值**
	# （`Attempted to set an object of type 'Object' into a TypedArray,
	# which does not inherit from 'Node'`），池子会静默丢项。
	# 无类型 `Array` 允许存失效引用，读取侧统一用 `is_instance_valid` 兜底（见 `spawn`）。
	var free_list: Array = []
	_buckets[kind] = {
		"scene": scene,
		"free": free_list,
		"max_idle": max_idle,
	}
	for i in prewarm:
		var n := scene.instantiate()
		n.set_meta(META_POOLED, kind)
		n.set_meta(META_IN_POOL, true)
		stat_created += 1
		_buckets[kind]["free"].append(n)


func _exit_tree() -> void:
	# 池里的空闲节点不在场景树上，退出时不会自动释放，这里手动清掉，
	# 否则编辑器/命令行退出会报一堆泄漏警告。
	for kind in _buckets.keys():
		var free_list: Array = _buckets[kind]["free"]
		for n in free_list:
			if is_instance_valid(n):
				n.free()
		free_list.clear()


func is_registered(kind: StringName) -> bool:
	return _buckets.has(kind)


## 取一个实例并挂到 parent 下（若已在树上则先摘下）。
func spawn(kind: StringName, parent: Node) -> Node:
	assert(_buckets.has(kind), "对象池未注册：%s" % kind)
	var bucket: Dictionary = _buckets[kind]
	var free_list: Array = bucket["free"]
	var node: Node = null
	if free_list.is_empty():
		node = (bucket["scene"] as PackedScene).instantiate()
		node.set_meta(META_POOLED, kind)
		stat_created += 1
	else:
		node = free_list.pop_back() as Node
		stat_reused += 1

	node.set_meta(META_IN_POOL, false)

	if node.get_parent() != null:
		node.get_parent().remove_child(node)
	parent.add_child(node)

	if node is CanvasItem:
		(node as CanvasItem).visible = true
	# 约定式回调：有就调用，没有就算了。不是信号，是显式方法调用。
	if node.has_method(&"on_pool_get"):
		node.call(&"on_pool_get")
	return node


## 回收。同步摘树，立刻可复用。
func despawn(kind: StringName, node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if not _buckets.has(kind):
		node.queue_free()
		return
	if node.get_meta(META_IN_POOL, false):
		push_warning("节点 %s 重复回收到池 %s" % [node.name, kind])
		return
	node.set_meta(META_POOLED, kind)
	node.set_meta(META_IN_POOL, true)

	if node.has_method(&"on_pool_release"):
		node.call(&"on_pool_release")

	var bucket: Dictionary = _buckets[kind]
	var free_list: Array = bucket["free"]
	if free_list.size() >= int(bucket["max_idle"]):
		node.queue_free()
		return

	if node.get_parent() != null:
		node.get_parent().remove_child(node)
	if node is CanvasItem:
		(node as CanvasItem).visible = false
	free_list.append(node)


## 只回收“从 meta 能认出归属”的节点，给通用清理路径用。
func despawn_auto(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if not node.has_meta(META_POOLED):
		node.queue_free()
		return
	despawn(node.get_meta(META_POOLED), node)


func clear() -> void:
	for kind in _buckets.keys():
		var free_list: Array = _buckets[kind]["free"]
		for n in free_list:
			if is_instance_valid(n) and not n.is_queued_for_deletion():
				n.queue_free()
		free_list.clear()
