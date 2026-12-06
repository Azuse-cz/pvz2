extends RefCounted

## **音效（SFX）注册表** —— 全项目唯一的音效资源登记处，不放音乐。
##
## 所有 `preload("res://assets/audios/...")` 只出现在本文件和 `music_all.gd`。
## 植物 / 子弹 / 僵尸 / 防具 / UI 的数据只存语义 id（StringName），
## 由使用方在业务触发点调 `AudioManager.play(id)`。
## 本表只描述"这条音效是什么、怎么放"（资源 / 音量 / 冷却 / 变体 / 总线），
## 不描述"什么时候触发"——触发时机属于业务代码。
##
## 加一条音效：
##   1. 把文件放进 `assets/audios/...`（本项目现有资源在 `assets/audios/game/`）；
##   2. 在 `SFX_ROWS` 里加一行；
##   3. 在 `SFX_STREAMS` 里加一行 `preload("res://...")` 绑定文件。
## 只登记 id、不绑 stream 也是合法的（资源未接，运行期静默）。
##
## 字段：
##   volume_db  基础音量（叠加在调用方音量上）
##   cooldown   冷却；-1 = 自动（时长 ×0.5），0 = 不冷却
##   bus        播放总线（默认 Master）

## id → preload 的音频。音效都是短音频，preload 只加载压缩流，
## OGG 解码由 Godot 在音频线程完成，不做显式 PCM 解码。
const SFX_STREAMS := {
	&"ready": preload("res://assets/audios/game/SoundReady1.ogg"),
	&"ready2": preload("res://assets/audios/game/SoundReady2.ogg"),
	# UI 按钮（wav）：开始游戏 / 加速 / 取消加速 / 拿起·放下铲子。
	&"start_game": preload("res://assets/audios/game/StartGame.wav"),
	&"speed": preload("res://assets/audios/ui/Speed.wav"),
	&"cancel_speed": preload("res://assets/audios/ui/CancelSpeed.wav"),
	&"pick_up_shovel": preload("res://assets/audios/ui/PickUpShovel.wav"),
	# 种子卡（ogg）：选中 / 取消 / 失败（阳光不足、冷却中、超过选卡上限）。
	&"card_on": preload("res://assets/audios/card/SoundSeedOn.ogg"),
	&"card_off": preload("res://assets/audios/card/SoundSeedOff.ogg"),
	&"card_fail": preload("res://assets/audios/card/SoundSeedFail.ogg"),
	# 植物近战（菜问）：直拳 / 上勾拳。
	&"bonkchoy_punch": preload("res://assets/audios/plant/bonkchoy/BonkChoyAttack.mp3"),
	&"bonkchoy_punch_heavy": preload("res://assets/audios/plant/bonkchoy/BonkChoyHeavyAttack.mp3"),
	# 一个语义 id 配多个录音时，播放端随机挑一个（`AudioDefinition.variants`）。
	&"sun_collect": [
		preload("res://assets/audios/sun/collect.wav"),
		preload("res://assets/audios/sun/collect2.wav"),
		preload("res://assets/audios/sun/collect3.wav"),
		preload("res://assets/audios/sun/collect4.wav"),
	],
}

const SFX_ROWS := [
	# ---------------- 开场 / UI ----------------
	# OGG 开头 / 种子卡：本机没 ffmpeg，测不了响度，先统一 +1.0 dB 保守抬升
	#（与 WAV 校准后的平均增益同量级）。装 ffmpeg 后重跑
	# `python tools/audit_audio_loudness.py`，把精确 gain 替换掉这里的 1.0。
	{"id": &"ready", "name": "开场 Ready-Set（好/准备）", "cooldown": 0.0, "volume_db": 1.0},
	{"id": &"ready2", "name": "开场 Plant（开始）", "cooldown": 0.0, "volume_db": 1.0},

	# volume_db 由 `tools/audit_audio_loudness.py` 测出并校准：目标 RMS -24 dBFS、
	# 峰值上限 -1 dBFS。换音频文件后重跑脚本、把新 gain 抄回这里即可。
	{"id": &"start_game", "name": "开始游戏按钮", "cooldown": 0.0, "volume_db": -2.0},
	{"id": &"speed", "name": "加速开启", "cooldown": 0.0, "volume_db": 1.4},
	{"id": &"cancel_speed", "name": "取消加速", "cooldown": 0.0, "volume_db": 2.1},
	{"id": &"pick_up_shovel", "name": "拿起 / 放下铲子", "cooldown": 0.0, "volume_db": 1.8},
	# 种子卡也是 OGG：同样先给 +1.0 dB 保守值（测不了，但比 0 更接近按钮音量）。
	{"id": &"card_on", "name": "选中种子卡", "cooldown": 0.0, "volume_db": 1.0},
	{"id": &"card_off", "name": "取消选中种子卡", "cooldown": 0.0, "volume_db": 1.0},
	{"id": &"card_fail", "name": "选卡失败（阳光/冷却/上限）", "cooldown": 0.0, "volume_db": 1.0},

	# 4 个变体共用一个 volume_db，取 +1.6（建议增益 +1.4~+1.7）。
	{"id": &"sun_collect", "name": "拾取阳光（4 随机）", "cooldown": 0.0, "volume_db": 1.6},

	# ---------------- SFX：植物 ----------------
	{"id": &"bonkchoy_punch", "name": "菜问直拳"},
	{"id": &"bonkchoy_punch_heavy", "name": "菜问上勾拳"},

	# ---------------- SFX：僵尸 ----------------
	{"id": &"zombie_eat", "name": "僵尸啃食", "cooldown": 0.5},
	{"id": &"zombie_die", "name": "僵尸死亡"},

	# ---------------- SFX：防具 ----------------
	{"id": &"hit_cone", "name": "路障命中"},
	{"id": &"hit_bucket", "name": "铁桶命中"},
	{"id": &"hit_brick", "name": "砖头命中"},
]


static func get_row(id: StringName) -> Dictionary:
	for row: Dictionary in SFX_ROWS:
		if row["id"] == id:
			return row
	return {}


## 数据包契约：把表转成类型化数组。
static func create_entries() -> Array[AudioDefinition]:
	var out: Array[AudioDefinition] = []
	for row: Dictionary in SFX_ROWS:
		var d: AudioDefinition = AudioDefinition.new()
		d.check_row_keys("sfx", row)
		d.id = row["id"]
		d.display_name = row.get("name", String(row["id"]))
		d.kind = AudioDefinition.Kind.SFX
		# 只对有资源的条目做格式适配；没接的条目（stream == null）直接跳过。
		# 值是数组 = 同一语义的多个变体：第一个进 stream，其余进 variants。
		var raw: Variant = SFX_STREAMS.get(row["id"], null)
		if raw is Array:
			var variants: Array = raw
			if not variants.is_empty():
				d.stream = AudioDefinition.prepare_sfx_stream(variants[0] as AudioStream)
			for i in range(1, variants.size()):
				d.variants.append(
					AudioDefinition.prepare_sfx_stream(variants[i] as AudioStream))
		else:
			var single: AudioStream = raw
			d.stream = AudioDefinition.prepare_sfx_stream(single) if single != null else null
		d.volume_db = row.get("volume_db", 0.0)
		d.cooldown = row.get("cooldown", -1.0)
		d.bus = row.get("bus", &"Master")
		out.append(d)
	return out
