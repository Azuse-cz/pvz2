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


# ------------------------------------------------------------------
# 单位换算：**数据表里的距离一律用"格"，不用像素**
# ------------------------------------------------------------------
#
# 为什么：像素距离绑死了格子尺寸。换一张按更高分辨率画的地图 / 调 cell_size，
# 所有"射程 78 / 击退 40 / 溅射半径 96"这类数字都得手改一遍，而且改漏了没人发现。
# 用格表示之后，数据只描述"几格"，换算只发生在这里：
#
#   啃食距离 0.48 格   → cells_to_px(0.48)  → 约 79px
#   溅射半径 2 格      → cells_to_px(2.0)   → 328px（做溅射时直接用，不要再写像素）
#
# 纵向同理用 cells_to_py（行高和列宽不相等，别混用）。

## 格 → 横向像素（列宽）。距离类数据（射程/啃食/溅射/击退）都用它。
func cells_to_px(cells: float) -> float:
	return cells * cell_size.x


## 格 → 纵向像素（行高）。只在需要"上下几格"时用。
func cells_to_py(cells: float) -> float:
	return cells * cell_size.y


## 像素 → 格（调试 / 把旧的手写像素值换成格时用）。
func px_to_cells(px: float) -> float:
	return px / cell_size.x if cell_size.x != 0.0 else 0.0



## 格位中心的世界坐标。
func cell_center(cell: Vector2i) -> Vector2:
	return origin + Vector2(cell.x - 1, cell.y - 1) * cell_size + cell_size * 0.5


## 种植点：比格子中心略低，让角色脚踩在格线上（PvZ 的视觉习惯）。
func cell_plant_point(cell: Vector2i) -> Vector2:
	return origin + Vector2(cell.x - 1, cell.y - 1) * cell_size + Vector2(cell_size.x * 0.5, cell_size.y * 0.78)


## 世界坐标反推格位。界外会返回越界的格位，调用方用 is_inside 判断。
func cell_at(pos: Vector2) -> Vector2i:
	var local := (pos - origin) / cell_size
	return Vector2i(floori(local.x) + 1, floori(local.y) + 1)


## 行中心的 y。
func line_center_y(line: int) -> float:
	return origin.y + (line - 1) * cell_size.y + cell_size.y * 0.5


## 该行的**地面** y —— 行底部那条线。
## 这是地形层的物理下界：投射物不会飞出地图，而是落到所在行的地面上；
## 将来做落地判定 / 碰撞 / 影子投影都从这里取，不要另算一套。
func line_ground_y(line: int) -> float:
	return origin.y + clampi(line, 1, rows) * cell_size.y


## 某个世界坐标所在行的地面 y（x 越界时按最近列的行算，供"飞出边界"时取地面）。
func ground_y_at(pos: Vector2) -> float:
	return line_ground_y(cell_at(pos).y)


## 角色站立位置在行内的比例（0 = 行顶，1 = 行底）。
## 僵尸比植物略高（0.68 < 植物的 0.72），斜视角下形成"站在后面"的纵深感；
## 完全贴到行底（1.0）会显得贴在格子上、没有体积。
var stand_ratio: float = 0.72


## 该行的**站立线** y —— 角色脚底应该踩的位置（行内 stand_ratio）。
##
## 与 line_ground_y 的区别（很重要，别混用）：
##   - 地面线 = 行**下边界**，是物理下界（子弹落地、影子落点）；
##   - 站立线 = 行内偏上的位置，角色脚踩这里，身体向上，才不会跨到下一行。
func line_stand_y(line: int) -> float:
	var l := clampi(line, 1, rows)
	return origin.y + (l - 1) * cell_size.y + cell_size.y * stand_ratio


## —— z 层级（渲染顺序）：行 > 类别 > 行内档位（贪心复用）——
##
## 优先级（从低到高）：
##   1. 行（下一行盖上一行）
##   2. 类别（同一行里，植物双带在低段，僵尸整段在植物之上，车/碎片在本行顶层）
##   3. 行内档位（僵尸按行内实际 x 排名，越靠前档位越高，整只盖住后面那只）
##
## 小推车**不参与**行内 x 排名：它是清场道具，行驶中要一路压过同行所有角色。
## 它也不进 Z_TOPMOST 那种全局固定层 —— 那会让上一行的车盖住下一行的僵尸，
## 破坏「行 > 类别」。车的层次按行算，见 z_mower()。
##
## 为什么不再按"列"排：
##   一列只有 164px 宽，而一只僵尸的部件本身就占几十个 z 单位
##   （美术里每个 Sprite2D 都带相对 z_index）。一格里塞不下第二只僵尸的整段 z，
##   于是同格两只必然同 z —— 谁盖谁只能由子节点顺序决定，出怪顺序一变就翻。
##   按行内实际 x 排名（含 C28 贪心复用）后，重不重叠都不影响正确性。
##
## Z 空间预算（C29，目标 = 每行 30 档，且 5 行同时成立）：
##   部件可见跨度   实测最大 41（僵尸五段动画逐帧采样；静态 52/59 含隐藏粒子帧）
##   排名步长       48  = 41 + 7 余量（> 跨度即可，30 档才塞得下）
##   植物双带       2×48（双子可见跨度 36 < 48，相邻列整株压整株）
##   行窗口        1560 = 2×48 + 30×48 + 碎片/余量
##   角色区        -4000 .. 3899（约 7900 个槽位）
##
## 角色区为什么能用到负数：舞台背景/草坪/格线整体移到 z=-4096（见 battle.tscn
## 的 Stage 与 Lawn），语义零变化（背景永远在最底），却把 [1..3899] 之外整个
## 负区间腾给了角色。原先 0..3899 只有 3900 个槽位，5 行 × 30 档需要 ~7800，
## 不挪背景数学上无解。
##
## 各段核算：
##   行 n 基址   = Z_ROW_BASE0 + (n-1) × 1560；行 1 = -4000，行 5 = 2240
##   植物        base .. base+95（双带 48，可见跨度 ≤36）
##   僵尸        base+96 .. base+1488（30 档 × 48），部件最高 +41 → base+1529
##   车/碎片顶层 base+1536；车可见部件最高 +19 → base+1555 < base+1560（下一行基址）✓
##   行 5 最高部件 2240+1488+41 = 3769 < 3900（子弹）✓
##   行 1 最低部件 -4000 > -4096（背景）✓
##
## 容量边界：rank > 29 的溢出僵尸挤最高档，靠子节点顺序兜底（整体前后仍对，
## 部件会交错）。这是 Z 空间硬限制；触发分层渲染设计的条件见 docs/接手文档.md。
const Z_ROW_WINDOW := 1560
const Z_ROW_BASE0 := -4000     ## 行 1 基址（背景/草坪在 -4096，中间 96 留给舞台内部相对 z）
const Z_PART_SPAN := 48        ## 单角色局部 Z 预算 = 实测最大可见跨度 41 + 7 余量
const Z_RANK_STEP := 48        ## = Z_PART_SPAN：相邻角色 z 差 ≥48，整段错开、绝不交错
const Z_MAX_RANK := 29         ## 0..29 = 一行 30 档（C29 目标；植物双带占 0..95）
## 子弹固定层：直接抬到所有角色之上（< 阳光 4000）。

## 子弹固定层：按行列算会被"右侧/下一行的僵尸"压住，直接抬到所有角色之上（< 阳光 4000）。
const Z_PROJECTILE_FIXED := 3900
## 阳光固定层：与子弹同属"角色之上"的固定层（阳光 4000 > 子弹 3900 > 碎片顶层 3889）。
## 原先散落在 sun_drop.gd 里的硬编码 4000，C28.1 收拢到这里。
const Z_SUN_FIXED := 4000
## 阳光 / 叶绿素这些掉落物的**子部件自带局部 z**（sun.tscn 用到 0..3、
## plant_food.tscn 用到 1..6），叠在 Z_SUN_FIXED 上会往上长。
## 实测症状：铲子只压住阳光的**光晕**，中心亮球浮在铲子上面（光标层只 +1 不够）。
const Z_DROP_LOCAL_SPAN := 8
## 手持工具（铲子 / 挥铲演出 / 手持植物预览）的固定顶层。
## 不能用 100 这类小值：行基址 Z_ROW_BASE0=-4000、每行 +1560，行 4 起就 >100，
## 植物会盖住铲子（截图实测：2 路不挡、4 路挡）。
## 也要盖过掉落物**整段局部 z**，否则阳光芯会浮在铲子上面（见 Z_DROP_LOCAL_SPAN）。
const Z_CURSOR_FIXED := Z_SUN_FIXED + Z_DROP_LOCAL_SPAN
## "永远在最上"的兜底层（防具碎片从头顶掉落时用，压过子弹）。
const Z_TOPMOST := Z_PROJECTILE_FIXED + 1


## 某一行的 z 基址。行与行之间必须整段隔开：僵尸比一行还高，上半身会伸进上一行。
func z_row_base(line: int) -> int:
	return Z_ROW_BASE0 + (clampi(line, 1, rows) - 1) * Z_ROW_WINDOW


## 植物层：**相邻两列分到两个互不重叠的 z 带**（相差 Z_PART_SPAN）。
##
## 以前整行共用一个 z：两株的美术宽度一旦超过一格（卷心菜投手 1.4 倍后 ~250px >
## 164px 格宽），两株的部件相对 z_index 就会**交错** —— 卷心菜盖住向日葵的脸，
## 向日葵的眼睛却又画在卷心菜之上（"眼睛透出来"）。分带差按 Z_PART_SPAN 走，
## 保证"整株压住整株"。相邻列必在不同带（col%2 交替），间隔 ≥2 列的
## 两株不会重叠、可以同带。带宽与行窗口的完整核算见文件头的「Z 空间预算」。
func z_plant(line: int, col: int = 1) -> int:
	return z_row_base(line) + (absi(col) % 2) * Z_PART_SPAN


## 「两只僵尸可能互相遮挡」的锚点间距。小于它才需要不同的排序档位；
## 大于它（互相够不着）可以复用同一档，省下档位给真正挤在一起的群。
## 取值 = 僵尸美术包围盒宽 166px（相对根 -98..+68）+ 动画摆动余量；
## 巨人类等更宽的角色接入时需要重新评估。
const Z_SORT_GAP := 220.0


## 僵尸层：rank 0 = 本行最靠后（x 最大），rank 越大越靠前（x 越小）→ z 越大 → 盖住后面那只。
## 超过 Z_MAX_RANK 的挤在最高一档，靠子节点顺序兜底：**整体前后仍对，部件会交错**。
## 这是 Z 空间的容量限制（行窗口已顶满，见文件头预算），不是已解决的问题——
## 只有当单行连续重叠长期超过 Z_MAX_RANK + 1 只且实际影响视觉时，才启动独立的分层渲染设计。
func z_zombie(line: int, rank: int) -> int:
	# 从 2 × Z_RANK_STEP 起：让出植物两条分带，僵尸整段压在植物之上
	return z_row_base(line) + 2 * Z_RANK_STEP + clampi(rank, 0, Z_MAX_RANK) * Z_RANK_STEP


## 本行"最上层"：碎片、小推车这类要盖住**本行所有角色**的东西用它。
func z_row_top(line: int) -> int:
	# 植物两带 + 30 个僵尸档 + 一档余量 = 1536 < 行窗口 1560
	return z_row_base(line) + Z_RANK_STEP * (Z_MAX_RANK + 3)


## 小推车层：与碎片共用本行顶层，停放和行驶都压过植物与全部僵尸档位。
##
## 为什么不参与行内 x 排名：车被触发后向右行驶，按 x 排名会被更靠左的僵尸反超，
## 正是"被遮挡"的成因。恒定顶层才保证它一路可见；同时仍按行算，下一行整体盖
## 上一行的规则不变（不抬到 Z_TOPMOST 那种全局固定层）。
##
## 预算（改动前先复核）：本行顶层距下一行基址只剩
##   Z_ROW_WINDOW - Z_RANK_STEP * (Z_MAX_RANK + 3) = 24。
## 车的可见部件相对 z 实测 0..19（modern）/ 0..12（egypt），动画 :z_index 轨道
## 同范围；隐藏帧写 -4096 但同时 :visible = false，不参与绘制。所以整台车连
## 部件都落在本行窗口内，不会盖到下一行。将来接入部件跨度 ≥24 的新皮肤，
## 必须先重算 Z_ROW_WINDOW / Z_ROW_BASE0，不能单独把车往上抬。
func z_mower(line: int) -> int:
	return z_row_top(line)


## 失败线相对草坪左缘的偏移（单位：格）。由 Lawn 的 defeat_offset_cells 同步过来。
var defeat_offset_cells: float = 1.83


## 失败线 x：僵尸走到这里 = 进屋吃掉脑子（判负）。
func defeat_x() -> float:
	return origin.x - defeat_offset_cells * cell_size.x


func lawn_left() -> float:
	return origin.x


## 草坪右边界（僵尸从右侧越过此线即为“入场”）。
func lawn_right() -> float:
	return origin.x + columns * cell_size.x
