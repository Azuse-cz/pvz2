class_name ProjectileData
extends Resource

## 投射物数据。

@export var id: StringName = &"pea"
@export var damage: float = 20.0
@export var speed: float = 420.0
@export var kind: GameEnums.DamageKind = GameEnums.DamageKind.NORMAL
@export var color: Color = Color(0.45, 0.85, 0.30)
@export var radius: float = 9.0
## 是否穿透（命中后不消失）。
@export var pierce: bool = false
