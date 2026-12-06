class_name ArmorComponent
extends ComponentBase

## 防具组件：把 ZombieData.armors（id 列表）装配成多层护甲。
##
## 设计要点：
##   - **多层可叠加**：armors = ["bucket", "cone"] → 索引 0 是最外层（先挨打），
##     外层的血扣光才轮到内层，最后才扣本体。**数组顺序是唯一的层序权威**。
##   - **数据驱动**：一层防具长什么样在 ArmorDefinition 里（血量 / 标志位 / 阶段阈值 /
##     阶段节点名 / 音效），组件只负责"按数据装、按伤害换阶段"。
##   - **缺什么就少什么**：没有数据、没有节点、没有音效，都不影响属性生效——
##     只是看不见 / 听不见。这样没做美术的防具也能先用起来。
##   - 一击只作用于最外层，**默认不溢出**（和原版一致）；需要溢出可以开 overflow_damage。
##
## ## 三槽与材质（照抄 PvZ_HE 的 `ARMOR_METHOD_FLAGS`）
##
## 每一层在 `ArmorDefinition.flags` 里带一个**槽位位**（BODY / SHIELD / HELM）：
##   - 受击时按 `armors` 顺序找"这次命中能打到"的第一层（`HitInfo.armor_slots`）。
##   - 抛射物（投手）的 `armor_slots` 不含 SHIELD → **整层跳过手持盾**，
##     直接吃头盔 / 本体。这就是"投手打不到铁门"的实现，与材质无关。
##   - `METALLIC` 只是**材质标记**，唯一用途是给磁力菇一类"吸金属"能力查询
##     （`metal_layers()` / `has_metal()`），**不参与任何伤害分支**。
##
## P01 用 `armorShield / armorHelm / armorBody` 三个数组分开遍历；这里不那样做，
## 因为本项目的 `armors` 数组顺序已经是层序权威（AGENTS §4），再分三份就是第二份顺序。
## 顺序遍历 + 槽位过滤与分组遍历等价：同一个僵尸的盾必然配在盔的外侧。
##
## 阶段节点在美术树里按名字找（ArmorDefinition.stage_parts 填场景里的节点名），
## 同一层里只让"当前阶段"的节点可见，其余隐藏。
##
## `stage_parts` 填的是 **gate 容器**（`gate_head_armor_cone_norm` 之类），不是里面的精灵：
## 动画会把精灵自己的 `visible` 逐帧写一遍，改精灵会被覆盖；容器不在轨道里，
## 关容器 = 整组不画。和僵尸断臂/掉头（`BodyStage`）是同一条规则，
## 流程见 `docs/部件阶段与容器显隐.md`。

## 一击打穿一层后，多余伤害是否继续打到下一层 / 本体。默认关（原版行为）。
## 层上带 `ABSORBOVERFLOW` 时无论如何都吞掉溢出。
@export var overflow_damage: bool = false

## 一次吸收的结果。
##
## 拆成两块是因为 `PASSDAMAGE`（穿透型护盾）要**同时**打本层和本体：
## `bypass` 走本体，`to_body` 走"这一发剩下的、还没被防具吃掉的量"。
## 两者相加 = 最终落到本体的伤害；`amount - to_body - bypass` = 被防具吃掉的部分。
class Result:
	## 继续落到本体（或下一层）的量。
	var to_body: float = 0.0
	## 穿透：额外直接打到本体的量（本层照扣同样多）。默认 0。
	var bypass: float = 0.0

## 一层护甲。
class Layer:
	var data: ArmorDefinition
	var hp: float = 0.0
	var stage: int = 0
	## 每个阶段对应的场景节点（找不到就是 null，不影响属性）。
	var parts: Array[Node2D] = []

## 当前护甲层。索引 0 = 最外层。
var layers: Array[Layer] = []

var _built: bool = false


func _init() -> void:
	component_id = &"armor"


func _on_bind() -> void:
	# 构建要等 ctx 注入（要查工厂里的 ArmorDefinition），推迟到 setup()。
	pass


## 由 CharacterBase 在 spawn 之后调用（此时 ctx / factory 就绪）。
##
## 数据来源：僵尸取 `ZombieDefinition.armors`，植物取 `PlantDefinition.armors`
## （坚果的"开大铁甲"走这条）。植物若声明 `armor_on_food = true`，**出生不穿**——
## 由叶绿素大招调 `grant()` 现场装一层，之后和普通防具完全一样（吃伤害 / 换阶段 / 碎掉）。
func setup() -> void:
	if _built:
		return
	_built = true

	var pd := host.data as PlantDefinition
	if pd != null and pd.armor_on_food:
		return

	for id in _armor_ids():
		_add_layer(id, false)

	_refresh_all()


## 现场装一层防具（叶绿素开大 / 临时护盾）。**索引 0 = 最外层**，所以插到队首。
## 同一 id 已经在身上时返回 false（重复喂叶绿素不会叠第二套甲）。
func grant(id: StringName) -> bool:
	if id == &"" or has_layer(id):
		return false
	if not _add_layer(id, true):
		return false
	_refresh_all()
	return true


## 身上有没有这一层（按防具 id 查）。**已经打碎的层不算**（先清掉 0 血层）。
func has_layer(id: StringName) -> bool:
	_drop_broken()
	for layer in layers:
		if layer.data.id == id:
			return true
	return false


## 这一层当前处于第几档（0 = 完好；-1 = 身上没有这层）。
func stage_of(id: StringName) -> int:
	_drop_broken()
	for layer in layers:
		if layer.data.id == id:
			return layer.stage
	return -1


## 宿主数据声明的防具 id（僵尸 / 植物两种定义都认）。
func _armor_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	var zd := host.data as ZombieDefinition
	if zd != null:
		out.assign(zd.armors)
		return out
	var pd := host.data as PlantDefinition
	if pd != null:
		out.assign(pd.armors)
	return out


## 装一层。`outermost = true` 时插到队首（运行时 grant 的甲在外侧）。
func _add_layer(id: StringName, outermost: bool) -> bool:
	if id == &"":
		return false
	if not GameData.has_armor(id):
		push_warning("防具数据找不到：%s（检查 DataPacks.ARMORS）" % id)
		return false
	var data: ArmorDefinition = GameData.get_armor(id)
	var layer := Layer.new()
	layer.data = data
	layer.hp = data.max_hp
	layer.parts = _resolve_parts(data)
	if outermost:
		layers.push_front(layer)
	else:
		layers.append(layer)
	return true


# ------------------------------------------------------------------
# 伤害
# ------------------------------------------------------------------

## 吸收伤害。返回**这一发之后怎么走**（见 `Result`）。
##
## - 按 `armors` 顺序找第一层"这次命中打得到"的防具（槽位过滤，见类注释）。
## - 默认一击只作用于那一层（不溢出）；`overflow_damage` 打开后才把多余的往下传。
## - 层上带 `ABSORBOVERFLOW` 时强制吞掉溢出。
## - 层上带 `INVINCIBLE` 时整层吞掉，连溢出都不产生。
## - 层上带 `PASSDAMAGE` 时，同一发**同时**打本层和本体（`Result.bypass`）。
func absorb(hit: HitInfo, amount: float) -> Result:
	var res := Result.new()
	res.to_body = amount
	_drop_broken()
	if layers.is_empty() or amount <= 0.0:
		return res

	var index := _first_absorbable(hit.armor_slots)
	if index < 0:
		# 没有任何一层能接这一发（例如只剩手持盾、来的是抛射物）：原样落到本体。
		return res

	var layer := layers[index]

	if layer.data.has_flag(GameEnums.ArmorFlag.INVINCIBLE):
		res.to_body = 0.0
		return res

	var effective: float = amount
	if hit != null and hit.kind == GameEnums.DamageKind.FIRE:
		effective *= maxf(0.0, layer.data.fire_damage_mult)
	var dealt := minf(effective, layer.hp)
	layer.hp -= dealt
	if layer.data.has_flag(GameEnums.ArmorFlag.DAMAGEABLE):
		_refresh(layer)
	_play_hit_sfx(layer)

	if layer.data.has_flag(GameEnums.ArmorFlag.PASSDAMAGE):
		res.bypass = amount

	if layer.hp <= 0.0:
		_break_layer(layer, dealt)

	if layer.data.has_flag(GameEnums.ArmorFlag.ABSORBOVERFLOW):
		res.to_body = 0.0
	elif overflow_damage:
		res.to_body = maxf(0.0, amount - dealt)
	else:
		res.to_body = 0.0
	return res


## 从最外层开始找第一层"这次命中打得到"的防具，返回下标；没有返回 -1。
## `slot_mask` 来自 `HitInfo.armor_slots`：抛射物不含 SHIELD 位，于是整层跳过手持盾。
func _first_absorbable(slot_mask: int) -> int:
	for i in layers.size():
		if (layers[i].data.slot_mask() & slot_mask) != 0:
			return i
	return -1


## 当前是否还有护甲（给 UI / 规则查询用）。
func has_armor() -> bool:
	return not layers.is_empty()


## 某一层当前血量（没有该层 / 已经打掉 = 0）。会顺手清掉已破层。
## 读报僵尸用它判断报纸是否已经碎了。
func layer_hp(id: StringName) -> float:
	_drop_broken()
	for layer in layers:
		if layer.data.id == id:
			return layer.hp
	return 0.0


## 是否还有金属防具 —— 磁力菇一类"吸金属"能力的判据。
## **与伤害无关**：金属只影响能不能被吸走，不影响能不能被打。
func has_metal() -> bool:
	for layer in layers:
		if layer.data.is_metal():
			return true
	return false


## 所有金属防具层（最外层在前）。磁力菇按这个顺序挑要吸走的那一件。
func metal_layers() -> Array[Layer]:
	var out: Array[Layer] = []
	for layer in layers:
		if layer.data.is_metal():
			out.append(layer)
	return out


## 是否阻挡穿透型弹体继续飞（`CANT_PENETRATE`）。
func blocks_penetration() -> bool:
	for layer in layers:
		if layer.data.has_flag(GameEnums.ArmorFlag.CANT_PENETRATE):
			return true
	return false


## 最外层的护甲数据（没有就是 null）。

# ------------------------------------------------------------------
# 内部
# ------------------------------------------------------------------

## 按数据里的节点名，在美术树里把每个阶段的节点都找出来（找不到就是 null + 告警一次）。
func _resolve_parts(data: ArmorDefinition) -> Array[Node2D]:
	var out: Array[Node2D] = []
	var root: Node = null
	if host != null and host.visual != null:
		root = host.visual.sprite
	for part_name in data.stage_parts:
		var found: Node2D = null
		if root != null and part_name != &"":
			found = _find_named(root, part_name)
			if found == null:
				# 预制体删掉 Point 后容器本来就不在场景里：只要 data.json 的 groups
				# 能对上这个名字，GPU 变体仍然可用，不要误报"改名"。
				var visual: VisualComponent = host.visual if host != null else null
				if visual == null or not visual.has_part_group(part_name):
					# 改名会静默失效，不如吵一声（每层每阶段只报一次，不刷屏）。
					push_warning("ArmorComponent: 防具 %s 的阶段容器 %s 不在美术树里" % [
						data.id, part_name])
		out.append(found)
	return out


func _find_named(root: Node, target: StringName) -> Node2D:
	for c in root.get_children():
		if c.name == target and c is Node2D:
			return c as Node2D
		var found := _find_named(c, target)
		if found != null:
			return found
	return null


func _refresh_all() -> void:
	for layer in layers:
		_refresh(layer)


## 按血量比例算当前阶段，切换该层节点的可见性。
func _refresh(layer: Layer) -> void:
	var stages := layer.data.damage_stages
	if stages.is_empty():
		return
	var ratio := 1.0
	if layer.data.max_hp > 0.0:
		ratio = clampf(layer.hp / layer.data.max_hp, 0.0, 1.0)

	# 阈值是“进入下一档的门槛”（从高到低）：
	#   stages = [1.0, 0.66, 0.33] → 100%~66% 完好（0），66%~33% 中度（1），33%~0 重度（2）
	# ratio 低于门槛才退到下一档，所以 1.0 门槛时 stage 仍是 0。
	var stage := 0
	for i in stages.size():
		if ratio < stages[i]:
			stage = i
		else:
			break
	layer.stage = stage

	for i in layer.parts.size():
		var node := layer.parts[i]
		if node != null and is_instance_valid(node):
			node.visible = (i == stage)
		# 没有容器节点（Point 已删）时靠数据组名换 GPU 变体。
		if i < layer.data.stage_parts.size() and host != null and host.visual != null:
			host.visual.set_part_visible(layer.data.stage_parts[i], i == stage)
	_notify_variant()


## 这一层碎了：把当前阶段的节点"摘"下来做掉落物，再全部隐藏。
## 容器显隐变了：让 GPU 视觉层重算变体。
func _notify_variant() -> void:
	if host == null:
		return
	var v = host.get_component(&"visual")
	if v != null and v.has_method(&"invalidate_variant"):
		v.call(&"invalidate_variant")


func _break_layer(layer: Layer, dealt: float) -> void:
	# DROPABLE 决定"碎掉时有没有碎片飞出去"；不带该位的防具直接消失（如一次性护盾）。
	if layer.data.has_flag(GameEnums.ArmorFlag.DROPABLE):
		_spawn_drop(layer, dealt)
	for i in layer.parts.size():
		var node := layer.parts[i]
		if node != null and is_instance_valid(node):
			node.visible = false
		if i < layer.data.stage_parts.size() and host != null and host.visual != null:
			host.visual.set_part_visible(layer.data.stage_parts[i], false)
	_notify_variant()
	# 外层碎了之后，内层要重新刷一次（确保它自己的节点是可见的）。
	_refresh_lower_layers()


## 防具掉落：用这一层"当前阶段"的节点做素材（路障 / 铁桶飞出去）。
## 和僵尸断肢同一套 DropPiece，只是来源是防具的 gate 容器里的贴图。
## 打碎它的那一击越疼，崩得越远；并且只在本行（band，下边界是**站立线**＝脚边，
## 不是行下边界，否则碎块看着会掉到僵尸前面去）。
func _spawn_drop(layer: Layer, dealt: float) -> void:
	if host == null or host.ctx == null:
		return
	# 掉的是**当前档**的贴图（打碎瞬间多半是 damage_02）：碎掉的就是这一档，
	# 视觉上"你打烂的那只桶飞出去了"，别偷偷换成完好那只。
	var src: Sprite2D = null
	if not layer.parts.is_empty():
		src = _first_sprite(layer.parts[clampi(layer.stage, 0, layer.parts.size() - 1)])
	if src == null:
		return
	var grid: BattleGrid = host.ctx.grid
	var line: int = host.line
	var bottom: float = grid.line_stand_y(line)
	var top: float = bottom - grid.cell_size.y
	# 只有 y 有意义：横向不限制，碎片可以飞出草坪
	var band := Rect2(0.0, top, 0.0, bottom - top)
	# 抬到**本行最上层**（本行所有僵尸的部件之上）：僵尸部件的 z_index 是相对父节点的
	# （外侧手臂 +37~41），只给 +20 会被那只手臂遮住。
	var z: int = grid.z_row_top(line)
	var mult: float = 1.0
	var v_mult: float = 1.0
	var hit: HitInfo = host.last_hit if host != null else null
	var t := GameData.get_tuning()
	if hit != null and t != null and (hit.kind == GameEnums.DamageKind.EXPLOSIVE or hit.tag == &"ash"):
		mult = t.drop_ash_mult
		v_mult = t.drop_ash_vertical_mult
	DropPiece.spawn_from(host.ctx.entity_root, host.ctx.clock, src, bottom, dealt,
			band, z, 1.0, mult, v_mult)


## 死亡时把**还没被打碎**的护甲按当前阶段掉下来并隐藏。
## 用 `_spawn_drop` 取 `parts[layer.stage]`，掉的正是那一只。
##
## 触发场景不只是灰烬击杀：穿透类伤害、以及"掉头阈值先到"的死亡都会留下完整护甲，
## 不处理的话无头僵尸会顶着路障/铁桶演完整段 die（用户报的"掉头没隐藏防具"）。
## 处理完把该层血量置 0，重复调用不会掉两份。
func drop_layers_on_death(dmg: float) -> void:
	for layer in layers:
		if layer.hp <= 0.0 or layer.parts.is_empty():
			continue
		if layer.data.has_flag(GameEnums.ArmorFlag.DROPABLE):
			_spawn_drop(layer, dmg)
		for node in layer.parts:
			if node != null and is_instance_valid(node):
				node.visible = false
		if host != null and host.visual != null:
			for part_name in layer.data.stage_parts:
				host.visual.set_part_visible(part_name, false)
		layer.hp = 0.0
	_notify_variant()


func _first_sprite(root: Node) -> Sprite2D:
	if root == null or not is_instance_valid(root):
		return null
	if root is Sprite2D and (root as Sprite2D).texture != null:
		return root as Sprite2D
	for c in root.get_children():
		var s := _first_sprite(c)
		if s != null:
			return s
	return null


func _refresh_lower_layers() -> void:
	for i in range(1, layers.size()):
		_refresh(layers[i])


func _drop_broken() -> void:
	while not layers.is_empty() and layers[0].hp <= 0.0:
		var broken: Layer = layers.pop_front()
		for node in broken.parts:
			if node != null and is_instance_valid(node):
				node.visible = false
		if not layers.is_empty():
			_refresh(layers[0])


func _play_hit_sfx(layer: Layer) -> void:
	# 音效统一走 AudioManager：数据里只存语义 id，资源缺省时静默跳过。
	AudioManager.play(layer.data.hit_sfx)
