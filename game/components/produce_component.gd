class_name ProduceComponent
extends ComponentBase

## 定时产出（阳光花、金币花、补给箱都用它）。
##
## 参考项目把“产阳光”写在 ProduceComponent 里，但它又直接 new 阳光实体、
## 直接算落点、直接加钱，等于把“产出规则”和“阳光表现”搅在一起。
##
## 这里组件只发“产出事件”给 ctx，具体是加钱、掉实体、弹提示，由 ctx 决定。

## 产出间隔（逻辑秒）。在预制体里调。
@export var interval: float = 8.0
## 单次产出数量。
@export var amount: int = 25
## 首次产出前的等待（默认半个间隔，避免开局瞬间给钱）。
var first_delay: float = -1.0

var _timer: float = 0.0


func _init() -> void:
	component_id = &"produce"


func _on_bind() -> void:
	_timer = 0.0 if first_delay < 0.0 else first_delay


func tick(delta: float) -> void:
	_timer += delta
	if _timer < interval:
		return
	_timer -= interval
	host.ctx.on_produced(host, amount)
