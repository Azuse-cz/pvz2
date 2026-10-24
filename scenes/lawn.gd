class_name BattleLawn
extends Node2D

## 草坪绘制。参数全部导出，在编辑器 Inspector 里就能改格子数、格宽、起点，
## 不用进代码。BattleContext 也直接读这里的参数，保证"画出来的格子"和
## "逻辑用的格子"永远一致（只有一处真相）。

@export var columns: int = 9:
	set(v):
		columns = v
		queue_redraw()
@export var rows: int = 5:
	set(v):
		rows = v
		queue_redraw()
@export var cell_size: Vector2 = Vector2(96, 104):
	set(v):
		cell_size = v
		queue_redraw()
## 第 1 行第 1 列左上角的世界坐标。
@export var origin: Vector2 = Vector2(150, 110):
	set(v):
		origin = v
		queue_redraw()

## 铲子模式下的悬停高亮格（-1,-1 表示无）。由 battle 每帧更新。
var highlight_cell: Vector2i = Vector2i(-1, -1):
	set(v):
		highlight_cell = v
		queue_redraw()

@export_group("配色")
## 铲子悬停高亮的格子底色。
@export var highlight_color: Color = Color(1, 0.92, 0.3, 0.3)
## 格线颜色。对齐背景时临时调成亮色（如纯红），对完记得改回来。
@export var grid_line_color: Color = Color(0, 0, 0, 0.07):
	set(v):
		grid_line_color = v
		queue_redraw()
@export var color_a: Color = Color(0.44, 0.66, 0.34)
@export var color_b: Color = Color(0.39, 0.60, 0.30)
@export var border_color: Color = Color(0.22, 0.30, 0.18)
@export var home_line_color: Color = Color(0.92, 0.32, 0.28, 0.85)


## 格位是否在草坪内（与 BattleGrid.is_inside 同一套边界，本地实现避免反向依赖）。
func is_inside(cell: Vector2i) -> bool:
	return cell.x >= 1 and cell.y >= 1 and cell.x <= columns and cell.y <= rows


func _draw() -> void:
	var total := Vector2(columns, rows) * cell_size
	# alpha>0 才填充底色（有真背景时设成透明，Lawn 只当网格参考线）。
	var has_fill: bool = color_a.a > 0.0
	draw_rect(Rect2(origin - Vector2(12, 12), total + Vector2(24, 24)), border_color, has_fill, 2.0 if has_fill else 1.0)

	for y in rows:
		for x in columns:
			var r := Rect2(origin + Vector2(x, y) * cell_size, cell_size)
			if has_fill:
				draw_rect(r, color_a if (x + y) % 2 == 0 else color_b)
			draw_rect(r, grid_line_color, false, 1.0)

	# 铲子悬停高亮
	if is_inside(highlight_cell):
		var hr := Rect2(origin + Vector2(highlight_cell.x - 1, highlight_cell.y - 1) * cell_size, cell_size)
		draw_rect(hr, highlight_color)

	# 左边界：僵尸越过即判负
	draw_line(
		Vector2(origin.x, origin.y),
		Vector2(origin.x, origin.y + total.y),
		home_line_color, 2.0
	)
