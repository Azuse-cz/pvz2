class_name LevelLoader
extends RefCounted

## 关卡 JSON 的**唯一**解析器：一关一个文件，数据与代码彻底分开。
##
## 文件位置：`data/levels/<世界>/<关卡>.json`（不在 `script/` 下）。
## 结构参考原版 `LevelDefinition.objdata` / `WaveManagerProperties`，按
## 「单关定义 → 预置植物 → 波次管理」三层组织：
##
## {
##   "id": "level_egypt_1",           // 必填，全局唯一
##   "name": "神秘埃及 · 第一关",       // 必填，HUD 显示名
##   "stage_module": "egypt",         // 必填，指向 stages_all.gd（原版 StageModule）
##   "music_type": "egypt_battle",    // 可选，BGM id；没填 = <stage_module>_battle
##   "initial_sun": 750,              // 可选，没填 = 50
##   "win_hint": "……",                // 可选
##   "loot": "default",               // 可选：原版 Loot（预留，暂无运行时消费方）
##   "first_reward_type": "none",     // 可选：原版 FirstRewardType（预留）
##   "modules": [                     // 可选：本关启用的常驻系统（原版 Modules）
##     {"id": "sun_rain"},
##     {"id": "seed_bank", "params": {"max_pick": 3}},
##     {"id": "lawn_mowers"}
##   ],
##   "initial_plants": [              // 可选：开局预置植物（原版 InitialPlantProperties）
##     ["sunflower", 2, 3],
##     ["cabbagepult", 4, 2, true]    // 第 4 项 true = 开局开大
##   ],
##   "waves": {                       // 必填（原版 WaveManagerProperties）
##     "wave_count": 6,               // 必填，最大波次（原版 WaveCount）
##     "flag_wave_interval": 3,       // 必填，每几波一面旗（原版 FlagWaveInterval）
##     "dynamic_zombies": [ … ],      // 可选：原版 DynamicZombies（预留，暂无运行时消费方）
##     "wave_1": [                    // 键必须是 wave_1 … wave_N
##       {"at": 4.0, "zombies": [{"type": "zombie_basic", "row": 3}]}
##     ],
##     "wave_4": [
##       {"at": 34.0, "zombies": [
##         {"type": "zombie_cone", "row": 1, "plantfood": true}
##       ]},
##       {"at": 36.0, "event": "sandstorm", "params": {"duration": 10.0}}
##     ]
##   },
##   "grid_items": [["tombstone", 4, 2]]   // 可选
## }
##
## 一个波次动作 = 一次群体出怪（原版 SpawnZombiesJitteredWaveActionProps）
## 或一次关卡事件。`zombies` 里一行一只，同一动作的僵尸共享 `at`；
## 战斗侧按"一帧最多放一只"分摊，所以不需要手写每只的微小时间差。
##
## 只做**结构校验**（必填键 / 类型 / 数组形状）；id 引用、时间排序等语义校验
## 仍在 DataValidator。解析失败不会中断启动：错误写进 errors，并跳过该关。

static func load_files(paths: Array, errors: Array[String]) -> Array[LevelDefinition]:
	var out: Array[LevelDefinition] = []
	for raw_path in paths:
		var path: String = str(raw_path)
		if not FileAccess.file_exists(path):
			errors.append("关卡文件不存在：%s" % path)
			continue
		var text: String = FileAccess.get_file_as_string(path)
		if text.strip_edges().is_empty():
			errors.append("关卡文件为空或读取失败：%s" % path)
			continue
		var json := JSON.new()
		var err: int = json.parse(text)
		if err != OK:
			errors.append("关卡 JSON 解析失败：%s 第 %d 行：%s" % [
				path, json.get_error_line(), json.get_error_message()
			])
			continue
		var data: Variant = json.data
		if not (data is Dictionary):
			errors.append("关卡 JSON 顶层必须是对象：%s" % path)
			continue
		var level := _parse_level(data as Dictionary, path, errors)
		if level != null:
			out.append(level)
	return out


static func _parse_level(row: Dictionary, path: String, errors: Array[String]) -> LevelDefinition:
	var start: int = errors.size()
	var id := _string_field(row, "id", path, errors)
	var display_name := _string_field(row, "name", path, errors)
	var stage_module := _string_field(row, "stage_module", path, errors)
	var initial_sun := _int_field_or(row, "initial_sun", 50, path, errors)
	var initial_plants := _initial_plants(row.get("initial_plants"), path, errors)
	var grid_items := _grid_items(row.get("grid_items"), path, errors)
	var modules := _modules(row.get("modules"), path, errors)
	# 原版预留字段：只校验类型并保存，不要求有消费方。
	var loot_key := _reserved_string(row, "loot", path, errors)
	var first_reward_type := _reserved_string(row, "first_reward_type", path, errors)

	# v1 字段明确报错：迁移后静默读不到会让关卡"看起来没配"。
	for legacy: String in ["map_id", "pre_plants", "music"]:
		if row.has(legacy):
			errors.append("关卡 %s 使用了旧字段 %s（v2 用 stage_module / initial_plants / music_type）"
				% [path, legacy])
	if row.has("wave_count") or row.has("flag_wave_interval"):
		errors.append("关卡 %s 的 wave_count / flag_wave_interval 必须写在 waves 对象里" % path)
	if row.has("events"):
		errors.append("关卡 %s 的事件必须写在 waves 的波次里（wave_N 内用 {\"event\": ...}）" % path)

	var lv: LevelDefinition = LevelDefinition.new()
	_parse_waves(row.get("waves"), path, errors, lv)
	if errors.size() > start:
		return null

	lv.id = StringName(id)
	lv.display_name = display_name
	# 旧字段保留：HUD 读的是 level_name，与 display_name 同值
	lv.level_name = display_name
	lv.map_id = StringName(stage_module)
	lv.music = StringName(_optional_string(row, "music_type"))
	lv.initial_sun = initial_sun
	lv.win_hint = _optional_string(row, "win_hint")
	lv.pre_plants = initial_plants
	lv.grid_items = grid_items
	lv.modules = modules
	lv.loot_key = StringName(loot_key)
	lv.first_reward_type = StringName(first_reward_type)
	return lv


# ------------------------------------------------------------------
# 必填字段
# ------------------------------------------------------------------

static func _string_field(row: Dictionary, key: String, path: String,
		errors: Array[String]) -> String:
	var v: Variant = row.get(key)
	if not (v is String) or (v as String).is_empty():
		errors.append("关卡 %s 缺少字符串字段 %s" % [path, key])
		return ""
	return v as String


static func _int_field(row: Dictionary, key: String, path: String,
		errors: Array[String]) -> int:
	var v: Variant = row.get(key)
	if not _is_number(v):
		errors.append("关卡 %s 的 %s 必须是数字" % [path, key])
		return 0
	return int(v)


static func _int_field_or(row: Dictionary, key: String, fallback: int, path: String,
		errors: Array[String]) -> int:
	if not row.has(key):
		return fallback
	return _int_field(row, key, path, errors)


# ------------------------------------------------------------------
# 波次：waves { wave_count, flag_wave_interval, wave_1: [动作…] … }
# ------------------------------------------------------------------

static func _parse_waves(value: Variant, path: String,
		errors: Array[String], lv: LevelDefinition) -> void:
	if not (value is Dictionary):
		errors.append("关卡 %s 的 waves 必须是对象（wave_count / flag_wave_interval / wave_1 …）"
			% path)
		return

	var waves: Dictionary = value
	var wave_count := _int_field(waves, "wave_count", path, errors)
	var flag_wave_interval := _int_field(waves, "flag_wave_interval", path, errors)
	if wave_count <= 0:
		errors.append("关卡 %s 的 waves.wave_count 必须 >= 1" % path)
	if flag_wave_interval < 0:
		errors.append("关卡 %s 的 waves.flag_wave_interval 不能为负数" % path)
	lv.wave_count = wave_count
	lv.flag_wave_interval = flag_wave_interval
	# 原版 DynamicZombies：预留，暂无运行时消费方；只校验形状。
	lv.dynamic_zombies = _dynamic_zombies(waves.get("dynamic_zombies"), path, errors)

	var order_to_key: Dictionary[int, String] = {}
	for raw_key: Variant in waves.keys():
		var key_text: String = str(raw_key)
		if key_text in ["wave_count", "flag_wave_interval", "dynamic_zombies"]:
			continue
		var order: int = _wave_order(key_text)
		if order <= 0:
			errors.append("关卡 %s 的 waves 键必须是 wave_N（实际：%s）" % [path, key_text])
			continue
		order_to_key[order] = key_text

	if order_to_key.size() != wave_count:
		errors.append("关卡 %s 的 wave_count=%d，但 waves 有 %d 个波"
			% [path, wave_count, order_to_key.size()])

	var orders: Array = order_to_key.keys()
	orders.sort()
	for raw_order: Variant in orders:
		var order: int = int(raw_order)
		var key_text: String = order_to_key[order]
		var raw_actions: Variant = waves[key_text]
		if not (raw_actions is Array):
			errors.append("关卡 %s 的 waves.%s 必须是数组" % [path, key_text])
			continue
		var actions: Array = raw_actions
		for raw_action in actions:
			_parse_wave_action(raw_action, order - 1, path, key_text, errors, lv)

	# 战斗按时间轴出怪；分组只影响波次 / 旗帜，时间顺序在这里统一。
	lv.waves.sort_custom(func(a: WaveEntry, b: WaveEntry) -> bool:
		return a.at < b.at)
	lv.events.sort_custom(func(a: LevelEventEntry, b: LevelEventEntry) -> bool:
		return a.at < b.at)


## 一个波次里的动作：群体出怪（zombies）或事件（event），二选一。
static func _parse_wave_action(raw_action: Variant, wave_index: int, path: String,
		wave_key: String, errors: Array[String], lv: LevelDefinition) -> void:
	if not (raw_action is Dictionary):
		errors.append("关卡 %s 的 waves.%s 动作必须是对象：%s"
			% [path, wave_key, str(raw_action)])
		return
	var action: Dictionary = raw_action
	var at_value: Variant = action.get("at")
	if not _is_number(at_value):
		errors.append("关卡 %s 的 waves.%s 动作缺少数字字段 at" % [path, wave_key])
		return
	var at: float = float(at_value)

	var has_zombies: bool = action.has("zombies")
	var has_event: bool = action.has("event")
	if has_zombies == has_event:
		errors.append("关卡 %s 的 waves.%s 动作必须且只能有 zombies 或 event"
			% [path, wave_key])
		return

	if has_zombies:
		_parse_zombie_group(action.get("zombies"), at, wave_index, path, wave_key, errors, lv)
		return

	var event_id: Variant = action.get("event")
	if not (event_id is String) or (event_id as String).is_empty():
		errors.append("关卡 %s 的 waves.%s 的 event 必须是非空字符串"
			% [path, wave_key])
		return
	var params: Dictionary = {}
	if action.has("params"):
		var raw_params: Variant = action.get("params")
		if not (raw_params is Dictionary):
			errors.append("关卡 %s 的 waves.%s 的 params 必须是对象"
				% [path, wave_key])
			return
		params = (raw_params as Dictionary).duplicate(true)
	var e: LevelEventEntry = LevelEventEntry.new()
	e.event_id = StringName(event_id as String)
	e.at = at
	e.params = params
	e.wave_index = wave_index
	lv.events.append(e)


## 一个出怪动作里的僵尸列表（原版 SpawnZombiesJitteredWaveActionProps.Zombies）。
static func _parse_zombie_group(value: Variant, at: float, wave_index: int, path: String,
		wave_key: String, errors: Array[String], lv: LevelDefinition) -> void:
	if not (value is Array) or (value as Array).is_empty():
		errors.append("关卡 %s 的 waves.%s 的 zombies 必须是非空数组" % [path, wave_key])
		return
	var rows: Array = value
	for raw in rows:
		if not (raw is Dictionary):
			errors.append("关卡 %s 的 waves.%s 的僵尸条目必须是对象：%s"
				% [path, wave_key, str(raw)])
			continue
		var item: Dictionary = raw
		var type_value: Variant = item.get("type")
		if not (type_value is String) or (type_value as String).is_empty():
			errors.append("关卡 %s 的 waves.%s 的僵尸缺少非空字符串 type" % [path, wave_key])
			continue
		var row_value: Variant = item.get("row")
		if not _is_number(row_value):
			errors.append("关卡 %s 的 waves.%s 的僵尸缺少数字字段 row" % [path, wave_key])
			continue
		var carries_plantfood: bool = false
		if item.has("plantfood"):
			var pf_value: Variant = item.get("plantfood")
			if not (pf_value is bool):
				errors.append("关卡 %s 的 waves.%s 的 plantfood 必须是 true/false"
					% [path, wave_key])
				continue
			carries_plantfood = bool(pf_value)
		var w: WaveEntry = WaveEntry.new()
		w.at = at
		w.zombie_id = StringName(type_value as String)
		w.line = int(row_value)
		w.wave_index = wave_index
		w.carries_plantfood = carries_plantfood
		lv.waves.append(w)


## "wave_12" → 12；非法键返回 -1。
static func _wave_order(key: String) -> int:
	if not key.begins_with("wave_"):
		return -1
	var suffix: String = key.trim_prefix("wave_")
	if suffix.is_empty() or not suffix.is_valid_int():
		return -1
	var n: int = suffix.to_int()
	return n if n > 0 else -1


# ------------------------------------------------------------------
# 关卡局部记录
# ------------------------------------------------------------------

static func _initial_plants(value: Variant, path: String, errors: Array[String]) -> Array[PlantEntry]:
	var out: Array[PlantEntry] = []
	if value == null:
		return out
	if not (value is Array):
		errors.append("关卡 %s 的 initial_plants 必须是数组" % path)
		return out
	var rows: Array = value
	for raw in rows:
		if not (raw is Array) or (raw as Array).size() < 3:
			errors.append("关卡 %s 的 initial_plants 条目必须是 [植物id, 列, 行]：%s"
				% [path, str(raw)])
			continue
		var item: Array = raw
		if not (item[0] is String) or not _is_number(item[1]) or not _is_number(item[2]):
			errors.append("关卡 %s 的 initial_plants 条目类型不对：%s" % [path, str(raw)])
			continue
		var plantfood: bool = false
		if item.size() >= 4:
			if not (item[3] is bool):
				errors.append("关卡 %s 的 initial_plants 第 4 项必须是 true/false：%s"
					% [path, str(raw)])
				continue
			plantfood = bool(item[3])
		var e: PlantEntry = PlantEntry.new()
		e.plant_id = StringName(item[0] as String)
		e.cell = Vector2i(int(item[1]), int(item[2]))
		e.plantfood = plantfood
		out.append(e)
	return out


## 本关启用的常驻模块：`[{"id": "...", "params": {...}}, ...]`。
## 缺省 = 不启用任何可选模块（核心战斗流程仍走 battle）。
static func _modules(value: Variant, path: String, errors: Array[String]) -> Array[LevelModuleEntry]:
	var out: Array[LevelModuleEntry] = []
	if value == null:
		return out
	if not (value is Array):
		errors.append("关卡 %s 的 modules 必须是数组" % path)
		return out
	var rows: Array = value
	var seen: Dictionary[StringName, bool] = {}
	for raw in rows:
		if not (raw is Dictionary):
			errors.append("关卡 %s 的 modules 条目必须是对象：%s" % [path, str(raw)])
			continue
		var item: Dictionary = raw
		var id_value: Variant = item.get("id")
		if not (id_value is String) or (id_value as String).is_empty():
			errors.append("关卡 %s 的 modules 条目缺少非空字符串 id" % path)
			continue
		var module_id := StringName(id_value as String)
		if seen.has(module_id):
			errors.append("关卡 %s 的 modules 重复启用：%s" % [path, module_id])
			continue
		seen[module_id] = true
		var params: Dictionary = {}
		if item.has("params"):
			var raw_params: Variant = item.get("params")
			if not (raw_params is Dictionary):
				errors.append("关卡 %s 的模块 %s 的 params 必须是对象" % [path, module_id])
				continue
			params = (raw_params as Dictionary).duplicate(true)
		var entry := LevelModuleEntry.new()
		entry.module_id = module_id
		entry.params = params
		out.append(entry)
	return out


static func _grid_items(value: Variant, path: String, errors: Array[String]) -> Array:
	var out: Array = []
	if value == null:
		return out
	if not (value is Array):
		errors.append("关卡 %s 的 grid_items 必须是数组" % path)
		return out
	var rows: Array = value
	for raw in rows:
		if not (raw is Array) or (raw as Array).size() < 3:
			errors.append("关卡 %s 的 grid_items 条目必须是 [kind, 列, 行]：%s"
				% [path, str(raw)])
			continue
		out.append((raw as Array).duplicate())
	return out


# ------------------------------------------------------------------
# 可选字段 / 工具
# ------------------------------------------------------------------

static func _optional_string(row: Dictionary, key: String) -> String:
	var v: Variant = row.get(key)
	if v is String:
		return v as String
	return ""


## 原版预留字段：缺省 = 空；出现时必须是字符串。
static func _reserved_string(row: Dictionary, key: String, path: String,
		errors: Array[String]) -> String:
	if not row.has(key):
		return ""
	var v: Variant = row.get(key)
	if not (v is String):
		errors.append("关卡 %s 的 %s 必须是字符串" % [path, key])
		return ""
	return v as String


## 原版 DynamicZombies：数组，每项是对象；已知键做类型校验，未知键原样保留。
static func _dynamic_zombies(value: Variant, path: String,
		errors: Array[String]) -> Array:
	var out: Array = []
	if value == null:
		return out
	if not (value is Array):
		errors.append("关卡 %s 的 waves.dynamic_zombies 必须是数组" % path)
		return out
	var rows: Array = value
	for raw in rows:
		if not (raw is Dictionary):
			errors.append("关卡 %s 的 waves.dynamic_zombies 条目必须是对象：%s"
				% [path, str(raw)])
			continue
		var entry: Dictionary = (raw as Dictionary).duplicate(true)
		for key in ["point_increment_per_wave", "starting_points", "starting_wave"]:
			if entry.has(key) and not _is_number(entry[key]):
				errors.append("关卡 %s 的 waves.dynamic_zombies.%s 必须是数字" % [path, key])
		if entry.has("zombie_pool"):
			var pool_value: Variant = entry["zombie_pool"]
			if not (pool_value is Array):
				errors.append("关卡 %s 的 waves.dynamic_zombies.zombie_pool 必须是数组" % path)
			else:
				for raw_id in (pool_value as Array):
					if not (raw_id is String) or (raw_id as String).is_empty():
						errors.append("关卡 %s 的 waves.dynamic_zombies.zombie_pool 条目必须是非空字符串"
							% path)
						break
		out.append(entry)
	return out


static func _is_number(v: Variant) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT
