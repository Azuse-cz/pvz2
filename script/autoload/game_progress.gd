extends Node

## 关卡进度（跨场景存档 + 解锁规则）。
##
## **解锁规则只在这里实现一次**（数据只提供顺序）：
##   - 世界内：前一关通关 → 下一关解锁；世界第一关默认解锁。
##   - 世界之间：`world.unlock_after` 指向前置世界 → 前置世界的**最后一关**通关后解锁本世界。
##
## 存档：`user://progress.cfg`（ConfigFile，带 version；读失败按"新档"处理，不崩）。
## 选关传参：`selected_level` 由世界地图写，battle 读取后清空 —— 避免第二次进战斗
## 还沿用上一关（这是跨场景传参唯一允许的通道，不塞进 GameData 数据层）。

const SAVE_PATH := "user://progress.cfg"
const SAVE_VERSION := 1
const KEY_VERSION := "meta/version"
const KEY_CLEARED := "progress/cleared"

## 已通关的关卡 id 集合。
var cleared: Dictionary[StringName, bool] = {}
## 世界地图选中的关卡（空 = 没选，battle 用自己的 level_id）。
var selected_level: StringName = &""


func _ready() -> void:
	load_progress()


# ------------------------------------------------------------------
# 解锁判定
# ------------------------------------------------------------------

## 关卡是否解锁：世界里排在第一位的直接解锁，其余看"前一关是否通关"。
## 找不到所属世界时保守返回 false（数据没登记就不该能进）。
func is_level_unlocked(level_id: StringName) -> bool:
	var world_id: StringName = GameData.world_of_level(level_id)
	if world_id == &"":
		return false
	if not is_world_unlocked(world_id):
		return false
	var w: WorldDefinition = GameData.get_world(world_id)
	if w == null:
		return false
	var idx: int = w.level_ids.find(level_id)
	if idx < 0:
		return false
	if idx == 0:
		return true
	return cleared.has(w.level_ids[idx - 1])


## 世界是否解锁：没有前置世界 → 解锁；有前置 → 前置世界最后一关通关。
func is_world_unlocked(world_id: StringName) -> bool:
	var w: WorldDefinition = GameData.get_world(world_id)
	if w == null:
		return false
	if w.unlock_after == &"":
		return true
	var prev: WorldDefinition = GameData.get_world(w.unlock_after)
	if prev == null or prev.level_ids.is_empty():
		return false
	return cleared.has(prev.level_ids[prev.level_ids.size() - 1])


## 世界是否全部通关（世界地图上打勾用）。
func is_world_cleared(world_id: StringName) -> bool:
	var w: WorldDefinition = GameData.get_world(world_id)
	if w == null or w.level_ids.is_empty():
		return false
	for lid in w.level_ids:
		if not cleared.has(lid):
			return false
	return true


# ------------------------------------------------------------------
# 写入
# ------------------------------------------------------------------

## 标记通关并立即存档。重复标记是幂等的（不重复写盘）。
func mark_cleared(level_id: StringName) -> void:
	if level_id == &"" or cleared.has(level_id):
		return
	cleared[level_id] = true
	save_progress()


## 清空进度（调试 / 新档）。
func reset_progress() -> void:
	cleared.clear()
	selected_level = &""
	save_progress()


func save_progress() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", SAVE_VERSION)
	var ids: Array[String] = []
	for lid: StringName in cleared.keys():
		ids.append(String(lid))
	cfg.set_value("progress", "cleared", ids)
	var err := cfg.save(SAVE_PATH)
	if err != OK:
		push_warning("进度保存失败（%s）：%s" % [SAVE_PATH, error_string(err)])


## 从存档读取（路径可传，测试用）。读不到 / 版本不符 = 按新档处理，不崩。
func load_progress(path: String = SAVE_PATH) -> void:
	cleared.clear()
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return                       # 没有存档 = 新档，不是错误
	var ver: int = int(cfg.get_value("meta", "version", 0))
	if ver != SAVE_VERSION:
		push_warning("进度存档版本 %d 与当前 %d 不一致，忽略旧档" % [ver, SAVE_VERSION])
		return
	for raw in cfg.get_value("progress", "cleared", []):
		var lid := StringName(str(raw))
		if lid != &"":
			cleared[lid] = true
