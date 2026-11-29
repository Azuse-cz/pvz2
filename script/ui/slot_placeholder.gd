extends Node2D

## 种子栏空槽占位：显示"就绪"卡背的半透明副本。
## 贴图统一从 CardArt 图集切，场景不存独立 png 引用。

@onready var sprite: Sprite2D = $Sprite


func _ready() -> void:
	sprite.texture = CardArt.slice_of(&"ready")
