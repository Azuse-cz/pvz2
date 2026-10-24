class_name PlayerWallet
extends RefCounted

## 玩家资源：阳光 / 金币。
##
## 参考项目把阳光值存在 UI（TowerDefenseInGameSeedBank.sunNum）里，
## 再通过 TowerDefenseManager.GetSun() -> GetSeedBank() -> sunNum 一路摸过去：
## 数据归属在表现层，导致“没有 UI 就没法跑逻辑”，也没法做无头测试。
##
## 这里资源属于战斗域的数据对象，UI 只做拉取（pull），不反向持有。

var sun: int = 50
var coins: int = 0


func add_sun(n: int) -> void:
	sun += maxi(0, n)


func can_afford(cost: int) -> bool:
	return sun >= cost


## 扣费成功返回 true，不足返回 false（不自动扣成负数）。
func spend_sun(cost: int) -> bool:
	if not can_afford(cost):
		return false
	sun -= cost
	return true


func add_coins(n: int) -> void:
	coins += maxi(0, n)
