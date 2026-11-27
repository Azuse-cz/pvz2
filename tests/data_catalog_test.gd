extends Node

## 数据目录测试（headless，场景模式）：
##   godot --headless --path <项目> res://tests/data_catalog_test.tscn
##
## 验证：Catalog 可加载、校验无错误、ID 查询/整域遍历/跨域引用正确。

var _fail: Array[String] = []
var _pass: Array[String] = []


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass.append(label)
	else:
		_fail.append(label)


func _ready() -> void:
	var gd: Node = get_node_or_null("/root/GameData")
	_check(gd != null, "GameData Autoload 存在")
	if gd == null:
		_finish()
		return

	if not gd.is_loaded():
		var loaded: bool = gd.reload()
		_check(loaded, "GameCatalog 可加载")

	var report: DataValidator.Report = gd.validate()
	for e in report.errors:
		print("  ERROR ", e)
	for w in report.warnings:
		print("  WARN  ", w)
	_check(report.ok(), "数据校验无错误（%s）" % report.summary())

	var plants: Array[PlantDefinition] = gd.get_all_plants()
	var cards: Array[CardDefinition] = gd.get_all_cards()
	var zombies: Array[ZombieDefinition] = gd.get_all_zombies()
	var armors: Array[ArmorDefinition] = gd.get_all_armors()
	var projectiles: Array[ProjectileDefinition] = gd.get_all_projectiles()
	var levels: Array[LevelDefinition] = gd.get_all_levels()
	var stages: Array[StageDefinition] = gd.get_all_stages()
	var modules: Array[LevelModuleDefinition] = gd.get_all_modules()

	_check(plants.size() == 9, "植物 9 条（实际 %d）" % plants.size())
	_check(cards.size() == 9, "卡片 9 条（实际 %d）" % cards.size())
	_check(zombies.size() == 6, "僵尸 6 条（实际 %d）" % zombies.size())
	var giant: ZombieDefinition = gd.get_zombie(&"zombie_gargantuar")
	_check(giant != null and giant.throw_zombie_id == &"zombie_basic",
		"巨人扔什么写在数据表里（throw_zombie_id = zombie_basic，暂无小鬼美术）")
	_check(armors.size() == 5, "防具 5 条（实际 %d）" % armors.size())
	_check(projectiles.size() == 6, "投射物 6 条（实际 %d）" % projectiles.size())
	_check(levels.size() >= 2, "关卡至少 2 条（实际 %d）" % levels.size())
	_check(stages.size() >= 1, "舞台至少 1 条（实际 %d）" % stages.size())
	_check(modules.size() == 4, "关卡模块 4 条（实际 %d）" % modules.size())
	for m: LevelModuleDefinition in modules:
		_check(m.module_script != null, "模块 %s 有实现脚本" % m.id)

	# 音频注册表：SFX / MUSIC 都要有，且实体与关卡引用的 id 必须登记。
	var audios: Array[AudioDefinition] = gd.get_all_audios()
	var sfx_count := 0
	var music_count := 0
	for a: AudioDefinition in audios:
		if a.kind == AudioDefinition.Kind.SFX:
			sfx_count += 1
		else:
			music_count += 1
	_check(sfx_count > 0 and music_count > 0,
		"音频注册表区分 SFX / MUSIC（SFX=%d / MUSIC=%d）" % [sfx_count, music_count])

	var missing_audio: Array[String] = []
	for p: PlantDefinition in plants:
		for cue_id in [p.fire_sfx, p.food_sfx, p.punch_sfx, p.punch_sfx_heavy]:
			if cue_id != &"" and not gd.has_audio(cue_id):
				missing_audio.append("plant:%s=%s" % [p.id, cue_id])
	for z: ZombieDefinition in zombies:
		for id in [z.eat_sfx, z.die_sfx]:
			if id != &"" and not gd.has_audio(id):
				missing_audio.append(String(id))
	for a: ArmorDefinition in armors:
		if a.hit_sfx != &"" and not gd.has_audio(a.hit_sfx):
			missing_audio.append(String(a.hit_sfx))
	for pr: ProjectileDefinition in projectiles:
		for cue_id in [pr.hit_sfx, pr.break_sfx]:
			if cue_id != &"" and not gd.has_audio(cue_id):
				missing_audio.append("proj:%s=%s" % [pr.id, cue_id])
	for lv: LevelDefinition in levels:
		var mid: StringName = lv.music
		if mid == &"" and lv.map_id != &"":
			mid = StringName(String(lv.map_id) + "_battle")
		if mid != &"" and not gd.has_audio(mid):
			missing_audio.append(String(mid))
	_check(missing_audio.is_empty(),
		"实体音效与关卡 BGM 都已装配（缺失 %s）" % ", ".join(missing_audio))

	# —— 全局音频槽位：开场 / 菜单 / 选关地图 / 地图 BGM 都从数据表取值 ——
	var tune: TuningDefinition = gd.get_tuning()
	_check(tune != null and tune.intro_sfx.size() == 3,
		"开场三段字幕各有音效槽位（%d 段）" % (tune.intro_sfx.size() if tune != null else 0))
	var slot_bad: Array[String] = []
	if tune != null:
		for cue_id in tune.intro_sfx:
			if not gd.has_audio(cue_id):
				slot_bad.append(String(cue_id))
			else:
				var cue: AudioDefinition = gd.get_audio(cue_id)
				if cue == null or cue.kind != AudioDefinition.Kind.SFX:
					slot_bad.append(String(cue_id) + "(非SFX)")
		for mid in [tune.menu_music, tune.world_map_music]:
			if not gd.has_audio(mid):
				slot_bad.append(String(mid))
			else:
				var md: AudioDefinition = gd.get_audio(mid)
				if md == null or md.kind != AudioDefinition.Kind.MUSIC:
					slot_bad.append(String(mid) + "(非MUSIC)")
	_check(tune != null and slot_bad.is_empty(),
		"菜单/选关/开场音频 id 都在注册表且类型正确（缺失 %s）" % ", ".join(slot_bad))
	# 变体：一个语义 id 多个录音（拾取阳光 4 个），主 stream + variants 都要在。
	var sun_cue: AudioDefinition = gd.get_audio(&"sun_collect")
	_check(sun_cue != null and sun_cue.stream != null and sun_cue.variants.size() == 3,
		"拾取阳光有 4 个随机变体（1 主 + %d 变体）"
		% (sun_cue.variants.size() if sun_cue != null else -1))
	# UI 按钮音效：键名从调参表读，代码里不再写字面量。
	# 曾经只往 SFX_STREAMS 加了 wav、忘了补 SFX_ROWS，播放静默。
	var ui_ids: Array[StringName] = []
	if tune != null:
		ui_ids = [tune.start_game_sfx, tune.speed_on_sfx, tune.speed_off_sfx,
			tune.shovel_pick_sfx, tune.card_on_sfx, tune.card_off_sfx,
			tune.card_fail_sfx, tune.sun_collect_sfx]
	var ui_bad: Array[String] = []
	for uid in ui_ids:
		if not gd.has_audio(uid):
			ui_bad.append(String(uid))
		else:
			var ud: AudioDefinition = gd.get_audio(uid)
			if ud == null or ud.stream == null:
				ui_bad.append(String(uid) + "(无资源)")
	_check(tune != null and ui_ids.size() == 8 and ui_bad.is_empty(),
		"UI 音效槽位来自调参表且都已登记（缺失 %s）" % ", ".join(ui_bad))
	# 菜问攻击音效：资源从 plants_all.gd 行内 preload 搬进 sfx_all.gd 后，
	# 数据表只留键名，注册表必须能查到且真的有 stream。
	var bonk_bad: Array[String] = []
	for bid in [&"bonkchoy_punch", &"bonkchoy_punch_heavy"]:
		if not gd.has_audio(bid):
			bonk_bad.append(String(bid))
		else:
			var bd: AudioDefinition = gd.get_audio(bid)
			if bd == null or bd.kind != AudioDefinition.Kind.SFX or bd.stream == null:
				bonk_bad.append(String(bid) + "(无资源)")
	var bonk: PlantDefinition = gd.get_plant(&"bonkchoy")
	if bonk == null or bonk.punch_sfx != &"bonkchoy_punch" \
			or bonk.punch_sfx_heavy != &"bonkchoy_punch_heavy":
		bonk_bad.append("plants_all 未填键名")
	_check(bonk_bad.is_empty(),
		"菜问攻击音效已集中注册、数据表只填键名（缺失 %s）" % ", ".join(bonk_bad))
	var st_modern: StageDefinition = gd.get_stage(&"modern")
	_check(st_modern != null and st_modern.music == &"modern_battle"
		and gd.has_audio(st_modern.music), "地图默认 BGM 由舞台数据表提供")

	# 数据包覆盖：登记了几个 .gd 包，就必须真的执行了几个（关卡是 JSON，单独校验）
	var registered: int = (DataPacks.PLANTS.size() + DataPacks.CARDS.size()
		+ DataPacks.ZOMBIES.size() + DataPacks.ARMORS.size()
		+ DataPacks.PROJECTILES.size() + DataPacks.AUDIO.size()
		+ DataPacks.EVENTS.size() + DataPacks.MODULES.size()
		+ DataPacks.STAGES.size() + DataPacks.TUNING.size()
		+ DataPacks.WORLDS.size())
	var executed: int = gd.catalog.pack_counts.size()
	_check(executed == registered, "全部登记数据包都已执行（%d/%d）" % [executed, registered])
	_check(gd.catalog.sources.size() == 12,
		"十二个域都有明确来源（%d/12，%s）" % [gd.catalog.sources.size(), gd.catalog.summary()])
	_check(gd.catalog.sources.get(&"levels", &"") == &"json"
		and DataPacks.LEVEL_FILES.size() == levels.size(),
		"关卡从 JSON 文件加载（%d 个文件 / %d 条）" % [
			DataPacks.LEVEL_FILES.size(), levels.size()])

	var pea: PlantDefinition = gd.get_plant(&"peashooter")
	_check(pea != null, "查询 peashooter")
	_check(pea != null and pea.prefab != null, "peashooter 有 prefab（实体数据）")

	# 战斗数值以数据表为唯一来源（预制体里不再写）
	_check(pea != null and is_equal_approx(pea.max_hp, 300.0), "植物血量在数据表里（实际 %.0f）" % (pea.max_hp if pea else -1.0))
	_check(pea != null and is_equal_approx(pea.fire_interval, 1.35), "豌豆开火间隔在数据表里")
	_check(pea != null and pea.projectile_id == &"pea", "豌豆的投射物 id 在数据表里")
	# 伤害只归子弹：植物定义里**没有**伤害字段，伤害只能来自子弹表
	var pea_proj: ProjectileDefinition = gd.get_projectile(&"pea")
	var proj_row: Dictionary = _row_of(DataPacks.PROJECTILES, &"pea")
	_check(pea_proj != null and pea_proj.damage > 0.0,
		"伤害只在子弹数据里（pea=%.0f）" % (pea_proj.damage if pea_proj else -1.0))
	_check(not ("fire_damage" in pea) and not ("damage" in pea),
		"植物定义里没有伤害字段（伤害不写在植物上）")
	# 表 → 定义 的同源校验：定义里的值必须就是表里那一行（防止适配器漏字段/被默认值顶替）
	_check(pea_proj != null and is_equal_approx(pea_proj.damage, float(proj_row["damage"]))
		and is_equal_approx(pea_proj.speed_cells, float(proj_row["speed_cells"])),
		"子弹定义与数据表逐字段一致（damage/speed）")

	var basic: ZombieDefinition = gd.get_zombie(&"zombie_basic")
	var zrow: Dictionary = _row_of(DataPacks.ZOMBIES, &"zombie_basic")
	_check(basic != null and basic.max_hp > 0.0 and basic.move_speed_cells > 0.0
		and basic.attack_dps > 0.0 and basic.attack_reach_cells > 0.0,
		"僵尸战斗数值齐全（hp %.0f / speed %.2f 格每s / dps %.0f / reach %.2f 格）" % [
			basic.max_hp if basic else -1.0, basic.move_speed_cells if basic else -1.0,
			basic.attack_dps if basic else -1.0, basic.attack_reach_cells if basic else -1.0])
	_check(basic != null and is_equal_approx(basic.max_hp, float(zrow["max_hp"]))
		and is_equal_approx(basic.move_speed_cells, float(zrow["move_speed_cells"]))
		and is_equal_approx(basic.attack_dps, float(zrow["attack_dps"]))
		and is_equal_approx(basic.attack_reach_cells, float(zrow["attack_reach_cells"])),
		"僵尸定义与数据表逐字段一致")
	_check(basic != null and is_equal_approx(basic.visual_scale, 1.0),
		"僵尸视觉大小是「相对原生」的倍率（默认 1.0，不是像素）")

	var twin_def: PlantDefinition = gd.get_plant(&"sunflower_twin")
	_check(twin_def != null and is_equal_approx(twin_def.produce_interval, 23.5)
		and twin_def.produce_amount == 50, "双子向日葵产出参数在数据表里（PvZ2 阳光基准 50）")

	# 卡片与植物分离：价格 / 冷藏在卡上，植物本体不再持有
	var pea_card: CardDefinition = gd.get_card_for_plant(&"peashooter")
	_check(pea_card != null and pea_card.sun_cost == 100 and pea_card.recharge == 5.0,
		"peashooter 的卡（100 阳光 / 5 秒冷却）")
	_check(pea_card != null and pea_card.plant_id == &"peashooter", "卡片指向正确的植物")
	_check(pea_card != null and is_equal_approx(pea_card.starting_cooldown, 0.0),
		"卡片有「开始冷却」字段（与种植后冷却分开）")
	_check(gd.get_card(&"peashooter") != null and not gd.has_card(&"no_such_card"),
		"get_card / has_card 正确区分存在与缺失")
	_check(gd.has_plant(&"sunflower") and not gd.has_plant(&"no_such_plant"), "has_plant 正确区分存在/缺失")

	var cone_zombie: ZombieDefinition = gd.get_zombie(&"zombie_cone")
	_check(cone_zombie != null and cone_zombie.armors.size() == 1
		and cone_zombie.armors[0] == &"cone", "zombie_cone 的防具引用")
	_check(gd.get_armor(&"cone") != null and gd.get_armor(&"cone").max_hp == 370.0,
		"cone 防具数值")
	_check(gd.get_projectile(&"pea") != null and gd.get_projectile(&"pea").scene != null,
		"pea 投射物场景引用")

	var level: LevelDefinition = gd.get_level(&"level_1")
	_check(level != null and level.waves.size() == 5 and level.wave_count == 5
		and level.flag_wave_interval == 3 and level.pre_plants.size() == 4,
		"level_1 波次/最大波/旗帜间隔/预置植物")
	_check(level != null and level.initial_sun == 800, "level_1 初始阳光")
	_check(level != null and level.has_module(&"sun_rain")
		and level.has_module(&"seed_bank") and level.has_module(&"lawn_mowers")
		and level.has_module(&"flag_zombie"),
		"level_1 通过 modules 声明天降阳光 / 种子库 / 小推车 / 旗帜波僵尸")
	var sb_entry: LevelModuleEntry = level.module_entry(&"seed_bank") if level != null else null
	var sb_cap: int = int(sb_entry.params.get("max_pick", 0)) if sb_entry != null else -1
	_check(sb_entry != null and sb_cap >= 1,
		"level_1 的种子库上限由关卡数据给出（%d）" % sb_cap)
	var flag_z: ZombieDefinition = gd.get_zombie(&"zombie_flag")
	var flag_arm: BodyStage = flag_z.body_stages[0] if flag_z != null and not flag_z.body_stages.is_empty() else null
	_check(flag_arm != null and flag_arm.hide_parts.has(&"part_arm_outer")
		and flag_arm.show_parts.has(&"part_arm_outer_break"),
		"旗帜僵尸 0.5 断臂：隐藏外臂、显示骨头容器")

	# —— 全局调参表：跨单位共用的数值只有这一份 ——
	var tuning: TuningDefinition = gd.get_tuning()
	var trow: Dictionary = _row_of(DataPacks.TUNING, &"default")
	_check(tuning != null, "全局调参表存在（tuning_all.gd）")
	_check(tuning != null and tuning.sun_value == int(trow["sun_value"]),
		"调参：阳光价值来自表（%d）" % (tuning.sun_value if tuning else -1))
	_check(tuning != null and tuning.drop_vx_per_damage > 0.0
		and tuning.drop_vx_min > 0.0 and tuning.drop_ash_mult >= 1.0
		and tuning.drop_ash_vertical_mult >= 1.0
		and tuning.drop_uppercut_head_mult >= 1.0,
		"调参：掉落初速有效（上限已解除）+ 灰烬/上勾拳倍率")
	_check(tuning != null and tuning.sun_lifetime > 0.0 and tuning.sun_fade_time > 0.0
		and tuning.sun_fly_duration > 0.0, "调参：阳光生命/淡出/飞行时长有效")

	# —— 组件真的从表里取值（不是自己在脚本里写死一份）——
	var field := SunField.new()
	add_child(field)
	var rain := SunRainModule.new()
	add_child(rain)
	_check(tuning != null and is_equal_approx(field.expire_time, tuning.sun_lifetime)
		and is_equal_approx(field.fly_duration, tuning.sun_fly_duration),
		"SunField 的过期/飞行时长取自调参表")
	_check(tuning != null and is_equal_approx(rain.interval, tuning.sun_rain_interval),
		"SunRain 的间隔取自调参表")
	_check(rain.get(&"sun_value") == null,
		"天降组件不再持有价值字段（值归阳光自己，天降只管掉什么）")
	field.free()
	rain.free()

	# —— 预制体铺的是「数据表镜像」：默认不生效（根节点 debug_use_editor_values=false），
	#    勾上才由 Inspector 接管。逐字段校验镜像 == Definition，防止改了表没同步镜像。
	var pea_scene: PackedScene = load("res://scenes/character/plant/peashooter.tscn")
	var stage_def: StageDefinition = gd.get_stage(&"modern")
	var cell_px: float = stage_def.cell_size.x if stage_def != null else 0.0
	var mirror_bad: Array[String] = []
	var mirror_checked: int = 0
	for d: PlantDefinition in plants:
		if d.prefab == null:
			continue
		mirror_checked += 1
		var inst: Node = d.prefab.instantiate()
		var hp: HealthComponent = inst.get_node_or_null("Health") as HealthComponent
		var vis: VisualComponent = inst.get_node_or_null("Visual") as VisualComponent
		var fire: FireComponent = inst.get_node_or_null("Fire") as FireComponent
		var produce: ProduceComponent = inst.get_node_or_null("Produce") as ProduceComponent
		if hp == null or not is_equal_approx(hp.max_hp, d.max_hp):
			mirror_bad.append("%s/max_hp" % d.id)
		if vis != null and not is_equal_approx(vis.visual_scale, d.visual_scale):
			mirror_bad.append("%s/visual_scale" % d.id)
		if (inst as EntityBase).debug_use_editor_values:
			mirror_bad.append("%s/override_on" % d.id)
		if fire != null and (not is_equal_approx(fire.interval, d.fire_interval)
			or not is_equal_approx(fire.interval_extra, d.fire_interval_extra)
			or fire.range_cells != d.fire_range_cells
			or fire.projectile_id != d.projectile_id
			or fire.motion != d.motion
			or not is_equal_approx(fire.arc_range_cells, d.arc_range_cells)
			or not is_equal_approx(fire.arc_height, d.arc_height)
			or not is_equal_approx(fire.arc_time, d.arc_time)
			or fire.same_lane_only != d.same_lane_only
			or fire.predict_landing != d.predict_landing):
			mirror_bad.append("%s/fire" % d.id)
		if produce != null and (not is_equal_approx(produce.interval, d.produce_interval)
			or not is_equal_approx(produce.interval_extra, d.produce_interval_extra)
			or not is_equal_approx(produce.first_delay, d.produce_start_delay)
			or not is_equal_approx(produce.first_delay_extra, d.produce_start_delay_extra)
			or produce.amount != d.produce_amount):
			mirror_bad.append("%s/produce" % d.id)
		inst.free()
	_check(mirror_bad.is_empty(),
		"植物预制体数值镜像 = 数据表（%d 条；差异 %s）" % [mirror_checked, ", ".join(mirror_bad)])

	var z_scene: PackedScene = load("res://scenes/character/zombie/zombie_tutorial.tscn")
	var znode: Node = z_scene.instantiate()
	var zhp: HealthComponent = znode.get_node_or_null("Health") as HealthComponent
	var zmove: MoveComponent = znode.get_node_or_null("Move") as MoveComponent
	var zatk: AttackComponent = znode.get_node_or_null("Attack") as AttackComponent
	# —— 视觉大小：数据是"相对原生的倍率"，缩放只发生在 Point 层，根节点留在原点 ——
	var demo: Node = pea_scene.instantiate()
	add_child(demo)
	await get_tree().process_frame
	var dv: VisualComponent = demo.get_node_or_null("Visual") as VisualComponent
	var dpoint: Node2D = demo.get_node_or_null("Point") as Node2D
	# 只在美术变换层（Point）下面取部件：根下还有 Shadow 这类不参与缩放的装饰。
	var dsp: Sprite2D = _first_sprite_under(dpoint)
	var origin_before: Vector2 = demo.global_position
	var native_scale: Vector2 = dpoint.scale if dpoint != null else Vector2.ONE
	var rel_before: Vector2 = dsp.global_position - origin_before if dsp != null else Vector2.ZERO
	if dv != null:
		dv.set_visual_scale(2.0)
	var rel_after: Vector2 = dsp.global_position - origin_before if dsp != null else Vector2.ZERO
	_check(dpoint != null and is_equal_approx(dpoint.scale.x, native_scale.x * 2.0),
		"visual_scale=2 → 美术层缩放翻倍（%.2f → %.2f）" % [native_scale.x, dpoint.scale.x])
	_check(demo.global_position == origin_before,
		"放大美术不影响实体坐标（根节点始终在原点）")
	_check(rel_before.y != 0.0 and is_equal_approx(rel_after.y / rel_before.y, 2.0),
		"美术是绕根原点放大的（同一部件的相对位移 ×2，实际 %.2f）" % [
			rel_after.y / rel_before.y if rel_before.y != 0.0 else 0.0])
	_check(dv != null and is_equal_approx(dv.body_size.y, 92.0 * 2.0),
		"体型 body_size 跟着放大（%.0f）" % (dv.body_size.y if dv else -1.0))
	demo.queue_free()
	await get_tree().process_frame

	var zd: ZombieDefinition = gd.get_zombie(&"zombie_basic")
	var zroot: EntityBase = znode as EntityBase
	_check(zd != null and zhp != null and is_equal_approx(zhp.max_hp, zd.max_hp)
		and zmove != null and is_equal_approx(zmove.speed, zd.move_speed_cells * cell_px)
		and zatk != null and is_equal_approx(zatk.dps, zd.attack_dps)
		and is_equal_approx(zatk.reach, zd.attack_reach_cells * cell_px),
		"僵尸预制体数值镜像 = 数据表（格→像素按 %.0f px/格）" % cell_px)
	# 真走一次工厂：不勾 → 表覆盖；勾上 → 保留 Inspector 里改过的值。
	var f: EntityFactory = EntityFactory.new()
	var p_on: PlantBase = pea_scene.instantiate() as PlantBase
	var p_off: PlantBase = pea_scene.instantiate() as PlantBase
	var hp_on: HealthComponent = p_on.get_node_or_null("Health") as HealthComponent
	var hp_off: HealthComponent = p_off.get_node_or_null("Health") as HealthComponent
	p_on.debug_use_editor_values = true
	if hp_on != null:
		hp_on.max_hp = 777.0
	if hp_off != null:
		hp_off.max_hp = 777.0
	var fire_off: FireComponent = p_off.get_node_or_null("Fire") as FireComponent
	if fire_off != null:
		fire_off.interval_extra = 0.0
	# 产出组件的新节奏字段也必须由工厂灌入（不能只靠预制体镜像）
	var sun_scene: PackedScene = load("res://scenes/character/plant/sunflower.tscn")
	var sun_p: PlantBase = sun_scene.instantiate() as PlantBase
	var sun_prod: ProduceComponent = sun_p.get_node_or_null("Produce") as ProduceComponent
	if sun_prod != null:
		sun_prod.interval_extra = 0.0
		sun_prod.first_delay = 0.0
		sun_prod.first_delay_extra = 0.0
	var probe_d: PlantDefinition = gd.get_plant(&"peashooter")
	var sun_d: PlantDefinition = gd.get_plant(&"sunflower")
	f._apply_plant_data(p_on, probe_d)
	f._apply_plant_data(p_off, probe_d)
	f._apply_plant_data(sun_p, sun_d)
	var rhythm_ok: bool = (
		fire_off != null and probe_d != null
		and is_equal_approx(fire_off.interval_extra, probe_d.fire_interval_extra)
		and sun_prod != null and sun_d != null
		and is_equal_approx(sun_prod.interval_extra, sun_d.produce_interval_extra)
		and is_equal_approx(sun_prod.first_delay, sun_d.produce_start_delay)
		and is_equal_approx(sun_prod.first_delay_extra, sun_d.produce_start_delay_extra))
	_check(zroot != null and not zroot.debug_use_editor_values
		and probe_d != null and hp_on != null and is_equal_approx(hp_on.max_hp, 777.0)
		and hp_off != null and is_equal_approx(hp_off.max_hp, probe_d.max_hp)
		and rhythm_ok,
		"调试覆盖开关：默认走表 / 勾选后 Inspector 值生效；节奏附加字段由工厂灌入")
	p_on.free()
	p_off.free()
	sun_p.free()
	znode.free()

	_finish()


## 找节点下第一个有贴图的 Sprite2D（测"美术是绕原点缩放"用）。
func _first_sprite_under(root: Node) -> Sprite2D:
	if root is Sprite2D and (root as Sprite2D).texture != null:
		return root as Sprite2D
	for c in root.get_children():
		var found := _first_sprite_under(c)
		if found != null:
			return found
	return null


## 在某个域的所有数据包里按 id 找一行（数据包没有 class_name，只能这样取）。
func _row_of(packs: Array[GDScript], id: StringName) -> Dictionary:
	for p in packs:
		var r: Dictionary = p.call("get_row", id)
		if not r.is_empty():
			return r
	return {}


func _finish() -> void:
	print("=== 数据目录测试 ===")
	for p in _pass:
		print("  OK   ", p)
	for f in _fail:
		print("  FAIL ", f)
	print("=== %d/%d ===" % [_pass.size(), _pass.size() + _fail.size()])
	get_tree().quit(0 if _fail.is_empty() else 1)
