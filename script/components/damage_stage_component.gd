class_name DamageStageComponent
extends ComponentBase

## 僵尸身体阶段：血量跌破阈值 → **切换容器显隐**（断臂 / 掉头），并掉一片。
##
## 思路来自参考工程「新建游戏项目」的 DamageStateComponent（阈值 → 换表现）。
## 那边是 `sprite_appear` / `sprite_disappear` + `node_drop`，我们用同样的三段：
##
##   断臂（0.66）：隐藏 part_arm_outer，显示 part_arm_outer_break，掉 hand.png
##   掉头（0.33）：隐藏 part_head，掉 head.png
##
## **必须隐藏容器、不能隐藏里面的精灵**：转换器为每个精灵都导出了 `:visible` 轨道，
## 动画每帧都会把精灵的 visible 写一遍 —— 直接改精灵下一帧就被覆盖。
## 容器不在任何轨道里，子节点跟着父节点不画。见 docs/部件阶段与容器显隐.md。
##
## 掉落规则：
##   - **首选 `Point/anim/ParticleDrops/<head|arm>`**：转换器烘好的专用掉落件（整套美术，
##     有下巴、眼睛、多只手），按身体容器的世界缩放做一次等比归一化后整组飞出。
##   - 没有粒子掉落件时退回**专用掉落图**（`BodyStage.drop_texture`），再退到身上容器 / 单精灵。
##   - **最后一击越疼，崩得越远**：冲量按 `dealt / 满血` 缩放（DropPiece.power）。
##   - **只在本行**：飞行被限制在所在行的格子条带里。
##
## 阶段**只进不退**：血回满也不会把已经断掉的手臂接回去。

## 已经进入的阶段数（0 = 完好）。
var stage: int = 0


## 是否已进入**最后一段**身体阶段（掉头）—— 即"临界/弥留"状态。
## 阶段只进不退，进了最后一段就不会再出来。
func is_final_stage() -> bool:
	var stages := _stages()
	return not stages.is_empty() and stage >= stages.size()

## 同一条告警只打一次（每帧扣血都会走这里）。
var _warned: Dictionary[StringName, bool] = {}


func _init() -> void:
	component_id = &"damage_stage"


## 由僵尸在每次真正扣到本体血量之后调用（见 DamageSystem）。
## `dealt` = 这一次真正打进本体的伤害，用来决定掉落物崩多远。
## 出生时的初始容器状态：正常件显示、备用件隐藏。
##
## 不能依赖场景默认值：普通 / 读报场景里 `part_arm_outer_break` 默认是可见的，
## 而且动画轨道也可能先把备用件画出来一帧。统一在出生时按数据表声明重置一次，
## 之后瞟到断臂阈值再走 `_enter()` 反过来。
func reset_parts() -> void:
	stage = 0
	var art: Node = host.visual.sprite if host.visual != null else null
	if art == null:
		return
	for st: BodyStage in _stages():
		for part: StringName in st.hide_parts:
			_set_visible(art, part, true)
		for part: StringName in st.show_parts:
			_set_visible(art, part, false)


func on_damaged(dealt: float = 0.0) -> void:
	# 显式标类型：本项目把"从 Variant 推断类型"设成错误级，不能用 :=
	var health: HealthComponent = host.health
	if health == null or health.max_hp <= 0.0:
		return
	var stages: Array[BodyStage] = _stages()
	if stages.is_empty():
		return

	var ratio: float = clampf(health.hp / health.max_hp, 0.0, 1.0)
	# 掉落初速要按**这一击请求了多少伤害**算，不是按 health.take() 实际扣掉多少：
	# 1800 点爆炸打 270 血的僵尸，dealt 只有 270，上限解除了也飞不远。
	# 上限已解除（2026-11-15），这里必须让大伤害真正体现在初速上。
	var power: float = dealt
	var hit: HitInfo = host.last_hit if host != null else null
	if hit != null:
		power = maxf(dealt, hit.amount)
	# 阈值从高到低配置；跌破一个就进入下一阶段，可以一次跨多档（大伤害）。
	while stage < stages.size() and ratio <= stages[stage].threshold:
		_enter(stages[stage], power)
		stage += 1


# ------------------------------------------------------------------
# 内部
# ------------------------------------------------------------------

func _stages() -> Array[BodyStage]:
	var zd := host.data as ZombieDefinition
	if zd == null:
		return []
	return zd.body_stages


func _enter(st: BodyStage, dealt: float) -> void:
	var art: Node = host.visual.sprite if host.visual != null else null
	if art == null:
		return

	# 1) 先显示备用件、再隐藏原部件：两个容器互不重叠，顺序只为读起来顺。
	for part_name in st.hide_parts:
		_set_visible(art, part_name, false)
	for part_name in st.show_parts:
		_set_visible(art, part_name, true)
	_notify_variant()

	# 2) 掉一片下来（可选）
	_spawn_drop(art, st, dealt)


## 容器显隐变了：让 GPU 视觉层重算变体（防具/断肢的 mesh 组合）。
func _notify_variant() -> void:
	if host == null:
		return
	var v = host.get_component(&"visual")
	if v != null and v.has_method(&"invalidate_variant"):
		v.call(&"invalidate_variant")


func _spawn_drop(art: Node, st: BodyStage, dealt: float) -> void:
	if st.drop_texture == null and st.drop_part == &"" and st.drop_group == &"":
		return
	# 锚点：优先用 drop_part 这个部件的世界坐标（断臂就在肩上飞出去，掉头就在颈部）。
	# 没填 drop_part 但有图时，退到身体中上部。
	var anchor := Vector2.ZERO
	var src: Sprite2D = null
	# 独立 GPU 单位：主播放器与 `Point/anim` 下的部件精灵在第一个 tick 就被删了
	# （见 `VisualComponent._try_standalone`），按名字查精灵**必然**查不到。
	# 那是既定事实，不是缺资源 —— 不要在这里刷警告（2026-12-06：每只僵尸死亡
	# 都会打两条 "掉落锚点找不到精灵"，把真正的警告埋掉了）。
	var standalone: bool = host.visual != null and host.visual.is_standalone()
	if st.drop_part != &"" and not standalone:
		src = _find_named(art, st.drop_part) as Sprite2D
		if src == null:
			_warn_once(st.drop_part, "DamageStage: 掉落锚点找不到精灵 %s" % st.drop_part)
	if src != null:
		anchor = src.global_position
	else:
		anchor = host.global_position + Vector2(0.0, -host.body_height() * 0.6)

	# 缩放跟随**角色美术的缩放**（僵尸美术根是 1.37）：掉落图是画师原始尺度，和角色本体
	# 同一套；部件精灵自己的 scale 是 0.78125（转换器归一化过），不能直接拿来用。
	var piece_scale: Vector2 = _character_scale(src)
	var band: Rect2 = _row_band()
	var ground_y: float = band.position.y + band.size.y
	# z 用**本行最上层**：碎片要看得见（放太后面会被身体彻底挡住）。
	# "别挡在身上"靠的是**向后崩**（dir = +1），不是靠压 z —— 压到后面就直接看不见了。
	# 碎片要比**本行所有僵尸的所有部件**都高：僵尸部件的 z_index 是相对父节点的
	# （外侧手臂自身 +37~41），只按"本行某只僵尸的 z"给会被那只手臂盖住。
	var z: int = host.ctx.grid.z_row_top(host.line)
	# 初速直接按**这一击的伤害**算（不是血量比例）：擦伤只掉在脚边，一击打死崩很远。
	var hit_damage: float = dealt

	# **向后崩**：僵尸朝左走，伤害来自左（前方），所以碎片应该被推向右（后方）。
	# 往左崩会看起来"掉在前面"——这就是玩家说的"很靠前"。
	# 偏移量是全局手感（tuning.drop_launch_offset），不在代码里写死。
	var dir := 1.0
	var t := GameData.get_tuning()
	# 击杀类型 → 掉落强度：灰烬爆炸横向 1.5 倍 + 往上炸飞一点；上勾拳致死的头飞更高。
	var launch_mult: float = 1.0
	var vertical_mult: float = 1.0
	var hit: HitInfo = host.last_hit if host != null else null
	if hit != null and t != null:
		if hit.kind == GameEnums.DamageKind.EXPLOSIVE or hit.tag == &"ash":
			launch_mult = t.drop_ash_mult
			vertical_mult = t.drop_ash_vertical_mult
		if hit.tag == &"uppercut" and _stage_drop_kind(st) == &"head":
			vertical_mult = maxf(vertical_mult, t.drop_uppercut_head_mult)
	# 数据缺失时退化成"不偏移"（GameData 已经报过错），不要在这里再写一份默认数字
	var launch: Vector2 = t.drop_launch_offset if t != null else Vector2.ZERO
	anchor += Vector2(dir * absf(launch.x), launch.y)

	# 整组掉落（首选）：转换器烘在 `Point/anim/ParticleDrops/<head|arm>` 里的专用掉落件。
	# **那份副本没有跟着本体的归一化缩放**（精灵是 1.0，本体部件是 0.78125），
	# 直接抄世界变换会大 1/0.78125 ≈ 1.28 倍 —— 玩家说的"部件特别大"。
	# 用身体同名容器的世界缩放做一次等比还原，内部相对位置 / 朝向保持粒子动画原样。
	var particle_group := _particle_group(art, st)
	if particle_group != null:
		var norm := _particle_norm_scale(art, st, particle_group)
		if norm > 0.0 and DropPiece.spawn_group(host.ctx.entity_root, host.ctx.clock,
				particle_group, ground_y, hit_damage, band, z, dir, norm,
				launch_mult, vertical_mult) != null:
			return

	# 没有粒子掉落件时，退到数据显式指定的组：
	# `drop_group` 填**角色身上的容器名**（`part_head` / `part_arm_outer`）时抄身上那片。
	if st.drop_group != &"":
		if not String(st.drop_group).begins_with("particles:"):
			var group: Node2D = _find_named(art, st.drop_group)
			if group != null and group.get_child_count() > 0:
				DropPiece.spawn_group(host.ctx.entity_root, host.ctx.clock, group,
					ground_y, hit_damage, band, z, dir, launch_mult, vertical_mult)
				return
		# 独立 GPU：精灵树在第一次 tick 就被删了，上面那条基于 Sprite2D 的整组掉落拿不到图。
		# 直接从**烘焙图集**按当前帧拼出同名的部件组（几何口径与 shader 一致），
		# 再走同一条掉落物理（同一份 hit_damage / band / z / 崩飞方向）。
		if host.visual != null and host.ctx != null:
			var baked: Node2D = host.visual.bake_drop_group(st.drop_group)
			if baked != null:
				# 粒子副本没有跟着本体归一化，直接用会比本体大约 1.28 倍；
				# `bake_drop_group` 已按同名部件的矩阵缩放比算好还原倍率。
				var norm: float = float(baked.get_meta(&"drop_uniform_scale", 1.0))
				var made: DropPiece = DropPiece.spawn_group(host.ctx.entity_root, host.ctx.clock,
					baked, ground_y, hit_damage, band, z, dir, norm, launch_mult, vertical_mult)
				baked.queue_free()
				if made != null:
					return
		if not String(st.drop_group).begins_with("particles:"):
			_warn_once(st.drop_group, "DamageStage: 掉落组容器找不到 %s" % st.drop_group)

	if st.drop_texture != null:
		DropPiece.spawn_texture(host.ctx.entity_root, host.ctx.clock, st.drop_texture,
			anchor, piece_scale, ground_y, z, hit_damage, band, dir,
			launch_mult, vertical_mult)
	elif src != null:
		DropPiece.spawn_from(host.ctx.entity_root, host.ctx.clock, src, ground_y,
			hit_damage, band, -1, 0.0, launch_mult, vertical_mult)


## 找 `Point/anim/ParticleDrops/<组>`：`drop_group = particles:xxx` 时用显式名，
## 否则按阶段语义（断臂 → arm、掉头 → head）自动挑。
func _particle_group(art: Node, st: BodyStage) -> Node2D:
	var key := ""
	if st.drop_group != &"" and String(st.drop_group).begins_with("particles:"):
		key = String(st.drop_group).trim_prefix("particles:")
	else:
		key = String(_stage_drop_kind(st))
	if key == "":
		return null
	var drops := host.find_child("ParticleDrops", true, false) as Node2D
	if drops == null and art != null:
		drops = art.find_child("ParticleDrops", true, false) as Node2D
	if drops == null:
		return null
	var group := drops.get_node_or_null(key) as Node2D
	if group == null or group.get_child_count() == 0:
		return null
	return group


## 把 ParticleDrops 的烘制副本归一化到本体尺寸。
##
## 这份副本是收集工具从 `particles` 动画里烘出来的静态件：组内精灵的变换是相对
## **锚点部件**的，锚点自身 0.78125 的归一化缩放被烘掉了；直接掉会按 Point 的 1.37 出图，
## 比身上大 1/0.78125 ≈ 1.28 倍。用身体同名容器的世界缩放 ÷ 粒子组的世界缩放还原。
## 返回 0 表示找不到参照（调用方退回身体容器，避免又掉出巨大的碎片）。
func _particle_norm_scale(art: Node, st: BodyStage, particle_group: Node2D) -> float:
	var body := _body_drop_container(art, st)
	if body == null:
		return 0.0
	var body_scale: float = DropPiece.group_world_scale(body)
	var part_scale: float = DropPiece.group_world_scale(particle_group)
	if body_scale <= 0.0 or part_scale <= 0.0:
		return 0.0
	return body_scale / part_scale


## 归一化参照：身上那个被隐藏的部件容器（`part_head` / `part_arm_outer`）。
## 数据里显式写了身体容器就用它；只写了 `particles:` 时按 `hide_parts` 找。
func _body_drop_container(art: Node, st: BodyStage) -> Node2D:
	if st.drop_group != &"" and not String(st.drop_group).begins_with("particles:"):
		var explicit := _find_named(art, st.drop_group)
		if explicit != null and explicit.get_child_count() > 0:
			return explicit
	for part: StringName in st.hide_parts:
		var found := _find_named(art, part)
		if found != null and found.get_child_count() > 0:
			return found
	return null



## 角色美术的**绝对**缩放（原生 × 数据倍率）。
## 以前是 `精灵.global_scale / 精灵.scale` 反推 —— 部件精灵自己的 scale 是转换器归一化过的
## （0.78125），global 里又混着 Point 的缩放，绕两层才得到 1.37。
## 现在结构里有明确的"美术变换层"，直接问 VisualComponent 就行。
## （僵尸：0.78125 × 1.37 = 1.07 → 1.07 / 0.78125 = 1.37）。
## 这样掉落物和僵尸本体是同一比例，不会出现"手比胳膊小一圈"。

## 阶段语义 → 粒子分类。0.5 断臂阶段 hide part_arm_outer → arm；掉头阶段 hide part_head → head。
func _stage_drop_kind(st: BodyStage) -> StringName:
	for part: StringName in st.hide_parts:
		var key := String(part).to_lower()
		if key.contains("head"):
			return &"head"
		if key.contains("arm") or key.contains("hand"):
			return &"arm"
	var drop_part := String(st.drop_part).to_lower()
	if drop_part.contains("head") or drop_part.contains("skull") or drop_part.contains("jaw"):
		return &"head"
	if drop_part.contains("arm") or drop_part.contains("hand"):
		return &"arm"
	return &""

func _character_scale(_src: Sprite2D) -> Vector2:
	var v: VisualComponent = host.visual if host != null else null
	var s: float = v.art_scale() if v != null else 1.0
	return Vector2(s, s)


## 纵向范围：行顶 .. **站立线**。**横向不限制**（碎片可以飞出草坪落到人行道上）。
##
## 下边界特意用 `line_stand_y`（脚踩的那条线）而不是 `line_ground_y`（行下边界）：
## 后者比脚还低半格，碎片落上去看着像"掉到僵尸前面去了"——就是玩家说的"很靠前"。
## 落在脚边才是"往后掉"。
func _row_band() -> Rect2:
	var ctx: BattleContext = host.ctx
	if ctx == null or ctx.grid == null:
		return Rect2()
	var grid: BattleGrid = ctx.grid
	var line: int = host.line
	var bottom: float = grid.line_stand_y(line)
	var top: float = bottom - grid.cell_size.y
	# 只有 y 有意义：x/宽 填 0，DropPiece 只卡纵向
	return Rect2(0.0, top, 0.0, bottom - top)


## 切一个容器的显隐。**先问视觉层**：预制体删掉 Point 后没有容器节点，
## 但 data.json 的 groups 里仍有同名组，视觉层会据此换 GPU 变体 mesh。
## 找不到任何目标才报警一次 —— 改名会静默失效，不如吵一声。
func _set_visible(root: Node, target: StringName, value: bool) -> void:
	if host != null and host.visual != null and host.visual.set_part_visible(target, value):
		return
	var node: Node2D = _find_named(root, target)
	if node == null:
		_warn_once(target, "DamageStage: 美术树里找不到容器 %s（改名了？）" % target)
		return
	node.visible = value


func _warn_once(key: StringName, msg: String) -> void:
	if _warned.has(key):
		return
	_warned[key] = true
	push_warning(msg)


## 按名字找部件容器 / 精灵。**跳过 `ParticleDrops` 子树**：
## 那是烘好的掉落美术副本（既有 `head` 也有和身上同名的节点），掉落走它、
## 但"身上的容器"必须只认本体那份，别让 DFS 顺序决定找到哪一份。
## 掉落件的尺寸参照也按本体算（见 `_particle_norm_scale`）。
func _find_named(root: Node, target: StringName) -> Node2D:
	for c in root.get_children():
		if c is Node2D and c.name == &"ParticleDrops":
			continue
		if c is Node2D and c.name == target:
			return c as Node2D
		var found := _find_named(c, target)
		if found != null:
			return found
	return null
