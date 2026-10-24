class_name HealthComponent
extends ComponentBase

## 生命值组件。
##
## 数值直接写在预制体的导出参数里（选中组件节点就能改），
## 不需要再单独维护一份"角色数值表"，避免两处不一致。
##
## 关键点：take() 返回"实际扣掉的血量"，并且只改自己的状态，**不发射死亡信号**。
## 参考项目在这里 emit hitpointsEmpty，然后由实体、HUD、关卡控制各自 connect，
## 死亡这件事被三个地方分别处理，顺序和幂等都靠运气。
##
## 这里：谁造成伤害，谁读返回值决定后续（ctx 看到 killed 才处理移除）。

## 最大生命值。在预制体里调。
@export var max_hp: float = 100.0

var hp: float = 100.0
var dead: bool = false


func _init() -> void:
	component_id = &"health"


func _on_bind() -> void:
	hp = max_hp
	dead = false


## 重置（复活/复用）。
func reset() -> void:
	hp = max_hp
	dead = false


## 扣血。返回实际扣除量（不会超过剩余血量）。
func take(amount: float) -> float:
	if dead or amount <= 0.0:
		return 0.0
	var before := hp
	hp = maxf(0.0, hp - amount)
	if hp <= 0.0:
		dead = true
		hp = 0.0
	return before - hp


func heal(amount: float) -> float:
	if dead or amount <= 0.0:
		return 0.0
	var before := hp
	hp = minf(max_hp, hp + amount)
	return hp - before


func ratio() -> float:
	if max_hp <= 0.0:
		return 0.0
	return clampf(hp / max_hp, 0.0, 1.0)


func is_full() -> bool:
	return is_equal_approx(hp, max_hp)
