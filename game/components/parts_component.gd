extends ComponentBase

## C9.2 原型：一对多 / 多对多逻辑组 + 实例 gate。
## C11.1.1：加载时校验清单记录的 Art 场景 SHA-256。
## 实例 gate 的 visible = individual AND 所有适用组状态 AND 所有纹理组状态。
## 物理祖先 gate 仍独立生效，不会被实例 gate 覆盖。

@export var manifest_path: String = "res://scenes/art/peashooter/parts_identity.json"
@export var art_path: NodePath = ^"Art"

var _art: Node = null
var _parts: Dictionary = {}
var _groups: Dictionary = {}
var _individual: Dictionary = {}
var _group_state: Dictionary = {}
var _texture_state: Dictionary = {}
var _texture_parts: Dictionary = {}


func _init() -> void:
	component_id = &"parts"


func _on_bind() -> void:
	_art = host.get_node_or_null(art_path)
	if _art == null:
		push_error("PartsComponent: art node not found: %s" % art_path)
		return
	var text := FileAccess.get_file_as_string(manifest_path)
	if text.is_empty():
		push_error("PartsComponent: manifest not found: %s" % manifest_path)
		return
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary:
		push_error("PartsComponent: invalid manifest: %s" % manifest_path)
		return
	if not _verify_scene_hash(data):
		return

	for part in data.get("parts", []):
		var pid := str(part["part_id"])
		var target := _art.get_node_or_null(NodePath(str(part["target_path"]))) as Node
		if target == null:
			push_error("PartsComponent: missing target %s" % part["target_path"])
			continue
		if target.get("part_enabled") == null:
			push_error("PartsComponent: %s lacks part_enabled (missing animated_part_sprite.gd?)" % part["target_path"])
			continue
		_parts[pid] = {
			"target": target,
			"textures": part.get("textures", []),
			"groups": [],
			"label": str(part.get("label", "")),
		}
		_individual[pid] = true

	for group in data.get("groups", []):
		var gid := str(group["group_id"])
		var gate := _art.get_node_or_null(NodePath("anim/" + str(group["gate"]))) as Node
		if gate == null:
			push_error("PartsComponent: missing logical gate %s" % group["gate"])
			continue
		var members: Array = []
		for member in group.get("members", []):
			members.append(str(member))
		_groups[gid] = {"gate": gate, "members": members,
			"slot": group.get("slot"), "equipment": group.get("equipment"),
			"stage": group.get("stage")}
		_group_state[gid] = bool(group.get("default_visible", false))
		gate.visible = _group_state[gid]
		for member in members:
			if _parts.has(member):
				_parts[member]["groups"].append(gid)

	for tex in data.get("texture_index", {}).keys():
		_texture_state[tex] = true
		_texture_parts[tex] = data["texture_index"][tex]

	_apply_all()


func has_part(part_id: StringName) -> bool:
	return _parts.has(str(part_id))


## 部件自身的显隐设置（不含组/纹理条件）。
func part_visible(part_id: StringName) -> bool:
	var pid := str(part_id)
	if not _parts.has(pid):
		push_error("PartsComponent: unknown part_id %s" % part_id)
		return false
	return bool(_individual.get(pid, true))


## 部件自身 + 全部组 + 全部纹理组的合成状态（不含物理祖先 gate）。
func part_effective_visible(part_id: StringName) -> bool:
	var pid := str(part_id)
	if not _parts.has(pid):
		push_error("PartsComponent: unknown part_id %s" % part_id)
		return false
	if not bool(_individual.get(pid, true)):
		return false
	for gid in _parts[pid]["groups"]:
		if not bool(_group_state.get(gid, false)):
			return false
	for tex in _parts[pid]["textures"]:
		if not bool(_texture_state.get(tex, true)):
			return false
	return true


func part_groups(part_id: StringName) -> PackedStringArray:
	var pid := str(part_id)
	if not _parts.has(pid):
		push_error("PartsComponent: unknown part_id %s" % part_id)
		return PackedStringArray()
	return PackedStringArray(_parts[pid]["groups"])


func group_visible(group_id: StringName) -> bool:
	var gid := str(group_id)
	if not _groups.has(gid):
		push_error("PartsComponent: unknown group_id %s" % group_id)
		return false
	return bool(_group_state.get(gid, false))


func set_part_visible(part_id: StringName, value: bool) -> bool:
	var pid := str(part_id)
	if not _parts.has(pid):
		push_error("PartsComponent: unknown part_id %s" % part_id)
		return false
	if bool(_individual[pid]) == value:
		return true
	_individual[pid] = value
	_apply(pid)
	return true


func set_group_visible(group_id: StringName, value: bool) -> bool:
	var gid := str(group_id)
	if not _groups.has(gid):
		push_error("PartsComponent: unknown group_id %s" % group_id)
		return false
	_group_state[gid] = value
	_groups[gid]["gate"].visible = value
	for member in _groups[gid]["members"]:
		if _parts.has(member):
			_apply(member)
	return true


func group_members(group_id: StringName) -> PackedStringArray:
	var gid := str(group_id)
	if not _groups.has(gid):
		push_error("PartsComponent: unknown group_id %s" % group_id)
		return PackedStringArray()
	return PackedStringArray(_groups[gid]["members"])


func parts_for_texture(texture_path: String) -> PackedStringArray:
	if not _texture_parts.has(texture_path):
		push_error("PartsComponent: unknown texture %s" % texture_path)
		return PackedStringArray()
	return PackedStringArray(_texture_parts[texture_path])


func set_texture_group_visible(texture_path: String, value: bool) -> bool:
	if not _texture_parts.has(texture_path):
		push_error("PartsComponent: unknown texture %s" % texture_path)
		return false
	_texture_state[texture_path] = value
	for pid in _texture_parts[texture_path]:
		if _parts.has(str(pid)):
			_apply(str(pid))
	return true


func set_skin(skin: StringName) -> bool:
	var found := false
	for gid in _groups.keys():
		if _groups[gid]["slot"] != "skin":
			continue
		var on := String(skin) != "" and str(_groups[gid]["equipment"]) == String(skin)
		found = found or on
		_set_group_state(gid, on)
	if String(skin) != "" and not found:
		push_error("PartsComponent: unknown skin %s" % skin)
		return false
	return true


func clear_skin() -> void:
	for gid in _groups.keys():
		if _groups[gid]["slot"] == "skin":
			_set_group_state(gid, false)


func set_armor(equipment: StringName, stage: StringName) -> bool:
	var found := false
	for gid in _groups.keys():
		if _groups[gid]["slot"] != "head_armor":
			continue
		var on := str(_groups[gid]["equipment"]) == String(equipment) \
			and str(_groups[gid]["stage"]) == String(stage)
		found = found or on
		_set_group_state(gid, on)
	return found


func clear_armor() -> void:
	for gid in _groups.keys():
		if _groups[gid]["slot"] == "head_armor":
			_set_group_state(gid, false)


func set_brick_stage(stage: StringName) -> bool:
	var found := false
	for gid in _groups.keys():
		if _groups[gid]["slot"] != "brick_armor":
			continue
		var on := str(_groups[gid]["stage"]) == String(stage)
		found = found or on
		_set_group_state(gid, on)
	return found


func clear_brick_stage() -> void:
	for gid in _groups.keys():
		if _groups[gid]["slot"] == "brick_armor":
			_set_group_state(gid, false)




## 按源 label 查稳定 part_id。
## 契约：label 唯一时返回该 part_id；**同名多个部件时返回 &"" 并报错**，不静默挑一个。
## 需要处理同名部件时，调用方必须改用 part_id，或先自己消歧（例如按 target_path 后缀）。
func part_id_for_label(label: String) -> StringName:
	var found: Array[String] = []
	for pid in _parts.keys():
		if str(_parts[pid].get("label", "")) == label:
			found.append(str(pid))
	if found.is_empty():
		return &""
	if found.size() > 1:
		found.sort()
		push_error("PartsComponent: label '%s' 对应 %d 个部件（%s），无法唯一确定；请改用 part_id"
			% [label, found.size(), ", ".join(found)])
		return &""
	return StringName(found[0])


## 同名 label 的全部 part_id（按 id 排序），用于诊断或批量处理；不报错。
func part_ids_for_label(label: String) -> PackedStringArray:
	var found: Array[String] = []
	for pid in _parts.keys():
		if str(_parts[pid].get("label", "")) == label:
			found.append(str(pid))
	found.sort()
	return PackedStringArray(found)


func part_count() -> int:
	return _parts.size()


func _set_group_state(gid: String, value: bool) -> void:
	_group_state[gid] = value
	_groups[gid]["gate"].visible = value
	for member in _groups[gid]["members"]:
		if _parts.has(member):
			_apply(member)


func _apply(part_id: String) -> void:
	var visible := bool(_individual.get(part_id, true))
	for gid in _parts[part_id]["groups"]:
		if not bool(_group_state.get(gid, false)):
			visible = false
	for tex in _parts[part_id]["textures"]:
		if not bool(_texture_state.get(tex, true)):
			visible = false
	# 动画拥有 animation_visible，逻辑拥有 part_enabled，最终 visible 由
	# game/components/animated_part_sprite.gd 单点合成：
	#   visible = animation_visible AND part_enabled
	# Parts 只写 part_enabled，不碰 visible / modulate / self_modulate。
	_parts[part_id]["target"].set("part_enabled", visible)

func _apply_all() -> void:
	for pid in _parts.keys():
		_apply(pid)


func _verify_scene_hash(data: Dictionary) -> bool:
	var scene_path := str(host.scene_file_path)
	if scene_path.is_empty():
		scene_path = _art.scene_file_path
	if scene_path.is_empty():
		push_error("PartsComponent: host has no scene_file_path; cannot verify manifest source")
		return false
	var expected := ""
	var actual := ""
	if FileAccess.file_exists(scene_path):
		expected = str(data.get("scene_sha256", ""))
		if expected.length() != 64 or not expected.is_valid_hex_number():
			push_error("PartsComponent: missing/invalid scene_sha256 in %s" % manifest_path)
			return false
		actual = FileAccess.get_sha256(scene_path)
	else:
		var remap_path := scene_path + ".remap"
		if not FileAccess.file_exists(remap_path):
			push_error("PartsComponent: Art scene and remap missing: %s" % scene_path)
			return false
		var remap := FileAccess.get_file_as_string(remap_path)
		var q1 := remap.find("\"")
		var q2 := remap.find("\"", q1 + 1)
		var target := ""
		if q1 >= 0 and q2 > q1:
			target = remap.substr(q1 + 1, q2 - q1 - 1)
		if target.is_empty() or not FileAccess.file_exists(target):
			push_error("PartsComponent: exported scene target missing: %s" % target)
			return false
		expected = str(data.get("export_scene_sha256", ""))
		if expected.length() != 64 or not expected.is_valid_hex_number():
			push_error("PartsComponent: missing/invalid export_scene_sha256 in %s" % manifest_path)
			return false
		actual = FileAccess.get_sha256(target)
	if actual.is_empty() or actual != expected:
		push_error("PartsComponent: scene hash mismatch for %s (actual %s, expected %s)"
			% [scene_path, actual, expected])
		return false
	return true
