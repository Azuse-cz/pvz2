class_name GameCatalog
extends RefCounted

## 游戏静态数据的唯一聚合对象。
##
## **唯一数据来源**：`DataPacks` 里登记的 GDScript 数据包（`.gd`，返回类型化数组）。
## 没有第二来源 —— 旧 `script/data/catalogs/*.tres` 已全部迁移并删除，
## 所以不存在"文件还在但没人读"的幽灵数据。
##
## 只聚合数据定义，不接管动画、贴图、场景实例化：
## 各 Definition 里的 PackedScene / Texture2D 仍然指向原来独立的资源文件。

const SCHEMA_VERSION: int = 1

var schema_version: int = SCHEMA_VERSION

var plants: Array[PlantDefinition] = []
var cards: Array[CardDefinition] = []
var zombies: Array[ZombieDefinition] = []
var armors: Array[ArmorDefinition] = []
var projectiles: Array[ProjectileDefinition] = []
## 音频注册表：SFX / MUSIC 的文件与播放属性。
var audios: Array[AudioDefinition] = []
var levels: Array[LevelDefinition] = []
var events: Array[LevelEventDefinition] = []
var modules: Array[LevelModuleDefinition] = []
var stages: Array[StageDefinition] = []
var worlds: Array[WorldDefinition] = []
## 全局调参（只有一条）。`tuning` 是它的便捷引用，null = 数据缺失（校验器会报错）。
var tunings: Array[TuningDefinition] = []
var tuning: TuningDefinition = null

## 域 -> 数据来源标记。目前恒为 &"packs"；保留字段是为了摘要日志里能一眼看出
## "这个域到底有没有数据源"，将来若出现第二种来源也有落点。
var sources: Dictionary[StringName, StringName] = {}

## 每个已登记数据包实际贡献的条目数（包脚本路径 -> 条数）。
## 用途：证明 reload() 真的执行了全部登记的数据包，而不是只加载入口就返回成功。
var pack_counts: Dictionary[String, int] = {}

## 构建期错误。不抛异常，交 GameData / DataValidator 统一报，避免半途中断。
var build_errors: Array[String] = []


func build() -> void:
	sources.clear()
	pack_counts.clear()
	build_errors.clear()

	plants.assign(_collect(&"plants", DataPacks.PLANTS))
	cards.assign(_collect(&"cards", DataPacks.CARDS))
	armors.assign(_collect(&"armors", DataPacks.ARMORS))
	zombies.assign(_collect(&"zombies", DataPacks.ZOMBIES))
	projectiles.assign(_collect(&"projectiles", DataPacks.PROJECTILES))
	audios.assign(_collect(&"audios", DataPacks.AUDIO))
	# 关卡是纯 JSON（一关一个文件），由 LevelLoader 解析；错误统一进 build_errors。
	levels.assign(LevelLoader.load_files(DataPacks.LEVEL_FILES, build_errors))
	sources[&"levels"] = &"json"
	events.assign(_collect(&"events", DataPacks.EVENTS))
	modules.assign(_collect(&"modules", DataPacks.MODULES))
	stages.assign(_collect(&"stages", DataPacks.STAGES))
	worlds.assign(_collect(&"worlds", DataPacks.WORLDS))
	tunings.assign(_collect(&"tuning", DataPacks.TUNING))
	tuning = tunings[0] if not tunings.is_empty() else null


## 收集一个域的数据：按 `DataPacks` 里登记的顺序依次调用各包的 create_entries()。
func _collect(domain: StringName, packs: Array[GDScript]) -> Array:
	var out: Array = []
	if packs.is_empty():
		sources[domain] = &"none"
		build_errors.append("域 %s 没有登记任何数据包（检查 script/data/packs.gd）" % domain)
		return out

	sources[domain] = &"packs"
	for src: GDScript in packs:
		var made: Variant = src.call("create_entries")
		if not (made is Array):
			build_errors.append("数据包 %s 的 create_entries() 没有返回数组" % src.resource_path)
			continue
		var arr: Array = made
		pack_counts[src.resource_path] = arr.size()
		if arr.is_empty():
			build_errors.append("数据包 %s 登记了但返回 0 条数据" % src.resource_path)
		out.append_array(arr)
	return out


## 某域的条目数，供校验器 / 日志打印。
func count_of(domain: StringName) -> int:
	match domain:
		&"plants": return plants.size()
		&"cards": return cards.size()
		&"zombies": return zombies.size()
		&"armors": return armors.size()
		&"projectiles": return projectiles.size()
		&"audios": return audios.size()
		&"levels": return levels.size()
		&"events": return events.size()
		&"modules": return modules.size()
		&"stages": return stages.size()
		&"tuning": return tunings.size()
	return 0


## 一行摘要，用于启动日志。
func summary() -> String:
	var parts: Array[String] = []
	for domain: StringName in [&"plants", &"cards", &"zombies", &"armors", &"projectiles", &"audios", &"levels", &"events", &"modules", &"stages", &"tuning"]:
		parts.append("%s=%d(%s)" % [domain, count_of(domain), sources.get(domain, &"?")])
	return " ".join(parts)
