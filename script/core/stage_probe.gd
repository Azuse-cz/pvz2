class_name StageProbe
extends RefCounted

## 固定容量分段计时（R4 T29 / T32）。
##
## 为什么要单独一套：`PerfProbe` 是**按名字**累计（`Dictionary` + `String` 键），
## 适合"每帧一次"的粗粒度阶段；而 `push()` / `move.tick()` 是**每单位每 tick**，
## 在里面拼字符串、建字典本身就会改变被测对象的成本。
##
## 这里全部用整数槽位 + `PackedInt64Array`：
##   - 热路径只有 `if enabled:` + 两次 `Time.get_ticks_usec()` + 一次整数累加；
##   - 不分配、不查表、不产生 String；
##   - 关闭时每个计时点是**一次 static bool 读**。
##
## 口径：
## - **包含式**：父段含子段，报告里禁止相加；
## - 计时器自身开销 = 同结构的空段（`NOOP`）读数，报告里要给出来并从其它段扣除；
## - `report()` 只在探针场景里调用，不在生产路径。

## 槽位定义（push 段 0–9 / move 段 10–23 / NOOP 校准 31）
const P_LOOKUP := 0        ## UnitRef 获取（字典查找或直接引用）
const P_GATE := 1          ## 入口守卫：valid / host / z_index / 变体 key / 状态比较
const P_FRAME := 2         ## 帧区间与帧号换算（Array 拆包 / 取模 / 钳位）
const P_BIND := 3          ## mm / idx 取用与换槽检查
const P_XF := 4            ## Transform2D 组装
const P_SET_XF := 5        ## set_instance_transform_2d
const P_CUSTOM_DIFF := 6   ## tint/frame 比较（要不要写 custom）
const P_SET_CUSTOM := 7    ## set_instance_custom_data
const P_TOTAL := 8         ## push 整体（含上面全部）

const M_ENTRY := 10        ## move 入口：击退 / moving 判断
const M_BOOST := 11        ## off-lawn boost + _sync_visual_boost
const M_ANIM := 12         ## 动画名变化检测 / 重新标定
const M_GROUND := 13       ## 地面差值采样（读 Ground.position）
const M_CAL := 14          ## 步幅标定累计
const M_WRITE := 15        ## global_position 写入
const M_SPEED := 16        ## actual_speed 平滑
const M_GRID := 17         ## 格位同步（cell_at / set_grid_pos）
const M_HOME := 18         ## 失败线判断
const M_TOTAL := 19        ## move 整体

const NOOP := 31           ## 校准用的空段

const SLOTS := 32

static var enabled: bool = false
## move 的分段单独开关：push 和 move 通常不一起测（会互相放大计时开销）。
static var move_enabled: bool = false

static var _us: PackedInt64Array = PackedInt64Array()
static var _calls: PackedInt64Array = PackedInt64Array()
static var _ready_flag: bool = false

const _NAMES := [
	"push 记录获取", "push 入口守卫", "push 帧号换算", "push 绑定取用",
	"push Transform 组装", "push set_transform", "push custom 比较", "push set_custom",
	"push 合计",
	"", "",
	"move 入口", "move boost", "move 动画名", "move 地面采样", "move 标定",
	"move 位置写入", "move 速度平滑", "move 格位同步", "move 失败线", "move 合计",
]


static func reset() -> void:
	if _us.size() != SLOTS:
		_us.resize(SLOTS)
		_calls.resize(SLOTS)
	for i in SLOTS:
		_us[i] = 0
		_calls[i] = 0
	_ready_flag = true


static func add(slot: int, usec: int) -> void:
	# 防御：任何调用方在 `reset()` 之前写入都不会越界（只在探针环境生效）。
	if _us.size() != SLOTS:
		reset()
	_us[slot] = _us[slot] + usec
	_calls[slot] = _calls[slot] + 1


## 校准：**复刻一个真实计时点的完整形态**（两次 `Time.get_ticks_usec()` +
## `if enabled` + 一次 `add()`），然后什么也不做。
##
## 为什么不能只量"两次数组写"：真实计时点的开销 90% 来自取时与 static 调用，
## 只量数组写会把校准值算小一个数量级，扣完还剩下"莫须有"的段成本。
static func noop_cost_ns(iterations: int) -> float:
	# 只保证容量，**不清零**：调用方通常先累计完真实段再取校准值。
	if _us.size() != SLOTS:
		reset()
	var t0 := Time.get_ticks_usec()
	for i in iterations:
		if enabled:
			pass
		var a := Time.get_ticks_usec()
		var b := Time.get_ticks_usec()
		add(NOOP, b - a)
	return float(Time.get_ticks_usec() - t0) * 1000.0 / float(iterations)


## {slot: [usec, calls]}，含名称。只在探针里调用。
static func report() -> Array:
	var out: Array = []
	for i in 21:
		if i >= _NAMES.size():
			break
		var name: String = _NAMES[i]
		if name == "":
			continue
		out.append([name, _us[i], _calls[i]])
	return out


## 某段的单次成本（µs）。`calls` 为 0 时返回 0。
static func per_call(slot: int) -> float:
	var c: int = _calls[slot]
	if c <= 0:
		return 0.0
	return float(_us[slot]) / float(c)
