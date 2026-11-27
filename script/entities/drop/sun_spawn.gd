class_name SunSpawn
extends RefCounted

## 一次阳光生成的**完整描述**（纯数据，无行为）。
##
## 生成方只负责"什么时候、在哪、生成多大"：
##   - 天降阳光（SunRainModule）→ SunSpawn.falling(...)
##   - 向日葵产出（ProduceComponent）→ SunSpawn.popping(...)
##
## 阳光自己（SunDrop）只负责"怎么演、什么时候过期"，不再反向定义生成规则。
## 字段全部只读约定：构造后不再修改。

enum Mode {
	## 从天上竖直落下，落到 to.y 停住。
	FALL,
	## 从产出口沿弧线弹出，落到 to 停住。
	POP,
}

var mode: Mode = Mode.FALL
## 这颗阳光的价值。**0 = 未指定**，由阳光自己取默认值（`tuning_all.sun_value`）。
##
## 为什么天降不填：天降的职责是"掉什么、落在哪"，不是"值多少"。
## 值属于阳光种类本身（小阳光 / 大阳光），换个世界掉大阳光不该去改天降组件。
var value: int = 0
## 出生位置。
var from: Vector2 = Vector2.ZERO
## 落点（只用到 x / y 里对应的那个）。
var to: Vector2 = Vector2.ZERO
## FALL 的下落速度（像素/逻辑秒）。
var fall_speed: float = 160.0
## POP 的弧顶高度（像素）与飞行时长（秒）。
var pop_height: float = 90.0
var pop_duration: float = 0.7


## 天降：**不传价值**（value 留 0，阳光自己取默认值）。
static func falling(p_from: Vector2, p_to: Vector2, p_value: int = 0,
		p_fall_speed: float = 160.0) -> SunSpawn:
	var s := SunSpawn.new()
	s.mode = Mode.FALL
	s.from = p_from
	s.to = p_to
	s.value = p_value
	s.fall_speed = maxf(p_fall_speed, 1.0)
	return s


static func popping(p_from: Vector2, p_to: Vector2, p_value: int,
		p_pop_height: float = 90.0, p_pop_duration: float = 0.7) -> SunSpawn:
	var s := SunSpawn.new()
	s.mode = Mode.POP
	s.from = p_from
	s.to = p_to
	s.value = p_value
	s.pop_height = p_pop_height
	s.pop_duration = maxf(p_pop_duration, 0.05)
	return s
