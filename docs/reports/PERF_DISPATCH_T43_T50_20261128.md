# 集中调度 / 数据导向批处理 · T43–T50 一次性执行报告（2026-11-28）

> 任务包：`pvz2_dispatch_t43_t50_one_shot`。本轮连续执行 T43 → T50，全部结论都落到代码/测量。
> 工作区：`D:\godot\工程\pvz2同人gpu动画版`，HEAD `936467ae3316110504ffa948d58bce3caf24d18b`（`main`）。
> **Git 写操作 = NONE**（无 add / commit / push / stash / checkout / switch / reset / clean，无分支/tag 变更）。
> 基线依据：`docs/reports/PERF_DISPATCH_T40_T42_20261128.md`（T40 bare tick 1000 档 `36.677 ms`）。

---

## 0. 最终结论：**PARTIAL GO**

| 实验层 | 结论 | 处置 |
|---|---|---|
| T43 编译执行记录（`_run_order`） | `KEEP` | 生产默认；语义等价、稳定性见 §4 |
| T44 操作码 + 类型化直调（typed dispatch） | **`NO-GO`** | 实测 **+9~13%**，代码已删除 |
| T45 phase-major | **`NO-GO / NOT IMPLEMENTED`** | 只保留架构决策 |
| T46 Move 字段选型 | `DONE` | 见 §6 |
| T47 Move PackedArray 后端 | **`NO-GO`** | 实测 **+11~17%**，`MoveComponent` 已精确还原为 HEAD 版本，`MoveDataStore` 已删除 |
| T48 语义回归 | `PASS` | 无新增失败（§8） |
| T49 性能验收 | `PARTIAL` | 同配置 A/B：1000 档 **−4.71%**（7 次重建）；跨运行对比 −1.8%（噪声内） |

**保留的唯一生产改动**：`EntityBase` 在组件登记时编译 `_run_order`（`_tick_order` 的有序子序列，
只去掉四个空 tick 组件），tick 热路径遍历它而不是 `_tick_order`。
改动量约 20 行 + 注释，回退只需删 `_run_order` 与分支。

---

## 1. 开工状态

| 项 | 实测（2026-11-28 13:00） |
|---|---|
| `git rev-parse HEAD` | `936467ae3316110504ffa948d58bce3caf24d18b` |
| `git branch --show-current` | `main` |
| 开工时未提交改动（**全部原样保留**） | `.agents/skills/test/SKILL.md`、`AGENTS.md`、`docs/reports/DESIGN_PATH_SKILL_CLASSIFICATION_OWNERSHIP_20261128.md`、`docs/接手文档.md` |
| 上一阶段本轮新增加（未提交） | `script/core/perf_probe.gd`、`component_base.gd`、`entity_base.gd`、`state_chart.gd`、`tools/_perf_dispatch_profile.*`、T40–T42 报告 |

**T40–T42 报告的算术勘误（任务包 §1.1）**

- 表 4.2 逐项相加：`17.456 + 10.344 + 0.321 + 0.317 + 0.276 + 0.243 + 0.056 = 29.013 ms`；
- 表 4.3 写的 `29.95` 是**笔误**，应为 `29.01`（占比 80.2%，不是 83%）；
- "其它五个组件合计 1.16 ms" 表述有误：实际是**四个空 tick 组件**（health/armor/attack/damage_stage
  = `1.157 ms`），`produce` 另计 `0.056 ms`；
- 原始测量数据未改动，本节只修正报告口径（`RESOLVED: 笔误`）。

---

## 2. T43 — 编译执行记录（`_run_order`）

### 2.1 结构

```gdscript
// EntityBase
var _tick_order: Array[ComponentBase]   // 原有：预制体组件顺序（完整）
var _run_order: Array[ComponentBase]    // 新增：有序子序列，只含"真正覆写 tick"的组件

func _register_component(c):           // bind 时调用一次
    ...
    _tick_order.append(c)
    if _component_ticks(c):            // 白名单排除 Health/Armor/Attack/DamageStage
        _run_order.append(c)
```

- **不是第二份状态**：只存组件实例引用，`enabled` 执行时实时读，不缓存任何 gameplay 字段。
- **不复制 EntityRegistry**：实体身份/生命周期仍由 `_all` / `_by_kind` / `_by_line` 负责。
- **热路径**：`for c in _run_order: if c.enabled: c.tick(delta)` —— 不查类型、不建 Dictionary。
- **生命周期**：随实体整棵出树；没有单独销毁组件的路径，无需额外回收代码。

### 2.2 等价性验证（`tools/_perf_dispatch_ab.tscn`）

`_run_order` 必须是 `_tick_order` 的**有序子序列**（同一实例、相对顺序不变），被省略的只能是四个空 tick 组件：

```
[zombie_basic]        plant sunflower[health,visual,buff,produce] -> run[visual,buff,produce]
                      zombie [health,visual,buff,armor,move,attack,damage_stage] -> run[visual,buff,move]
[zombie_newspaper]    zombie -> run[visual,buff,move]
[zombie_cone]         zombie -> run[visual,buff,move]
对照：实体=141 不一致=0 -> PASS
```

空 tick 组件现场复核：`grep '^func tick' script/components script/framework` 只命中
`visual / move / buff / produce / emit(fire) / punch`；`health / armor / attack / damage_stage` 无覆写。
**未知组件一律进执行记录**（通用 `c.tick()`），将来新增组件不会被误跳过。

---

## 3. T44 — Entity-major typed dispatch：**NO-GO**

### 3.1 先实现，再测量

实现过两种快路径（同一切换开关，便于 A/B）：

1. **typed**：`_plan_ops: PackedInt32Array` + `_plan_refs`，`match` 操作码 + `(c as VisualComponent).tick()`；
2. **compact**：只遍历 `_run_order`，仍走通用 `c.tick()`。

### 3.2 A/B（5 次重建，模式顺序轮换，同机同负载，探针关闭）

| 档 | generic avg (p50/std) | typed avg | typed Δ | compact avg | compact Δ |
|---:|---:|---:|---:|---:|---:|
| 100 | 4.301 (4.322/0.287) | 4.810 | **+11.83%** | 4.214 | −2.04% |
| 300 | 12.847 (12.546/0.664) | 14.028 | **+9.19%** | 12.032 | −6.34% |
| 500 | 19.906 (19.600/0.626) | 21.889 | **+9.96%** | 18.803 | −5.54% |
| 1000 | 39.225 (39.337/0.577) | 43.377 | **+10.59%** | 36.945 | **−5.81%** |

结论：

- **typed dispatch 稳定慢 9–13%**。原因：GDScript 里 `match` + 安全强制转换的成本高于
  Godot 自身的动态方法派发；被省掉的空 tick 虚调用只有约 `0.24 µs/次`。
  （试过把 `PackedInt32Array` 局部赋值去掉——那是值语义拷贝——只回收了约 1%，结论不变。）
- **compact 才有收益**：只减少"没有 tick 的组件"的调度次数，不动派发方式。
- 因此 typed 实现**已删除**，生产只保留 compact。

> 口径：这轮 A/B 的 generic 绝对值（39.2 ms）比 T40（36.7 ms）高，是探针场景搭建方式与运行漂移
> 造成的；**只用于同进程内相对比较**（同一次 setup 交替切换模式）。

---

## 4. T49 前的最终 A/B（7 次重建，终态代码）

| 档 | generic avg (p50/std) | compact avg (p50/std) | Δavg | Δp50 |
|---:|---:|---:|---:|---:|
| 100 | 3.862 (3.838/0.086) | 3.759 (3.719/0.133) | **−2.66%** | −3.10% |
| 300 | 11.373 (11.319/0.288) | 11.092 (11.003/0.268) | **−2.47%** | −2.79% |
| 500 | 19.084 (18.988/0.214) | 18.345 (18.215/0.299) | **−3.87%** | −4.07% |
| 1000 | 37.611 (37.704/0.230) | 35.841 (35.938/0.257) | **−4.71%** | −4.69% |

两次独立 A/B 的方向一致（1000 档 −4.7% 与 −5.8%），收益随档位增大而增大，符合"省的是每单位固定分发"。
**7 次重建的终版数据取了更保守的 −4.71%。**

---

## 5. T45 — phase-major：NO-GO（不实现）

T41 已给出 6 个具体反例，全部是现有游戏语义，不是并发顾虑：

1. `Move` 必须读本实体 `Visual` **本 tick** 推进后的 `Ground/ground_swatch` 位置（否则位移滞后一帧）；
2. `Visual` 在 `Buff` 之前运行、读到递减前的倍率；状态机之后读递减后的倍率（冰冻到期那一帧会变）；
3. 僵尸 `scan → strike` 与植物死亡立即生效：先统一扫描再统一攻击会改变后续僵尸的索敌结果；
4. 植物先于僵尸 tick，植物索敌看到的是僵尸**上一帧末**位置；调换阶段即改变开火时机；
5. 植物阶段生成的投射物会在**本帧**投射物阶段推进；预快照分批会把首帧位移推迟一帧；
6. `refresh_zombie_depth` 必须等全部僵尸写完本 tick 位置（屏障）。

**不新增代码、不新增开关。** 当前不值得继续。

---

## 6. T46 — 数组化字段选型（Move）

现场逐行审查 `move_component.gd` 的 `tick()` 及其调用方，把字段分四类：

| 类别 | 字段 | 是否迁移 |
|---|---|---|
| 每 tick 读写的数值状态 | `_ground_prev`(x,y)、`_walk_scale`、`_cal_dx`、`_cal_anim_time`、`actual_speed_px`、`_knock_left`、`_knock_dir`、`_off_lawn_boost_cached` + 3 个布尔（`moving` / `_home_reported` / `_off_lawn_boost_ready`） | **选为 T47 原型字段集** |
| 低频配置（只在 spawn / 狂暴时写） | `speed`、`direction`、`ground_motion_scale`、`ground_jump_threshold`、`report_home` | 不迁：迁进数组只会增加每次读取成本 |
| 对象引用 | `_ground_node`、`_visual_cache`、`host` | 不迁（规则要求） |
| 与动画名绑定的缓存 | `_last_anim`、`_anim_len_for`、`_anim_len_cache` | 不迁（StringName 不能进 PackedArray；`_anim_len_cache` 随动画名失效） |

选择依据：这 9 个浮点 + 1 个字节位是 `tick()` 地面分支里**每帧必然读写**的全部数值状态；
`_sync_grid_pos` / `_vis` / Visual 调用属于对象交互，不属于数组化范围。

---

## 7. T47 — Move PackedArray 后端：**NO-GO（已撤销）**

### 7.1 实现形态（已删除，保留记录）

- `MoveDataStore`（`RefCounted`，纯 `static` 列）：`ground_prev_x/y`、`walk_scale`、`cal_dx`、`cal_time`、
  `actual_speed`、`knock_left`、`knock_dir`、`boost_cached`（`PackedFloat64Array`）+ `flags`（`PackedByteArray`）；
- slot 在组件 `_init` 分配（工厂在 `add_child` 之前写 `speed`，必须早于任何外部写入）、
  在 `NOTIFICATION_PREDELETE` 归还并复用；
- `MoveComponent` 变成 façade：`moving` / `actual_speed_px` 是读写数组的 property，其余内部直接按 `_slot` 访问；
  原同名字段全部删除，**没有第二个可写状态源**；
- 执行位置不变：仍是实体 `_tick_order` 里的 Move 位置（不是全局批次）。

### 7.2 功能验证

- 现有套件在数组后端下：`newspaper 27/27`（狂暴 ×4 → `scale_speed` / 步幅重标定）、
  `armor 26/26`、`smoke 11/13`（与基线同两条），说明 start/stop、buff、地面位移、格位同步正确。
- 专项轨迹探针 `tools/_perf_move_equiv.tscn`（同一操作序列：缓速 / stop / start / 狂暴 / 击退）：
  **被判 `INCONCLUSIVE`**——同一份代码连续两次录制的轨迹就有 **114/360 行不同**
  （差异从第 65 帧起只出现在读报僵尸），说明该探针受非确定性影响（GPU 独立动画时钟切换时机等），
  不能拿它做逐行等价证明。**这项工具保留，但不能作为验收证据。**

### 7.3 性能 A/B（同进程、模式轮换、5 次重建）

| 档 | 旧 Move compact | 数组 Move compact | Δ |
|---:|---:|---:|---:|
| 100 | 3.887 | 4.541 | **+16.8%** |
| 300 | 10.981 | 12.493 | **+13.8%** |
| 500 | 18.332 | 20.465 | **+11.6%** |
| 1000 | 36.126 | 40.365 | **+11.7%** |

结论：**数组访问（静态列 + 下标）比对象字段访问更贵**，且 property 代理进一步放大成本。
按任务包规则 `NO-GO` → `move_component.gd` 已精确还原为 `HEAD` 版本（`git diff` 为空），
`script/framework/move_data_store.gd(.uid)` 已删除。

---

## 8. T48 — 语义回归矩阵

执行命令：`Godot_v4.7-stable_win64_console.exe --headless --path . res://tests/<x>.tscn`

| 套件 | 本轮 | 退出码 | 基线对照 |
|---|---|---:|---|
| `smoke` | **11/13** | 1 | 同基线两条：`植物开火 0 发`、`投射物走对象池` → `BASELINE-RED` |
| `sun_flow` | 35/40 | 1 | 与 11-27 基线同（F4 档位 5 条，TD-015）→ `BASELINE-RED` |
| `newspaper` | **27/27** | 0 | 一致 |
| `armor` | **26/26** | 0 | 一致 |
| `gargantuar_state` | 49/59 | 1 | 同基线 10 项（断臂/掉头/砸击）→ `BASELINE-RED` |
| `zombie_stage` | 4/5 | 1 | 同基线（`容器节点齐全`）→ `BASELINE-RED` |
| `level_event` | **20/20** | 0 | 一致 |

**新增失败 = 0。** 执行顺序 / `enabled` 动态开关（Buff 空表、死亡禁用、Produce 开关）/
`_on_tick` 原位 / Visual→Move / 跨实体死亡可见性 / 本帧投射物 / depth 屏障 都走原路径，未被改动。

---

## 9. T49 — 性能验收

### 9.1 四档 bare tick（终态代码，每档 **7 次重建**，`PERF_T01_REPS=7`）

| 档 | avg | p50 | std | min | max | T40 基线 | Δ vs T40 |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 100 | 3.780 | 3.733 | 0.124 | 3.698 | 4.080 | 3.742 | +1.0% |
| 300 | 11.055 | 11.074 | 0.185 | 10.740 | 11.370 | 10.529 | +5.0% |
| 500 | 18.321 | 18.291 | 0.201 | 18.041 | 18.683 | 18.022 | +1.7% |
| 1000 | **36.007** | 35.873 | 0.312 | 35.656 | 36.550 | 36.677 | **−1.8%** |

**口径说明（必须一起看）**：跨运行/跨探针的绝对值漂移在本项目已记录为 3–6.5%
（同代码两次 1000 档曾差 3.1%），所以上表 100/300 的 +1~5% **不能归因于本次改动**；
**同进程、同 setup、模式轮换的 A/B（§4）才是本次改动的证据**：`−2.5% ~ −4.7%`，方向一致。
300 档的 +5.0% 与 A/B 的 −2.47% 相反，判定为运行漂移（std 0.185 远小于差值，但跨运行漂移已知更大）。

### 9.2 10 秒有效窗口（`PERF_WINDOW_S=10`）

| 负载 | avg | p50 | p95 | fps | 结束时植物 |
|---|---:|---:|---:|---:|---:|
| +300 | 71.20 ms | 57.55 | 123.93 | 14 | 31（已被啃掉 14 株） |
| +500 | 189.82 ms | 188.94 | 212.13 | 5 | 35 |
| +1000 | **355.00 ms** | 351.62 | 383.93 | **3** | 40 |

FPS 只作辅助：1000 档仍然是个位数帧，**tick 才是决策口径**。
10 秒窗口的负载会漂移： zombies 在这段时间里走进草坪开始啃食（结束时植物 45→31/35/40），
所以长窗口数字与本轮 1.5 秒窗口、以及 T40 的 1.5 秒窗口**不可直接相减**；
它的价值只在于确认"帧率量级没有变差"。

### 9.3 判定

- 1000 档 A/B **−4.71%**（第二次独立 A/B −5.81%），低档无稳定退化 → 落在"3–5% 边缘"区间；
- 但该改动**显著简化结构**：热路径少调度 4/7 个组件、无新增状态、回退 20 行；
- 任务包判定表：`3%–5%` 只有"代码显著简化或收益稳定"才保留 → **本研究两条都成立** → 保留。

---

## 10. 最终生产代码清单

| 文件 | 改动 | 作用 |
|---|---|---|
| `script/framework/entity_base.gd` | +`_run_order`、`_compile_step`、`_component_ticks`、`dispatch_mode`（默认 `MODE_COMPACT`）、tick 分支 | 编译执行记录 + 旧/新路径可切换回退 |
| `script/core/perf_probe.gd` | 组件级剖析 API（默认关闭） | T42 工具，保留 |
| `script/framework/component_base.gd` | `_perf_slot` | 同上 |
| `script/framework/state_chart.gd` | 三子段计时（仅 `comp_profiling` 时） | 同上 |
| `tools/_perf_bench.gd` | `PERF_WINDOW_S` / `PERF_T01_REPS` | T49 采样参数 |
| `tools/_perf_dispatch_profile.gd/.tscn` | 新增探针 | 组件级成本 |
| `tools/_perf_dispatch_ab.gd/.tscn` | 新增探针 | 执行记录等价性 + A/B |
| `tools/_perf_move_equiv.gd/.tscn` | 新增探针（判 INCONCLUSIVE） | 保留为后续工具 |

**已删除**：`script/framework/move_data_store.gd`（含 `.uid`）、typed dispatch 代码（未留开关）。

`script/components/move_component.gd`：**与 HEAD 完全一致**（`git diff` 为空，仅换行已恢复 CRLF）。

---

## 11. 未解决与后续

1. **执行模型收益上限**：压缩执行记录只省 2.5–4.7%；要再上一个数量级仍只能靠 GPU/表现层迁移
   （T42 已量化：读报僵尸 visual 36.9 µs vs 普通僵尸 15.9 µs，差在 AP 采样整棵 Sprite 树）。
2. **轨迹探针非确定性**：`_perf_move_equiv` 同代码两次差 114/360 行，来源未定位（怀疑 GPU 独立动画时钟
   与 AP 的切换时机）；在修复前不能作为等价性证据。
3. **300 档跨运行漂移**：T40 10.529 / T49 11.055（+5%）与 A/B 的 −2.47% 矛盾，需要在更长时间、
   更多重复下复测，否则任何 300 档结论都只能算 `INCONCLUSIVE`。
4. typed dispatch 的结论只对 GDScript 4.7 成立；若将来引入 C# / GDExtension，可重新评估。
