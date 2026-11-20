extends Node

## 音频总线：SFX 节流 + BGM 交叉播放。
##
## 对标 Gardendless 的分层：
##   - SFX  ≈ `SoundRescourses`（请求入队 / 同 clip 冷却 / 单通道 one-shot）；
##   - Music ≈ `SoundManager`（双播放器交叉）。
##
## **资源只来自注册表**：`AudioDefinition.stream` 是数据包
## `script/data/audio/sfx_all.gd`（音效）或 `music_all.gd`（音乐）里
## `preload(...)` 进来的 `AudioStream`。本类**不做任何文件名 / 路径匹配**；
## `stream == null` = 资源未接，静默跳过。
##
## **SFX 规则**（数据层只存语义 id，播放全在这里）：
##   1. 一次 `play()` 只入队；同一帧的请求在 `_flush_sfx()`（deferred / 帧末）统一播放；
##   2. 每个 `id + pitch` 一个冷却窗口，默认 = 音频长度 × 0.5；
##      冷却中的请求直接丢弃（和原实现一样，先查冷却、再查同帧合并）；
##   3. `cooldown == 0` 时同帧同 id 会合并，音量线性相加并夹到 1.0；
##   4. 48 个 `AudioStreamPlayer` 轮转，超过 48 条时自然覆盖最老的一条；
##   5. 音频由注册表 preload 常驻，播放时不再读盘。
##
## **Music 规则**：
##   1. 两路 `AudioStreamPlayer` 交叉淡入淡出；
##   2. 注册表 preload 常驻，`release_music()` 只停播（要真正卸载需从注册表移除 preload）；
##   3. 主菜单 / 世界地图 / 战斗各自调 `play_music()`，切场景自动交叉。
##
## 主菜单 `menu`、世界地图 `world_map`、战斗 `level.music`（空则 `<map_id>_battle`）。

## 同时可叠加的 SFX 数。对齐 Gardendless / Cocos 的 `maxAudioChannel = 48`。
const SFX_VOICES := 48
## 不显式传 cooldown 时，默认冷却 = 音频长度 × 这个比例（原实现 ratio 0.5）。
const DEFAULT_COOLDOWN_RATIO := 0.5
## 音乐交叉淡入淡出默认时长（秒）。
const MUSIC_FADE := 0.4
const SILENT_DB := -80.0

var _players: Array[AudioStreamPlayer] = []
var _next: int = 0

## 同一帧的待播 SFX：id -> {stream, volume(线性), pitch, bus}。
var _pending: Dictionary[StringName, Dictionary] = {}
## 冷却剩余：`"id|pitch"` -> 秒。
var _cooldowns: Dictionary[String, float] = {}
var _flush_scheduled: bool = false
var _sfx_volume: float = 1.0

var _music_players: Array[AudioStreamPlayer] = []
var _music_active: int = 0
var _music_id: StringName = &""
var _music_volume: float = 1.0
## 当前曲目的注册表基础音量（dB）；由 play_music 从 AudioDefinition 灌入。
var _music_offset_db: float = 0.0
var _music_tween: Tween = null


func _ready() -> void:
	# 音频是跨场景的：树暂停时音乐 / 冷却仍应继续走（战斗暂停走 ctx.clock，不影响这里）。
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_sfx()
	_setup_music()


func _process(delta: float) -> void:
	if _cooldowns.is_empty():
		return
	for key in _cooldowns.keys():
		var left: float = float(_cooldowns[key]) - delta
		if left <= 0.0:
			_cooldowns.erase(key)
		else:
			_cooldowns[key] = left


# ------------------------------------------------------------------
# SFX
# ------------------------------------------------------------------

## 播放一个**注册表 id**（僵尸 / 防具 / UI）。空 id / 缺资源 = 不发声。
## `pitch` 用于同一种音效的轻微个体差（例如僵尸啃食）。
## `cooldown` 不传 = 音频长度 × 0.5；传 0 = 不设冷却（同帧重复会合并音量）。
## `no_stack` = 同帧重复时直接丢弃，不叠音量。
func play(id: StringName, volume_db: float = 0.0, pitch: float = 1.0,
		cooldown: float = NAN, no_stack: bool = false) -> void:
	if id == &"" or _players.is_empty():
		return
	if GameData == null or not GameData.has_audio(id):
		return
	var def: AudioDefinition = GameData.get_audio(id)
	if def == null or def.kind != AudioDefinition.Kind.SFX:
		return
	_play_definition(def, volume_db, pitch, cooldown, no_stack)


## 播放一个**行内音效**（植物 / 子弹数据包里的 `preload`）。
## 走同一条冷却 / 帧末队列 / 48 声道逻辑；`def.id` 是冷却键。
func play_cue(def: AudioDefinition, volume_db: float = 0.0, pitch: float = 1.0,
		cooldown: float = NAN, no_stack: bool = false) -> void:
	if def == null or def.kind != AudioDefinition.Kind.SFX:
		return
	_play_definition(def, volume_db, pitch, cooldown, no_stack)


func _play_definition(def: AudioDefinition, volume_db: float, pitch: float,
		cooldown: float, no_stack: bool) -> void:
	if _players.is_empty() or def == null:
		return
	# 变体：同一语义 id 可以有多个录音（拾取阳光 4 个），**播放时随机挑一个**。
	# 只在这里挑，冷却键仍是 id|pitch，所以随机不会绕开冷却刷条数。
	var candidates: Array[AudioStream] = []
	if def.stream != null:
		candidates.append(def.stream)
	for v in def.variants:
		if v != null:
			candidates.append(v)
	if candidates.is_empty():
		return
	var stream: AudioStream = candidates[randi() % candidates.size()]
	var cue_id: StringName = def.id
	if cue_id == &"":
		cue_id = StringName("@cue_%d" % def.get_instance_id())

	var pitch_scale: float = maxf(pitch, 0.01)
	var key := _cooldown_key(cue_id, pitch_scale)
	# 冷却中直接丢弃（包含同帧刚入队的那条 —— 与原实现一致的顺序）。
	if _cooldowns.has(key):
		return
	if _pending.has(cue_id):
		if no_stack:
			return
		var entry: Dictionary = _pending[cue_id]
		entry["volume"] = minf(1.0, float(entry["volume"]) + db_to_linear(volume_db))
		return

	var wait: float = cooldown
	if is_nan(wait):
		wait = def.cooldown if def.cooldown >= 0.0 else stream.get_length() * DEFAULT_COOLDOWN_RATIO
	if wait > 0.0:
		# 原实现每帧按 dt × speed 递减；pitch 越高冷却越短，这里直接折成等价秒数。
		_cooldowns[key] = wait / pitch_scale
	_pending[cue_id] = {
		"stream": stream,
		"volume": db_to_linear(volume_db + def.volume_db),
		"pitch": pitch_scale,
		"bus": def.bus,
	}
	if not _flush_scheduled:
		_flush_scheduled = true
		call_deferred("_flush_sfx")


## 帧末统一播放：把同一帧的请求一次消化掉，避免同批实体各开一条声道。
func _flush_sfx() -> void:
	_flush_scheduled = false
	if _pending.is_empty():
		return
	var gain_db: float = linear_to_db(maxf(_sfx_volume, 0.0001))
	if _sfx_volume > 0.0:
		for id in _pending.keys():
			var entry: Dictionary = _pending[id]
			var volume: float = clampf(float(entry["volume"]), 0.0001, 1.0)
			var player: AudioStreamPlayer = _players[_next]
			_next = (_next + 1) % _players.size()
			var bus: StringName = entry.get("bus", &"Master")
			player.bus = bus
			player.stream = entry["stream"] as AudioStream
			# 校准增益叠加后可能超过 0 dB：夹住，避免数字削波（真正的响度统一靠数据表 volume_db）。
			player.volume_db = minf(linear_to_db(volume) + gain_db, 0.0)
			player.pitch_scale = float(entry["pitch"])
			player.play()
	_pending.clear()


func _setup_sfx() -> void:
	for i in SFX_VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = &"Master"
		add_child(p)
		_players.append(p)


# ------------------------------------------------------------------
# Music
# ------------------------------------------------------------------

## 播放（或交叉切到）一首 BGM。同一个 id 正在播 = 不重启。
func play_music(id: StringName, fade: float = MUSIC_FADE) -> void:
	if id == &"" or _music_players.is_empty():
		return
	if id == _music_id and _music_players[_music_active].playing:
		return
	if GameData == null or not GameData.has_audio(id):
		return
	var def: AudioDefinition = GameData.get_audio(id)
	if def == null or def.kind != AudioDefinition.Kind.MUSIC:
		return
	var stream: AudioStream = def.stream
	if stream == null:
		return
	_apply_music_loop(stream, def.loop)
	_music_offset_db = def.volume_db

	if _music_tween != null:
		_music_tween.kill()
		_music_tween = null

	var old: AudioStreamPlayer = _music_players[_music_active]
	var next_index: int = 1 - _music_active
	var newp: AudioStreamPlayer = _music_players[next_index]
	newp.stop()
	newp.stream = stream
	newp.volume_db = SILENT_DB
	newp.play()
	_music_active = next_index
	_music_id = id

	var target_db: float = _music_target_db()
	if fade > 0.0:
		_music_tween = create_tween()
		_music_tween.set_parallel(true)
		_music_tween.tween_property(newp, "volume_db", target_db, fade)
		_music_tween.tween_property(old, "volume_db", SILENT_DB, fade)
		_music_tween.chain().tween_callback(_stop_and_clear.bind(old))
	else:
		newp.volume_db = target_db
		_stop_and_clear(old)


func stop_music(fade: float = MUSIC_FADE) -> void:
	if _music_id == &"" or _music_players.is_empty():
		return
	if _music_tween != null:
		_music_tween.kill()
		_music_tween = null
	var p: AudioStreamPlayer = _music_players[_music_active]
	if fade > 0.0:
		_music_tween = create_tween()
		_music_tween.tween_property(p, "volume_db", SILENT_DB, fade)
		_music_tween.tween_callback(_stop_and_clear.bind(p))
	else:
		_stop_and_clear(p)
	_music_id = &""
	_music_offset_db = 0.0


func pause_music() -> void:
	if _music_id != &"" and not _music_players.is_empty():
		_music_players[_music_active].stream_paused = true


func resume_music() -> void:
	if _music_id != &"" and not _music_players.is_empty():
		_music_players[_music_active].stream_paused = false


## 停掉两路音乐。注册表仍持有 preload 资源，所以这里**不释放内存**；
## 要真正卸载，需从 `sfx_all.gd` / `music_all.gd` 的 `*_STREAMS` 移除对应 preload。
func release_music() -> void:
	if _music_tween != null:
		_music_tween.kill()
		_music_tween = null
	for p in _music_players:
		p.stop()
		p.stream = null
	_music_id = &""
	_music_offset_db = 0.0


func get_current_music() -> StringName:
	return _music_id


func _setup_music() -> void:
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.bus = &"Master"
		p.volume_db = SILENT_DB
		add_child(p)
		_music_players.append(p)


## 不同格式的循环开关（Ogg / MP3 用 loop，WAV 用 loop_mode）。
func _apply_music_loop(stream: AudioStream, loop: bool) -> void:
	if stream is AudioStreamWAV:
		var wav := stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD if loop else AudioStreamWAV.LOOP_DISABLED
		wav.loop_begin = 0
		wav.loop_end = 0
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = loop
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = loop


func _music_target_db() -> float:
	return linear_to_db(maxf(_music_volume, 0.0001)) + _music_offset_db


## 停掉并清空引用：淡出的旧曲在 stop 后立刻释放，避免缓存删除后播放器还拽着资源。
func _stop_and_clear(player: AudioStreamPlayer) -> void:
	player.stop()
	player.stream = null


# ------------------------------------------------------------------
# 音量 / 工具
# ------------------------------------------------------------------

## 线性 0..1 的 SFX 总音量；0 = 静音（之后的请求直接不播）。
func set_sfx_volume_linear(value: float) -> void:
	_sfx_volume = clampf(value, 0.0, 1.0)


## 线性 0..1 的音乐总音量。
func set_music_volume_linear(value: float) -> void:
	_music_volume = clampf(value, 0.0, 1.0)
	if _music_id != &"" and _music_tween == null and not _music_players.is_empty():
		_music_players[_music_active].volume_db = _music_target_db()


func get_sfx_volume_linear() -> float:
	return _sfx_volume


func get_music_volume_linear() -> float:
	return _music_volume


static func _cooldown_key(id: StringName, pitch: float) -> String:
	return "%s|%.3f" % [String(id), pitch]
