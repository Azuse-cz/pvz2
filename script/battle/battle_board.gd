class_name BattleBoard
extends RefCounted

## 棋盘：格位 -> 植物 的 O(1) 映射。
##
## 参考项目把格子内容放在 TowerDefenseCellInstance 里，再由 MapControl.plantGrid
## 二维数组持有，查询要走 TowerDefenseManager.GetMapCell()，而 GetMapCell 又要经过
## MapControl 单例、边界检查、Vector2i 反查……一次判断牵出四五个对象。
##
## 这里只保留最必要的一张表：格子有植物还是没植物。
## 需要更复杂的地面物（墓碑/传送门/冰面）时，扩展成 CellState 结构即可，接口不变。

var grid: BattleGrid
var _plants: Dictionary[Vector2i, PlantBase] = {}
## 格上物件（墓碑 / 弹坑 / 传送门这类地面物）。
## 关卡数据 `LevelDefinition.grid_items` 里有条目时由 battle 灌进来；
## 铲子高亮、以后的种植/铲除判定都读这里，不要再各写一份"这个格子是不是墓碑"。
var _grid_items: Dictionary[Vector2i, StringName] = {}


func _init(p_grid: BattleGrid) -> void:
	grid = p_grid


func plant_at(cell: Vector2i) -> PlantBase:
	return _plants.get(cell)


func has_plant(cell: Vector2i) -> bool:
	return _plants.has(cell) and is_instance_valid(_plants[cell])


## 返回 false 表示该格已被占用。
func place_plant(cell: Vector2i, plant: PlantBase) -> bool:
	if has_plant(cell):
		return false
	_plants[cell] = plant
	return true


func remove_plant(cell: Vector2i) -> void:
	_plants.erase(cell)


## 登记 / 清除一格上的地面物（kind 如 &"tombstone" / &"crater"）。
func set_grid_item(cell: Vector2i, kind: StringName) -> void:
	_grid_items[cell] = kind


func clear_grid_item(cell: Vector2i) -> void:
	_grid_items.erase(cell)


func has_grid_item(cell: Vector2i) -> bool:
	return _grid_items.has(cell)


func grid_item_at(cell: Vector2i) -> StringName:
	if _grid_items.has(cell):
		return _grid_items[cell]
	return &""


func clear() -> void:
	_plants.clear()
	_grid_items.clear()


func plant_count() -> int:
	return _plants.size()
