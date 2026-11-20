class_name StageView
extends Node2D

## 世界舞台的"装配器"：把 `StageDefinition` 灌进场景里的几个空壳节点。
##
## **结构留在场景，外观留在数据**（和卡片同一个思路）：
##
##   Stage (Node2D)          <- 本脚本
##   ├── Background          <- Sprite2D，贴图 / 偏移来自数据
##   ├── LawnTiles           <- Sprite2D，草坪贴图 / 偏移来自数据
##   └── Camera2D            <- 全项目唯一的取景相机，位置 / zoom 来自数据
##
## 为什么不再单独做一个 `modern_stage.tscn` 再实例化进来：
##   1. 多一层实例化，节点路径变成 `Stage/Background/Modern`，调位置要在两个文件之间跳；
##   2. 这层包装不带任何逻辑，只是把美术搬了一层，换世界还得复制整个场景；
##   3. 现在换世界 = 改数据表一行（`script/data/stages/stages_all.gd`），场景一个字不动。
##
## **世界只负责“长什么样”**：玩法事件（沙尘暴 / 墓碑雨…）不挂在这里，
## 而是写成独立 `LevelEvent`，由关卡 `events` 按时间调用（见 `LevelEventRunner`）。
##
## **编辑器里为什么看得见**：`battle.tscn` 的两个 Sprite2D **预填了默认贴图**
## （就是 `modern` 那两张），所以不跑任何脚本也能看到背景和草坪。
## 那两张图只是**编辑器预览默认值**：`apply()` 在运行时无条件覆盖它们，
## 数据表才是运行时唯一来源（换世界改表即可，游戏里不会用到场景里那张图）。
## 代价：换世界后编辑器里看到的仍是旧图 —— 想让预览也跟着变，顺手换一下两个 Sprite2D 的 texture。
##
## 这个取舍是刻意的：不为"编辑器预览"引入 @tool / 保存钩子，
## 也不让编辑器把场景标脏（改表还是唯一真相）。

@onready var background: Sprite2D = $Background
@onready var tiles: Sprite2D = $LawnTiles
@onready var camera: Camera2D = $Camera2D

## 当前生效的舞台数据（没 apply 过就是 null）。
var definition: StageDefinition = null

## 应用一条舞台数据：无条件覆盖场景里预填的贴图 / 位置 / 相机（运行时唯一来源）。
## 由 `battle.gd` 在 `_ready` 里、`ctx.setup()` 之前调用 —— 网格参数也从这里取。
func apply(def: StageDefinition) -> bool:
	definition = def
	if def == null:
		return false

	_apply_sprite(background, def.background, def.background_offset)
	_apply_sprite(tiles, def.tiles, def.tiles_offset)

	camera.position = def.camera_position
	camera.zoom = Vector2(def.camera_zoom, def.camera_zoom)
	if not camera.enabled:
		camera.enabled = true

	return true


## 没有贴图就整层隐藏 —— 不留一块紫黑占位（缺美术时宁可空着）。
func _apply_sprite(sprite: Sprite2D, texture: Texture2D, offset: Vector2) -> void:
	if sprite == null:
		return
	sprite.texture = texture
	sprite.position = offset
	sprite.visible = texture != null
