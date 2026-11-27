class_name AudioDefinition
extends GameDefinition

## 音频注册表条目：一条 SFX 或一首 BGM 的**资源与播放属性**。
##
## 实体数据只存语义 id（`fire_sfx` / `eat_sfx` / `level.music`），
## 资源解析与播放参数统一走这里。**不做文件名匹配**：`stream` 由数据包
## 直接 `preload(...)` 进来，AudioManager 只用这条引用。
##
## `stream == null` 是合法状态：音频资源还没接，运行期静默跳过。

enum Kind { SFX, MUSIC }

## 这条是音效还是音乐。决定哪些字段生效。
@export var kind: Kind = Kind.SFX

## 预加载的音频资源。在 `sfx_all.gd` / `music_all.gd` 的 `*_STREAMS` 表里用
## `preload("res://...")` 填；null = 未接资源（静默）。
@export var stream: AudioStream = null

## 基础音量（dB）。叠加在调用方传入的 `volume_db` 上。
@export var volume_db: float = 0.0

## SFX 冷却（秒）。-1 = 自动（音频长度 × 0.5）；0 = 不冷却；>0 = 固定冷却。
## 对 MUSIC 无效。
@export var cooldown: float = -1.0
## MUSIC 是否循环。对 SFX 无效。
@export var loop: bool = true

## 播放总线（Godot AudioServer 的 bus 名）。
@export var bus: StringName = &"Master"

@export_group("音乐分层（仅 MUSIC）")
## 曲目归属的世界（`modern` / `egypt`…）。空 = 全局曲目（菜单 / 世界地图）。
## 与 `state` 一起构成曲目目录的查找键，由 `MusicDirector` 解析；
## **SFX 必须留空**，否则校验报错。
@export var world: StringName = &""

## 曲目在分层状态机里的语义状态（`normal` / `cys` / `victory` / `lose`…）。
## 与 `world` 成对填写；同一个 `(world, state)` 只允许一条曲目。
@export var state: StringName = &""

## 循环点（秒）。0 = 用整段音频自然循环；>0 = 在 `MusicDirector` 接入双播放器后，
## 到达该时间点切到另一路播放器，实现 Gardendless 的 `musicLength` 无缝衔接。
## 当前 `AudioManager` 尚未消费该值（音乐分层骨架阶段），见 `docs/音乐分层系统.md`。
@export var loop_length: float = 0.0

## **SFX 变体**：同一个语义 id 的多个录音（如拾取阳光 4 个），播放时随机挑一个。
## `stream` 也是候选之一；两者都空 = 未接资源。对 MUSIC 无效。
## 冷却键仍是 `id|pitch`，所以多个变体共享同一条冷却，不会因为随机而刷更多条。
@export var variants: Array[AudioStream] = []


## 音效一律不循环：OGG/MP3 的 loop 导入选项若被误开，播一次就会无限循环。
## **只在数据装配期调用一次**（`create_entries()`），不是每帧；按实际类型分支，
## 没资源（null）或其它格式直接返回，没有额外开销。本项目 OGG / WAV 混用，
## 所以三类都要处理，不能只认 OGG（wav 的 loop_mode 也要关）。
static func prepare_sfx_stream(stream: AudioStream) -> AudioStream:
	if stream == null:
		return null
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = false
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = false
	elif stream is AudioStreamWAV:
		(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_DISABLED
	return stream
