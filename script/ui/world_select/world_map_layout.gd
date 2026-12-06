class_name WorldMapLayout
extends RefCounted

## 世界地图的视觉布局表。
##
## 贴图全部来自原版 PvZ2 埃及世界地图图集（`assets/art/ui/world_select/egypt/`），
## 由 Cocos 资源里的 SubTexture 坐标原样切出，没有重绘或缩放重采样。
##
## 坐标是 0..1 的归一化屏幕坐标（相对 1280x720 视口），`width` 是贴图宽度（像素），
## 高度按贴图原始比例推导。`z` 决定绘制层次（越大越靠前）。
## `tint` 把远景压暗压蓝，制造空气透视。
## `level_index` 标记“这座岛承载第几关的节点”，节点中心 = 岛原点 + `node_anchor`。

const EGYPT_ART := "res://assets/art/ui/world_select/egypt/%s.png"

## 主岛仍用早期从原版整图裁下的两座大岛（有机轮廓、带完整支撑），
## 其余环境元素一律走原版图集切片。
const TEX_EGYPT_TOMB := preload("res://assets/art/ui/world_select/island_egypt_tomb.png")
const TEX_EGYPT_SPHINX := preload("res://assets/art/ui/world_select/island_egypt_sphinx.png")

## 远景统一压暗压蓝：越远越接近背景色。
const FAR_TINT := Color(0.62, 0.72, 0.88)
const MID_TINT := Color(0.82, 0.88, 0.96)


static func for_world(world_id: StringName) -> Dictionary:
	if world_id == &"egypt":
		return egypt()
	return {}


static func egypt() -> Dictionary:
	return {
		"background": "egypt",
		"layers": [
			# ---- 远景：压暗压蓝、靠边、不抢主体 ----
			{"tex": "far_island0", "pos": Vector2(0.135, 0.215), "width": 278.0,
				"z": 0, "alpha": 0.26, "tint": FAR_TINT},
			{"tex": "far_island1", "pos": Vector2(0.858, 0.108), "width": 235.0,
				"z": 0, "alpha": 0.22, "tint": FAR_TINT},
			{"tex": "far_pyramid0", "pos": Vector2(0.062, 0.610), "width": 108.0,
				"z": 2, "alpha": 0.20, "tint": FAR_TINT},
			{"tex": "far_pyramid1", "pos": Vector2(0.952, 0.340), "width": 92.0,
				"z": 2, "alpha": 0.17, "tint": FAR_TINT},
			{"tex": "far_pyramid2", "pos": Vector2(0.878, 0.905), "width": 74.0,
				"z": 2, "alpha": 0.15, "tint": FAR_TINT},
			{"tex": "far_tree", "pos": Vector2(0.048, 0.372), "width": 92.0,
				"z": 2, "alpha": 0.20, "tint": FAR_TINT},
			{"tex": "far_feet", "pos": Vector2(0.968, 0.520), "width": 62.0,
				"z": 2, "alpha": 0.16, "tint": FAR_TINT},

			# ---- 中景：漂浮小岛与散板，让空域不空 ----
			{"tex": "island1", "pos": Vector2(0.098, 0.800), "width": 118.0,
				"z": 6, "alpha": 0.52, "tint": MID_TINT, "shadow": true},
			{"tex": "island0", "pos": Vector2(0.948, 0.470), "width": 108.0,
				"z": 6, "alpha": 0.50, "tint": MID_TINT, "shadow": true},
			{"tex": "floatingPlank0", "pos": Vector2(0.478, 0.612), "width": 84.0,
				"z": 5, "alpha": 0.62, "tint": MID_TINT, "rot": -16.0},
			{"tex": "floatingPlank1", "pos": Vector2(0.212, 0.715), "width": 96.0,
				"z": 5, "alpha": 0.58, "tint": MID_TINT, "rot": 8.0},
			{"tex": "floatingPlank2", "pos": Vector2(0.800, 0.148), "width": 70.0,
				"z": 5, "alpha": 0.52, "tint": MID_TINT, "rot": 15.0},

			# ---- 岛间不搭木板：原版埃及地图靠关卡虚线连接，木板只做岛面平台 ----
			# ---- 起点：玩家房子（原版），整体留在画面内 ----
			{"tex": "playerHouse", "pos": Vector2(0.892, 0.660), "width": 250.0,
				"z": 12, "alpha": 1.0, "shadow": true},

			# ---- 近景点缀（压在岛面上） ----
			{"tex": "tree", "pos": Vector2(0.340, 0.402), "width": 92.0,
				"z": 26, "alpha": 1.0},
			{"tex": "colume", "pos": Vector2(0.236, 0.458), "width": 40.0,
				"z": 26, "alpha": 1.0},
			{"tex": "plants", "pos": Vector2(0.172, 0.618), "width": 78.0,
				"z": 26, "alpha": 1.0},
			{"tex": "star_big", "pos": Vector2(0.575, 0.082), "width": 40.0,
				"z": 8, "alpha": 0.85},
			{"tex": "star_small", "pos": Vector2(0.318, 0.135), "width": 20.0,
				"z": 8, "alpha": 0.68},
			{"tex": "star_small", "pos": Vector2(0.712, 0.098), "width": 14.0,
				"z": 8, "alpha": 0.58},
		],
		"islands": [
			{"tex": TEX_EGYPT_TOMB, "pos": Vector2(0.285, 0.545), "width": 418.0,
				"node_anchor": Vector2(0.5, 0.42), "level_index": 0, "z": 20},
			{"tex": TEX_EGYPT_SPHINX, "pos": Vector2(0.662, 0.338), "width": 326.0,
				"node_anchor": Vector2(0.5, 0.40), "level_index": 1, "z": 20},
		],
	}
