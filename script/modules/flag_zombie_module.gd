class_name FlagZombieModule
extends LevelModule

## 旗帜波僵尸：每个"大波 / 旗帜波"固定刷 1 只旗帜僵尸，行数随机。
## 只有**最后一波**有概率刷 2 只（`double_chance`），其它旗帜波永远 1 只。
##
## 旗帜僵尸 id 由关卡参数 `zombie_id` 决定 —— **自由装配**：
## modern 关卡填 `zombie_flag`，以后埃及 / 海盗有自己的旗帜美术就填对应 id，
## 规则本身不用改，也不用在 battle.gd 里写 `if world == ...`。
##
## 为什么做成模块而不是写死在 battle：
##   - 每关可以决定有没有旗帜僵尸、用哪套美术、最后双旗概率；
##   - 波次推进由 battle 调 `on_wave_started()`，模块只负责"刷几只 / 刷哪行"。

## 旗帜僵尸 id（对应 zombies_all.gd）。
var zombie_id: StringName = &""
## 最后一波刷 2 只的概率（0~1）；其它旗帜波不受影响。
var double_chance: float = 0.0


func _on_setup() -> void:
	zombie_id = param_stringname(&"zombie_id", &"")
	double_chance = clampf(param_float(&"double_chance", 0.0), 0.0, 1.0)
	if zombie_id == &"":
		push_error("FlagZombieModule: 没有配置 zombie_id（检查 modules_all.gd 或关卡 modules 条目）")


func _on_wave_started(_wave_number: int, is_flag_wave: bool, is_last_flag_wave: bool) -> void:
	if not is_flag_wave or zombie_id == &"" or ctx == null:
		return
	var count: int = 1
	if is_last_flag_wave and double_chance > 0.0 and ctx.rng.randf() < double_chance:
		count = 2
	for row: int in _pick_rows(count):
		ctx.spawn_zombie(zombie_id, row)


## 随机行；要 2 只时尽量错开行（行数不足才允许同排）。
func _pick_rows(count: int) -> Array[int]:
	var out: Array[int] = []
	var rows: int = maxi(ctx.grid.rows, 1)
	var first: int = ctx.rng.randi_range(1, rows)
	out.append(first)
	if count <= 1:
		return out
	var second: int = first
	if rows > 1:
		while second == first:
			second = ctx.rng.randi_range(1, rows)
	out.append(second)
	return out
