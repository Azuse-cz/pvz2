extends RefCounted
class_name MusicDirector

## 音乐分层路由（骨架）。
##
## **定位**：只做「状态 → 曲目 id」的解析，不持有播放器、不改 `AudioManager`。
## 真正的播放仍是 `AudioManager.play_music(id)`：同一 id 正在播不会重启，
## 所以没有对应分层曲目时，状态切换会自然回退到当前战斗 BGM，听感不变。
##
## 对标 Gardendless 的 `SoundManager`：
##   - `MusicFeatures` 曲目目录  → 这里用 `AudioDefinition.world/state/loop_length` 表达；
##   - `MusicEnum` 下标          → 这里用 `(world, state)` 字符串键查表；
##   - `(世界, 事件)` 状态机      → `battle.gd` 在选卡 / 开打 / 结算时调用本类；
##   - `musicLength` 循环点      → `loop_length` 字段，等播放端接入双播放器后生效。
##
## **数据唯一来源**：曲目由 `music_all.gd` 登记，`GameData` 索引；
## 本类不写死任何曲目名、不扫目录、不做文件名匹配。
##
## 当前只启用四个状态（其余 P1~P4 / Zomboss / jam 等留给后续曲目）：
##   `normal`  → 战斗主循环
##   `cys`     → 选卡（Choose Your Seeds）
##   `victory` → 胜利
##   `lose`    → 失败
## 没有对应状态曲目时，调用方传 fallback（通常是本关的 `normal` 曲目）。

## 战斗主循环。
const STATE_NORMAL := &"normal"
## 选卡界面（Choose Your Seeds）。
const STATE_CYS := &"cys"
## 胜利结算。
const STATE_VICTORY := &"victory"
## 失败结算。
const STATE_LOSE := &"lose"


## 精确查找 `(world, state)` 对应的 MUSIC 曲目 id；没有返回空。
## `world` / `state` 任一为空 = 不参与分层（全局菜单曲不填这两个字段）。
static func resolve(world: StringName, state: StringName) -> StringName:
	if world == &"" or state == &"":
		return &""
	if GameData == null:
		return &""
	for raw: AudioDefinition in GameData.get_all_audios():
		var a: AudioDefinition = raw as AudioDefinition
		if a == null or a.kind != AudioDefinition.Kind.MUSIC:
			continue
		if a.world == world and a.state == state:
			return a.id
	return &""


## 查不到就回退到 `fallback`。调用方用它把「还没接曲目的状态」落到当前 BGM。
static func resolve_or(world: StringName, state: StringName, fallback: StringName) -> StringName:
	var id: StringName = resolve(world, state)
	return id if id != &"" else fallback


## 本关战斗 BGM 的唯一解析入口（保持原优先级）：
##   关卡 JSON 的 `music` > 舞台表的 `music` > `(地图, normal)` 分层曲目 > `<map_id>_battle`。
## 前三处都只填注册表的语义 id；业务代码不写死曲目名。
static func battle_music_id(level_music: StringName, map_id: StringName,
		stage_music: StringName) -> StringName:
	if level_music != &"":
		return level_music
	if map_id == &"":
		return &""
	if stage_music != &"":
		return stage_music
	var routed: StringName = resolve(map_id, STATE_NORMAL)
	if routed != &"":
		return routed
	return StringName(String(map_id) + "_battle")


## 曲目的循环点（秒）。0 = 用整段音频自然循环。
## 仅 MUSIC 有效；未登记 / 非 MUSIC / 负值都返回 0。
static func loop_length(id: StringName) -> float:
	if id == &"" or GameData == null or not GameData.has_audio(id):
		return 0.0
	var a: AudioDefinition = GameData.get_audio(id)
	if a == null or a.kind != AudioDefinition.Kind.MUSIC:
		return 0.0
	return maxf(a.loop_length, 0.0)
