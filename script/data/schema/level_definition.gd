class_name LevelDefinition
extends GameDefinition

## 关卡定义：地图、初始资源、预置植物、波次时间轴。
##
## 关卡是“游戏静态数据”，但内部的两个数组（pre_plants / waves）是**关卡局部记录**，
## 没有跨关卡复用的 ID，所以继续以嵌套子资源存在，不单独进 Catalog。
##
## 波次在 JSON 里按 `waves { wave_count, flag_wave_interval, wave_1…N }` 编写；
## 加载时摊平进 `waves`（真正驱动出怪的时间轴），同时用 `wave_count` 保留总波次用于旗帜 / HUD。
## 选关地图上的节点位置不在这里 —— 那属于世界布局（`WorldDefinition.level_map_pos`）。

## 关卡名（HUD 显示）。保留旧字段名以兼容现有数据；
## 新数据请同时把 display_name 填成同一个值。
@export var level_name: String = "前院 · 白天"

## 关卡用哪张地图（指向 `stages_all.gd` 的舞台 id）。网格参数目前仍由场景里的 Lawn 节点决定。
##
## **默认空 = 未指定**。加载器要求关卡 JSON 必填 `stage_module`（`level_loader._string_field`，
## 缺了直接报错并丢弃该关卡），所以这里不该假装有个默认地图 ——
## 以前默认写 `front_yard_day`，而舞台表里根本没有这个 id，
## 一旦绕过加载器直接 new 一个 LevelDefinition，就会拿一个不存在的 id 去查舞台。
@export var map_id: StringName = &""

## 本关 BGM 的 id（对应 `assets/audio/music/<id>.wav|.ogg|.mp3`）。
## JSON 字段名是 `music_type`；空 = 按地图推导 `<map_id>_battle`（battle 里统一换算）。
@export var music: StringName = &""

## 胜利条件文案（关卡选择界面的「HowToWinTheGame」，参考 xw 的 LevelTres）。
## 空 = 界面显示默认文案。
@export var win_hint: String = ""

## 开局阳光。没填 = 50。
@export var initial_sun: int = 50

## 僵尸从右侧入场到判负的时间（秒）。0 = 不限时。
@export var time_limit: float = 0.0

## 开局预置的植物（可空）。JSON 字段名是 `initial_plants`。
@export var pre_plants: Array[PlantEntry] = []

## **每几波算一个"大波"**（参考原版 `FlagWaveInterval`，写在 `waves.flag_wave_interval`）：
## 进度条按大波数量等分插旗，僵尸头走到旗位就升旗。0 = 只有最后一波插旗。
@export var flag_wave_interval: int = 0

## 摊平后的出场时间轴（按 at 从小到大）。每个条目带 `wave_index` 指回它属于第几波。
@export var waves: Array[WaveEntry] = []

## 最大波次（参考原版 `WaveCount`，写在关卡 JSON 的 `waves.wave_count`）。
@export var wave_count: int = 0

## 关卡事件时间轴（按 at 从小到大）。事件实现独立于世界 / 背景，
## 同一事件可在任意关卡复用；这里只写“何时调用哪个事件、覆盖哪些参数”。
@export var events: Array[LevelEventEntry] = []

## 本关启用的常驻模块（天降阳光 / 种子库 / 小推车开关……）。
## **启用哪些系统由这里决定，不由战斗场景里挂什么节点决定**；
## 模块实现与默认参数在 `script/data/modules/modules_all.gd`。
@export var modules: Array[LevelModuleEntry] = []

## 格上物件（墓碑 / 弹坑 / 传送门这类地面物）：紧凑数组 `[kind, 列, 行]`，
## 与 pre_plants / waves 同一写法。目前关卡都留空；等世界模块接入时在这里配，
## battle 会灌进 `BattleBoard`，铲子高亮等判定统一读 `board.has_grid_item()`。
@export var grid_items: Array = []

## 原版 `Loot`：关卡掉落表键（如 `default` / `none`）。
## **预留，暂无运行时消费方**；加载器只放行与保存，不参与结算。
@export var loot_key: StringName = &""

## 原版 `FirstRewardType`：首通奖励类型（如 `unlock_plant` / `powerupgadget` / `mapgadget`）。
## **预留，暂无运行时消费方**；加载器只放行与保存。
@export var first_reward_type: StringName = &""

## 原版 `WaveManagerModuleProperties.DynamicZombies`：按波数递增出怪点数的难度曲线。
## 每项 `{point_increment_per_wave, starting_points, starting_wave, zombie_pool}`。
## **预留，暂无运行时消费方**；加载器只校验形状并原样保存。
@export var dynamic_zombies: Array = []


## 已放出 `spawned` 个出场条目时，当前是第几波（1 起；0 = 还没开始）。
## HUD / 波次条用它把“摊平时间轴”换算回“总波次”。
func wave_number_for_spawn(spawned: int) -> int:
	if waves.is_empty() or spawned <= 0:
		return 0
	var i: int = clampi(spawned - 1, 0, waves.size() - 1)
	return waves[i].wave_index + 1


## **全项目唯一的"大波 / 旗帜波"计算**（1 起，升序）。
##
## 规则（与波次条 `WaveMeter` 原来那份一致）：
##   - 每 `flag_wave_interval` 波一个大波；
##   - 最后一波必算（原版最后一波也是大波，进度条上必须插旗）；
##   - `flag_wave_interval = 0` → 只有最后一波。
##
## `WaveMeter` 插旗和 `FlagZombieModule` 刷旗帜僵尸都调这一个函数，
## 不允许再各写一份取模 / 补最后一波的逻辑。
static func compute_flag_wave_numbers(total: int, every: int) -> Array[int]:
	var out: Array[int] = []
	if total <= 0:
		return out
	if every > 0:
		var n: int = every
		while n <= total:
			out.append(n)
			n += every
	if out.is_empty() or out[out.size() - 1] != total:
		out.append(total)
	return out


## 本关所有旗帜波（1 起）。
func flag_wave_numbers() -> Array[int]:
	return compute_flag_wave_numbers(wave_count, flag_wave_interval)


## 第 `wave_number`（1 起）是不是旗帜波。
func is_flag_wave(wave_number: int) -> bool:
	return flag_wave_numbers().has(wave_number)


## 第 `wave_number` 是不是**最后一个**旗帜波（只有它允许旗帜僵尸出 2 只）。
func is_last_flag_wave(wave_number: int) -> bool:
	var flags := flag_wave_numbers()
	return not flags.is_empty() and flags[flags.size() - 1] == wave_number


## 本关是否启用了某个模块（battle / HUD 用它决定系统开关）。
func has_module(id: StringName) -> bool:
	for m in modules:
		if m != null and m.module_id == id:
			return true
	return false


## 取本关的模块启用条目；没启用返回 null。
func module_entry(id: StringName) -> LevelModuleEntry:
	for m in modules:
		if m != null and m.module_id == id:
			return m
	return null
