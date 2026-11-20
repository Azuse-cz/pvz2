class_name CardArt
extends RefCounted

## 卡片美术注册表：**卡背 + 植物图标，唯一登记处**。
##
## 全项目**只有这一处**登记卡面素材 —— 加一个世界的卡背、或给一株植物配图标，
## 都是在这里加一行 `preload`，不需要新建任何卡片场景，也不会把"美术"和
## "花费/冷却/卡背世界"这些数值搅在一起。
##
## 为什么用字典 + preload，而不是拼路径再 `ResourceLoader.exists()`：
##   - 拼路径要运行时查磁盘；名字打错只会**静默**回退成空图，很难发现；
##   - preload 写错是解析期报错，而且资源必然进导出包（不会漏）。
##
## `ALIASES` 负责"关卡用的地图 id"→"卡背素材名"的翻译，
## 这样关卡改地图名不必动卡背素材。

## ---------------- 卡背：世界 id → 贴图 ----------------

## 素材名 → 贴图。键就是 `assets/art/ui/card/<键>.png` 的文件名。
const BACKS: Dictionary[StringName, Texture2D] = {
	&"modernday": preload("res://assets/art/ui/card/modernday.png"),
	&"egypt": preload("res://assets/art/ui/card/egypt.png"),
	&"pirate": preload("res://assets/art/ui/card/pirate.png"),
	&"cowboy": preload("res://assets/art/ui/card/cowboy.png"),
	&"future": preload("res://assets/art/ui/card/future.png"),
	&"dark": preload("res://assets/art/ui/card/dark.png"),
	&"beach": preload("res://assets/art/ui/card/beach.png"),
	&"iceage": preload("res://assets/art/ui/card/iceage.png"),
	&"lostcity": preload("res://assets/art/ui/card/lostcity.png"),
	&"eighties": preload("res://assets/art/ui/card/eighties.png"),
	&"dino": preload("res://assets/art/ui/card/dino.png"),
	&"homeless": preload("res://assets/art/ui/card/homeless.png"),
	&"empty": preload("res://assets/art/ui/card/empty_packet.png"),
}

## 地图 / 关卡 id → 素材名。没登记的 id 直接按原名查 `BACKS`。
const ALIASES: Dictionary[StringName, StringName] = {
	&"front_yard_day": &"modernday",
	&"modern": &"modernday",
	&"night": &"dark",
	&"frost": &"iceage",
}


## ---------------- 植物图标：plant_id → 贴图 ----------------

## 卡面缩略图。**没登记 = 卡上不显示图标**（等美术接入，不报错、不回退别图）。
## 想加图标：把 png 放进 `assets/art/ui/plant_icon/`，在这里加一行 `preload`。
const ICONS: Dictionary[StringName, Texture2D] = {
	&"sunflower": preload("res://assets/art/ui/plant_icon/sunflower.png"),
	&"sunflower_twin": preload("res://assets/art/ui/plant_icon/twinsunflower.png"),
	&"peashooter": preload("res://assets/art/ui/plant_icon/peashooter.png"),
	&"wallnut": preload("res://assets/art/ui/plant_icon/wallnut.png"),
	&"potatomine": preload("res://assets/art/ui/plant_icon/potatomine.png"),
	&"cabbagepult": preload("res://assets/art/ui/plant_icon/cabbagepult.png"),
	&"bonkchoy": preload("res://assets/art/ui/plant_icon/bonkchoy.png")
}


## ---------------- 查询 ----------------

## 取某个世界的卡背。查不到就回退到空卡背（永远返回有效贴图）。
static func back_for(world_id: StringName) -> Texture2D:
	var key: StringName = world_id
	if ALIASES.has(key):
		key = ALIASES[key]
	if BACKS.has(key):
		return BACKS[key]
	push_warning("CardArt: 没有登记卡背的世界 id：%s（已回退空卡背）" % world_id)
	return BACKS[&"empty"]


## 卡背是否登记过（不做回退；校验 / 编辑器工具用）。
static func has_back(world_id: StringName) -> bool:
	var key: StringName = world_id
	if ALIASES.has(key):
		key = ALIASES[key]
	return BACKS.has(key)


## 取某株植物的卡面图标。**未登记返回 null**（调用方负责隐藏图标）。
static func icon_for(plant_id: StringName) -> Texture2D:
	return ICONS.get(plant_id)


## 图标是否登记过（校验 / 编辑器工具用）。
static func has_icon(plant_id: StringName) -> bool:
	return ICONS.has(plant_id)
