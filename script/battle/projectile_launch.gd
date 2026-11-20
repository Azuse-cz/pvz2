class_name ProjectileLaunch
extends RefCounted

## 一次发射的**飞行参数**。由发射方（组件 / 角色）决定，不是子弹数据的属性。
##
## 为什么单独抽出来：
##   同一颗子弹（damage / speed / kind / scene）可以被不同攻击方式打出去 ——
##   豌豆射手直线打 pea，卷心菜把它抛出去，都不需要新增一个"投掷的豌豆"条目。
##
## 用法：
##   ctx.spawn_projectile(&"pea", self, -1, marker_pos)                     # 默认直线
##   ctx.spawn_projectile(&"pea", self, -1, marker_pos,
##       ProjectileLaunch.lob(6.0, 160.0, 1.1))                            # 抛出去

## 飞行方式：ProjectileDefinition.Motion.STRAIGHT / ARC。
var motion: int = ProjectileDefinition.Motion.STRAIGHT

## ARC 专用：射程（格），飞到这么远落地。
var arc_range_cells: float = 6.0
## ARC 专用：肉眼可见的弧顶高度（像素）。
var arc_height: float = 150.0
## ARC 专用：飞行时长（逻辑秒）。
var arc_time: float = 1.2

## 是否同行才命中。直线弹默认 true；抛物线通常会关掉（可砸到别的路）。
var same_lane_only: bool = true

## 抛投锁定的目标（发射时算定，参考 PVZ-Godot dream 的追踪抛投）。
## 飞行中贝塞尔终点每帧向它修正（累计修正超过 lob_track_max_diff_cells
## 后冻结），落地命中交给引擎物理 overlap。null = 空抛（固定射程）。
var track_target: CharacterBase = null

## 这一发的速度倍率（1 = 数据表原速）。只对直线弹生效：
## 叶绿素大招每颗 1±jitter 随机，对应原版 8±1.5 px/帧。
var speed_scale: float = 1.0

## 是否只命中 track_target（目标死亡后自动解除）。
## 对应原版大招弹的 `targetLocked`：卷心菜大招每一颗都锁定分配给它的僵尸。
var lock_target: bool = false


## 直线飞行（默认参数）。
static func straight() -> ProjectileLaunch:
	return ProjectileLaunch.new()


## 抛物线飞行。
static func lob(range_cells: float, height: float, time: float,
		p_same_lane: bool = false) -> ProjectileLaunch:
	var l: ProjectileLaunch = ProjectileLaunch.new()
	l.motion = ProjectileDefinition.Motion.ARC
	l.arc_range_cells = range_cells
	l.arc_height = height
	l.arc_time = time
	l.same_lane_only = p_same_lane
	return l
