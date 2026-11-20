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

## 手持（种植物 / 铲子）时的**十字高亮**中心格（-1,-1 表示无）。
## 参考 `新建游戏项目/Scripts/Managers/Base/lawn_highlight.gd`：整行 + 整列
## 两条半透明带，而不是只框住一个格子；只在可种植的格子上显示。
## （旧的铲子单格黄框 highlight_cell 已并入这套十字带，不再单画。）
var crosshair_cell: Vector2i = Vector2i(-1, -1):
	set(v):
		crosshair_cell = v
		queue_redraw()

## 角色站立位置在行内的比例（0=行顶，1=行底）。僵尸比植物高一点，
## 调小这个值 = 角色整体上移。battle 会把它同步给 BattleGrid.line_stand_y。
@export var stand_ratio: float = 0.72:
	set(v):
		stand_ratio = v
		queue_redraw()

## 失败线（僵尸进屋 / 脑子被吃掉）相对草坪左缘的偏移，单位：格。
## 3.2 格 ≈ 草坪左缘到房子右墙。调这一个数字就能移动失败位置。
@export var defeat_offset_cells: float = 1.83:
	set(v):
		defeat_offset_cells = v
		queue_redraw()

@export_group("调试渲染")
## 是否画格线 / 每行地面线 / 外框 / 失败区。
## 默认关；F4 调试模式切到"格子/地面/失败区"时由 DebugOverlay 打开。
## 对齐背景、调站立线、量失败位置时才需要看这些。
@export var show_debug: bool = false:
	set(v):
		show_debug = v
		queue_redraw()

@export_group("配色")
## 手持（种植物 / 铲子）的十字高亮带颜色（参考工程用白色 20% 透明）。
@export var crosshair_color: Color = Color(1, 1, 1, 0.2)
## 格线颜色。对齐背景时临时调成亮色（如纯红），对完记得改回来。
@export var grid_line_color: Color = Color(0, 0, 0, 0.07):
	set(v):
		grid_line_color = v
		queue_redraw()
## 格线粗细（debug 渲染，加粗便于看清格位）。
@export var grid_line_width: float = 2.0:
	set(v):
		grid_line_width = v
		queue_redraw()
## 每行**地面线**的颜色（行底部 = 物理地面，和格线区分开）。
@export var ground_line_color: Color = Color(1.0, 0.62, 0.15, 0.9):
	set(v):
		ground_line_color = v
		queue_redraw()
## 地面线粗细（比格线更粗，一眼能认出"这行落在哪"）。
@export var ground_line_width: float = 4.0:
	set(v):
		ground_line_width = v
		queue_redraw()
@export var border_color: Color = Color(0.22, 0.30, 0.18)
@export var home_line_color: Color = Color(0.92, 0.32, 0.28, 0.85)


## 格位是否在草坪内（与 BattleGrid.is_inside 同一套边界，本地实现避免反向依赖）。
func is_inside(cell: Vector2i) -> bool:
	return cell.x >= 1 and cell.y >= 1 and cell.x <= columns and cell.y <= rows


## 十字高亮带的两块矩形：**整行 + 整列**（对齐参考工程的 HLine / VLine）。
## 抽成纯函数方便无头测试几何，不用真的渲染；格子无效时返回空数组。
func crosshair_rects(cell: Vector2i = crosshair_cell) -> Array[Rect2]:
	if not is_inside(cell):
		return []
	var total := Vector2(columns, rows) * cell_size
	var row_y := origin.y + (cell.y - 1) * cell_size.y
	var col_x := origin.x + (cell.x - 1) * cell_size.x
	return [
		Rect2(origin.x, row_y, total.x, cell_size.y),
		Rect2(col_x, origin.y, cell_size.x, total.y),
	]


## 只画"坐标 debug"：外框、格线、**每行地面线**、判负线；`show_debug` 关闭时一个都不画。
## 手持十字带（种植物 / 铲子共用）是玩法反馈，始终画。
## 纯色棋盘填充已移除 —— 地板由关卡背景（Row05）提供。
##
## 地面线 = 每行格子底部（与 BattleGrid.line_ground_y 同一套数字），
## 是物理层的下界参考：子弹不掉出地图、落地都落在这条线上。
func _draw() -> void:
	# 手持十字高亮（整行 + 整列；种植物与铲子共用同一套）
	for r in crosshair_rects():
		draw_rect(r, crosshair_color)

	if not show_debug:
		return

	var total := Vector2(columns, rows) * cell_size
	draw_rect(Rect2(origin - Vector2(12, 12), total + Vector2(24, 24)), border_color, false, grid_line_width)

	for y in rows:
		for x in columns:
			var r := Rect2(origin + Vector2(x, y) * cell_size, cell_size)
			draw_rect(r, grid_line_color, false, grid_line_width)

	# 每行地面线：行底部横线（比格线粗、用另一种颜色）
	for line in range(1, rows + 1):
		var gy := origin.y + line * cell_size.y
		draw_line(
			Vector2(origin.x, gy),
			Vector2(origin.x + total.x, gy),
			ground_line_color, ground_line_width
		)

	# 失败线：僵尸走到这里 = 进屋吃掉脑子（默认 = 草坪左缘 / 房子右墙）
	var dx := origin.x - defeat_offset_cells * cell_size.x
	var top := origin.y - 40.0
	var bottom := origin.y + total.y + 40.0
	# 失败区（房子侧）—— 越过去就等于进屋
	draw_rect(Rect2(Vector2(dx - 420.0, top), Vector2(420.0, bottom - top)), Color(0.8, 0.15, 0.1, 0.12))
	draw_line(Vector2(dx, top), Vector2(dx, bottom), home_line_color, maxf(3.0, ground_line_width))
	# 线上标注世界坐标（调失败线位置时看这个数字）
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(dx + 12.0, top + 40.0), "FAIL x=%.0f" % dx,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 34, home_line_color)
	draw_string(font, Vector2(dx + 12.0, top + 12.0), "offset %.2f cells" % defeat_offset_cells,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(1, 0.72, 0.6, 0.9))
