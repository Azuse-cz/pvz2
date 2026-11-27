class_name AnimationTrackPruner
extends RefCounted

## 常量轨修剪：动画里"所有关键帧同值"的 value 轨不携带任何逐帧信息，
## 但 AnimationPlayer 仍会每帧对它做采样与属性写入。158 个单位约 3.8 万条轨/帧，
## 其中约 8 成是这种常量轨（实测 idle 252 条里 212 条），是主要的 CPU 开销。
##
## 做法：扫描一次 → 把常量值写进实例节点 → 关掉该轨的采样（`track_set_enabled`）。
## 逐帧采样直接消失；画面必须与原来完全一致。
##
## 归属：美术适配层。只处理 `Animation.TYPE_VALUE` 轨；method / audio / animation
## 轨一律不碰 —— `Fire` / `Produce` / `smash_cell` 这些事件轨是运行时契约。
## 只改内存里的 Animation 资源，不改磁盘 .tres，也不动节点名 / 层级 / 轨道顺序。
##
## **为什么不能只在 bind 时写一次值**：同一条常量轨在不同动画里常量值可能不同
## （典型 `visible`：idle 隐藏、walk 显示；实测僵尸 4 个动画里 27 个属性是这种）。
## 所以按 (动画, 轨道) 粒度关轨，并在**每次播放该动画时**把该动画的常量值写回节点。
##
## 缓存按 Animation 资源 instance_id：同款单位共享同一份资源，只扫一次。
## 扫描成本一次性（僵尸 4 个动画 1223 条轨）；切动画时最多补写几十个属性。

## 一条被关掉的常量轨：值写回哪个节点、哪个属性、写成什么。
class ConstantTrack:
	var node_path: NodePath
	var property: StringName
	var value: Variant

## Animation 资源 instance_id -> Array[ConstantTrack]。
static var _cache: Dictionary[int, Array] = {}


## 扫描该播放器下的全部动画资源：关掉常量 value 轨的采样并缓存待写值。
## 幂等；每个资源只处理一次。
static func prepare(player: AnimationPlayer) -> void:
	if player == null:
		return
	for anim_name in player.get_animation_list():
		var a: Animation = player.get_animation(anim_name)
		if a == null:
			continue
		var id: int = a.get_instance_id()
		if _cache.has(id):
			continue
		_cache[id] = _scan_and_disable(a, player)


## 播放某个动画之后调用：把该动画的常量值写进**本实例**的节点。
## 该动画里这些轨已被关掉，采样不会再把它们覆盖回旧值。
static func apply_constants(player: AnimationPlayer, anim_name: StringName) -> void:
	if player == null:
		return
	var a: Animation = player.get_animation(anim_name)
	if a == null:
		return
	var entries: Array = _cache.get(a.get_instance_id(), [])
	if entries.is_empty():
		return
	var root_node: Node = player.get_node_or_null(player.root_node)
	if root_node == null:
		return
	for e in entries:
		var track := e as ConstantTrack
		var node: Node = root_node.get_node_or_null(track.node_path)
		if node == null:
			continue
		node.set(track.property, track.value)


## 找出常量 value 轨：关采样，返回待写值列表。
##
## **只关“常量值 = 节点当前值（场景默认）”的轨。**
## 值不相等的常量轨必须留给引擎：比如向日葵 `sunflower_petals_glow:visible` 在
## special 里恒为 true，但它的 transform 是变化轨；如果只把 visible 提前补写，
## transform 要等下一次采样才更新 —— 中间一帧花瓣会出现在默认位置（脚底）。
## 留给引擎同帧写 visible/transform 就不会错位。
static func _scan_and_disable(a: Animation, player: AnimationPlayer) -> Array:
	var out: Array = []
	var root_node: Node = player.get_node_or_null(player.root_node)
	for t in a.get_track_count():
		if a.track_get_type(t) != Animation.TYPE_VALUE:
			continue
		var keys: int = a.track_get_key_count(t)
		if keys <= 0:
			continue
		var first: Variant = a.track_get_key_value(t, 0)
		var constant := true
		for k in range(1, keys):
			if a.track_get_key_value(t, k) != first:
				constant = false
				break
		if not constant:
			continue
		# 轨道路径形如 "Point/anim/part_head/zombie_jaw:visible"：
		# 冒号前是相对 AnimationPlayer.root_node 的节点路径，冒号后是属性名。
		var text := String(a.track_get_path(t))
		var split: int = text.find(":")
		if split <= 0:
			continue
		var property: StringName = a.track_get_path(t).get_concatenated_subnames()
		if root_node == null:
			continue
		var node: Node = root_node.get_node_or_null(NodePath(text.substr(0, split)))
		if node == null:
			continue
		var track := ConstantTrack.new()
		track.node_path = NodePath(text.substr(0, split))
		track.property = property
		track.value = first
		out.append(track)
		a.track_set_enabled(t, false)
	return out
