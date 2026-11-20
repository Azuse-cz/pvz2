extends CanvasLayer

## 切场景时的加载过场（PvZ2 的"菊花"）。
##
## 场景本体是**转换器产物**（`assets/anim/ui/loading/load_icon_back`）：
## 9 片花瓣 `petal_anim*` + `AnimationPlayer`（autoplay = `animation`），中心两张 front 图。
## 所以本脚本**不碰任何花瓣轨道**，只管"整体怎么进出场"：
##   - `Dim`：全屏压暗；
##   - `Point`：菊花整体，做位移 + 缩放。
##
## 入场 / 退场都是**弹性**的，不是线性放大：
##   位置用 `TRANS_BACK`（冲过头再回落）、缩放用 `TRANS_ELASTIC`（抖两下），
##   观感就是"从下方 QQ 弹弹地弹出来"；退场反向、曲线对称。
##
## 真正的资源预热在 `Boot`（启动 init）完成，这里只负责盖住 change_scene 那一瞬间。

const DIM_ALPHA := 0.72
const DIM_TIME := 0.28

## 入场：从屏幕中心往下这么多像素开始往上弹。
const RISE := 78.0
## 缩放弹完比位移慢一点，位移先到位、缩放继续抖，才有"弹"的层次。
const IN_RISE_TIME := 0.4
## 菊花最终大小：**保持转换器产物的原始尺寸**（1.0 倍），不再额外放大。
const FLOWER_SCALE := 1.0
## 缩放分两段：先冲到 OVERSHOOT 倍，再回落 —— "放大过头再缩回"才是 QQ 弹弹的手感。
const SCALE_UP_TIME := 0.3
const SCALE_SETTLE_TIME := 0.24
const SCALE_OVERSHOOT := 1.12
## 退场：缩下去的同时往下沉，和入场对称。
const OUT_TIME := 0.4
const OUT_SINK := 60.0
## 退场前先"胀一下"（蓄力感），再缩下去。
const OUT_ANTICIPATE_TIME := 0.12

## 菊花中心在屏幕上的基准位置。窗口尺寸变化时重算（过场只存活一秒，不做复杂跟随）。
var _base_pos: Vector2 = Vector2.ZERO

@onready var _dim: ColorRect = %Dim
@onready var _point: Node2D = %Point
## 转换器产物里的 AnimationPlayer 没有标唯一名（也不该为了脚本去改产物），
## 按直接子节点路径取；取不到就跳过（花瓣停住也比整个过场崩掉好）。
@onready var _anim: AnimationPlayer = get_node_or_null("AnimationPlayer") as AnimationPlayer


func _ready() -> void:
	_base_pos = _screen_center()
	_point.position = _base_pos
	_point.scale = Vector2.ZERO
	_dim.color.a = 0.0
	# autoplay 已在场景里配好，这里只兜底（场景被复用/改过 autoplay 时也能转）。
	if _anim != null and _anim.current_animation.is_empty() and _anim.has_animation(&"animation"):
		_anim.play(&"animation")


func _screen_center() -> Vector2:
	return get_viewport().get_visible_rect().size * 0.5


## init 阶段用：只做"虚 → 实"的淡入（不弹、不位移、不压暗）。
## Boot 里把本场景当"加载图标"用，所以提供一组不带弹性的入口。
func fade_in(scale_mul: float = 1.0) -> void:
	_point.position = _base_pos
	_point.scale = Vector2.ONE * FLOWER_SCALE * scale_mul
	_point.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_point, "modulate:a", 1.0, 0.6).set_trans(Tween.TRANS_SINE)
	await tw.finished


## init 阶段用：只做"实 → 虚"的淡出。
func fade_out() -> void:
	var tw := create_tween()
	tw.tween_property(_point, "modulate:a", 0.0, 0.5).set_trans(Tween.TRANS_SINE)
	await tw.finished


## 出现：压暗 + 从下方弹起放大。调用方 await 它之后再去切场景。
##
## 两条 tween 并行而不是一条 chain：
##   - `move` 管压暗 + 位移（0.4s 平滑升上来）；
##   - `pop`  管缩放（0.3s 冲到 1.12 → 0.24s 回落到 1.0）。
## 如果串进同一条 tween，缩放会等位移跑完才回弹，中间那 0.1s 会"僵在 1.12"。
func play_in() -> void:
	_point.position = _base_pos + Vector2(0.0, RISE)
	_point.scale = Vector2.ZERO

	var move := create_tween()
	move.set_parallel(true)
	move.tween_property(_dim, "color:a", DIM_ALPHA, DIM_TIME)
	move.tween_property(_point, "position", _base_pos, IN_RISE_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	var pop := create_tween()
	pop.tween_property(_point, "scale", Vector2.ONE * FLOWER_SCALE * SCALE_OVERSHOOT, SCALE_UP_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	pop.tween_property(_point, "scale", Vector2.ONE * FLOWER_SCALE, SCALE_SETTLE_TIME) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	await move.finished
	await pop.finished


## 消失：先微微一胀，再缩小并往下沉 —— 和入场对称的弹性节奏。
func play_out() -> void:
	var move := create_tween()
	move.set_parallel(true)
	move.tween_property(_dim, "color:a", 0.0, OUT_TIME)
	move.tween_property(_point, "position", _base_pos + Vector2(0.0, OUT_SINK), OUT_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)

	var pop := create_tween()
	pop.tween_property(_point, "scale", Vector2.ONE * FLOWER_SCALE * SCALE_OVERSHOOT, OUT_ANTICIPATE_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	pop.tween_property(_point, "scale", Vector2.ZERO, OUT_TIME) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)

	await move.finished
	await pop.finished
