class_name CharacterDefinition
extends GameDefinition

## 可生成角色的共同定义：阵营 + 预制体 + **视觉大小**。
##
## 数值只在数据表里（预制体的组件只是"能力与结构"）。
## 距离一律用**格**（见 `BattleGrid.cells_to_px`），不用像素。

@export var faction: GameEnums.Faction = GameEnums.Faction.PLANT

## 指向“美术 + 组件”一体的角色场景。**存路径，不存 PackedScene**。
##
## 为什么是路径：`preload` 场景会让数据包脚本**一被加载就把所有角色预制体
## （连带动画库 / 贴图，实测 5s+）同步读进内存**，而数据包是在 autoload 阶段
## 被 `GameData` 拉起来的 —— 那时还没有任何画面，玩家只能看黑屏。
## 改成路径后数据构建回到毫秒级，真正的资源加载交给 `Boot` 用
## `ResourceLoader.load_threaded_request` 分项预热（有进度条、不冻主线程）。
##
## 留空 = 还没有美术/逻辑，工厂会静默跳过。
var prefab_path: String = ""

## `prefab_path` 留空 **且** 本字段为 true = "数值已就绪、美术还没接"，这是**已知状态**，
## 数据校验不再为它打警告（2026-12-06：寒冰射手 snow_pea 就是这种情况）。
## 默认 false：留空但没声明 = 真的漏了美术，校验照旧警告。
@export var art_pending: bool = false

var _prefab: PackedScene = null

## 预制体本体：**首次访问时按 `prefab_path` 加载**，之后由引擎缓存命中。
## 保留同名字段是为了让工厂 / UI / 测试不用改调用点（`d.prefab.instantiate()`）。
var prefab: PackedScene:
	get:
		if _prefab == null and not prefab_path.is_empty():
			_prefab = load(prefab_path) as PackedScene
		return _prefab


## 由启动预热带把已读好的预制体绑上（`Boot` 的资源队列调）。
##
## 为什么需要它：`ResourceLoader.load_threaded_get()` 返回的 PackedScene 如果没人持有，
## 引擎会在下一帧把它从资源缓存里释放 —— 于是"预热过"的 prefab 第一次使用时还要
## 重新 `load()`（实测首次进关多付 230 ms 主线程）。让 Definition 拿住引用，
## 缓存才真正留得住，而且 Definition 本来就常驻 GameData，不额外引入生命周期。
func bind_prefab(scene: PackedScene) -> void:
	if _prefab == null:
		_prefab = scene

@export_group("视觉")

## **相对预制体原生大小的倍率**，不是像素、也不是绝对缩放。
##
## 预制体里美术的缩放（`Point.scale`）是这套美术的"1 倍"基准 —— 不管它是 1.0、1.37
## 还是 1.4，在数据里都算 1。所以：
##   1.0 = 原样（绝大多数）；2.0 = 放大一倍；0.5 = 缩小一半
## 生成时由 `VisualComponent` 把 `Point.scale` 设成「原生 × 这个值」，
## 根节点始终留在原点（实体坐标 = 玩法锚点，不会被美术缩放带跑）。
## 放大**不会**改玩法：移动速度、射程、血量仍按数据表来（地面驱动会反向补偿）。
@export var visual_scale: float = 1.0
