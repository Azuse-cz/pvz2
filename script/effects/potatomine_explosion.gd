class_name PotatomineExplosionFx
extends Node2D

## 土豆地雷爆炸特效：`animation` / `animation2` / `animation3` 随机一段，播完回池。
##
## 为什么需要这一层：转换器产物用 **±4096 的 z_index** 表示「绕到后面 / 前面」，
## 直接丢到场上会掉到背景层（Godot 单节点 z_index 还限制 -4096..4096，抬根节点也救不了）。
## 和 `PlantFoodFx` / `PlantFoodCarrierAura` 同一套做法：每帧把动画写出来的 z 归一化到
## 局部 0..42 的带内，根节点整体放到 `Z_SUN_FIXED + 1`。**只改实例，不改转换产物**。
##
## 性能：这个场景有 145 个节点 / 141 个精灵、每段动画 600~700 条轨道，
## 每次爆炸都 instantiate 一次会明显掉帧。所以：
##   - 场景由攻击方 `preload`（资源在脚本加载时就绪，爆炸瞬间不读盘）；
##   - 实例**池化复用**，播完只隐藏 + 停 process，不 queue_free；
##   - `_process` 只跑在正在播放的实例上，且只写当前可见的精灵。

const ANIMS: Array[StringName] = [&"animation", &"animation2", &"animation3"]
const FRONT_Z := 42
const BACK_Z := 0
const POOL_MAX := 4

## 刻意用**非类型化**数组：静态池跨场景存活，重开 / 切关后可能残留已释放对象，
## 类型化数组 pop 出来再做 `as` 会触发 "Trying to cast a freed object"。
## 取出时先 is_instance_valid 再 cast，且实例退出树时自己从池里摘掉。
static var _pool: Array = []

var _ap: AnimationPlayer = null
var _sprites: Array[Sprite2D] = []
var _playing: bool = false


## 取一个空闲实例（或新建一个），在 pos 处播随机一段。
## `packed` 由攻击方 preload 后传入 —— 本脚本不能 preload 自己所在的场景（循环引用）。
static func play_at(parent: Node, pos: Vector2, packed: PackedScene) -> void:
	# 重开 / 切关时传进来的 entity_root 可能也已被释放。
	if parent == null or not is_instance_valid(parent) or packed == null:
		return
	var fx: PotatomineExplosionFx = null
	while not _pool.is_empty():
		# **先判有效再 cast**：对 freed object 做 `as` 就是这次报错的根因。
		var candidate: Variant = _pool.pop_back()
		if not is_instance_valid(candidate):
			continue
		var c := candidate as PotatomineExplosionFx
		if c == null:
			continue
		if c.get_parent() == parent:
			fx = c
			break
		# 场景已换：旧实例挂在别的树里，直接丢掉。
		c.queue_free()
	if fx == null:
		fx = packed.instantiate() as PotatomineExplosionFx
		if fx == null:
			return
		# 场景自带 autoplay=animation：入树前清掉，避免先播固定那段。
		var ap := fx.get_node_or_null("AnimationPlayer") as AnimationPlayer
		if ap != null:
			ap.autoplay = &""
		parent.add_child(fx)   # _ready() 里会接第一次播放
	else:
		fx._restart()
	fx.global_position = pos


func _ready() -> void:
	# 比 AnimationPlayer 晚执行：先让动画写 z，再归一化。
	process_priority = 100
	z_index = BattleGrid.Z_SUN_FIXED + 1
	_ap = get_node_or_null("AnimationPlayer") as AnimationPlayer
	if _ap == null:
		push_warning("PotatomineExplosionFx: 找不到 AnimationPlayer")
		queue_free()
		return
	# autoplay 已由 play_at() 在入树前清掉；这里再设会被引擎警告「已入树后无效」。
	if not _ap.animation_finished.is_connected(_on_anim_finished):
		_ap.animation_finished.connect(_on_anim_finished)
	# 场景销毁 / 重开时，在节点被释放**之前**把它从静态池摘掉。
	if not tree_exiting.is_connected(_on_tree_exiting):
		tree_exiting.connect(_on_tree_exiting)
	for n in find_children("*", "Sprite2D", true, false):
		var s := n as Sprite2D
		if s != null:
			_sprites.append(s)
	_restart()


func _restart() -> void:
	if _ap == null:
		return
	# stop() 可能同步带出 animation_finished：先标成没在播，忽略它。
	_playing = false
	_ap.stop()
	visible = true
	set_process(true)
	var pick: StringName = ANIMS[randi() % ANIMS.size()]
	_playing = true
	_ap.play(pick)


func _process(_delta: float) -> void:
	for s in _sprites:
		if not is_instance_valid(s) or not s.visible:
			continue
		s.z_index = FRONT_Z if s.z_index >= 0 else BACK_Z


## 退出场景树（含 queue_free）时清理静态池，池里永远不留失效引用。
func _on_tree_exiting() -> void:
	_pool.erase(self)


func _on_anim_finished(_name: StringName) -> void:
	if not _playing:
		return
	_playing = false
	_ap.stop()
	visible = false
	set_process(false)
	if _pool.size() < POOL_MAX:
		_pool.append(self)
	else:
		queue_free()
