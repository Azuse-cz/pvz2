class_name SunDrop
extends DropNodeBase

## 场上的一颗阳光 —— **纯表现 + 一个点击面**。
##
## 它**不知道**：什么时候该掉、怎么掉、待多久过期、被收集后飞去哪。
## 这些都是「阳光系统」的规则（`SunField`），由它每帧把结果写进来：
##   place_at(pos) / set_alpha(a) / set_interactive(on)
##
## 本类只保留三件事，且都不是规则：
##   - 价值：用于显示大小与调试标注（由生成方给，阳光不猜）；
##   - 外观：交给 SunVisual（尺寸 / 悬停 / 淡出）；
##   - 点击面：交给 SunHotspot，按下时只把"我被点了"回调给系统。
##
## 想改阳光的行为（下落速度、过期时间、飞向哪里）→ 改 SunField，不要改这里。

## 价值。**生成方可以不指定**（传 0）：那就用阳光自己的默认值
## （`tuning_all.sun_value`，PvZ2 同人的基数 50）。
## 这样"天降掉什么"和"这颗值多少"是两件事 —— 换世界掉大阳光不用改天降组件。
## 数据源：天降不填；向日葵用 `plants_all` 的 `produce_amount` 显式给。
var sun_value: int = 0

var _on_press: Callable = Callable()

@onready var visual: SunVisual = $anim
@onready var hotspot: SunHotspot = $CollectButton


func _ready() -> void:
	# 阳光必须始终可见可点：固定在所有角色之上（角色最高部件见 BattleGrid 各段核算）。
	z_index = BattleGrid.Z_SUN_FIXED
	visual.apply_value(sun_value)
	hotspot.setup(_pressed, _hover)


## 由 SunField 在生成时调用：注入价值与"被点击"的回调。
## `value <= 0`（生成方没指定）= 用阳光自己的默认值。
func setup(value: int, on_press: Callable) -> void:
	sun_value = value
	if sun_value <= 0:
		var t := GameData.get_tuning()
		sun_value = t.sun_value if t != null else 0
	_on_press = on_press
	visual.apply_value(sun_value)


# ------------------------------------------------------------------
# 系统写进来的表现指令（不包含任何规则）
# ------------------------------------------------------------------

func place_at(pos: Vector2) -> void:
	global_position = pos


func set_alpha(a: float) -> void:
	visual.set_alpha(a)


## 飞行中/淡出中不该再被点，由系统关掉热区。
func set_interactive(on: bool) -> void:
	hotspot.set_enabled(on)
	if not on:
		visual.set_hover(false)


## 收集半径 = 热区半径（判定与调试共用，不另设常量）。
func collect_radius() -> float:
	return hotspot.radius()


# ------------------------------------------------------------------
# 交互：只上报，不做决定
# ------------------------------------------------------------------

func _pressed() -> void:
	if _on_press.is_valid():
		_on_press.call()


func _hover(on: bool) -> void:
	if hotspot.disabled:
		return
	visual.set_hover(on)
