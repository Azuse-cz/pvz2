class_name PamAtlasSprite
extends Node2D

## 直接播放 PvZ2 PAM 图集动画的节点（不依赖转换器产物）。
##
## 用法：把 `anim_path` 指到 `*.PAM.json` / `*Anim.json`，`atlas_path` 指到 `*Atlas.json`，
## `texture` 给图集 png，然后 `state` 填状态名（PAM 里的 label，如 idle / walk）。
## 播放逻辑与坐标换算全在 `PamAtlasAnim` 里，这个节点只负责「每帧 _draw 一遍」。
##
## 注意：图集矩形直接按 png 真实像素做 UV 归一化（与 gdx 一致），
## 所以 atlas_pixel_size 留 0 时取 texture 尺寸即可，不要传逻辑画布尺寸。

@export_file("*.json") var anim_path := ""
@export_file("*.json") var atlas_path := ""
@export var texture: Texture2D = null
## 图集像素尺寸；0 表示用 texture 的尺寸（推荐）。
@export var atlas_pixel_size := Vector2i.ZERO
## 四边形用 PAM 的逻辑尺寸（gdx 的抵消做法）；默认 false，按图集原像素画，
## 需要还原 1/1.2857 的显示比例时直接调节点 scale（现有转换器产物就是这么做的）。
@export var use_pam_size := false
## 初始状态名；留空表示播整条时间轴。
@export var state := &"idle"
@export var autoplay := true
@export var looping := true
## 逐帧推进时是否 queue_redraw（纯采样用途可关掉）。
@export var redraw_each_frame := true

var anim: PamAtlasAnim = null


func _ready() -> void:
	load_anim()
	if anim != null and not state.is_empty():
		anim.set_state(state)
	set_process(autoplay)


func load_anim() -> bool:
	if anim_path.is_empty() or atlas_path.is_empty():
		return false
	var size := atlas_pixel_size
	if size == Vector2i.ZERO and texture != null:
		size = texture.get_size()
	anim = PamAtlasAnim.from_files(anim_path, atlas_path, size)
	if anim == null:
		push_error("PamAtlasSprite: 解析失败 %s" % anim_path)
		return false
	anim.looping = looping
	anim.use_pam_size = use_pam_size
	return true


func play(state_name: StringName) -> void:
	if anim == null:
		return
	anim.set_state(state_name)
	if redraw_each_frame:
		queue_redraw()


func _process(delta: float) -> void:
	if anim == null:
		return
	if not anim.looping and anim.is_finished():
		return
	anim.update(delta)
	if redraw_each_frame:
		queue_redraw()


func _draw() -> void:
	if anim == null:
		return
	anim.draw(self, texture)
