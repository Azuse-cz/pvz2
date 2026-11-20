class_name SunHotspot
extends Button

## 阳光的**收集热区**：只管"被点到"和"悬停"，不知道阳光是什么。
##
## 回调由宿主（SunDrop）注入，所以本类不依赖 SunDrop 类型，
## 也不发射业务信号 —— 与项目"业务层不写 signal"的约束一致。
##
## 热区尺寸就是节点尺寸（sun.tscn 里 140×140 → 半径 70）。
## 视觉缩放不会改变热区大小（缩放发生在 anim 上，不在这里）。

var _on_press: Callable = Callable()
var _on_hover: Callable = Callable()
var _wired: bool = false


## 由宿主在 _ready 时注入：
##   on_press  —— 被点击
##   on_hover  —— 悬停状态变化（bool）
func setup(on_press: Callable, on_hover: Callable) -> void:
	_on_press = on_press
	_on_hover = on_hover
	if _wired:
		return
	_wired = true
	pressed.connect(_pressed)
	mouse_entered.connect(_mouse_entered)
	mouse_exited.connect(_mouse_exited)


## 收集半径（调试渲染与点选判定共用这个数，避免两套常量）。
func radius() -> float:
	return minf(size.x, size.y) * 0.5


## 收集过程中/过期时关掉，避免"飞到一半又被点一次"。
func set_enabled(on: bool) -> void:
	disabled = not on
	mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE


func _pressed() -> void:
	if _on_press.is_valid():
		_on_press.call()


func _mouse_entered() -> void:
	if _on_hover.is_valid():
		_on_hover.call(true)


func _mouse_exited() -> void:
	if _on_hover.is_valid():
		_on_hover.call(false)
