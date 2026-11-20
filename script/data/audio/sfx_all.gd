extends RefCounted

## **音效（SFX）注册表** —— 只放**全局 / 跨实体**音效，不放音乐。
##
## 分工：
##   - 植物开火 / 大招音效：直接写在 `plants_all.gd` 的行里（preload）；
##   - 子弹命中 / 破碎音效：直接写在 `projectiles_all.gd` 的行里（preload）；
##   - 僵尸 / 防具 / UI / 开场：在这里登记「id → preload 音频 + 播放属性」。
##
## 加一条全局音效：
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
	# 开场只有两段录音（PvZ 同款 Ready-Set / Plant），字幕却是三段。
	# 每段用哪个 id 由 `tuning_all.gd` 的 `intro_sfx` 决定（数据表填值）：
	#   ready  = SoundReady1（「好…」「准备…」各触发一次）
	#   ready2 = SoundReady2（「开始！」）
	# 补了第三段录音后，在这里加一条 id、把 intro_sfx 换成三个不同 id 即可。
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
	# 拾取阳光：一个语义 id 配 4 个录音，播放时随机挑一个（`AudioDefinition.variants`）。
	# 加第 5 个录音只改这个数组，调用点仍然是 play(&"sun_collect")。
	&"sun_collect": [
		preload("res://assets/audios/sun/collect.wav"),
		preload("res://assets/audios/sun/collect2.wav"),
		preload("res://assets/audios/sun/collect3.wav"),
		preload("res://assets/audios/sun/collect4.wav"),
	],
}

const SFX_ROWS := [
	# ---------------- 开场 / UI ----------------
	# 开场播报不设冷却：重开/连点时仍要能完整播出。
	# OGG 开头 / 种子卡：本机没 ffmpeg，测不了响度，先统一 +1.0 dB 保守抬升
	#（与 WAV 校准后的平均增益同量级）。装 ffmpeg 后重跑
	# `python tools/audit_audio_loudness.py`，把精确 gain 替换掉这里的 1.0。
	{"id": &"ready", "name": "开场 Ready-Set（好/准备）", "cooldown": 0.0, "volume_db": 1.0},
	{"id": &"ready2", "name": "开场 Plant（开始）", "cooldown": 0.0, "volume_db": 1.0},

	# UI 按钮：冷却是 0 —— 连点 / 反复开关都要能立刻响应。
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

	# 拾取阳光：4 个变体共享一条冷却；同帧多颗合并成一条（音量叠加），不刷 4 条。
	# 4 个变体的建议增益是 +1.4~+1.7，共用一个 volume_db，取 +1.6。
	{"id": &"sun_collect", "name": "拾取阳光（4 随机）", "cooldown": 0.0, "volume_db": 1.6},

	# ---------------- SFX：僵尸 ----------------
	# 啃食是高频事件：固定 0.5s，避免同一只僵尸每口都刷一条。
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
