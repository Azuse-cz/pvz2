class_name DebugConsole
extends CanvasLayer

## 调试指令栏（T 键开关）。
##
## 只给开发和测试用：不参与战斗逻辑，不进注册表，关掉就什么都不影响。
## 指令语法参考工作区的 `plants-vs.zombies-xw-(4.5)/PvzSp指令系统介绍.txt`，
## 但砍到只剩最常用的几条，且**大小写不敏感**：
##
##   give sun <数量>              给阳光（类型留位：以后 give coin / give gem）
##   give food <数量>             给叶绿素（大招资源，图标暂用色块占位）
##   cd                          所有植物卡冷却立即完成（别名 cooldown）
##   summon <僵尸id?> <列> <行>   在草坪指定格**召唤**僵尸（默认 zombie_basic）
##   spawn <僵尸id?> <行>         在场景出生点**生成**僵尸，自己走进来
##   planting <植物id?> <列> <行> 种植物（别名 plant；不给 id 就用当前手持/首张卡）
##   kill all|plants|zombies      清场 / 清植物 / 清僵尸（单数写法也认）
##   kill <列> <行>               杀掉这一格上的植物和僵尸
##   slow <类型> <倍率> [秒] [行]  减速 / 定住（类型 = zombie|plant|all；倍率 0.5 = 半速、
##                                0 = 定住、1 = 恢复；秒省略 = 永久，行省略 = 全场）
##   clear                       清空消息区（别名 cls）
##   pause                       暂停 / 继续战斗时钟
##   shovel [角度]                铲除弧线的 n°（0 = 跟随 tuning_all）；不给参数看当前值
##   shovel blade [朝向] [转多少] 铲尖朝向（0 = 铲尖朝上、顺时针为正）；不给参数看当前值
##   help                        指令列表
##
## 坐标一律是**草坪格坐标**，1 起（列 1..9，行 1..5），和关卡数据里写的一致。
## **Ctrl+T 开关**（不能只用 T：输入框有焦点时普通按键会被文本框吃掉）。
## Tab 补全：指令名，以及 give / summon / spawn / plantation / kill 后面的参数
## （id 从 GameData 现取，不在代码里另抄一份清单）。
## 候选列表可以用**鼠标点**（点哪项就补哪项）；**↑↓ 翻历史指令**（以撒手感），
## 候选挪动改成 **Ctrl+↑↓**（免得和翻历史打架）。

const LOG_MAX := 5
## 历史指令最多记多少条（超出丢最旧的）
const HISTORY_MAX := 50
const COMMANDS := ["give", "cd", "summon", "spawn", "planting", "kill", "slow", "mower", "debug", "map", "clear", "pause", "shovel", "help"]

var _battle: Node = null
var _ctx: BattleContext = null
var _open: bool = false
## 打开时是不是我们冻结的 SceneTree（关掉时只还原我们自己的冻结）
var _froze_tree: bool = false

var _log: TextEdit = null
var _line: LineEdit = null
var _suggest: ItemList = null
var _suggest_box: PanelContainer = null
var _lines: Array[String] = []

## 补全循环：第一次 Tab 记住"原始词 + 起点"，同一位置继续按 Tab 就轮换候选（类似 MC）。
var _cycle_word: String = ""
var _cycle_start: int = -1
var _cycle_index: int = 0

## 候选列表**这次显示的**是哪些项（鼠标点第 N 项要按这个数组取，不能重算前缀）
var _suggest_matches: Array[String] = []

## 指令历史（↑↓ 翻）：`_history_index = -1` 表示"没在翻，光标在草稿上"。
## `_history_draft` 是开始翻之前手里那行字，↓ 越过最新一条时还回去（和 shell 一致）。
var _history: Array[String] = []
var _history_index: int = -1
var _history_draft: String = ""
## 代码写 `_line.text` 时置真，免得被当成"玩家手打"而重置历史指针
var _syncing_text: bool = false

## 打开时是否**冻结整个场景**（默认开）。
## 用 `get_tree().paused`，不是只暂停战斗时钟 —— 只暂停 clock 的话 AnimationPlayer 照播、
## tween 照走，画面还在动。冻结之后所有 `_process` / 动画 / 粒子全停，只留指令栏自己能响应。
## 想在开着的状态下看效果：敲 `pause` 解冻，再敲一次重新冻结。
@export var freeze_while_open: bool = true


## 由 battle.gd 在 ready 时调用（此时 ctx 已 setup）。
func setup(battle: Node) -> void:
	_battle = battle
	_ctx = battle.ctx


func _ready() -> void:
	# 场景被冻结时（get_tree().paused = true）指令栏必须还能用，否则就再也关不掉了
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 128
	_build_ui()
	visible = false


# ------------------------------------------------------------------
# 开关
# ------------------------------------------------------------------

func is_open() -> bool:
	return _open


func toggle() -> void:
	if _open:
		close()
	else:
		open()


func open() -> void:
	_open = true
	visible = true
	# **整个场景冻结**：不只是逻辑时钟。动画、粒子、补间、所有 _process 一起停。
	if freeze_while_open and not get_tree().paused:
		_froze_tree = true
		get_tree().paused = true
	if _line != null:
		_set_line_text("")
		_line.grab_focus()
		call_deferred("_deferred_focus_input")
	_history_index = -1
	_history_draft = ""


func close() -> void:
	_open = false
	visible = false
	if _froze_tree:
		get_tree().paused = false
	_froze_tree = false
	_cycle_word = ""
	_cycle_start = -1
	_cycle_index = 0
	_history_index = -1
	_history_draft = ""
	if _line != null:
		_line.release_focus()
	_refresh_suggestions("")


## 用 `_input` 而不是 `_unhandled_input`：`_unhandled_input` 在 GUI 之后，
## 输入框有焦点时按键被吃掉，就再也收不到「关掉指令栏」的那一下。
func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	# Ctrl+T：输入框有焦点时也能开关（普通 T 会被当成打字）
	if key.keycode == KEY_T and key.ctrl_pressed:
		toggle()
		get_viewport().set_input_as_handled()
	elif key.keycode == KEY_ESCAPE and _open:
		close()
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------------
# 执行
# ------------------------------------------------------------------

## 执行一行指令，返回给玩家看的回执（出错也走这里，不抛异常）。
## 不依赖 UI，可以直接被测试调用。
func execute(raw: String) -> String:
	if _ctx == null:
		return "指令栏还没接到战斗上下文"
	var tokens := _tokenize(raw)
	if tokens.is_empty():
		return ""
	var head := String(tokens[0]).to_lower()
	var msg := ""
	match head:
		"give":
			msg = _cmd_give(tokens)
		"cd", "cooldown":
			msg = _cmd_cooldown()
		"summon":
			msg = _cmd_summon(tokens)
		"spawn":
			msg = _cmd_spawn(tokens)
		"plant", "planting":
			msg = _cmd_plant(tokens)
		"kill":
			msg = _cmd_kill(tokens)
		"slow", "speed":
			msg = _cmd_slow(tokens)
		"mower":
			msg = _cmd_mower(tokens)
		"debug":
			msg = _cmd_debug(tokens)
		"map":
			msg = _cmd_map(tokens)
		"clear", "cls":
			clear_log()
			return ""
		"pause":
			msg = _cmd_pause()
		"shovel":
			msg = _cmd_shovel(tokens)
		"help":
			msg = _help_text()
		_:
			msg = "未知指令：%s（输入 help 看列表）" % head
	_push_log("> " + raw.strip_edges())
	_push_log(msg)
	return msg


## 提交一行（UI 用）：执行完**把焦点交回输入框**，可以连着敲下一条。
## 历史只在这里记（玩家真敲过回车的才算），`execute()` 被测试直接调不会污染历史。
## 注意：`map` 这类指令会重开场景 —— 本节点可能已不在树里，动焦点前必须守卫。
func submit(raw: String) -> void:
	var cmd := raw.strip_edges()
	if cmd != "":
		_remember(cmd)
	execute(raw)
	_history_index = -1
	_history_draft = ""
	if _line != null and is_instance_valid(_line) and _line.is_inside_tree():
		_set_line_text("")
		_line.grab_focus()
		call_deferred("_deferred_focus_input")


## 清空消息区（`clear` 指令走这里）。
func clear_log() -> void:
	_lines.clear()
	if _log != null:
		_log.text = ""


func _tokenize(raw: String) -> PackedStringArray:
	return raw.strip_edges().replace("\t", " ").split(" ", false)


# ------------------------------------------------------------------
# 历史（↑ 翻上一次、↓ 往回走；以撒 / shell 的手感）
# ------------------------------------------------------------------

## 记一条到历史尾部。连续敲同一条只留一份（`spawn zombie 3` 敲十次也只占一格）。
func _remember(cmd: String) -> void:
	if cmd == "":
		return
	if not _history.is_empty() and _history[_history.size() - 1] == cmd:
		return
	_history.append(cmd)
	while _history.size() > HISTORY_MAX:
		_history.pop_front()


## 历史快照（测试用；返回副本，外部改不动内部）。
func history() -> Array[String]:
	return _history.duplicate()


## ↑ = -1，↓ = +1。
## 第一次按 ↑：把当前这行存成草稿，跳到最新一条；↓ 走过最新一条就还回草稿。
func history_move(delta: int) -> void:
	if _line == null or _history.is_empty():
		return
	if _history_index < 0:
		if delta > 0:
			return  # 本来就在"最新"外面，再往下没有更近的
		_history_draft = _line.text
		_history_index = _history.size() - 1
		_set_line_text(_history[_history_index])
		return
	var next := _history_index + delta
	if next >= _history.size():
		_history_index = -1
		_set_line_text(_history_draft)
		return
	_history_index = maxi(next, 0)
	_set_line_text(_history[_history_index])


# ------------------------------------------------------------------
# 各条指令
# ------------------------------------------------------------------

func _cmd_give(t: PackedStringArray) -> String:
	if t.size() < 3:
		return "用法：give sun|food <数量>"
	var kind := String(t[1]).to_lower()
	if kind != "sun" and kind != "food":
		return "只支持 give sun / give food（%s 以后再接）" % kind
	if not String(t[2]).is_valid_int():
		return "数量要是整数：%s" % t[2]
	var n := int(t[2])
	if kind == "food":
		if _ctx.wallet.plantfood_full():
			return "叶绿素库存已满（%d/%d）" % [_ctx.wallet.plantfood, _ctx.wallet.plantfood_max]
		var added: int = _ctx.wallet.add_plantfood(n)
		return "叶绿素 %+d（现在 %d/%d）" % [added, _ctx.wallet.plantfood, _ctx.wallet.plantfood_max]
	_ctx.wallet.add_sun(n)
	return "阳光 %+d（现在 %d）" % [n, _ctx.wallet.sun]


func _cmd_pause() -> String:
	# 冻结的是整个 SceneTree（和打开指令栏时同一套），不是战斗时钟
	var tree := get_tree()
	tree.paused = not tree.paused
	_froze_tree = tree.paused
	return "已冻结（再敲一次继续）" if tree.paused else "继续"


func _cmd_cooldown() -> String:
	if _battle == null or _battle.hud == null:
		return "找不到卡槽"
	_battle.hud.bank.clear_cooldowns()
	return "所有卡片冷却已清空"


func _cmd_summon(t: PackedStringArray) -> String:
	var parsed := _parse_id_and_numbers(t)
	var id: StringName = _zombie_id(parsed["id"])
	var nums: Array[int] = parsed["nums"]
	if nums.size() < 2:
		return "用法：summon zombie <列> <行>"
	var cell := Vector2i(nums[0], nums[1])
	if not _ctx.grid.is_inside(cell):
		return "超出草坪：列 1..%d，行 1..%d" % [_ctx.grid.columns, _ctx.grid.rows]
	if not GameData.has_zombie(id):
		return "没有这个僵尸：%s" % id
	var z := _ctx.spawn_zombie(id, cell.y, _ctx.grid.cell_center(cell).x)
	if z == null:
		return "召唤失败（战斗已结束？）"
	return "在 %d 列 %d 行召唤了 %s" % [cell.x, cell.y, id]


func _cmd_spawn(t: PackedStringArray) -> String:
	var parsed := _parse_id_and_numbers(t)
	var raw_id: StringName = parsed["id"]
	var nums: Array[int] = parsed["nums"]
	# spawn food / spawn sun：生成"掉落物"，不是僵尸
	if raw_id == &"food":
		return _spawn_plant_food()
	if raw_id == &"sun":
		return _spawn_sun_burst(1 if nums.is_empty() else nums[0])

	var id: StringName = _zombie_id(raw_id)
	if nums.is_empty():
		return "用法：spawn zombie <行> | spawn food | spawn sun [数量]"
	var row: int = nums[0]
	if row < 1 or row > _ctx.grid.rows:
		return "行号要 1..%d" % _ctx.grid.rows
	if not GameData.has_zombie(id):
		return "没有这个僵尸：%s" % id
	var z := _ctx.spawn_zombie(id, row)
	if z == null:
		return "生成失败（战斗已结束？）"
	return "第 %d 行生成 %s（从出生点走进来）" % [row, id]


## 随机位置生成一颗正常叶绿素（走 PlantFoodWander，落到地上会自己游走）。
func _spawn_plant_food() -> String:
	var grid: BattleGrid = _ctx.grid
	var line := randi_range(1, grid.rows)
	var x := randf_range(grid.lawn_left(), grid.lawn_right())
	var drop := _ctx.spawn_plant_food_drop(Vector2(x, grid.line_stand_y(line)))
	if drop == null:
		return "本关没有叶绿素掉落模块（BattleContext 的 PlantFoodField 没接），用不了"
	return "第 %d 行随机位置生成叶绿素（x≈%.0f）" % [line, x]


## 立刻掉 n 颗阳光：直接走天降阳光模块，不等 interval。
func _spawn_sun_burst(count: int) -> String:
	if _ctx.sun_rain == null:
		return "本关没有启用 sun_rain 模块（检查关卡 JSON 的 modules），用不了"
	var n := clampi(count, 1, 50)
	_ctx.sun_rain.burst(n)
	return "立刻掉 %d 颗阳光（天降阳光模块）" % n


func _cmd_plant(t: PackedStringArray) -> String:
	var parsed := _parse_id_and_numbers(t)
	var id: StringName = parsed["id"]
	var nums: Array[int] = parsed["nums"]
	if nums.size() < 2:
		return "用法：planting <植物id> <列> <行>"
	var cell := Vector2i(nums[0], nums[1])
	if not _ctx.grid.is_inside(cell):
		return "超出草坪：列 1..%d，行 1..%d" % [_ctx.grid.columns, _ctx.grid.rows]
	# 没写 id（或写了占位 plant）→ 用当前手持的卡，其次第一张卡
	if id == &"" or id == &"plant":
		id = _default_plant_id()
		if id == &"":
			return "没说种什么，也没有手持的卡：planting <植物id> <列> <行>"
	if not GameData.has_plant(id):
		return "没有这个植物：%s" % id
	if _ctx.board.has_plant(cell):
		return "这一格已经有植物了"
	var p := _ctx.spawn_plant(id, cell, false)  # false：调试种植不扣阳光
	if p == null:
		return "种植失败"
	return "在 %d 列 %d 行种下 %s" % [cell.x, cell.y, id]


func _cmd_kill(t: PackedStringArray) -> String:
	if t.size() < 2:
		return "用法：kill all|plants|zombies|<列> <行>"
	var sub := String(t[1]).to_lower()
	match sub:
		"all":
			var a := _kill_kind(GameEnums.KIND_PLANT) + _kill_kind(GameEnums.KIND_ZOMBIE)
			return "清场：杀掉 %d 个单位" % a
		"plant", "plants":
			return "杀掉 %d 株植物" % _kill_kind(GameEnums.KIND_PLANT)
		"zombie", "zombies":
			return "杀掉 %d 只僵尸" % _kill_kind(GameEnums.KIND_ZOMBIE)
	# 坐标形态：kill <列> <行>
	if t.size() >= 3 and String(t[1]).is_valid_int() and String(t[2]).is_valid_int():
		var cell := Vector2i(int(t[1]), int(t[2]))
		var n := _kill_at(cell)
		return "在 %d 列 %d 行杀掉 %d 个单位" % [cell.x, cell.y, n]
	return "看不懂 kill %s（用 all / plants / zombies / 列 行）" % sub


## slow <类型> <倍率> [秒] [行]
##   类型：zombie|zombies / plant|plants / all（单复数都认）
##   倍率：乘上去的倍率 —— 0.5 = 半速、0 = 定住、1 = 恢复原速
##   秒  ：省略 = 永久
##   行  ：省略 = 全场
## 走的正是 CharacterBase.apply_slow → motion_rate，所以动画、位移（根运动）、
## 啃咬 DPS、开火/产出冷却会一起变，不需要另外写表现代码。
func _cmd_slow(t: PackedStringArray) -> String:
	if t.size() < 3:
		return "用法：slow <zombie|plant|all> <倍率> [秒] [行]（0.5 = 半速，0 = 定住，1 = 恢复）"
	var kind := String(t[1]).to_lower()
	var want_zombie := false
	var want_plant := false
	match kind:
		"zombie", "zombies":
			want_zombie = true
		"plant", "plants":
			want_plant = true
		"all", "unit", "units":
			want_zombie = true
			want_plant = true
		_:
			return "不认识 %s（用 zombie / plant / all）" % kind

	var factor_tok := String(t[2])
	if not factor_tok.is_valid_float():
		return "倍率要是数字（0.5 = 半速，0 = 定住）：%s" % factor_tok
	var factor := clampf(factor_tok.to_float(), 0.0, 4.0)

	# 后面只接两个数：秒、行
	var rest: Array[float] = []
	for i in range(3, t.size()):
		var tok := String(t[i])
		if not tok.is_valid_float():
			return "多余的参数：%s（只接 秒 和 行）" % tok
		rest.append(tok.to_float())
	if rest.size() > 2:
		return "参数太多：slow <类型> <倍率> [秒] [行]"
	var duration: float = maxf(0.0, rest[0]) if rest.size() >= 1 else 0.0
	var row: int = int(rest[1]) if rest.size() >= 2 else 0
	if row != 0 and (row < 1 or row > _ctx.grid.rows):
		return "行号要 1..%d（不给就是全场）" % _ctx.grid.rows

	var n := 0
	if want_zombie:
		n += _slow_kind(GameEnums.KIND_ZOMBIE, factor, duration, row)
	if want_plant:
		n += _slow_kind(GameEnums.KIND_PLANT, factor, duration, row)
	if n == 0:
		return "没有可施加的单位（%s%s）" % [kind, "" if row == 0 else " 第 %d 行" % row]

	var what := "恢复原速"
	if factor <= 0.0:
		what = "定住"
	elif not is_equal_approx(factor, 1.0):
		what = "%.2f× 速度" % factor
	var where := "全场" if row == 0 else "第 %d 行" % row
	if is_equal_approx(factor, 1.0):
		return "%s %d 个单位：恢复原速" % [where, n]
	var when := "永久" if duration <= 0.0 else "%.1f 秒" % duration
	return "%s %d 个单位：%s，%s" % [where, n, what, when]


## 按类别施加（行 0 = 全场）。倍率 1 视为"撤掉减速"，不留空 buff。
func _slow_kind(kind: StringName, factor: float, duration: float, row: int) -> int:
	var n := 0
	for e in _ctx.registry.of_kind(kind):
		if e == null or not is_instance_valid(e):
			continue
		var c := e as CharacterBase
		if c == null or c.buffs == null or not c.is_targetable():
			continue
		if row != 0 and c.line != row:
			continue
		if is_equal_approx(factor, 1.0):
			c.buffs.remove(&"slow")
		else:
			c.apply_slow(factor, duration)
		n += 1
	return n


## mower [行] —— 立即触发小推车（无视触发范围）。不给行 = 所有行。
func _cmd_mower(t: PackedStringArray) -> String:
	# mower on|off <行>：**生成**一辆小推车
	#   on  = 会响应僵尸（该行已有车时直接把它激活，不再生成第二辆）
	#   off = 禁止触发（停着不动；该行已有车时不允许，只能 on）
	if t.size() >= 2:
		var sub := String(t[1]).to_lower()
		if sub == "on" or sub == "off":
			if t.size() < 3 or not String(t[2]).is_valid_int():
				return "用法：mower on|off <行>"
			var r := int(t[2])
			if r < 1 or r > _ctx.grid.rows:
				return "行号要 1..%d" % _ctx.grid.rows
			return _spawn_mower(r, sub == "on")

	var row := 0
	if t.size() >= 2:
		if not String(t[1]).is_valid_int():
			return "用法：mower [行]（不给行 = 所有行）｜mower on|off <行>"
		row = int(t[1])
		if row < 1 or row > _ctx.grid.rows:
			return "行号要 1..%d" % _ctx.grid.rows
	var n := 0
	for e in _ctx.registry.of_kind(GameEnums.KIND_ITEM):
		var m := e as LawnMower
		if m == null or not is_instance_valid(m) or m.is_running:
			continue
		if row != 0 and m.line != row:
			continue
		m.force_start()
		n += 1
	if n == 0:
		return "没有可触发的小推车（可能都已经跑起来了）"
	return "触发 %d 辆小推车%s" % [n, "" if row == 0 else "（第 %d 行）" % row]


## 该行现有的小推车（已移除的不算）。
func _mower_at(row: int) -> LawnMower:
	for e in _ctx.registry.of_kind(GameEnums.KIND_ITEM):
		var m := e as LawnMower
		if m != null and is_instance_valid(m) and not m.is_removed and m.line == row:
			return m
	return null


func _spawn_mower(row: int, active: bool) -> String:
	var existing := _mower_at(row)
	if existing != null:
		if not active:
			return "第 %d 行已有小推车，不能生成 off —— 只能 on（会直接激活现有那辆）" % row
		existing.force_start()
		return "第 %d 行已有小推车 → 已激活" % row
	var m := _battle.call(&"spawn_mower_at", row, active) as LawnMower
	if m == null:
		return "生成失败（小推车预制体没加载到？）"
	return "第 %d 行生成%s小推车" % [row,
		"激活的" if active else "禁止触发的（停着不动，僵尸踩线也不冲）"]


## debug [模式|fps] —— 调试渲染开关（取代原 F3/F4 按键）。
##   模式：off / grid / boxes / sun / spawn / all（或 0..5）
##   fps ：切换左上角帧率显示
## 不带参数 = 报当前模式。
func _cmd_debug(t: PackedStringArray) -> String:
	var overlay: Node = _battle.get("debug_overlay")
	if overlay == null:
		return "本场景没有 DebugOverlay"
	var names: Array[String] = ["off", "grid", "boxes", "sun", "spawn", "plant", "all"]
	if t.size() < 2:
		var cur: int = overlay.mode
		return "当前调试渲染：%s（用法：debug <off|grid|boxes|sun|spawn|all|fps>，或 0..%d）" % [names[cur], names.size() - 1]
	var arg := String(t[1]).to_lower()
	if arg == "fps":
		var hud: Node = _battle.get("hud")
		if hud == null or not hud.has_method("toggle_fps"):
			return "本场景没有 HUD 帧率显示"
		hud.call("toggle_fps")
		return "帧率显示已切换"
	var idx := names.find(arg)
	if idx == -1 and arg.is_valid_int():
		var n := int(arg)
		if n >= 0 and n < names.size():
			idx = n
	if idx == -1:
		return "不认识 %s（off / grid / boxes / sun / spawn / all / fps，或 0..%d）" % [arg, names.size() - 1]
	overlay.set("mode", idx)
	return "调试渲染：%s" % overlay.MODE_NAMES[idx]


## map [stage_id|off] —— 切换地图（换舞台外观/网格，关卡不变），重开战斗生效。
## 不带参数 = 列出可选舞台和当前覆盖。
func _cmd_map(t: PackedStringArray) -> String:
	if t.size() < 2:
		var lines := ["可选舞台："]
		for st in GameData.get_all_stages():
			var mark := "（当前覆盖）" if st.id == GameData.debug_map_override else ""
			lines.append("  %s  %s %s" % [st.id, st.display_name, mark])
		lines.append("用法：map <stage_id> 切换并重开；map off 恢复关卡默认")
		return "\n".join(lines)
	var arg := String(t[1]).to_lower()
	if arg == "off" or arg == "reset":
		GameData.debug_map_override = &""
		return "已清除地图覆盖（重开战斗生效）"
	if GameData.get_stage(arg) == null:
		return "找不到舞台 %s（map 不带参数看列表）" % arg
	GameData.debug_map_override = StringName(arg)
	var battle := _battle
	if battle != null and battle.is_inside_tree():
		var tree := battle.get_tree()
		# 指令栏开着会冻结 SceneTree（freeze_while_open）。重开场景前必须解冻：
		# 本节点随旧场景销毁、close() 不会再跑，新场景会继承 paused=true 整局卡死。
		if _froze_tree and tree.paused:
			tree.paused = false
			_froze_tree = false
		# 帧末再重载：reload_current_scene 会立刻把本节点移出树，
		# 直接调会让 submit 后续的 grab_focus 报 "!is_inside_tree()"。
		tree.call_deferred("reload_current_scene")
		return "切换到舞台 %s（正在重开战斗）" % arg
	return "已设置地图覆盖 %s（重开战斗生效）" % arg


# ------------------------------------------------------------------
# 内部
# ------------------------------------------------------------------
## 代码写输入框（历史 / 提交后清空）：只刷新候选，不当成"玩家手打"
## —— 否则 `_on_line_changed` 会把刚设好的历史指针又重置掉。
func _set_line_text(t: String) -> void:
	if _line == null:
		return
	_syncing_text = true
	_line.text = t
	_line.caret_column = t.length()
	_syncing_text = false
	_cycle_word = ""
	_cycle_start = -1
	_cycle_index = 0
	_refresh_suggestions()


## 把 "summon zombie 3 2" / "summon zombie_cone 3 2" 拆成 id + 数字列表。
## 数字之外的那个 token 当 id；没给就留空，由各条指令决定默认值。
func _parse_id_and_numbers(t: PackedStringArray) -> Dictionary:
	var nums: Array[int] = []
	var id: StringName = &""
	for i in range(1, t.size()):
		var tok := String(t[i])
		if tok.is_valid_int():
			nums.append(int(tok))
		else:
			id = StringName(tok)
	return {"id": id, "nums": nums}


## "zombie" / "zombies" 是类型占位词，不是 id；空着也按普通僵尸算。
func _zombie_id(id: StringName) -> StringName:
	if id == &"" or id == &"zombie" or id == &"zombies":
		return &"zombie_basic"
	return id


func _default_plant_id() -> StringName:
	if _battle == null:
		return &""
	if _battle.seed_id != &"":
		return _battle.seed_id
	if _battle.picked.size() > 0:
		return _battle.picked[0]
	return &""


func _kill_kind(kind: StringName) -> int:
	var n := 0
	for e in _ctx.registry.of_kind(kind):
		if e == null or not is_instance_valid(e):
			continue
		if not (e is CharacterBase):
			continue
		var c := e as CharacterBase
		if c.is_targetable():
			c.begin_death()
			n += 1
	return n


func _kill_at(cell: Vector2i) -> int:
	var n := 0
	var p := _ctx.board.plant_at(cell)
	if p != null and is_instance_valid(p) and p.is_targetable():
		p.begin_death()
		n += 1
	for e in _ctx.registry.of_kind(GameEnums.KIND_ZOMBIE):
		if e == null or not is_instance_valid(e):
			continue
		var z := e as ZombieBase
		if z == null or not z.is_targetable():
			continue
		if _ctx.grid.cell_at(z.global_position) == cell:
			z.begin_death()
			n += 1
	return n


## 铲除弧线 / 铲尖朝向实时调参：不改数据表，直接覆盖下一次挥铲用的角度。
##   shovel <角度>                弧线扫过的 n°
##   shovel blade <朝向> <转多少>  铲尖朝向（0 = 铲尖朝上、顺时针为正）
func _cmd_shovel(t: PackedStringArray) -> String:
	if t.size() >= 2 and String(t[1]) == "blade":
		return _cmd_shovel_blade(t)
	if t.size() < 2:
		return "铲除弧线 %.0f°／铲尖朝向 %.0f° 自转 %.0f°（实时覆盖：%s；shovel <角度>，shovel blade <朝向> <转多少>，0 = 跟随表）" % [
			ShovelSwing.effective_arc_deg(),
			ShovelSwing.effective_blade_deg(),
			ShovelSwing.effective_blade_spin_deg(),
			"关闭" if is_zero_approx(ShovelSwing.arc_override_deg) else "开启"]
	var deg: float = clampf(String(t[1]).to_float(), -360.0, 360.0)
	ShovelSwing.arc_override_deg = deg
	if is_zero_approx(deg):
		return "铲除弧线恢复数据表默认值 %.0f°" % ShovelSwing.effective_arc_deg()
	return "铲除弧线改成 %.0f°（下一铲生效；调好写回 tuning_all.gd）" % deg


## 铲尖朝向 + 一次挥铲里再转多少（0 = 跟随表）。
func _cmd_shovel_blade(t: PackedStringArray) -> String:
	if t.size() < 4:
		return "铲尖朝向 %.0f°／自转 %.0f°（shovel blade <朝向> <转多少>，0 = 跟随表）" % [
			ShovelSwing.effective_blade_deg(),
			ShovelSwing.effective_blade_spin_deg()]
	ShovelSwing.blade_start_override_deg = clampf(String(t[2]).to_float(), -360.0, 360.0)
	ShovelSwing.blade_spin_override_deg = clampf(String(t[3]).to_float(), -360.0, 360.0)
	var deg: float = ShovelSwing.effective_blade_deg()
	var spin: float = ShovelSwing.effective_blade_spin_deg()
	if is_zero_approx(ShovelSwing.blade_start_override_deg) \
			and is_zero_approx(ShovelSwing.blade_spin_override_deg):
		return "铲尖朝向恢复数据表默认值（%.0f°／自转 %.0f°）" % [deg, spin]
	return "铲尖朝向 %.0f°／自转 %.0f°（下一铲生效；调好写回 tuning_all.gd）" % [deg, spin]


func _help_text() -> String:
	return "give sun|food N | cd | summon zombie 列 行 | spawn zombie 行 | spawn food | spawn sun [数量] | planting 植物id 列 行 | kill all|plants|zombies|列 行 | slow 类型 倍率 [秒] [行] | mower [行] | mower on|off 行 | debug off|grid|boxes|sun|spawn|all|fps | map [stage_id|off] | clear | pause | shovel [角度] | shovel blade 朝向 转多少"


# ------------------------------------------------------------------
# 补全（Tab / ↑↓）：MC 那种"边打边列候选"
# ------------------------------------------------------------------

## 光标所在的词：{start, end, word, before}
func _word_at(text: String, caret: int) -> Dictionary:
	var caret_pos: int = clampi(caret, 0, text.length())
	var start := caret_pos
	while start > 0 and text[start - 1] != " ":
		start -= 1
	var end := caret_pos
	while end < text.length() and text[end] != " ":
		end += 1
	return {
		"start": start,
		"end": end,
		"word": text.substr(start, end - start),
		"before": text.substr(0, start).strip_edges(),
	}


## 按前缀从候选池里挑（大小写不敏感）。
func _matches_for(before: String, word: String) -> Array[String]:
	var out: Array[String] = []
	var lower := word.to_lower()
	for c in _completion_pool(before):
		if lower == "" or c.to_lower().begins_with(lower):
			out.append(c)
	return out


## 当前该补什么：第一个词补指令名；第二个词按上一条指令补参数。
func _completion_pool(before: String) -> Array[String]:
	var out: Array[String] = []
	if before == "":
		out.assign(COMMANDS)
		return out
	var parts := _tokenize(before)
	if parts.size() != 1:
		return out
	match String(parts[0]).to_lower():
		"give":
			out.assign(["sun", "food"])
		"summon", "spawn":
			if String(parts[0]).to_lower() == "spawn":
				out.assign(["zombie", "food", "sun"])
			for d in GameData.get_all_zombies():
				out.append(String(d.id))
		"mower":
			out.assign(["on", "off"])
		"plant", "planting":
			for d in GameData.get_all_plants():
				out.append(String(d.id))
		"kill":
			out.assign(["all", "plants", "zombies"])
		"slow", "speed":
			out.assign(["zombie", "plant", "all"])
	return out


## 单次补全（纯函数，测试用）：返回 {"text","caret","matches"}，没得补返回 {}。
func complete_text(text: String, caret: int) -> Dictionary:
	var info := _word_at(text, caret)
	var matches := _matches_for(info["before"], info["word"])
	if matches.is_empty():
		return {}
	var pick := matches[0]
	var idx := matches.find(info["word"])
	if idx >= 0:
		pick = matches[(idx + 1) % matches.size()]
	return {
		"text": text.substr(0, int(info["start"])) + pick + text.substr(int(info["end"])),
		"caret": int(info["start"]) + pick.length(),
		"matches": matches,
	}


## Tab：补全并**在同一位置轮换候选**（MC 的手感）。
func complete_current_word() -> void:
	if _line == null:
		return
	var text := _line.text
	var info := _word_at(text, _line.caret_column)
	var start: int = info["start"]
	# 第一次按 Tab 记住原始词；之后起点没变就继续用原来的前缀轮换
	if _cycle_start != start:
		_cycle_word = info["word"]
		_cycle_start = start
		_cycle_index = 0
	var matches := _matches_for(info["before"], _cycle_word)
	if matches.is_empty():
		return
	var pick: String = matches[_cycle_index % matches.size()]
	_cycle_index = (_cycle_index + 1) % matches.size()
	# 写 text 时挡住 `_on_line_changed`，否则它会清掉刚记下的前缀和轮换下标
	# （表现就是"Tab 只补第一项，再按不动"）
	_syncing_text = true
	_line.text = text.substr(0, start) + pick + text.substr(int(info["end"]))
	_line.caret_column = start + pick.length()
	_syncing_text = false
	_refresh_suggestions(_cycle_word)


## 刷新输入框上方的候选列表；没有候选就藏起来。
## anchor 为空时用光标所在词做前缀。
## 显示的这批项**存进 `_suggest_matches`**：鼠标点第 N 项就按这个数组取，
## 不能点的时候再按前缀重算（Tab 之后前缀变了，重算会得到另一批）。
func _refresh_suggestions(anchor: String = "") -> void:
	if _suggest == null or _suggest_box == null or _line == null:
		return
	var info := _word_at(_line.text, _line.caret_column)
	var word := anchor if anchor != "" else String(info["word"])
	var matches := _matches_for(info["before"], word)
	_suggest.clear()
	_suggest_matches = matches
	if matches.is_empty():
		_suggest_box.visible = false
		return
	for m in matches:
		_suggest.add_item(m)
	_suggest.select(_cycle_index % matches.size())
	_suggest_box.visible = true


## 鼠标点候选：**立刻**把点中的那一项写进输入框（Tab 那种轮换才需要按多次）。
func pick_suggestion(index: int) -> void:
	if _line == null or index < 0 or index >= _suggest_matches.size():
		return
	var info := _word_at(_line.text, _line.caret_column)
	var start: int = info["start"]
	var pick := _suggest_matches[index]
	_syncing_text = true
	_line.text = _line.text.substr(0, start) + pick + _line.text.substr(int(info["end"]))
	_line.caret_column = start + pick.length()
	_syncing_text = false
	# 轮换下标记在点中的这一项上（之后按 Tab 从它往后转）
	_cycle_word = ""
	_cycle_start = -1
	_cycle_index = index
	# 焦点还给输入框：鼠标点在列表上是"补全"，不是"换个地方打字"
	_line.grab_focus()
	call_deferred("_deferred_focus_input")
	_refresh_suggestions()


## 延迟把焦点交回输入框：**必须再自检一次**。
## 重开场景的指令（map …）和这个延迟调用排在同一个帧末队列里，
## 重载先执行 → 输入框已经出树；直接 call_deferred("grab_focus")
## 会报 "grab_focus: Condition !is_inside_tree() is true"。
func _deferred_focus_input() -> void:
	if not is_inside_tree():
		return
	if _line != null and is_instance_valid(_line) and _line.is_inside_tree():
		_line.grab_focus()


## 鼠标点在候选列表上：按下即补全（不等 release，也不依赖 ItemList 自己的点击状态机）。
func _on_suggest_gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
		return
	var index := _suggest.get_item_at_position(mb.position)
	if index < 0:
		return
	pick_suggestion(index)
	_suggest.accept_event()


## ↑↓ 在候选里挪一格（改的是轮换下标，Tab 时才真正写进输入框）。
func _move_suggestion(delta: int) -> void:
	if _suggest == null or _suggest_box == null or not _suggest_box.visible:
		return
	var n := _suggest.item_count
	if n <= 0:
		return
	_cycle_index = posmod(_cycle_index + delta, n)
	_suggest.select(_cycle_index)


# ------------------------------------------------------------------
# UI
# ------------------------------------------------------------------

func _build_ui() -> void:
	var box := PanelContainer.new()
	box.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	box.offset_left = 16.0
	box.offset_right = -16.0
	box.offset_top = -196.0
	box.offset_bottom = -16.0
	box.mouse_filter = Control.MOUSE_FILTER_STOP

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.07, 0.9)
	style.border_color = Color(0.35, 0.8, 0.55, 0.9)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(8.0)
	box.add_theme_stylebox_override("panel", style)
	add_child(box)

	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 4)
	box.add_child(rows)

	# 消息区用 TextEdit（只读）：能选中、能 Ctrl+C / 右键复制 —— Label 做不到。
	_log = TextEdit.new()
	_log.editable = false
	_log.context_menu_enabled = true
	_log.selecting_enabled = true
	_log.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.add_theme_font_size_override("font_size", 13)
	_log.mouse_filter = Control.MOUSE_FILTER_STOP
	rows.add_child(_log)

	# 候选列表（MC 那种"输入框上方一条"）：默认隐藏，有候选才出现
	_suggest_box = PanelContainer.new()
	var sstyle := StyleBoxFlat.new()
	sstyle.bg_color = Color(0.03, 0.03, 0.05, 0.95)
	sstyle.border_color = Color(0.3, 0.7, 0.5, 0.8)
	sstyle.set_border_width_all(1)
	sstyle.set_content_margin_all(4.0)
	_suggest_box.add_theme_stylebox_override("panel", sstyle)
	_suggest_box.visible = false
	rows.add_child(_suggest_box)

	_suggest = ItemList.new()
	_suggest.custom_minimum_size = Vector2(0.0, 92.0)
	_suggest.add_theme_font_size_override("font_size", 13)
	# 候选要能**接鼠标**（点一下就补全），但不能抢走输入框的键盘焦点
	_suggest.mouse_filter = Control.MOUSE_FILTER_STOP
	_suggest.focus_mode = Control.FOCUS_NONE
	# 自己处理"按下"而不是用 ItemList.item_clicked：
	# item_clicked 要 press/release 落在同一项上，中间任何一次鼠标移动都会把它废掉；
	# 这里按下即补全，既符合"点一下就好"，也不受鼠标抖动影响。
	_suggest.gui_input.connect(_on_suggest_gui_input)
	_suggest_box.add_child(_suggest)

	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 6)
	rows.add_child(line)

	var prompt := Label.new()
	prompt.text = ">"
	prompt.add_theme_font_size_override("font_size", 14)
	line.add_child(prompt)

	_line = LineEdit.new()
	_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_line.custom_minimum_size = Vector2(0.0, 30.0)
	_line.placeholder_text = "give sun 500   spawn zombie 3   kill all   （Tab/点击补全 · ↑↓ 翻历史 · Ctrl+T 关闭）"
	_line.add_theme_font_size_override("font_size", 14)
	_line.text_submitted.connect(_on_submitted)
	_line.text_changed.connect(_on_line_changed)
	_line.gui_input.connect(_on_input_gui)
	line.add_child(_line)

	_refresh_log()


func _on_submitted(text: String) -> void:
	submit(text)


func _on_line_changed(_text: String) -> void:
	# 手打改字：退出"翻历史"状态（下一次 ↑ 还是从最新一条开始），重算候选
	if not _syncing_text:
		_history_index = -1
	_cycle_word = ""
	_cycle_start = -1
	_cycle_index = 0
	_refresh_suggestions()


func _on_input_gui(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_TAB:
			complete_current_word()
			_line.accept_event()
		KEY_UP:
			_on_arrow(-1, key.ctrl_pressed)
			_line.accept_event()
		KEY_DOWN:
			_on_arrow(1, key.ctrl_pressed)
			_line.accept_event()


## ↑↓ 的两套语义（同一组键，靠 Ctrl 区分）：
##   裸 ↑↓   = 翻历史指令（以撒 / shell），没有历史时退回挪候选，旧手感不丢；
##   Ctrl+↑↓ = 只在候选列表里挪（Tab 才写进输入框）。
func _on_arrow(delta: int, with_ctrl: bool) -> void:
	if with_ctrl or _history.is_empty():
		_move_suggestion(delta)
		return
	history_move(delta)


func _push_log(msg: String) -> void:
	if msg == "":
		return
	_lines.append(msg)
	while _lines.size() > LOG_MAX:
		_lines.pop_front()
	_refresh_log()


func _refresh_log() -> void:
	if _log == null:
		return
	_log.text = "\n".join(_lines)
	# 滚到最底（TextEdit 自己会夹紧范围）
	_log.scroll_vertical = 1 << 20
