class_name BattleGrid
extends RefCounted

## 网格坐标系统：格位 <-> 世界坐标的唯一换算入口。
##
## 参考项目把这些换算塞在 TowerDefenseManager 里（GetMapGridPos / GetMapCellPos /
## GetMapCellPlantPos / GetMapLineY 等 10 来个方法），每个都从 MapControl 里读配置，
## MapControl 不在时返回一堆“兜底默认值”，出问题时很难定位。
##
## 这里做成纯数据 + 纯函数：不依赖场景树，可以直接单元测试。

## 列数、行数（1 起计数，和 PvZ 习惯一致；存储时用 1-based 的 Vector2i）。
var columns: int = 9
var rows: int = 5
## 单格尺寸（像素）。
var cell_size: Vector2 = Vector2(96.0, 104.0)
## 第 1 行第 1 列左上角的世界坐标。
var origin: Vector2 = Vector2(120.0, 96.0)


func _init(p_columns: int = 9, p_rows: int = 5, p_cell_size: Vector2 = Vector2(96, 104), p_origin: Vector2 = Vector2(120, 96)) -> void:
	columns = p_columns
	rows = p_rows
	cell_size = p_cell_size
	origin = p_origin


## 格位是否在界内。所有从坐标反推格位的地方都要过这一道。
func is_inside(cell: Vector2i) -> bool:
	return cell.x >= 1 and cell.y >= 1 and cell.x <= columns and cell.y <= rows


## 格位中心的世界坐标。
func cell_center(cell: Vector2i) -> Vector2:
	return origin + Vector2(cell.x - 1, cell.y - 1) * cell_size + cell_size * 0.5


## 种植点：比格子中心略低，让角色脚踩在格线上（PvZ 的视觉习惯）。
func cell_plant_point(cell: Vector2i) -> Vector2:
	return origin + Vector2(cell.x - 1, cell.y - 1) * cell_size + Vector2(cell_size.x * 0.5, cell_size.y * 0.72)


## 世界坐标反推格位。界外会返回越界的格位，调用方用 is_inside 判断。
func cell_at(pos: Vector2) -> Vector2i:
	var local := (pos - origin) / cell_size
	return Vector2i(floori(local.x) + 1, floori(local.y) + 1)


## 行中心的 y。
func line_center_y(line: int) -> float:
	return origin.y + (line - 1) * cell_size.y + cell_size.y * 0.5


## 渲染层次：行优先、列次之。
## 斜视角下，下一行完全遮住上一行；同一行内右边的格子遮住左边的
## （"1 列被 2 列挡"）。背景贴图 z=0，实体从 1 起。
func z_for(cell: Vector2i) -> int:
	var row := clampi(cell.y, 1, rows)
	var col := clampi(cell.x, 1, columns)
	return (row - 1) * (columns + 2) + col


## 草坪左边界（僵尸越过则判负）。
func lawn_left() -> float:
	return origin.x


## 草坪右边界（僵尸从右侧越过此线即为“入场”）。
func lawn_right() -> float:
	return origin.x + columns * cell_size.x
