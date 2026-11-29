class_name CardArt
extends RefCounted

## 卡片美术注册表：**卡背 + 植物图标，唯一登记处**。
##
## 全项目**只有这一处**登记卡面素材 —— 加一个世界的卡背、或给一株植物配图标，
## 都是在这里加一行，不需要新建任何卡片场景，也不会把"美术"和
## "花费/冷却/卡背世界"这些数值搅在一起。
##
## 卡背来自 PAM 图集 `All_Cards_1536_00.png`（20 张卡切在一张 1024×1024 图里）。
## `REGIONS` 是从同目录 `All_Cards_1536_00.json` 抄出的**硬编码**矩形：
##   - JSON 的 ax/ay 是逻辑坐标，实际像素 = 逻辑 × 2；
##   - aw/ah 的负号是 PAM 的历史标记，**不是翻转**（图集里所有卡都正立存放），取绝对值。
## 硬编码而非运行时读 JSON：拼路径会运行时查磁盘、名字打错只会静默空图；
## 常量表写错在切图时可校验，且 preload 保证图集一定进导出包。
##
## `ALIASES` 负责"关卡用的地图 id"→"卡背素材名"的翻译，
## 这样关卡改地图名不必动卡背素材。

## 唯一的卡背图集（preload：解析期发现缺失，且必然进导出包）。
const ATLAS: Texture2D = preload("res://assets/art/ui/card/All_Cards_1536_00.png")

## 素材名 → 图集内矩形（PNG 像素坐标，已 ×2）。
## 来源：assets/art/ui/card/All_Cards_1536_00.json 的 resources[].path[1] + ax/ay/|aw|/|ah|。
const REGIONS: Dictionary[StringName, Rect2i] = {
	&"beach": Rect2i(0, 0, 238, 152),
	&"boost": Rect2i(240, 0, 238, 152),
	&"cooldown": Rect2i(480, 0, 230, 144),
	&"cowboy": Rect2i(720, 0, 238, 152),
	&"dark": Rect2i(0, 160, 238, 152),
	&"dino": Rect2i(240, 160, 238, 152),
	&"egypt": Rect2i(480, 160, 238, 152),
	&"eighties": Rect2i(720, 160, 238, 152),
	&"empty_packet": Rect2i(0, 320, 238, 150),
	&"future": Rect2i(240, 320, 238, 152),
	&"homeless": Rect2i(480, 320, 238, 152),
	&"iceage": Rect2i(720, 320, 238, 152),
	&"lostcity": Rect2i(0, 480, 238, 152),
	&"modernday": Rect2i(240, 480, 238, 152),
	&"pirate": Rect2i(480, 480, 238, 152),
	&"ready": Rect2i(720, 480, 238, 152),
	&"ready_premium": Rect2i(0, 640, 238, 156),
	&"select": Rect2i(240, 640, 236, 152),
	&"selected": Rect2i(480, 640, 238, 152),
	&"selected_premium": Rect2i(720, 640, 238, 150),
}

## ---------------- 卡背：世界 id → 贴图 ----------------

## 素材名 → 从图集切出的贴图。AtlasTexture 不能在 const 里 new，改静态初始化一次。
static var BACKS: Dictionary[StringName, Texture2D] = {}

## 地图 / 关卡 id → 素材名。没登记的 id 直接按原名查 `BACKS`。
const ALIASES: Dictionary[StringName, StringName] = {
	&"front_yard_day": &"modernday",
	&"modern": &"modernday",
	&"night": &"dark",
	&"frost": &"iceage",
}


static func _static_init() -> void:
	for key: StringName in [
		&"modernday", &"egypt", &"pirate", &"cowboy", &"future", &"dark",
		&"beach", &"iceage", &"lostcity", &"eighties", &"dino", &"homeless", &"empty_packet",
	]:
		BACKS[key] = slice_of(key)


## 从图集切一个 AtlasTexture；名字未登记返回 null。
static func slice_of(name: StringName) -> Texture2D:
	if not REGIONS.has(name):
		push_error("CardArt: 图集里没有登记素材 %s" % name)
		return null
	var tex := AtlasTexture.new()
	tex.atlas = ATLAS
	tex.region = REGIONS[name]
	return tex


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
