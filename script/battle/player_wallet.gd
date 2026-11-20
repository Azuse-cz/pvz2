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
## 叶绿素（能量豆）。由 BattleContext 用调参表 plantfood_start / plantfood_max 初始化，UI 只 pull。
var plantfood: int = 0
## 库存上限（PvZ2 同人 `PlantFoodCount.maxCount`）。满了不可再收集 / 再 give。
var plantfood_max: int = 3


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


## 增加叶绿素，**夹到库存上限**（PvZ2 满库存时掉落物不可收集）。
## 返回实际增加的数量，满了返回 0，方便调用方给出"已满"反馈。
func add_plantfood(n: int) -> int:
	var before: int = plantfood
	plantfood = mini(maxi(0, plantfood_max), plantfood + maxi(0, n))
	return plantfood - before


func plantfood_full() -> bool:
	return plantfood >= maxi(0, plantfood_max)


func can_use_plantfood() -> bool:
	return plantfood > 0


## 扣一个叶绿素成功返回 true；不足时不扣、返回 false。
func spend_plantfood() -> bool:
	if not can_use_plantfood():
		return false
	plantfood -= 1
	return true
