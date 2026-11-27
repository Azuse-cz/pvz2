class_name DataValidator
extends RefCounted

## 数据完整性检查。只读，不修改 Catalog。
##
## 错误（errors）：数据不可用 —— 缺 ID、ID 重复、Catalog 缺失、跨域引用断裂。
## 警告（warnings）：数据可用但值得注意 —— 缺美术 prefab、缺贴图、阶段数不匹配等。
##
## 由 GameData 在加载后调用；也可以单独在测试/编辑器脚本里调用。

class Report:
	var errors: Array[String] = []
	var warnings: Array[String] = []

	func ok() -> bool:
		return errors.is_empty()

	func summary() -> String:
		return "errors=%d warnings=%d" % [errors.size(), warnings.size()]

	func print_all(prefix: String = "GameData") -> void:
		for e in errors:
			push_error("%s: %s" % [prefix, e])
		for w in warnings:
			push_warning("%s: %s" % [prefix, w])


static func validate(catalog: GameCatalog) -> Report:
	var r := Report.new()
	if catalog == null:
		r.errors.append("GameCatalog 为空（检查 script/data/packs.gd 的登记）")
		return r

	if catalog.schema_version != GameCatalog.SCHEMA_VERSION:
		r.warnings.append("schema_version=%d，当前代码期望 %d" % [
			catalog.schema_version, GameCatalog.SCHEMA_VERSION
		])

	_validate_plants(catalog.plants, r)
	_validate_cards(catalog.cards, catalog.plants, r)
	_validate_zombies(catalog.zombies, r)
	_validate_armors(catalog.armors, r)
	_validate_projectiles(catalog.projectiles, r)
	_validate_audios(catalog.audios, r)
	_validate_tuning(catalog.tunings, r)
	_validate_events(catalog.events, r)
	_validate_modules(catalog.modules, r)
	_validate_stages(catalog.stages, r)
	_validate_cross_refs(catalog, r)
	return r


# ------------------------------------------------------------------
# 各数据域
# ------------------------------------------------------------------

static func _validate_plants(entries: Array[PlantDefinition], r: Report) -> void:
	if entries.is_empty():
		r.errors.append("植物数据为空（检查 DataPacks.PLANTS）")
		return
	_check_ids("植物", entries, r)
	for raw in entries:
		var d: PlantDefinition = raw as PlantDefinition
		if d == null:
			continue
		_check_common("植物", d, r)
		if d.faction != GameEnums.Faction.PLANT:
			r.warnings.append("植物 %s 的 faction=%d，不是 PLANT" % [d.id, d.faction])
		if d.prefab_path.is_empty():
			r.warnings.append("植物 %s 没有 prefab（等待美术接入，工厂会跳过）" % d.id)
		else:
			_check_prefab_path("植物 %s 的 prefab" % d.id, d.prefab_path, r)
		# 数值是"唯一来源"，就必须是有效值：0 会让植物一出场就死
		if d.max_hp <= 0.0:
			r.errors.append("植物 %s 的 max_hp 必须大于 0（数据表必填）" % d.id)
		if d.visual_scale <= 0.0:
			r.errors.append("植物 %s 的 visual_scale 必须大于 0（1 = 预制体原生大小）" % d.id)
		if d.fire_interval < 0.0:
			r.errors.append("植物 %s 的 fire_interval 不能为负数" % d.id)
		if d.produce_interval < 0.0:
			r.errors.append("植物 %s 的 produce_interval 不能为负数" % d.id)
		# 发射方式（怎么飞）是植物数据的一部分，ARC 的参数必须是有效值
		if d.motion == ProjectileDefinition.Motion.ARC:
			if d.arc_time <= 0.0:
				r.errors.append("植物 %s 是抛投，但 arc_time <= 0（弹丸会永远飞）" % d.id)
			if d.arc_range_cells <= 0.0:
				r.errors.append("植物 %s 是抛投，但 arc_range_cells <= 0" % d.id)
			if d.arc_height <= 0.0:
				r.warnings.append("植物 %s 的 arc_height <= 0（抛物线会画成平线）" % d.id)


## 卡片是 UI 条目，与植物实体分开校验：价格 / 冷却属于卡，prefab 属于植物。
static func _validate_cards(entries: Array[CardDefinition], plants: Array[PlantDefinition], r: Report) -> void:
	if entries.is_empty():
		r.errors.append("卡片数据为空（检查 DataPacks.CARDS）")
		return
	_check_ids("卡片", entries, r)

	var known: Dictionary[StringName, bool] = {}
	for raw in plants:
		var p: PlantDefinition = raw as PlantDefinition
		if p != null:
			known[p.id] = true

	var seen: Dictionary[StringName, StringName] = {}
	for raw in entries:
		var c: CardDefinition = raw as CardDefinition
		if c == null:
			continue
		_check_common("卡片", c, r)
		if c.plant_id == &"":
			r.errors.append("卡片 %s 没有填 plant_id" % c.id)
		elif not known.has(c.plant_id):
			r.errors.append("卡片 %s 指向不存在的植物 %s" % [c.id, c.plant_id])
		elif seen.has(c.plant_id):
			r.warnings.append("植物 %s 有多张卡（%s 与 %s），默认用第一张"
				% [c.plant_id, seen[c.plant_id], c.id])
		else:
			seen[c.plant_id] = c.id
		if c.sun_cost < 0:
			r.errors.append("卡片 %s 的 sun_cost 不能为负数" % c.id)
		if c.recharge < 0.0:
			r.errors.append("卡片 %s 的 recharge 不能为负数" % c.id)


static func _validate_zombies(entries: Array[ZombieDefinition], r: Report) -> void:
	if entries.is_empty():
		r.errors.append("僵尸数据为空（检查 DataPacks.ZOMBIES）")
		return
	_check_ids("僵尸", entries, r)
	var zombie_ids: Dictionary = _ids_of(entries)
	for raw in entries:
		var d: ZombieDefinition = raw as ZombieDefinition
		if d == null:
			continue
		_check_common("僵尸", d, r)
		if d.faction != GameEnums.Faction.ZOMBIE:
			r.warnings.append("僵尸 %s 的 faction=%d，不是 ZOMBIE" % [d.id, d.faction])
		if d.prefab_path.is_empty():
			r.warnings.append("僵尸 %s 没有 prefab（等待美术接入，工厂会跳过）" % d.id)
		else:
			_check_prefab_path("僵尸 %s 的 prefab" % d.id, d.prefab_path, r)
		if d.spawn_delay < 0.0:
			r.errors.append("僵尸 %s 的 spawn_delay 不能为负数" % d.id)
		if d.max_hp <= 0.0:
			r.errors.append("僵尸 %s 的 max_hp 必须大于 0（数据表必填）" % d.id)
		if d.visual_scale <= 0.0:
			r.errors.append("僵尸 %s 的 visual_scale 必须大于 0（1 = 预制体原生大小）" % d.id)
		if d.move_speed_cells < 0.0:
			r.errors.append("僵尸 %s 的 move_speed_cells（格/秒）不能为负数" % d.id)
		if d.attack_dps < 0.0:
			r.errors.append("僵尸 %s 的 attack_dps 不能为负数" % d.id)
		if d.attack_reach_cells <= 0.0:
			r.errors.append("僵尸 %s 的 attack_reach_cells（格）必须大于 0（否则永远啃不到）" % d.id)
		if d.throw_bloodline < 0.0 or d.throw_bloodline > 1.0:
			r.errors.append("僵尸 %s 的 throw_bloodline 必须在 0~1（现在是 %s）"
				% [d.id, d.throw_bloodline])
		if d.throw_flight_time <= 0.0:
			r.errors.append("僵尸 %s 的 throw_flight_time 必须大于 0" % d.id)
		if d.throw_arc_height_cells < 0.0:
			r.errors.append("僵尸 %s 的 throw_arc_height_cells 不能为负数" % d.id)
		if d.throw_min_column < 0:
			r.errors.append("僵尸 %s 的 throw_min_column 不能为负数" % d.id)
		if d.throw_target_column < 0:
			r.errors.append("僵尸 %s 的 throw_target_column 不能为负数" % d.id)
		if d.frenzy_attack_bonus <= 0.0 or d.frenzy_speed_bonus <= 0.0:
			r.errors.append("僵尸 %s 的狂暴倍率必须大于 0（attack=%.2f / speed=%.2f）"
				% [d.id, d.frenzy_attack_bonus, d.frenzy_speed_bonus])
		if d.paper_break_iframe_cap < 0.0:
			r.errors.append("僵尸 %s 的 paper_break_iframe_cap 不能为负数" % d.id)
		if d.paper_break_iframe_time < 0.0:
			r.errors.append("僵尸 %s 的 paper_break_iframe_time 不能为负数" % d.id)
		# 投掷物必须真实存在（巨人的"扔什么"不能靠运行时才发现空指针）
		if d.throw_zombie_id != &"" and not zombie_ids.has(d.throw_zombie_id):
			r.errors.append("僵尸 %s 的 throw_zombie_id=%s 不存在（检查 zombies/zombies_all.gd）"
				% [d.id, d.throw_zombie_id])


static func _validate_armors(entries: Array[ArmorDefinition], r: Report) -> void:
	if entries.is_empty():
		r.errors.append("防具数据为空（检查 DataPacks.ARMORS）")
		return
	_check_ids("防具", entries, r)
	for raw in entries:
		var d: ArmorDefinition = raw as ArmorDefinition
		if d == null:
			continue
		_check_common("防具", d, r)
		if d.max_hp <= 0.0:
			r.errors.append("防具 %s 的 max_hp 必须大于 0" % d.id)
		if d.fire_damage_mult <= 0.0:
			r.errors.append("防具 %s 的 fire_damage_mult 必须大于 0" % d.id)
		if d.damage_stages.is_empty():
			r.warnings.append("防具 %s 没有 damage_stages，永远显示第一阶段" % d.id)
		else:
			_check_stage_order(d, r)
		if d.stage_parts.is_empty():
			r.warnings.append("防具 %s 没有 stage_parts（属性生效但不可见）" % d.id)
		elif not d.damage_stages.is_empty() and d.stage_parts.size() != d.damage_stages.size():
			r.warnings.append("防具 %s 的 stage_parts=%d 与 damage_stages=%d 数量不一致" % [
				d.id, d.stage_parts.size(), d.damage_stages.size()
			])


static func _validate_projectiles(entries: Array[ProjectileDefinition], r: Report) -> void:
	if entries.is_empty():
		r.errors.append("投射物数据为空（检查 DataPacks.PROJECTILES）")
		return
	_check_ids("投射物", entries, r)
	for raw in entries:
		var d: ProjectileDefinition = raw as ProjectileDefinition
		if d == null:
			continue
		_check_common("投射物", d, r)
		if d.damage < 0.0:
			r.errors.append("投射物 %s 的 damage 不能为负数" % d.id)
		if d.speed_cells < 0.0:
			r.errors.append("投射物 %s 的 speed_cells（格/秒）不能为负数" % d.id)
		if d.visual_scale <= 0.0:
			r.errors.append("投射物 %s 的 visual_scale 必须大于 0" % d.id)
		if d.scene == null:
			r.warnings.append("投射物 %s 没有配置 scene（scenes/bullet/<id>.tscn，运行时不可见）" % d.id)
		else:
			_check_resource_path("投射物 %s 的 scene" % d.id, d.scene, r)
		if d.max_flight_time <= 0.0:
			r.errors.append("投射物 %s 的 max_flight_time 必须 > 0（时间制回收，0 会永不消失）" % d.id)
		if d.chill_time < 0.0:
			r.errors.append("投射物 %s 的 chill_time 不能为负数" % d.id)
		if d.chill_time > 0.0 and d.kind != GameEnums.DamageKind.ICE:
			r.warnings.append("投射物 %s 不是 ICE 却配了 chill_time（确认是否有意）" % d.id)
		if d.chill_time > 0.0 and (d.chill_move_mult <= 0.0 or d.chill_move_mult > 4.0):
			r.warnings.append("投射物 %s 的 chill_move_mult 建议在 0~4（现在是 %s）" % [d.id, d.chill_move_mult])
		# 飞行方式不在这张表里校验：它由发射方的 ProjectileLaunch 决定，
		# 同一颗子弹可能这一发直线、下一发抛物。


## 音频注册表：id 唯一、kind 合法、冷却/音量/总线有效。
## `stream == null` **不算错误**（音频资源可以后补，AudioManager 会静默跳过）。
static func _validate_audios(entries: Array[AudioDefinition], r: Report) -> void:
	if entries.is_empty():
		r.errors.append("音频注册表为空（检查 DataPacks.AUDIO / sfx_all.gd、music_all.gd）")
		return
	_check_ids("音频", entries, r)
	# 音乐分层路由：同一个 (world, state) 只能有一条曲目，否则解析结果不稳定。
	var music_keys: Dictionary = {}
	for raw in entries:
		var d: AudioDefinition = raw as AudioDefinition
		if d == null:
			continue
		_check_common("音频", d, r)
		if d.cooldown < -1.0:
			r.errors.append("音频 %s 的 cooldown 必须 >= -1（-1=自动，0=不冷却）" % d.id)
		if not is_finite(d.volume_db):
			r.errors.append("音频 %s 的 volume_db 不是有效数字" % d.id)
		if d.bus == &"":
			r.errors.append("音频 %s 的 bus 不能为空" % d.id)
		if d.kind != AudioDefinition.Kind.MUSIC:
			if d.world != &"" or d.state != &"" or d.loop_length != 0.0:
				r.errors.append("音频 %s 是 SFX，不能填 world/state/loop_length" % d.id)
			continue
		if d.loop_length < 0.0 or not is_finite(d.loop_length):
			r.errors.append("音乐 %s 的 loop_length 必须是 >= 0 的有限数字" % d.id)
		if (d.world == &"") != (d.state == &""):
			r.errors.append("音乐 %s 的 world 与 state 必须同时填写或同时留空" % d.id)
		elif d.world != &"":
			var key := "%s|%s" % [d.world, d.state]
			if music_keys.has(key):
				r.errors.append("音乐分层键 %s 重复（%s 与 %s）" % [key, music_keys[key], d.id])
			else:
				music_keys[key] = d.id


## 全局调参：**只能有一条**，且手感数值不能是 0/负数（0 会让碎片不动、阳光立刻过期）。
static func _validate_tuning(entries: Array[TuningDefinition], r: Report) -> void:
	if entries.is_empty():
		r.errors.append("全局调参表为空（检查 DataPacks.TUNING / script/data/tuning/tuning_all.gd）")
		return
	if entries.size() > 1:
		r.errors.append("全局调参表只能有一条（实际 %d 条），运行时只取第一条" % entries.size())
	_check_ids("调参", entries, r)
	var t: TuningDefinition = entries[0] as TuningDefinition
	if t == null:
		r.errors.append("全局调参表条目类型不符")
		return
	# 阳光
	if t.sun_value <= 0:
		r.errors.append("调参 sun_value 必须大于 0")
	var positive: Array = [
		["sun_lifetime", t.sun_lifetime], ["sun_fade_time", t.sun_fade_time],
		["sun_fly_duration", t.sun_fly_duration], ["sun_rain_interval", t.sun_rain_interval],
		["sun_pop_duration", t.sun_pop_duration],
	]
	for item in positive:
		var pair: Array = item
		if float(pair[1]) <= 0.0:
			r.errors.append("调参 %s 必须大于 0" % pair[0])
	if t.sun_rain_fall_speed <= 0.0:
		r.errors.append("调参 sun_rain_fall_speed 必须大于 0")
	# 掉落碎片
	if t.drop_gravity <= 0.0:
		r.errors.append("调参 drop_gravity 必须大于 0")
	if t.drop_lifetime <= 0.0:
		r.errors.append("调参 drop_lifetime 必须大于 0")
	# 初速上限已解除（2026-11-15），只校验斜率 / 下限与击杀倍率。
	if t.drop_vx_per_damage <= 0.0 or t.drop_vx_min <= 0.0:
		r.errors.append("调参 drop_vx_per_damage / drop_vx_min 必须大于 0")
	if t.drop_ash_mult < 1.0 or t.drop_ash_vertical_mult < 1.0 \
			or t.drop_uppercut_head_mult < 1.0:
		r.errors.append("调参 drop_ash_mult / drop_ash_vertical_mult / drop_uppercut_head_mult 不能小于 1")
	if t.drop_bounce < 0.0 or t.drop_bounce > 1.0:
		r.warnings.append("调参 drop_bounce=%s 不在 0~1（>1 会越弹越高）" % t.drop_bounce)
	if t.drop_friction < 0.0 or t.drop_friction > 1.0:
		r.warnings.append("调参 drop_friction=%s 不在 0~1" % t.drop_friction)
	# 场外
	if t.off_lawn_speed_boost < 1.0:
		r.warnings.append("调参 off_lawn_speed_boost=%s < 1（场外反而更慢）" % t.off_lawn_speed_boost)
	# 叶绿素携带者
	if t.plantfood_carrier_chance < 0.0 or t.plantfood_carrier_chance > 1.0:
		r.warnings.append("调参 plantfood_carrier_chance=%s 不在 0~1" % t.plantfood_carrier_chance)
	if t.plantfood_collect_radius <= 0.0:
		r.errors.append("调参 plantfood_collect_radius 必须大于 0")
	if t.plantfood_lifetime <= 0.0 or t.plantfood_fade_time <= 0.0:
		r.errors.append("调参 plantfood_lifetime / plantfood_fade_time 必须大于 0")
	if t.plantfood_fx_on_time <= 0.0 or t.plantfood_fx_off_time <= 0.0:
		r.errors.append("调参 plantfood_fx_on_time / plantfood_fx_off_time 必须大于 0")
	if t.drop_warn_time <= 0.0:
		r.errors.append("调参 drop_warn_time 必须大于 0")
	if t.drop_blink_hz_min <= 0.0 or t.drop_blink_hz_max < t.drop_blink_hz_min:
		r.warnings.append("调参 drop_blink_hz_min/max 无效（min=%s, max=%s）" % [
			t.drop_blink_hz_min, t.drop_blink_hz_max])


# ------------------------------------------------------------------
# 跨域引用
# ------------------------------------------------------------------
## 关卡事件：事件本身是独立场景，校验“有场景、路径有效”。
## 事件不绑定世界 —— 所以这里不检查它和舞台的关系。
static func _validate_events(entries: Array[LevelEventDefinition], r: Report) -> void:
	if entries.is_empty():
		r.errors.append("事件数据为空（检查 DataPacks.EVENTS）")
		return
	_check_ids("事件", entries, r)
	for raw in entries:
		var d: LevelEventDefinition = raw as LevelEventDefinition
		if d == null:
			continue
		_check_common("事件", d, r)
		if d.scene == null:
			r.errors.append("事件 %s 没有 scene（无法实例化）" % d.id)
		else:
			_check_resource_path("事件 %s 的 scene" % d.id, d.scene, r)


## 关卡模块：每个模块必须有实现脚本；参数默认值由模块自己的脚本解释。
static func _validate_modules(entries: Array[LevelModuleDefinition], r: Report) -> void:
	if entries.is_empty():
		r.errors.append("关卡模块数据为空（检查 DataPacks.MODULES）")
		return
	_check_ids("关卡模块", entries, r)
	for raw in entries:
		var d: LevelModuleDefinition = raw as LevelModuleDefinition
		if d == null:
			continue
		_check_common("关卡模块", d, r)
		if d.module_script == null:
			r.errors.append("关卡模块 %s 没有实现脚本（module_script 为空）" % d.id)
		if not (d.params is Dictionary):
			r.errors.append("关卡模块 %s 的 params 必须是 Dictionary" % d.id)


## 舞台（地图）：贴图、取景、网格参数。
## 缺贴图是警告（能跑，只是看不见）；网格/取景参数非法是错误（会算错格子或黑屏）。
static func _validate_stages(entries: Array[StageDefinition], r: Report) -> void:
	if entries.is_empty():
		r.errors.append("舞台数据为空（检查 DataPacks.STAGES）")
		return
	_check_ids("舞台", entries, r)
	for raw in entries:
		var st: StageDefinition = raw as StageDefinition
		if st == null:
			continue
		_check_common("舞台", st, r)
		if st.background == null:
			r.warnings.append("舞台 %s 没有背景贴图" % st.id)
		# tiles 为空是**合法的单图格式**（草坪画在背景里，如埃及）：
		# StageView 会把 LawnTiles 整层隐藏。只有"背景和草坪都没有"才算缺美术。
		if st.tiles == null and st.background == null:
			r.warnings.append("舞台 %s 既没有背景也没有草坪贴图（单图格式至少要背景）" % st.id)
		if st.columns <= 0 or st.rows <= 0:
			r.errors.append("舞台 %s 的网格必须是正数（%d 列 × %d 行）" % [st.id, st.columns, st.rows])
		if st.cell_size.x <= 0.0 or st.cell_size.y <= 0.0:
			r.errors.append("舞台 %s 的 cell_size 必须为正：%s" % [st.id, st.cell_size])
		if st.camera_zoom <= 0.0:
			r.errors.append("舞台 %s 的 camera_zoom 必须 > 0（现在是 %s）" % [st.id, st.camera_zoom])
		if st.stand_ratio < 0.0 or st.stand_ratio > 1.0:
			r.warnings.append("舞台 %s 的 stand_ratio 应在 0~1（现在是 %s）" % [st.id, st.stand_ratio])


## 关卡启用的模块：id 必须存在、不能重复、覆盖参数必须在模块定义里声明过。
## 再对当前两个带参数的模块做语义检查（种子库上限 / 卡池、天降参数为正）。
static func _validate_level_modules(lv: LevelDefinition,
		module_defs: Dictionary[StringName, LevelModuleDefinition],
		plant_ids: Dictionary, plant_defs: Dictionary[StringName, PlantDefinition],
		zombie_ids: Dictionary, zombie_defs: Dictionary[StringName, ZombieDefinition],
		r: Report) -> void:
	var seen: Dictionary[StringName, bool] = {}
	for raw in lv.modules:
		var m: LevelModuleEntry = raw as LevelModuleEntry
		if m == null:
			r.errors.append("关卡 %s 的 modules 含有空条目" % lv.id)
			continue
		if m.module_id == &"":
			r.errors.append("关卡 %s 的模块条目缺少 id" % lv.id)
			continue
		if seen.has(m.module_id):
			r.errors.append("关卡 %s 重复启用了模块：%s" % [lv.id, m.module_id])
			continue
		seen[m.module_id] = true
		if not module_defs.has(m.module_id):
			r.errors.append("关卡 %s 启用了不存在的模块：%s（检查 modules/modules_all.gd）"
				% [lv.id, m.module_id])
			continue

		var md: LevelModuleDefinition = module_defs[m.module_id]
		for key: Variant in m.params.keys():
			if not md.params.has(key):
				r.errors.append("关卡 %s 的模块 %s 覆盖了未声明参数：%s"
					% [lv.id, m.module_id, str(key)])

		var merged: Dictionary = md.params.duplicate(true)
		merged.merge(m.params, true)

		if m.module_id == &"seed_bank":
			var max_pick: int = int(merged.get("max_pick", 0))
			if max_pick <= 0:
				r.errors.append("关卡 %s 的种子库 max_pick 必须 >= 1" % lv.id)
			for list_key: String in ["pool", "blacklist"]:
				var arr: Variant = merged.get(list_key)
				if not (arr is Array):
					r.errors.append("关卡 %s 的种子库 %s 必须是数组" % [lv.id, list_key])
					continue
				for raw_pid in arr:
					var pid := StringName(str(raw_pid))
					if not plant_ids.has(pid):
						r.errors.append("关卡 %s 的种子库 %s 引用了不存在的植物：%s"
							% [lv.id, list_key, pid])
					elif plant_defs.has(pid) and plant_defs[pid].prefab_path.is_empty():
						r.warnings.append("关卡 %s 的种子库 %s 含无 prefab 的植物 %s（不会出现在选卡里）"
							% [lv.id, list_key, pid])
		elif m.module_id == &"sun_rain":
			for key: String in ["interval", "fall_speed", "spawn_y"]:
				var v: Variant = merged.get(key)
				if v != null and float(v) <= 0.0:
					r.errors.append("关卡 %s 的天降参数 %s 必须大于 0" % [lv.id, key])
			var margin_value: Variant = merged.get("margin")
			if margin_value != null and float(margin_value) < 0.0:
				r.errors.append("关卡 %s 的天降参数 margin 不能为负数" % lv.id)
		elif m.module_id == &"flag_zombie":
			var zid := StringName(str(merged.get("zombie_id", "")))
			if zid == &"":
				r.errors.append("关卡 %s 的旗帜僵尸没有配置 zombie_id" % lv.id)
			elif not zombie_ids.has(zid):
				r.errors.append("关卡 %s 的旗帜僵尸 id 不存在：%s" % [lv.id, zid])
			elif zombie_defs.has(zid) and zombie_defs[zid].prefab_path.is_empty():
				r.errors.append("关卡 %s 的旗帜僵尸 %s 没有 prefab（美术未接入）" % [lv.id, zid])
			var chance: float = float(merged.get("double_chance", 0.0))
			if chance < 0.0 or chance > 1.0:
				r.errors.append("关卡 %s 的旗帜僵尸 double_chance 必须在 0~1" % lv.id)


static func _validate_cross_refs(catalog: GameCatalog, r: Report) -> void:
	var plant_ids := _ids_of(catalog.plants)
	var zombie_ids := _ids_of(catalog.zombies)
	var armor_ids := _ids_of(catalog.armors)
	var stage_ids := _ids_of(catalog.stages)
	var projectile_ids := _ids_of(catalog.projectiles)
	var event_ids := _ids_of(catalog.events)
	var event_defs: Dictionary[StringName, LevelEventDefinition] = {}
	for raw in catalog.events:
		var ed: LevelEventDefinition = raw as LevelEventDefinition
		if ed != null:
			event_defs[ed.id] = ed

	var module_defs: Dictionary[StringName, LevelModuleDefinition] = {}
	for raw in catalog.modules:
		var md: LevelModuleDefinition = raw as LevelModuleDefinition
		if md != null:
			module_defs[md.id] = md
	var plant_defs: Dictionary[StringName, PlantDefinition] = {}
	for raw in catalog.plants:
		var pd: PlantDefinition = raw as PlantDefinition
		if pd != null:
			plant_defs[pd.id] = pd
	var zombie_defs: Dictionary[StringName, ZombieDefinition] = {}
	for raw in catalog.zombies:
		var zd: ZombieDefinition = raw as ZombieDefinition
		if zd != null:
			zombie_defs[zd.id] = zd

	# 音频注册表：实体只写语义 id，这里保证每个 id 都有登记（缺登记是 warning，不挡运行）。
	var sfx_ids: Dictionary[StringName, bool] = {}
	var music_ids: Dictionary[StringName, bool] = {}
	for raw in catalog.audios:
		var ad: AudioDefinition = raw as AudioDefinition
		if ad == null:
			continue
		if ad.kind == AudioDefinition.Kind.SFX:
			sfx_ids[ad.id] = true
		else:
			music_ids[ad.id] = true

	# 全局音频槽位（调参表）：开场 / 主菜单 / 选关地图，不再在代码里写死 id。
	var tuning: TuningDefinition = catalog.tuning
	if tuning != null:
		for cue_id in tuning.intro_sfx:
			if cue_id == &"":
				continue
			if sfx_ids.has(cue_id):
				pass
			elif music_ids.has(cue_id):
				r.errors.append("调参 intro_sfx 的 %s 在注册表里是 MUSIC" % cue_id)
			else:
				r.errors.append("调参 intro_sfx 的 %s 未在音效注册表登记" % cue_id)
		for cue_id in [tuning.start_game_sfx, tuning.speed_on_sfx, tuning.speed_off_sfx,
				tuning.shovel_pick_sfx, tuning.card_on_sfx, tuning.card_off_sfx,
				tuning.card_fail_sfx, tuning.sun_collect_sfx]:
			_check_sfx_ref("调参 UI 音效", cue_id, sfx_ids, music_ids, r)
		for mid in [tuning.menu_music, tuning.world_map_music]:
			if mid == &"":
				continue
			if music_ids.has(mid):
				pass
			elif sfx_ids.has(mid):
				r.errors.append("调参的 BGM %s 在注册表里是 SFX" % mid)
			else:
				r.warnings.append("调参的 BGM %s 未在音乐注册表登记" % mid)
	# 舞台（地图）默认 BGM：缺登记只警告，不挡运行（资源可能还没接）。
	for raw in catalog.stages:
		var st: StageDefinition = raw as StageDefinition
		if st != null and st.music != &"" and not music_ids.has(st.music):
			r.warnings.append("舞台 %s 的 BGM %s 未在音乐注册表登记" % [st.id, st.music])

	if not catalog.zombies.is_empty():
		for raw in catalog.zombies:
			var z: ZombieDefinition = raw as ZombieDefinition
			if z == null:
				continue
			for armor_id in z.armors:
				if armor_id == &"":
					r.warnings.append("僵尸 %s 的 armors 含空 ID" % z.id)
					continue
				if not armor_ids.has(armor_id):
					r.errors.append("僵尸 %s 引用了不存在的防具：%s" % [z.id, armor_id])

	# 植物发射的子弹 id 必须真的存在（数据表是唯一来源，不能靠运行时空指针发现）
	for raw in catalog.plants:
		var p: PlantDefinition = raw as PlantDefinition
		if p != null and p.projectile_id != &"" and not projectile_ids.has(p.projectile_id):
			r.errors.append("植物 %s 引用了不存在的子弹：%s" % [p.id, p.projectile_id])
		if p != null and p.plantfood_projectile_id != &"" \
				and not projectile_ids.has(p.plantfood_projectile_id):
			r.errors.append("植物 %s 的大招子弹不存在：%s"
				% [p.id, p.plantfood_projectile_id])

	# 音效：所有实体统一只存注册表键名（空 = 不播），资源只在 sfx_all.gd。
	for raw in catalog.plants:
		var p: PlantDefinition = raw as PlantDefinition
		if p != null:
			_check_sfx_ref("植物 %s 的 fire_sfx" % p.id, p.fire_sfx, sfx_ids, music_ids, r)
			_check_sfx_ref("植物 %s 的 food_sfx" % p.id, p.food_sfx, sfx_ids, music_ids, r)
			_check_sfx_ref("植物 %s 的 punch_sfx" % p.id, p.punch_sfx, sfx_ids, music_ids, r)
			_check_sfx_ref("植物 %s 的 punch_sfx_heavy" % p.id,
				p.punch_sfx_heavy, sfx_ids, music_ids, r)
	for raw in catalog.zombies:
		var z: ZombieDefinition = raw as ZombieDefinition
		if z != null:
			_check_sfx_ref("僵尸 %s 的 eat_sfx" % z.id, z.eat_sfx, sfx_ids, music_ids, r)
			_check_sfx_ref("僵尸 %s 的 die_sfx" % z.id, z.die_sfx, sfx_ids, music_ids, r)
	for raw in catalog.armors:
		var a: ArmorDefinition = raw as ArmorDefinition
		if a != null:
			_check_sfx_ref("防具 %s 的 hit_sfx" % a.id, a.hit_sfx, sfx_ids, music_ids, r)
	for raw in catalog.projectiles:
		var pr: ProjectileDefinition = raw as ProjectileDefinition
		if pr != null:
			_check_sfx_ref("投射物 %s 的 hit_sfx" % pr.id, pr.hit_sfx, sfx_ids, music_ids, r)
			_check_sfx_ref("投射物 %s 的 break_sfx" % pr.id, pr.break_sfx, sfx_ids, music_ids, r)

	if catalog.levels.is_empty():
		r.errors.append("关卡数据为空（检查 DataPacks.LEVEL_FILES 与 data/levels/）")
		return
	_check_ids("关卡", catalog.levels, r)
	for raw in catalog.levels:
		var lv: LevelDefinition = raw as LevelDefinition
		if lv == null:
			continue
		_check_common("关卡", lv, r)
		if lv.level_name.is_empty() and lv.display_name.is_empty():
			r.warnings.append("关卡 %s 没有 level_name / display_name" % lv.id)
		if lv.map_id == &"":
			r.warnings.append("关卡 %s 没有 map_id" % lv.id)
		elif not stage_ids.has(lv.map_id):
			r.errors.append("关卡 %s 的 map_id=%s 没有对应的舞台（检查 stages/stages_all.gd）"
				% [lv.id, lv.map_id])
		# BGM：显式 music 优先，否则 <map_id>_battle；缺登记是 warning。
		var music_id: StringName = lv.music
		if music_id == &"" and lv.map_id != &"":
			music_id = StringName(String(lv.map_id) + "_battle")
		if music_id != &"":
			if music_ids.has(music_id):
				pass
			elif sfx_ids.has(music_id):
				r.errors.append("关卡 %s 的 BGM %s 在注册表里是 SFX" % [lv.id, music_id])
			else:
				r.warnings.append("关卡 %s 的 BGM %s 未在音乐注册表登记（检查 music_all.gd）"
					% [lv.id, music_id])
		if lv.initial_sun < 0:
			r.errors.append("关卡 %s 的 initial_sun 不能为负数" % lv.id)
		if lv.time_limit < 0.0:
			r.errors.append("关卡 %s 的 time_limit 不能为负数" % lv.id)
		if not lv.waves.is_empty() and lv.wave_count <= 0:
			r.errors.append("关卡 %s 的 wave_count 无效（有出场条目但总波次 <= 0）" % lv.id)
		if lv.pre_plants.is_empty() and lv.waves.is_empty():
			r.warnings.append("关卡 %s 既没有预置植物也没有波次" % lv.id)

		_validate_level_modules(lv, module_defs, plant_ids, plant_defs,
			zombie_ids, zombie_defs, r)

		for raw_entry in lv.pre_plants:
			var entry: PlantEntry = raw_entry as PlantEntry
			if entry == null:
				r.errors.append("关卡 %s 的 pre_plants 含有空条目" % lv.id)
				continue
			if entry.plant_id == &"":
				r.errors.append("关卡 %s 的预置植物缺少 plant_id" % lv.id)
			elif not plant_ids.has(entry.plant_id):
				r.errors.append("关卡 %s 引用了不存在的植物：%s" % [lv.id, entry.plant_id])
			if entry.cell.x < 1 or entry.cell.y < 1:
				r.warnings.append("关卡 %s 的预置植物 %s 格位异常：%s" % [
					lv.id, entry.plant_id, entry.cell
				])

		var last_at := -1.0
		for raw_wave in lv.waves:
			var wave: WaveEntry = raw_wave as WaveEntry
			if wave == null:
				r.errors.append("关卡 %s 的 waves 含有空条目" % lv.id)
				continue
			if wave.zombie_id == &"":
				r.errors.append("关卡 %s 的波次缺少 zombie_id" % lv.id)
			elif not zombie_ids.has(wave.zombie_id):
				r.errors.append("关卡 %s 引用了不存在的僵尸：%s" % [lv.id, wave.zombie_id])
			if wave.at < 0.0:
				r.errors.append("关卡 %s 的波次时间不能为负数" % lv.id)
			elif wave.at < last_at:
				r.warnings.append("关卡 %s 的波次没有按时间排序（%.1f 在 %.1f 之后）" % [
					lv.id, wave.at, last_at
				])
			last_at = maxf(last_at, wave.at)
			if wave.line < 1:
				r.errors.append("关卡 %s 的波次行号必须 >= 1" % lv.id)
			if wave.wave_index < 0 or wave.wave_index >= lv.wave_count:
				r.errors.append("关卡 %s 的波次条目 wave_index=%d 越界（总波次 %d）"
					% [lv.id, wave.wave_index, lv.wave_count])

		# 关卡事件：只校验“引用的 id 存在 + 时间合法 + 按时间排序”，
		# 不校验事件与地图的搭配 —— 事件本来就不绑定背景。
		var last_event_at := -1.0
		for raw_event in lv.events:
			var event_entry: LevelEventEntry = raw_event as LevelEventEntry
			if event_entry == null:
				r.errors.append("关卡 %s 的 events 含有空条目" % lv.id)
				continue
			if event_entry.event_id == &"":
				r.errors.append("关卡 %s 的事件缺少 event_id" % lv.id)
			elif not event_ids.has(event_entry.event_id):
				r.errors.append("关卡 %s 引用了不存在的事件：%s（检查 events/events_all.gd）"
					% [lv.id, event_entry.event_id])
			else:
				# 参数键必须在事件定义里声明过：拼错不会被静默忽略。
				var event_def: LevelEventDefinition = event_defs[event_entry.event_id]
				for key: Variant in event_entry.params.keys():
					if not event_def.params.has(key):
						r.errors.append("关卡 %s 的事件 %s 覆盖了未声明参数：%s"
							% [lv.id, event_entry.event_id, str(key)])
			if event_entry.at < 0.0:
				r.errors.append("关卡 %s 的事件时间不能为负数" % lv.id)
			elif event_entry.at < last_event_at:
				r.warnings.append("关卡 %s 的事件没有按时间排序（%.1f 在 %.1f 之后）" % [
					lv.id, event_entry.at, last_event_at
				])
			last_event_at = maxf(last_event_at, event_entry.at)
			if event_entry.wave_index < 0 or event_entry.wave_index >= lv.wave_count:
				r.errors.append("关卡 %s 的事件 %s 的 wave_index=%d 越界（最大波 %d）"
					% [lv.id, event_entry.event_id, event_entry.wave_index, lv.wave_count])


# ------------------------------------------------------------------
# 通用
# ------------------------------------------------------------------

static func _check_common(domain: String, d: GameDefinition, r: Report) -> void:
	if d.display_name.is_empty():
		r.warnings.append("%s %s 没有 display_name" % [domain, d.id])


static func _check_ids(domain: String, entries: Array, r: Report) -> Dictionary:
	var seen: Dictionary = {}
	for raw in entries:
		var d: GameDefinition = raw as GameDefinition
		if d == null:
			r.errors.append("%s Catalog 含有空条目或类型不符" % domain)
			continue
		if d.id == &"":
			r.errors.append("%s 条目缺少 id（display_name=%s）" % [domain, d.display_name])
			continue
		if seen.has(d.id):
			r.errors.append("%s id 重复：%s" % [domain, d.id])
			continue
		seen[d.id] = true
	return seen


static func _ids_of(entries: Array) -> Dictionary:
	var out: Dictionary = {}
	for raw in entries:
		var d: GameDefinition = raw as GameDefinition
		if d != null and d.id != &"":
			out[d.id] = true
	return out


static func _check_stage_order(d: ArmorDefinition, r: Report) -> void:
	var prev := INF
	for v in d.damage_stages:
		if v > 1.0 or v < 0.0:
			r.warnings.append("防具 %s 的 damage_stages 含越界值：%s" % [d.id, v])
		if v > prev:
			r.warnings.append("防具 %s 的 damage_stages 不是从高到低" % d.id)
			break
		prev = v


## 角色 prefab 只校验**路径存在**，不取 `prefab`（那会触发 load）。
## 校验发生在启动/测试期，这里一旦加载就等于把线程预热的活搬回主线程。
static func _check_prefab_path(label: String, path: String, r: Report) -> void:
	if path.is_empty():
		r.errors.append("%s 没有 prefab_path（必须引用项目内场景）" % label)
	elif not ResourceLoader.exists(path):
		r.errors.append("%s 路径不存在：%s" % [label, path])


static func _check_resource_path(label: String, res: Resource, r: Report) -> void:
	var path := res.resource_path
	if path.is_empty():
		r.errors.append("%s 没有资源路径（必须引用项目内文件）" % label)
	elif not ResourceLoader.exists(path):
		r.errors.append("%s 路径不存在：%s" % [label, path])


## 一个 SFX 引用：登记了且 kind=SFX 才通过；登记成 MUSIC 是错误，完全没登记是警告。
## 空 id = 不播，合法。
static func _check_sfx_ref(label: String, id: StringName,
		sfx_ids: Dictionary, music_ids: Dictionary, r: Report) -> void:
	if id == &"":
		return
	if sfx_ids.has(id):
		return
	if music_ids.has(id):
		r.errors.append("%s=%s 在注册表里是 MUSIC，不能当 SFX" % [label, id])
	else:
		r.warnings.append("%s=%s 未在音效注册表登记（检查 sfx_all.gd）" % [label, id])
