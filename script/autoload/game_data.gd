extends Node

## GameData：游戏静态数据的**唯一运行时访问层**（Autoload 名：GameData）。
##
## 数据源：`GameCatalog.build()` 聚合 `DataPacks` 里登记的 GDScript 数据包。
## 数据包就写在 `script/data/<域>/*.gd` 里，**没有第二来源**（旧 .tres 已删除）。
## 本节点负责：
##   1. 构建 GameCatalog；
##   2. 从各域的类型化数组建立 ID 索引；
##   3. 检查重复 ID / 缺失引用 / 数据包未生效；
##   4. 向业务层提供强类型查询。
##
## 约束：
##   - 权威数据永远是各域的类型化数组，Dictionary 只是运行时索引；
##   - 业务代码不得直接读内部 Dictionary，也不得再扫数据目录；
##   - 不在这里写植物 / 僵尸行为，只做数据访问。

var catalog: GameCatalog = null
var last_report: DataValidator.Report = null

var _loaded: bool = false
var _load_attempted: bool = false
var _plants: Dictionary[StringName, PlantDefinition] = {}
var _cards: Dictionary[StringName, CardDefinition] = {}
## plant_id -> 默认卡（一株植物默认只有一张卡）。
var _cards_by_plant: Dictionary[StringName, CardDefinition] = {}
var _zombies: Dictionary[StringName, ZombieDefinition] = {}
var _armors: Dictionary[StringName, ArmorDefinition] = {}
var _projectiles: Dictionary[StringName, ProjectileDefinition] = {}
var _audios: Dictionary[StringName, AudioDefinition] = {}
var _levels: Dictionary[StringName, LevelDefinition] = {}
var _events: Dictionary[StringName, LevelEventDefinition] = {}
var _modules: Dictionary[StringName, LevelModuleDefinition] = {}
var _stages: Dictionary[StringName, StageDefinition] = {}
var _worlds: Dictionary[StringName, WorldDefinition] = {}


func _init() -> void:
	# Autoload 在自定义 SceneTree 的 _initialize 之前不一定已经 _ready；
	# 在 _init 就加载，保证第一场战斗的 _ready 能查到数据。
	# **构建本身是毫秒级**：数据包只存 prefab 路径，真正的场景加载在 Boot 里线程化做。
	reload()


func _ready() -> void:
	# 测试脚本可能在 _initialize 里先手动 reload；这里避免重复加载/重复告警。
	if not _loaded:
		reload()


# ------------------------------------------------------------------
# 加载 / 校验
# ------------------------------------------------------------------

## 重新加载总入口。返回 false 表示数据包构建失败或校验有错误。
func reload() -> bool:
	_load_attempted = true
	_loaded = false
	catalog = null
	last_report = null
	_clear_indexes()

	catalog = GameCatalog.new()
	catalog.build()

	# 构建期错误（数据包返回空 / 返回值类型不对）先报，避免"加载成功但没数据"。
	for e in catalog.build_errors:
		push_error("GameData: %s" % e)

	_build_indexes()

	last_report = DataValidator.validate(catalog)
	last_report.print_all("GameData")
	print("[GameData] %s" % catalog.summary())

	_loaded = true
	if not catalog.build_errors.is_empty():
		push_error("GameData: 数据构建失败（%d 项），游戏可能无法正常运行"
			% catalog.build_errors.size())
		return false
	if not last_report.ok():
		push_error("GameData: 数据校验失败（%s），游戏可能无法正常运行" % last_report.summary())
		return false
	return true


func is_loaded() -> bool:
	return _loaded


func validate() -> DataValidator.Report:
	_ensure_loaded()
	return DataValidator.validate(catalog)


func _clear_indexes() -> void:
	_plants.clear()
	_cards.clear()
	_cards_by_plant.clear()
	_zombies.clear()
	_armors.clear()
	_projectiles.clear()
	_audios.clear()
	_levels.clear()
	_events.clear()
	_modules.clear()
	_stages.clear()
	_worlds.clear()


func _build_indexes() -> void:
	if catalog == null:
		return
	_index_entries("植物", catalog.plants, _plants)
	_index_entries("卡片", catalog.cards, _cards)
	_index_cards_by_plant()
	_index_entries("僵尸", catalog.zombies, _zombies)
	_index_entries("防具", catalog.armors, _armors)
	_index_entries("投射物", catalog.projectiles, _projectiles)
	_index_entries("音频", catalog.audios, _audios)
	_index_entries("关卡", catalog.levels, _levels)
	_index_entries("事件", catalog.events, _events)
	_index_entries("关卡模块", catalog.modules, _modules)
	_index_entries("舞台", catalog.stages, _stages)
	_index_entries("世界", catalog.worlds, _worlds)


## 从类型化数组生成运行时索引。重复 ID 保留第一条并报错，绝不静默覆盖。
func _index_entries(domain: String, entries: Array, out: Dictionary) -> void:	for raw in entries:
		var d: GameDefinition = raw as GameDefinition
		if d == null:
			push_error("GameData: %s Catalog 含有空条目或类型不符" % domain)
			continue
		if d.id == &"":
			push_error("GameData: %s 条目缺少 id（display_name=%s）" % [domain, d.display_name])
			continue
		if out.has(d.id):
			push_error("GameData: %s id 重复：%s（保留第一条）" % [domain, d.id])
			continue
		out[d.id] = d


## 卡片按 plant_id 再建一份索引。同一株植物有多张卡时保留第一张（数组顺序）。
func _index_cards_by_plant() -> void:
	for id: StringName in _cards.keys():
		var c: CardDefinition = _cards[id]
		if c.plant_id == &"":
			push_error("GameData: 卡片 %s 没有填 plant_id" % c.id)
			continue
		if _cards_by_plant.has(c.plant_id):
			push_warning("GameData: 植物 %s 有多张卡（%s 与 %s），默认用第一张"
				% [c.plant_id, _cards_by_plant[c.plant_id].id, c.id])
			continue
		_cards_by_plant[c.plant_id] = c


# ------------------------------------------------------------------
# 查询：单条
# ------------------------------------------------------------------

func get_plant(id: StringName) -> PlantDefinition:
	_ensure_loaded()
	if not _plants.has(id):
		_missing("植物", id)
		return null
	return _plants[id] as PlantDefinition


## 按卡片 id 取卡。
func get_card(id: StringName) -> CardDefinition:
	_ensure_loaded()
	if not _cards.has(id):
		_missing("卡片", id)
		return null
	return _cards[id] as CardDefinition


## 按植物 id 取它默认的那张卡（UI / 扣阳光 / 冷却都走这里）。
func get_card_for_plant(plant_id: StringName) -> CardDefinition:
	_ensure_loaded()
	if not _cards_by_plant.has(plant_id):
		_missing("植物 %s 的卡片" % plant_id, plant_id)
		return null
	return _cards_by_plant[plant_id] as CardDefinition


func get_zombie(id: StringName) -> ZombieDefinition:
	_ensure_loaded()
	if not _zombies.has(id):
		_missing("僵尸", id)
		return null
	return _zombies[id] as ZombieDefinition


func get_armor(id: StringName) -> ArmorDefinition:
	_ensure_loaded()
	if not _armors.has(id):
		_missing("防具", id)
		return null
	return _armors[id] as ArmorDefinition


func get_projectile(id: StringName) -> ProjectileDefinition:
	_ensure_loaded()
	if not _projectiles.has(id):
		_missing("投射物", id)
		return null
	return _projectiles[id] as ProjectileDefinition


## 按 id 取音频注册表条目。AudioManager 先用 has_audio 判断，避免未登记 id 刷错误。
func get_audio(id: StringName) -> AudioDefinition:
	_ensure_loaded()
	if not _audios.has(id):
		_missing("音频", id)
		return null
	return _audios[id] as AudioDefinition


## 调试用地图覆盖（指令栏 `map <stage_id>` 写；空 = 用关卡自己的 map_id）。
## 覆盖只影响舞台外观/网格，关卡本身（波次/预置植物）仍是原关卡。
var debug_map_override: StringName = &""


## 按 id 取世界舞台（关卡数据用 map_id 指过来）。
func get_stage(id: StringName) -> StageDefinition:
	_ensure_loaded()
	if not _stages.has(id):
		_missing("舞台", id)
		return null
	return _stages[id] as StageDefinition


## 按 id 取世界（名称 + 舞台 + 关卡顺序 + 解锁前置）。
func get_world(id: StringName) -> WorldDefinition:
	_ensure_loaded()
	if not _worlds.has(id):
		_missing("世界", id)
		return null
	return _worlds[id] as WorldDefinition


func get_level(id: StringName) -> LevelDefinition:
	_ensure_loaded()
	if not _levels.has(id):
		_missing("关卡", id)
		return null
	return _levels[id] as LevelDefinition


## 按 id 取关卡事件（沙尘暴 / 墓碑雨…）。事件实现不绑定世界，可跨关卡复用。
func get_event(id: StringName) -> LevelEventDefinition:
	_ensure_loaded()
	if not _events.has(id):
		_missing("事件", id)
		return null
	return _events[id] as LevelEventDefinition


## 按 id 取关卡模块（天降阳光 / 种子库 / 小推车开关…）。
## 模块实现不绑定世界，关卡 JSON 的 `modules` 数组按 id 启用。
func get_module(id: StringName) -> LevelModuleDefinition:
	_ensure_loaded()
	if not _modules.has(id):
		_missing("关卡模块", id)
		return null
	return _modules[id] as LevelModuleDefinition


## 全局调参（阳光经济 / 掉落碎片 / 场外规则）。
## 只有一条；读不到就是数据缺失，用调用处的兜底常量继续跑但会报错。
func get_tuning() -> TuningDefinition:
	_ensure_loaded()
	if catalog == null or catalog.tuning == null:
		push_error("GameData: 全局调参表缺失（检查 script/data/tuning/tuning_all.gd 与 DataPacks.TUNING）")
		return null
	return catalog.tuning


# ------------------------------------------------------------------
# 查询：整域 / ID 列表
# ------------------------------------------------------------------

func get_all_plants() -> Array[PlantDefinition]:
	_ensure_loaded()
	var out: Array[PlantDefinition] = []
	if catalog != null:
		out.assign(catalog.plants)
	return out


func get_all_cards() -> Array[CardDefinition]:
	_ensure_loaded()
	var out: Array[CardDefinition] = []
	if catalog != null:
		out.assign(catalog.cards)
	return out


func get_all_zombies() -> Array[ZombieDefinition]:
	_ensure_loaded()
	var out: Array[ZombieDefinition] = []
	if catalog != null:
		out.assign(catalog.zombies)
	return out


func get_all_armors() -> Array[ArmorDefinition]:
	_ensure_loaded()
	var out: Array[ArmorDefinition] = []
	if catalog != null:
		out.assign(catalog.armors)
	return out


func get_all_projectiles() -> Array[ProjectileDefinition]:
	_ensure_loaded()
	var out: Array[ProjectileDefinition] = []
	if catalog != null:
		out.assign(catalog.projectiles)
	return out


func get_all_audios() -> Array[AudioDefinition]:
	_ensure_loaded()
	var out: Array[AudioDefinition] = []
	if catalog != null:
		out.assign(catalog.audios)
	return out


func get_all_levels() -> Array[LevelDefinition]:
	_ensure_loaded()
	var out: Array[LevelDefinition] = []
	if catalog != null:
		out.assign(catalog.levels)
	return out


func has_plant(id: StringName) -> bool:
	_ensure_loaded()
	return _plants.has(id)


func has_card(id: StringName) -> bool:
	_ensure_loaded()
	return _cards.has(id)


func has_zombie(id: StringName) -> bool:
	_ensure_loaded()
	return _zombies.has(id)


func has_armor(id: StringName) -> bool:
	_ensure_loaded()
	return _armors.has(id)


func has_audio(id: StringName) -> bool:
	_ensure_loaded()
	return _audios.has(id)


func has_projectile(id: StringName) -> bool:
	_ensure_loaded()
	return _projectiles.has(id)


func has_stage(id: StringName) -> bool:
	_ensure_loaded()
	return _stages.has(id)


func has_world(id: StringName) -> bool:
	_ensure_loaded()
	return _worlds.has(id)


func has_level(id: StringName) -> bool:
	_ensure_loaded()
	return _levels.has(id)


func has_event(id: StringName) -> bool:
	_ensure_loaded()
	return _events.has(id)


func has_module(id: StringName) -> bool:
	_ensure_loaded()
	return _modules.has(id)


func plant_ids() -> Array[StringName]:
	_ensure_loaded()
	return _keys_of(_plants)


func card_ids() -> Array[StringName]:
	_ensure_loaded()
	return _keys_of(_cards)


func zombie_ids() -> Array[StringName]:
	_ensure_loaded()
	return _keys_of(_zombies)


func armor_ids() -> Array[StringName]:
	_ensure_loaded()
	return _keys_of(_armors)


func projectile_ids() -> Array[StringName]:
	_ensure_loaded()
	return _keys_of(_projectiles)


func get_all_stages() -> Array[StageDefinition]:
	_ensure_loaded()
	var out: Array[StageDefinition] = []
	if catalog != null:
		out.assign(catalog.stages)
	return out


## 按 `order` 排序的世界列表（世界里已经排好）。派生不是第二份权威数据。
func get_all_worlds() -> Array[WorldDefinition]:
	_ensure_loaded()
	var out: Array[WorldDefinition] = []
	if catalog != null:
		out.assign(catalog.worlds)
	return out


## 关卡属于哪个世界（由 `world.level_ids` 反查；找不到返回空 id）。
## 这是**派生查询**，不写回关卡数据（同一事实只有一份）。
func world_of_level(level_id: StringName) -> StringName:
	_ensure_loaded()
	for w in get_all_worlds():
		if w.level_ids.has(level_id):
			return w.id
	return &""


func stage_ids() -> Array[StringName]:
	_ensure_loaded()
	return _keys_of(_stages)


func level_ids() -> Array[StringName]:
	_ensure_loaded()
	return _keys_of(_levels)


func get_all_events() -> Array[LevelEventDefinition]:
	_ensure_loaded()
	var out: Array[LevelEventDefinition] = []
	if catalog != null:
		out.assign(catalog.events)
	return out


func event_ids() -> Array[StringName]:
	_ensure_loaded()
	return _keys_of(_events)


func get_all_modules() -> Array[LevelModuleDefinition]:
	_ensure_loaded()
	var out: Array[LevelModuleDefinition] = []
	if catalog != null:
		out.assign(catalog.modules)
	return out


func module_ids() -> Array[StringName]:
	_ensure_loaded()
	return _keys_of(_modules)


# ------------------------------------------------------------------
# 内部
# ------------------------------------------------------------------

func _ensure_loaded() -> void:
	if not _loaded and not _load_attempted:
		reload()


func _keys_of(index: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	for k in index.keys():
		out.append(k)
	return out


func _missing(domain: String, id: StringName) -> void:
	push_error("GameData: 未找到%s id：%s（检查 script/data/packs.gd 登记的数据包里有没有这条）" % [domain, id])
