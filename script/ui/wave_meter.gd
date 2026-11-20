class_name WaveMeter
extends Node2D

## 波次进度条（独立场景 `scenes/ui/wave_meter.tscn`）。
##
## 参考 gdx `LevelProgressBar` + PvZ2 的关卡 json 规则：
##   - 关卡数据 `flag_wave_interval` 定义"每几波算一个大波" → 决定插几面旗；
##   - 旗子在条上**按大波数量等分**；
##   - 僵尸头从右往左走，**走到哪个旗位，那面旗才从条下升起来**；没走到的旗不出现。
##
## 场景结构（**全部是可编辑节点，运行时不拼装**）：
##   Frame             底框 progress_meter.png
##   FillClip          Control + clip_contents：内腔裁切框（填充不会溢出去）
##   FillClip/Fill     填充条（从僵尸头铺到右端，超出被裁）
##   Flags             旗位容器：Flag1..Flag6 是 `WaveMeterFlag` 节点，
##                     每面旗自带 Pole/Banner 两个 Sprite2D —— 位置、贴图、
##                     升幅都在编辑器里调；`progress` 是这面旗在条上的位置（0..1）
##   Head              僵尸头标记
##
## 用法（HUD 侧）：`setup(ctx, level)` → `set_active(true)` → 每帧 `tick(delta)`。

## 内腔尺寸（像素）：填充条与僵尸头的活动范围（量自 progress_meter.png：x19..527 / y16..50）。
const INNER_SIZE := Vector2(508.0, 34.0)
const INNER_LEFT := 19.0
const INNER_TOP := 16.0
## 僵尸头在框内的横向留边（头比条高，留边保证头始终留在条框里）。
const HEAD_INSET := 18.0
## 僵尸头走一格的时长。
const HEAD_MOVE_TIME := 0.5
## 僵尸头的吸附阈值（像素）：差值进到这个范围内就直接落到目标位。
## **必须真的落位**，不能"剩半像素就不动了"——最后一格旗在 progress = 1.0，
## 差 0.5px 就是差 ≈0.001 进度，旗子会永远升不起来（见 tick 里的说明）。
const HEAD_SNAP_EPS := 0.5
## 旗子的两个高度（**条空间** y，按作者约定的 66 → 0）：
##   没被碰到 = 66（沉在条下）；被碰到上浮到 0（立在条上沿）。
const FLAG_DOWN_Y := 66.0
const FLAG_RAISED_Y := 0.0

@onready var _fill: Sprite2D = $FillClip/Fill
@onready var _head: Sprite2D = $Head
@onready var _flags_root: Node2D = $Flags

var _ctx: BattleContext = null
var _level: LevelDefinition = null
## 场景里作者摆好的旗位（**第一个当模板**：摆一个就能跑，摆多个则优先复用）。
var _authored: Array[WaveMeterFlag] = []
## 代码按需复制出来的旗位（不足时复制模板），重开/换关时回收。
var _runtime_flags: Array[WaveMeterFlag] = []
## 本局真正启用的旗位（= 大波数），同样按 progress 升序。
var _active: Array[WaveMeterFlag] = []
## 僵尸头在 FillClip 里的局部 x（0 = 内腔左端，INNER_SIZE.x = 右端）。
var _head_x: float = 0.0
var _armed: bool = false


func _ready() -> void:
	_collect_slots()
	reset_meter()


## 绑定数据源（HUD 在 setup 时调用；不发信号，只被 push 数据）。
func setup(ctx: BattleContext, level: LevelDefinition) -> void:
	_ctx = ctx
	_level = level


## 显示/隐藏。显示时重置进度（开打、重开都走这里）。
func set_active(value: bool) -> void:
	visible = value
	if value:
		reset_meter()


## 复位：所有旗子藏回条下、僵尸头回到最右端。
func reset_meter() -> void:
	_armed = false
	_active.clear()
	_head_x = INNER_SIZE.x
	if is_node_ready() and _head != null:
		_head.position = Vector2(INNER_LEFT + _head_x, INNER_TOP + INNER_SIZE.y * 0.5)
	_free_runtime_flags()
	for slot in _authored:
		if is_instance_valid(slot):
			slot.reset_flag()


## 本局启用的旗数（= 大波数）。测试 / 调试用。
func active_flag_count() -> int:
	return _active.size()


## 场景里作者摆的旗位总数（不含代码复制的）。测试 / 调试用。
func flag_slot_count() -> int:
	return _authored.size()


## 每帧推进：僵尸头平滑 + 填充条跟随 + 走到旗位升旗。
func tick(delta: float) -> void:
	if not visible or _ctx == null or _level == null or not is_node_ready():
		return
	var total: int = _level.wave_count
	if total <= 0:
		return
	var done: int = clampi(_level.wave_number_for_spawn(_ctx.wave_index), 0, total)
	if not _armed:
		_armed = true
		_arm_flags(total)
		_head_x = INNER_SIZE.x

	# 僵尸头：按固定时长走完本次差值（不会瞬移）。
	# 注意**最后一段必须吸附到目标位**：步长按剩余距离成比例缩小，是个渐近过程，
	# 永远差一点到不了终点；旧写法 `if absf(dist) > 0.5` 会在距终点 0.48~0.5px 处
	# 直接停住，`_progress_at_x` 只能给出 0.9989 左右，比最后一格旗的 1.0 差 0.001，
	# 于是最后一面旗永远不升（用户实测）。这里改成"近了就落到目标"。
	var target: float = _x_at(float(done) / float(total))
	var dist := target - _head_x
	if absf(dist) <= HEAD_SNAP_EPS:
		_head_x = target
	else:
		var step: float = (absf(dist) / HEAD_MOVE_TIME) * delta
		_head_x += signf(dist) * minf(step, absf(dist))
	_head.position = Vector2(INNER_LEFT + _head_x, INNER_TOP + INNER_SIZE.y * 0.5)

	# 填充条：从僵尸头铺到内腔右端，超出的部分由 FillClip 裁掉（不怕超格）
	var w: float = maxf(0.0, INNER_SIZE.x - _head_x)
	_fill.visible = w > 0.5
	_fill.position = Vector2(_head_x, 0.0)
	_fill.scale = Vector2(w / maxf(1.0, float(_fill.texture.get_width())), 1.0)

	# 升旗：僵尸头**走到旗位**才升起来（没走到时旗子在条上不出现）
	var head_progress: float = _progress_at_x(_head_x)
	for flag in _active:
		if not is_instance_valid(flag) or flag.is_raised():
			continue
		if head_progress >= flag.progress - 0.001:
			flag.raise_flag()


# ------------------------------------------------------------------
# 旗位选择
# ------------------------------------------------------------------

func _collect_slots() -> void:
	_authored.clear()
	for c in _flags_root.get_children():
		if c is WaveMeterFlag:
			_authored.append(c as WaveMeterFlag)


## 回收代码复制出来的旗（作者摆的那些保留，只复位）。
func _free_runtime_flags() -> void:
	for f in _runtime_flags:
		if is_instance_valid(f):
			f.queue_free()
	_runtime_flags.clear()


## 本局启用哪几面旗：**大波数 N 完全由关卡数据算出来**（波次不是固定的），
## 旗位按 N 等分：第 k 面在 progress = k/N 处。
## 场景里只摆一个模板也能跑：不够就 `duplicate()` 补，够了就复用作者摆的。
func _arm_flags(total: int) -> void:
	_active.clear()
	_free_runtime_flags()
	for slot in _authored:
		if is_instance_valid(slot):
			slot.reset_flag()
	var need: int = _flag_wave_indices(total).size()
	if need <= 0:
		return
	var proto: WaveMeterFlag = _authored[0] if not _authored.is_empty() else null
	var flags: Array[WaveMeterFlag] = []
	for i in need:
		var f: WaveMeterFlag = null
		if i < _authored.size():
			f = _authored[i]
		elif proto != null:
			f = proto.duplicate() as WaveMeterFlag
			if f == null:
				continue
			_flags_root.add_child(f)
			_runtime_flags.append(f)
		if f == null:
			continue
		# 位置与进度全部由代码算（等分），场景里摆的 x 只是编辑器预览。
		f.progress = float(i + 1) / float(need)
		f.down_y = FLAG_DOWN_Y
		f.raised_y = FLAG_RAISED_Y
		f.position = Vector2(INNER_LEFT + _x_at(f.progress), f.down_y)
		f.reset_flag()
		flags.append(f)
	_active.assign(flags)
	if _active.size() < need:
		push_warning("WaveMeter: 旗位不足（需要 %d 面，实际只排了 %d 面；检查 Flags 下有没有旗位模板）"
			% [need, _active.size()])


## 由 `flag_wave_interval` 推"大波"下标（0 基）。
## 计算只在 `LevelDefinition.compute_flag_wave_numbers()` 维护一份，
## 旗帜僵尸模块用的是同一个函数，避免 HUD 和玩法对不上。
func _flag_wave_indices(total: int) -> Array[int]:
	var out: Array[int] = []
	var every: int = 0 if _level == null else _level.flag_wave_interval
	for n: int in LevelDefinition.compute_flag_wave_numbers(total, every):
		out.append(n - 1)
	return out


# ------------------------------------------------------------------
# 坐标换算
# ------------------------------------------------------------------

## 进度 0..1 → 僵尸头中心在条框里的 x（从右往左走，两端各留 HEAD_INSET）。
func _x_at(progress: float) -> float:
	var p: float = clampf(progress, 0.0, 1.0)
	return (INNER_SIZE.x - HEAD_INSET) - p * (INNER_SIZE.x - HEAD_INSET * 2.0)


## 反过来：条框里的 x → 进度（升旗判定用，必须与 `_x_at` 同一套留边）。
func _progress_at_x(x: float) -> float:
	var span: float = INNER_SIZE.x - HEAD_INSET * 2.0
	if span <= 0.0:
		return 0.0
	return clampf(((INNER_SIZE.x - HEAD_INSET) - x) / span, 0.0, 1.0)
