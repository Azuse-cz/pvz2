extends RefCounted

## **音乐（MUSIC）注册表** —— 只放音乐，不放音效。
##
## 音乐 id 由**数据表**引用，业务代码不写死曲目名：
##   `menu` / `world_map` ← `tuning_all.gd` 的 `menu_music` / `world_map_music`；
##   `modern_battle` / `egypt_battle` ← `stages_all.gd` 每行的 `music`（地图背景音乐），
##     关卡 JSON 的 `music` 可覆盖；两者都没填才按 `<map_id>_battle` 推导。
##
## 加一首音乐：
##   1. 把文件放进 `assets/audios/...`；
##   2. 在 `MUSIC_ROWS` 里加一行；
##   3. 在 `MUSIC_STREAMS` 里加一行 `preload("res://...")` 绑定文件。
## 只登记 id、不绑 stream 也是合法的（资源未接，运行期静默）。
##
## 字段：
##   volume_db  基础音量（叠加在总音乐音量上）
##   loop       是否循环（默认 true）
##   bus        播放总线（默认 Master）

## id → preload 的音乐。
## preload 只加载压缩流；OGG / MP3 解码由 Godot 在音频线程按播放需要完成，不做整段 PCM 预解码。
const MUSIC_STREAMS := {
	&"menu": preload("res://assets/audios/music/menu.mp3"),
	&"world_map": preload("res://assets/audios/music/world_map.mp3"),
	&"modern_battle": preload("res://assets/audios/music/modern_battle.mp3"),
	&"egypt_battle": preload("res://assets/audios/music/egypt_battle.mp3"),
}

const MUSIC_ROWS := [
	{"id": &"menu", "name": "主菜单"},
	{"id": &"world_map", "name": "世界地图"},
	{"id": &"modern_battle", "name": "摩登世界战斗"},
	{"id": &"egypt_battle", "name": "神秘埃及战斗"},
]


static func get_row(id: StringName) -> Dictionary:
	for row: Dictionary in MUSIC_ROWS:
		if row["id"] == id:
			return row
	return {}


## 数据包契约：把表转成类型化数组。
static func create_entries() -> Array[AudioDefinition]:
	var out: Array[AudioDefinition] = []
	for row: Dictionary in MUSIC_ROWS:
		var d: AudioDefinition = AudioDefinition.new()
		d.id = row["id"]
		d.display_name = row.get("name", String(row["id"]))
		d.kind = AudioDefinition.Kind.MUSIC
		d.stream = MUSIC_STREAMS.get(row["id"], null)
		d.volume_db = row.get("volume_db", 0.0)
		d.loop = row.get("loop", true)
		d.bus = row.get("bus", &"Master")
		out.append(d)
	return out
