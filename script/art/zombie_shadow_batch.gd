class_name ZombieShadowBatch
extends Node2D

## R6 · T49 僵尸阴影批次（原型，**默认关闭**）。
##
## 现状：每只僵尸的美术树里自带一个 `Shadow` 节点（`Sprite2D`），
## `VisualComponent._setup_shadow()` 只把它设成 `z_as_relative=false, z_index=-4090`。
## 1000 只僵尸 = 1000 个 CanvasItem，全部靠引擎逐项提交。
##
## 本类把它们收进**按纹理分组**的 MultiMesh：一个纹理一个 `MultiMeshInstance2D`，
## 每只僵尸只是其中一个实例（transform + modulate）。原 `Shadow` 精灵被隐藏，
## 但**保留节点**（美术树契约不变：动画/皮肤仍可引用它）。
##
## 职责边界：
## - 只做表现；不参与碰撞、受击、索敌、移动、死亡；
## - 不改变 `SHADOW_Z`（仍然 `z_as_relative = false` + 绝对 z），所以遮挡关系不变；
## - 单位位置每 tick 只读一次（`host.global_position`），写入实例 transform。
##
## 生命周期：`register()` 在 `VisualComponent` 绑定时调用，`unregister()` 在
## `_exit_tree` / 脱槽时调用。槽位用 **swap-remove + generation**，旧句柄不会写到新住户。
##
## 为什么默认关闭：它把 N 个 CanvasItem 换成 1 个（+N 次 setter）。
## 只有单位**在屏幕内**时渲染侧才占成本；屏幕外被裁剪的精灵本来就不提交。
## 所以收益与"屏内单位数"成正比 —— 必须用真实战斗档（100 僵尸在草坪内）测，
## 不能用"草坪外排队"的压测档下结论。见 R6 报告 §T49。

## 实验开关（默认关；打开后新绑定的单位才进批次，已有单位需重建场景）。
static var enabled: bool = false

class Slot:
	var mm: MultiMesh = null
	var mi: MultiMeshInstance2D = null
	var units: Array = []          # [Sprite2D 宿主实体指针] 顺序 == 实例下标
	var gen: PackedInt32Array = PackedInt32Array()
	var handle: PackedInt64Array = PackedInt64Array()
	var offsets: PackedVector2Array = PackedVector2Array()
	var scales: PackedVector2Array = PackedVector2Array()
	var tint: Array = []

var _slots: Dictionary = {}        # texture_path -> Slot
var _of: Dictionary = {}           # unit instance_id -> {slot, idx, handle}


## 把一个单位的阴影并入批次。`shadow` 是美术树里的原始 Sprite2D。
func register(host: EntityBase, shadow: Sprite2D) -> bool:
	if not enabled or host == null or shadow == null or shadow.texture == null:
		return false
	var iid: int = host.get_instance_id()
	if _of.has(iid):
		return true
	var key := String(shadow.texture.resource_path)
	var slot: Slot = _slots.get(key)
	if slot == null:
		slot = _make_slot(shadow.texture)
		_slots[key] = slot
	var idx: int = slot.units.size()
	slot.units.append(host)
	slot.gen.append(1)
	slot.handle.append(_mk_handle(idx, 1))
	slot.offsets.append(shadow.global_position - host.global_position)
	slot.scales.append(shadow.global_scale)
	slot.tint.append(shadow.modulate)
	_of[iid] = {"slot": slot, "idx": idx}
	_ensure_capacity(slot)
	shadow.visible = false
	_write(slot, idx)
	return true


func unregister(host: EntityBase) -> void:
	if host == null:
		return
	var iid: int = host.get_instance_id()
	var rec: Variant = _of.get(iid)
	if rec == null:
		return
	var slot: Slot = rec["slot"]
	var idx: int = rec["idx"]
	_of.erase(iid)
	var last: int = slot.units.size() - 1
	if idx != last:
		var moved: EntityBase = slot.units[last]
		slot.units[idx] = moved
		slot.gen[idx] = slot.gen[idx] + 1
		slot.handle[idx] = _mk_handle(idx, slot.gen[idx])
		slot.offsets[idx] = slot.offsets[last]
		slot.scales[idx] = slot.scales[last]
		slot.tint[idx] = slot.tint[last]
		var mrec: Variant = _of.get(moved.get_instance_id())
		if mrec != null:
			mrec["idx"] = idx
	slot.units.resize(last)
	slot.offsets.resize(last)
	slot.scales.resize(last)
	slot.tint.resize(last)
	slot.mm.visible_instance_count = last


## 每 tick 同步位置（只写 transform；modulate 不变就不写 custom）。
func sync() -> void:
	if not enabled:
		return
	for key in _slots:
		var slot: Slot = _slots[key]
		var n: int = slot.units.size()
		for i in n:
			var h: EntityBase = slot.units[i]
			if h == null or not is_instance_valid(h):
				continue
			var p: Vector2 = h.global_position + slot.offsets[i]
			var s: Vector2 = slot.scales[i]
			slot.mm.set_instance_transform_2d(i, Transform2D(Vector2(s.x, 0.0), Vector2(0.0, s.y), p))


func stats() -> Dictionary:
	var inst := 0
	var slots := 0
	for key in _slots:
		slots += 1
		inst += (_slots[key] as Slot).units.size()
	return {"slots": slots, "instances": inst}


func clear_all() -> void:
	for key in _slots:
		var slot: Slot = _slots[key]
		if slot.mi != null and is_instance_valid(slot.mi):
			slot.mi.queue_free()
	_slots.clear()
	_of.clear()


func _make_slot(tex: Texture2D) -> Slot:
	var slot := Slot.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_custom_data = true
	var q := QuadMesh.new()
	q.size = Vector2(tex.get_width(), tex.get_height())
	mm.mesh = q
	mm.instance_count = 128
	mm.visible_instance_count = 0
	var mi := MultiMeshInstance2D.new()
	mi.multimesh = mm
	mi.texture = tex
	mi.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	mi.z_as_relative = false
	mi.z_index = VisualComponent.SHADOW_Z
	add_child(mi)
	slot.mm = mm
	slot.mi = mi
	return slot


func _ensure_capacity(slot: Slot) -> void:
	var n: int = slot.units.size()
	if n <= slot.mm.instance_count:
		slot.mm.visible_instance_count = n
		return
	var cap: int = maxi(128, slot.mm.instance_count)
	while cap < n:
		cap *= 2
	slot.mm.instance_count = cap
	slot.mm.visible_instance_count = n
	for i in n:
		_write(slot, i)


func _write(slot: Slot, i: int) -> void:
	var h: EntityBase = slot.units[i]
	if h == null or not is_instance_valid(h):
		return
	var p: Vector2 = h.global_position + slot.offsets[i]
	var s: Vector2 = slot.scales[i]
	slot.mm.set_instance_transform_2d(i, Transform2D(Vector2(s.x, 0.0), Vector2(0.0, s.y), p))
	var c: Color = slot.tint[i]
	slot.mm.set_instance_custom_data(i, c)


static func _mk_handle(idx: int, gen: int) -> int:
	return (int(gen) << 24) | int(idx)
