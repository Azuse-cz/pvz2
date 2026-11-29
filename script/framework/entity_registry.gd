class_name EntityRegistry
extends RefCounted

## 实体注册表：替代参考项目的 get_tree().get_nodes_in_group("Character")。
##
## 参考项目的做法是每帧/每次索敌都 get_nodes_in_group() 再做 filter：
##   - 返回的是全树节点，规模上来后每次索敌都是 O(全场景实体)；
##   - group 是字符串，拼错静默返回空数组；
##   - 遍历时如果有人 queue_free()，数组内容当帧就可能失效；
##   - 无法表达“按行索引”这种 PvZ 里最常用的查询。
##
## 这里保留两个索引：
##   - by_kind：植物 / 僵尸 / 投射物 / 阳光……
##   - by_line：按行分桶，僵尸/投射物查询几乎 O(1)。
## 格位到植物由 BattleBoard 直接维护（O(1) 且语义更明确）。

var _all: Array[EntityBase] = []
var _by_kind: Dictionary[StringName, Array] = {}
var _by_line: Dictionary[int, Array] = {}

## 注册 / 注销钩子：由战斗运行时挂接（当前是 `BattleContext` 维护僵尸影子名单）。
##
## 框架层不关心钩子做什么，只保证"加入 / 移除之后**立刻**通知一次"，
## 于是任何镜像结构都不需要轮询、也不需要每帧重建。
## 未挂接时是两次 `Callable.is_valid()`（注册频率 = 出生/死亡，不是热路径）。
var on_add: Callable = Callable()
var on_remove: Callable = Callable()


func add(e: EntityBase) -> void:
	if _all.has(e):
		return
	_all.append(e)
	_kind_bucket(e.kind_tag).append(e)
	_line_bucket(e.line).append(e)
	if on_add.is_valid():
		on_add.call(e)


func remove(e: EntityBase) -> bool:
	var idx := _all.find(e)
	if idx == -1:
		return false
	_all.remove_at(idx)
	_erase_from(_kind_bucket(e.kind_tag), e)
	_erase_from(_line_bucket(e.line), e)
	if on_remove.is_valid():
		on_remove.call(e)
	return true


## 位置变化后同步“行”索引。
func update_index(e: EntityBase) -> void:
	_erase_from(_line_bucket(e.line), e)
	_line_bucket(e.line).append(e)


func all() -> Array[EntityBase]:
	return _all


## 某一类实体的快照副本。调用方可以安全地遍历（即使遍历中有人被移除）。
func of_kind(kind: StringName) -> Array:
	var bucket: Array = _by_kind.get(kind, [])
	return bucket.duplicate()


## 某一类实体的**内部桶**（不复制）。只读遍历用：
##   - 不要修改返回的数组；
##   - 遍历前先取 `size()`，本帧新 add 的实体不会被本次遍历带到（等价于旧快照语义）。
## 每帧 tick 用它，省掉 `of_kind` 的数组复制。
func bucket_of(kind: StringName) -> Array:
	return _by_kind.get(kind, [])


## 某一行上的实体快照。
func on_line(line: int) -> Array:
	var bucket: Array = _by_line.get(line, [])
	return bucket.duplicate()


func count_kind(kind: StringName) -> int:
	var bucket: Array = _by_kind.get(kind, [])
	return bucket.size()


func is_empty() -> bool:
	return _all.is_empty()


func clear() -> void:
	_all.clear()
	_by_kind.clear()
	_by_line.clear()


func _kind_bucket(kind: StringName) -> Array:
	if not _by_kind.has(kind):
		_by_kind[kind] = []
	return _by_kind[kind]


func _line_bucket(line: int) -> Array:
	if not _by_line.has(line):
		_by_line[line] = []
	return _by_line[line]


func _erase_from(bucket: Array, e: EntityBase) -> void:
	var idx := bucket.find(e)
	if idx != -1:
		bucket.remove_at(idx)
