class_name DataPacks
extends RefCounted

## 数据包清单：**静态数据的唯一登记点**。
##
## 每个域一个或多个数据包。通常一个域一个 `<域>_all.gd`（放该域的全部条目）；
## **关卡按参考项目一关一个 JSON 文件**（`data/levels/<世界>/<关卡>.json`，不在 script/ 下）。
## 其它域的数据本身是文件里的 `ROWS` 表（一行一个条目，`id` 写在行里），文件底部的
## `create_entries()` 只负责把表转成类型化数组 —— 数据看得见，代码只是适配器。
##
## 为什么是显式清单而不是扫目录：
##   1. `preload` 的路径写错 = 解析期 Parse Error；扫目录漏文件只会静默少数据；
##   2. Godot 导出按静态依赖收集资源，只被目录扫描发现、没进依赖链的脚本可能不进包。
##
## 同一个域可以有多个包（按章节 / DLC 拆），`GameCatalog` 按数组顺序合并。
##
## 每个包脚本的约定：
##   - `extends RefCounted`，无 `class_name`；
##   - 文件里一张 `ROWS` 表（该域的全部数据，一行一条，`id` 写在行里）+ `get_row(id)`；
##   - `static func create_entries() -> Array[<XxxDefinition>]` 作为类型适配器；
##   - 纯数据：不读场景树、不查 GameData、不写行为。

const PLANTS: Array[GDScript] = [
	preload("res://script/data/plants/plants_all.gd"),
]
const CARDS: Array[GDScript] = [
	preload("res://script/data/cards/cards_all.gd"),
]
const ZOMBIES: Array[GDScript] = [
	preload("res://script/data/zombies/zombies_all.gd"),
]
const ARMORS: Array[GDScript] = [
	preload("res://script/data/armors/armors_all.gd"),
]
const PROJECTILES: Array[GDScript] = [
	preload("res://script/data/projectiles/projectiles_all.gd"),
]
## 音频注册表：音效 / 音乐分两个包，避免混在同一个字典里。
const AUDIO: Array[GDScript] = [
	preload("res://script/data/audio/sfx_all.gd"),
	preload("res://script/data/audio/music_all.gd"),
]
## 关卡：**一关一个 JSON 文件**（纯数据，放在 `data/levels/<世界>/`，不在 script/ 下）。
## 这里只登记文件路径；解析与结构校验由 `LevelLoader` 负责。
const LEVEL_FILES: Array[String] = [
	"res://data/levels/modern/level_1.json",
	"res://data/levels/modern/level_2.json",
	"res://data/levels/egypt/level_egypt_1.json",
	"res://data/levels/egypt/level_egypt_2.json",
]
## 关卡事件（沙尘暴 / 墓碑雨 / 传送门这类独立玩法）。事件不绑定世界/背景，
## 关卡通过 `LevelDefinition.events` 按 id 调用。
const EVENTS: Array[GDScript] = [
	preload("res://script/data/events/events_all.gd"),
]
## 关卡模块（天降阳光 / 种子库 / 小推车开关这类整局常驻系统）。
## 关卡通过 `LevelDefinition.modules` 按 id 启用，不靠战斗场景里挂节点。
const MODULES: Array[GDScript] = [
	preload("res://script/data/modules/modules_all.gd"),
]
## 世界舞台（地图外观 + 取景 + 草坪网格）。关卡用 map_id 指过来。
const STAGES: Array[GDScript] = [
	preload("res://script/data/stages/stages_all.gd"),
]
## 世界（名称 + 舞台 + 关卡顺序 + 解锁前置）。关卡归属只写在这里。
const WORLDS: Array[GDScript] = [
	preload("res://script/data/worlds/worlds_all.gd"),
]
## 全局调参（跨单位共享的玩法数值）。只有一条 `default`。
const TUNING: Array[GDScript] = [
	preload("res://script/data/tuning/tuning_all.gd"),
]

## 各域数据包的约定目录。仅供开发期一致性测试使用，运行时不读目录。
const DIRS: Dictionary[StringName, String] = {
	&"plants": "res://script/data/plants",
	&"cards": "res://script/data/cards",
	&"zombies": "res://script/data/zombies",
	&"armors": "res://script/data/armors",
	&"projectiles": "res://script/data/projectiles",
	&"audios": "res://script/data/audio",
	&"levels": "res://data/levels",
	&"events": "res://script/data/events",
	&"modules": "res://script/data/modules",
	&"stages": "res://script/data/stages",
	&"worlds": "res://script/data/worlds",
	&"tuning": "res://script/data/tuning",
}


## 某域登记的包数（校验 / 测试用）。
static func count_of(domain: StringName) -> int:
	match domain:
		&"plants": return PLANTS.size()
		&"cards": return CARDS.size()
		&"zombies": return ZOMBIES.size()
		&"armors": return ARMORS.size()
		&"projectiles": return PROJECTILES.size()
		&"audios": return AUDIO.size()
		&"levels": return LEVEL_FILES.size()
		&"events": return EVENTS.size()
		&"modules": return MODULES.size()
		&"stages": return STAGES.size()
		&"worlds": return WORLDS.size()
		&"tuning": return TUNING.size()
	return 0
