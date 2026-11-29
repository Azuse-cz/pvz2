# 普通僵尸批量运行时与第二阶段热点收敛 · 第四轮执行报告（2026-11-29）

> 任务包：`PERF_TASKPACK_ROUND4_20261129`（T27–T36）。工作区 `D:\godot\工程\pvz2同人gpu动画版`。
> **未做任何 Git 写操作**（无 add / commit / push / stash / checkout / switch / reset / clean）。
> 依据：`docs/reports/PERF_TASKPACK_ROUND3_20261129.md`。
> 标注约定：**实测** = 本机本次运行输出；**历史** = 前几轮报告；**微基准** = 隔离计时；
> **推断** = 由实测推出但未直接测量。

---

## 0. 一页总览

| ID | 任务 | 状态 | 关键结论 |
|---|---|---|---|
| T27 | 基线与计时口径校准 | `DONE` | 手动 tick 与真实回调单步**同量级**（44.75 vs 40.99，比 1.09）；R3 的 `425/8=53.16` 是**错误推导**（把非步进开销均摊进了步数） |
| T28 | VisualBatch 边界与回退 | `PARTIAL` | 34 条断言 **32 pass / 2 fail**；**发现并修复一个真实缺陷**（`batch_ready()` 未判 `enabled`）；非循环"结束夹取 + 回调"用例失败，原因未定位 |
| T29 | `push()` 成本分解 | `DONE` | 1000 档：入口守卫 1.20µs、帧号换算 0.96、记录获取 0.79、绑定取用 0.72、`set_transform` 0.50、`set_custom` 0.40、Transform 组装 0.19、custom 比较 0.23（含 0.33µs/段计时下限） |
| T30 | UnitRef 强类型绑定 + 帧类型化 | `PARTIAL` | 隔离 push：6.243 → **5.530（−11.4%，`typed_frames`）**；再加 `direct_ref` 5.275（−4.6%，**在噪声内**）；输出逐实例一致 |
| T31 | 槽位局部性批量推送 | **`NO-GO`** | 整 tick −2.7%（噪声内）；且实测到**结构性风险**：`push` 会在遍历中途换槽、改写正在遍历的数组 |
| T32 | Move 子路径拆解 | `DONE` | 1000 档 walk：步幅标定 **3.17µs**、off-lawn boost **2.43**、位置写入 **2.22**、格位同步 **1.83**、地面采样 1.29、失败线 0.90 |
| T33 | Move SoA 原型 | **`NO-GO`（有证据）** | T32 显示成本在**调用链与节点属性**，不在"对象字段 vs 数组"；搬存储不动这些，等同 T47 已知失败 |
| T34 | 13–18ms 无逻辑帧时间归因 | `DONE` | 16.03ms 拆开：**AnimationPlayer ≈ 9.8ms**、节点处理 ≈ 1.9ms、可见绘制 ≈ 3.1ms、Area2D ≈ 0.6ms、引擎底噪 ≈ 1.2ms |
| T35 | 多负载综合 A/B | `PARTIAL` | queued：M0 46.20 / M1 36.20（−21.6%）/ M3 34.00（−26.4%），5 轮；"静止"负载实测为**每帧重启移动**（语义见 §8），M0 53.53 / M1 44.08 / M3 43.18；eating 与混合负载 `NOT RUN` |
| T36 | 回归与开关决策 | `DONE` | 6 个套件与基线逐项一致，**新增失败 0**；四个开关分别决策（§10） |

**本轮最重要的一条**（T34）：**无逻辑帧时间的大头不是绘制，是 266 个还在跑的 `AnimationPlayer`（≈9.8ms/帧）**。
这条把"接着优化 tick"和"把剩余单位切 standalone"两件事的优先级彻底分开了。

---

## 1. 开工状态与环境

```
$ git rev-parse HEAD                    936467ae3316110504ffa948d58bce3caf24d18b
$ git branch --show-current             main
$ git ls-remote origin refs/heads/main  936467ae3316110504ffa948d58bce3caf24d18b
$ git status --short                    100 条（含 R3 全部新增文件，全部保留）
```

工作区在开工时**不干净**（R3 的 Roster/ZombieSystem/VisualBatch、5 个探针、card atlas 迁移、文档），
本轮所有改动都是**追加式**，没有覆盖任何已有修改。

| 项 | 值 |
|---|---|
| 引擎 | `4.7.stable.official.5b4e0cb0f` |
| 渲染 | `D3D12 12_0 - Forward+`，`AMD Radeon RX 6750 GRE 10GB` |
| 窗口 / 同步 | `1280×720`、VSync 关、`Engine.max_fps = 0` |
| 物理 | `physics_ticks_per_second = 60`、`max_physics_steps_per_frame = 8` |
| 负载 | `level_1` 的 45 株向日葵 + N 只 `zombie_basic`（草坪外排队、全部 moving、无啃食） |
| 本轮实验开关默认值 | `ZombieSystem.mode=0`、`visual_batch.enabled=false`、`slot_major=false`、`use_typed_frames=false`、`use_direct_ref=false`、`use_frame_hint=true` |
| 探针开关默认值 | `StageProbe.enabled/move_enabled=false`、`BattleContext.step_probe=false` |

**性能测试纪律**：本轮所有计时运行都是单独启动的 Godot 进程，没有与其它 Godot 进程并行。

---

## 2. T27 — 计时口径校准（回答"425/8=53 与 44 为什么不等"）

### 2.1 三种口径必须分开（本轮已分开）

| 口径 | 定义 | 本轮实测（1000 僵尸，queued） |
|---|---|---|
| A `manual` | 关掉引擎驱动，同步连调 `ctx._physics_process(1/60)` | 见下表 |
| B `real_step` | 引擎真实调用 `_physics_process`，**回调内部**累计耗时 / 步数 | **44.75 ms/步** |
| C `frame` | 真实渲染帧时间 + 该帧物理步数 | **402.16 ms/帧，8.00 步/帧** |

```
frame 402.16 ms ≈ 8 步 × 44.75 + 44.2 ms（非步进部分：渲染 + 引擎/窗口）
```

**结论**：R3 用 `425.25 / 8 = 53.16` 反推"每步 53ms"是**错的** —— 帧时间里约 44ms 是
每帧一次的渲染/引擎开销，不能被 8 步均摊。真实单步（44.75）与手动单步（同一进程 rep0 的 40.99）
比值 **1.09**：真实循环里每步贵 ~9%，来自"步进与渲染交替"的缓存/调度干扰，
不是另一个数量级。

### 2.2 同进程 M0 / M1 / M3 A/B（5 轮轮换，每次重建场景，120 tick）

| 模式 | avg | p50 | p95 | std | min | max | Δavg |
|---|---:|---:|---:|---:|---:|---:|---:|
| M0 原组件分发 | 46.195 | 46.393 | 51.683 | 3.415 | 40.991 | 51.683 | — |
| M1 组件 + 视觉批量 | 36.203 | 36.075 | 40.900 | 2.793 | 33.170 | 40.900 | **−21.63%** |
| M3 集中直调 + 视觉批量 | **33.995** | 34.809 | 35.050 | 1.155 | 32.462 | 35.050 | **−26.41%** |

**必须连同噪声一起读**：M0 自身的 std 3.42、跨轮极差 10.69ms（26%），比任何一对差异都大；
M1/M3 的 std 只有 2.79/1.16 —— **批量路径不仅更快，波动也更小**。
R3 同负载同配置测到的是 −12.74% / −19.61%，本轮 −21.6% / −26.4%：
**方向一致、幅度不稳定**，所以本轮把"是否启用"的结论压到 `EXPERIMENTAL`（§10），
不拿单次最大收益当依据。

### 2.3 另一档负载（"静止"，实际语义见 §8）

| 模式 | avg | p50 | std | Δ |
|---|---:|---:|---:|---:|
| M0 | 53.533 | 52.219 | 2.390 | — |
| M1 | 44.077 | 44.338 | 0.765 | −17.66% |
| M3 | **43.178** | 43.306 | 0.459 | **−19.34%** |

真实循环：帧 492.21ms、8.00 步/帧、回调单步 **54.489ms**（手动 M0 53.533 → 比值 1.02）。

---

## 3. T28 — VisualBatch 资格、回退与生命周期（自动化）

`tools/_perf_r4_batch_test.tscn`（headless，**退出码 1**）：

```
== 结果：checks=34 fails=2 -> FAIL ==
```

| # | 用例 | 结果 |
|---|---|---|
| 1 | 稳态循环 walk：**逐 tick 配对**（12000 样本 = 200 单位 × 60 tick） | `PASS`：动画时间 / 帧号 / 根运动位置 / tint **全一致** |
| 2 | 批量期间切动画（→ eat） | `PASS`：当帧 `batch_ready()` 变 false；原路径刷一帧后恢复；新动画从 0 开始 |
| 3 | 非循环动画（die） | `FAIL`（2 条）：资格判定对，但"时间夹在 `_sa_len` / `_sa_done`"未成立 → 见 §3.2 |
| 4 | 方法轨事件 | `PASS`：注入事件后立即不可批量，移除后恢复 |
| 5 | 闪白 / 冰冻 | `PASS`：闪白期间不可批量、结束后恢复；**冰冻期间仍可批量且配对一致**（`tick_batched` 自己算 `CHILL_TINT`） |
| 6 | 变体脏标记 | `PASS`：脏 → 不可批量，一次 `push` 后恢复 |
| 7 | attach / detach | `PASS`：detach 后不可批量、`gpu_ref` 被清空（无悬空）、原路径仍能推进、重新 attach 后恢复 |
| 8 | 死亡 / 移除 / 同 tick 出生 | `PASS`：`mark_removed` 后组件禁用且批量不推进；出生后名单立刻 +1 |
| 9 | 特殊单位（读报） | `PASS`：能生成；`_sa == false` → 不可批量，走原路径 |
| 额外 | **"只走一条路径"证明** | `PASS`：批量推进后、驱动标记仍在时调 `tick()` **不会**再推进动画时间 |

### 3.1 本轮修复的真实缺陷

`VisualComponent.batch_ready()` **没有判断 `enabled`**：一个已被 `mark_removed()` 禁用、
或死亡流程 `disable_all_components()` 关掉的组件，仍会回答"可以批量推进"。
当前调用方（`ZombieVisualBatch`）自己另判了 `enabled`，所以生产没出事；
但资格函数本身语义不完整 —— 任何新调用方（例如 T31 的槽位遍历）都会踩到。
**已修**：`batch_ready()` 第一行改为 `if not enabled: return false`。

### 3.2 未解决：用例 3 的两条断言

现象：把 `_sa_time` 置到 `_sa_len - 0.001` 后 tick 一次，期望 `_sa_time` 被夹到 `_sa_len`
且 `_sa_done = true`，实测两者都不成立。

已排除的假设：`die` 状态存在（`states/lengths/loops` 都有，`loop=false`，`methods=[]`）、
`_sa_loop` 确实为 false（资格判定因此返回 false，该断言通过）、驱动标记已清空、
`_fire_event` 无事件可触发。**根因未定位** → 该用例记 `PARTIAL`，不计 PASS。
它不影响批量路径本身（批量路径**拒绝**非循环动画），影响的是"非循环动画在原路径下的收尾语义"，
属于既有代码，本轮不改。

---

## 4. T29 — `push()` 成本分解

`tools/_perf_r4_push.tscn`，1000 僵尸 + 批量路径开启，60 tick（1045 次 push/tick）：

| 段 | µs/次（原始） | 扣计时下限 | 占 push 合计 |
|---|---:|---:|---:|
| 入口守卫（`host.z_index` / 变体 key / 状态比较 / 换槽判定） | **1.197** | 0.866 | 13.6% |
| 帧号换算（帧区间 + `int(t×fps)` + 取模/钳位） | **0.961** | 0.630 | 10.9% |
| 记录获取（`Dictionary` 查 `UnitRef`） | 0.791 | 0.460 | 9.0% |
| 绑定取用（`mm` / `idx` / `visual_scale` / `global_position`） | 0.720 | 0.390 | 8.2% |
| `set_instance_transform_2d` | 0.498 | 0.167 | 5.7% |
| `set_instance_custom_data` | 0.398 | 0.067 | 4.5% |
| custom 是否要写（帧号/tint 比较） | 0.230 | ~0 | 2.6% |
| Transform2D 组装 | 0.192 | ~0 | 2.2% |
| **push 合计（含计时）** | **8.800** | — | 100% |
| **直接 push（无计时，同场景）** | **7.406** | — | — |

**计时下限**：复刻一个真实计时点（两次 `Time.get_ticks_usec()` + `if enabled` + 一次 `add()`）
实测 **330.9 ns/段**。8 个段合计 2.65µs，与"含计时 8.80 vs 直接 7.41 = 1.39µs"同量级
（差值小于 8×下限，因为部分段落在同一缓存热区）。**因此只有 >0.7µs 的段可被分辨**：
入口守卫、帧号换算、记录获取、绑定取用、`set_transform`。

**可缓存 / 失效条件**（本轮已验证过的两条）：
- 帧号换算：`start/count/fps` 只在**动画切换**时变 → 可做强类型字段（T30 v1，失效点 `_sa_start`）；
- 记录获取：`UnitRef` 与单位同生共死 → 可直接挂引用（T30 v2，失效点 `attach/detach`）。

**槽位分布**（1000 僵尸，本场景）：**156 个 MultiMesh**，平均 6.4 单位/槽。
没有硬件计数器，因此本报告**不宣称**"cache miss"，只说"访问局部性假设"。

---

## 5. T30 / T31 — 强类型绑定与槽位局部性

### 5.1 隔离 push A/B（同场景、5 轮交替）

| 方案 | avg µs/单位 | p50 | min | max | Δavg |
|---|---:|---:|---:|---:|---:|
| v0 现状（`Dictionary` + 无类型 `frames`） | 6.243 | 6.380 | 5.941 | 6.500 | — |
| v1 `+typed_frames`（`start/count/fps` 强类型字段） | **5.530** | 5.422 | 4.778 | 6.619 | **−11.41%** |
| v2 `+direct_ref`（`VisualComponent.gpu_ref` 直接引用） | 5.275 | 4.994 | 4.722 | 6.264 | −15.50% |
| v3 `+slot_major`（**push 代码与 v2 完全相同**） | 5.007 | 4.583 | 4.174 | 6.547 | −19.79% |

**v3 是噪声对照**：`slot_major` 只影响批次遍历顺序，对 `push()` 本体**零影响**，
所以 v2 → v3 的 −5.1% **就是本轮隔离测量的噪声水平**。据此：
- `typed_frames` −11.4% **超出噪声**，可确认；
- `direct_ref` −4.6% **落在噪声内**，判为 `NO IMPROVEMENT`（不宣称）；
- 两者叠加的 −15.5% 不能按"相加"理解。

### 5.2 输出等价（逐实例）

```
单位数=1000  Transform 不一致=0  custom 不一致=0  => PASS
```
（同一单位、同一 `anim_time`/`tint`/帧号提示下，v0/v1/v2/v3 写进 MultiMesh 的
`Transform2D` 与 custom data 逐实例完全相同；强制把 `u.frame/u.tint` 打成不可能命中的值再 push。）

### 5.3 T31 槽位遍历：`NO-GO`

- 整 tick A/B（1000 档，3 轮）：v3 相对 v0 **−2.7%**，落在 M0 自身 std（4.2）以内；
- **结构性风险（实测踩到）**：`_tick_slot_major` 遍历 `slot["units"]` 时，
  被遍历的那个数组会被 `push → _detach_slot/_attach_slot`（z 变化换槽、尾交换 + `remove_at`）
  **在同一 tick 内改写**，导致越界访问（日志里有连续 20+ 条 `Out of bounds get index`）。
  已在循环内加"每轮重读长度"兜底，但这说明**正确的槽位遍历必须把换槽延迟到遍历之后**，
  要多一层待处理队列 —— 为 −2.7%（噪声内）付这个复杂度不值得。
- 因此：**`slot_major` 保留为对照实验，默认关闭，判定 `NO-GO`。**
- 附带记录：`batch=999 回退=1` —— 槽位遍历会漏掉"未附着/刚换槽"的单位，这也是不能默认启用的理由。

---

## 6. T32 — Move 子路径成本

`tools/_perf_r4_move.tscn`，1000 僵尸，60 tick，`StageProbe.move_enabled`（每段含 0.33–0.49µs 计时下限）：

| 段 | walk（草坪外，boost 生效） | lawn（草坪内） | knockback | 
|---|---:|---:|---:|
| 入口 / 击退 | 0.233 | 0.247 | 1.414 |
| off-lawn boost + 同步给视觉 | 2.431 | 2.604 | 2.812 |
| 动画名变化 / 重标定 | 0.540 | 0.589 | 0.636 |
| 地面采样（读 `Ground.position`） | 1.294 | 1.545 | 1.547 |
| **步幅标定 `_cal_accumulate`** | **3.173** | **3.550** | **3.709** |
| **位置写入 `global_position.x +=`** | **2.218** | **2.432** | **2.414** |
| 速度平滑 | 0.546 | 0.607 | 0.637 |
| **格位同步 `_sync_grid_pos`** | **1.828** | **1.954** | **2.213** |
| 失败线判断 | 0.902 | 0.978 | 1.035 |
| **合计** | **16.553** | **17.906** | **20.367** |

分支命中（每帧，1000 单位）：walk `地面=998 / 速度驱动=0 / boost=998 / 跨格=9`；
lawn `boost=0 / 跨格=1`；knockback `击退=250 / 跨格=17`。

**三个最值得动的点（每 1000 单位的理论上限）**：

1. **步幅标定 3.17µs → 3.17 ms（7.5% 的 tick）**：它每 tick 调 `art_speed_scale()`，
   而后者会**重新走一遍整条速度链**（`clock.speed → motion_scale → host.motion_rate → buffs`），
   可改为复用视觉组件本 tick 已算过的速率（同一 tick 内纯函数，失效点 = buff 到期那一帧）。
2. **off-lawn boost 2.43µs**：`lawn_right()` 本身很便宜（3 次属性读），
   说明成本主要在 `host.global_position.x` 读 + `_sync_visual_boost` 的 `is_equal_approx` + 调用开销；
   可把 `lawn_right` / `defeat_x` 在绑定时缓存（棋盘不可变）。
3. **位置写入 2.22µs**：单次 `global_position.x +=` 在 R3 微基准里 405ns，
   实战里 2.2µs 说明还有 transform 通知与父变换开销 —— 这是"位置权威进数组、每 tick 只写一次
   transform"唯一真正值钱的地方（T33 评估对象）。

---

## 7. T33 — Move SoA 原型：`NO-GO`（有证据，非未做）

任务包允许"有证据判定 NO-GO"。本轮的证据链：

1. **T32 的成本分布**：Move 的 16.5µs 里，**没有一段是"对象字段访问"**。
   占比最高的三段是"重算速度链"（3.17）、"读节点位置 + 写节点位置"（2.22 + 1.29）、
   "格位查询"（1.83）。把 9 个数值字段搬进 `PackedFloat32Array` 不会让这三段变快。
2. **上一轮的实测反例**（历史，`PERF_DISPATCH_T43_T50` §7）：Move 的 PackedArray 后端
   **+11~17% 更慢**（静态列 + 下标 + property 代理）。本轮 T32 解释了原因：省下的字段访问被
   间接寻址吃掉，而真正的成本（调用链、节点属性）一点没动。
3. **R3 的微基准**：纯数值循环里数组比对象字段快 37%（289 vs 462 ns/单位/8 读写）——
   但那个循环里**没有** `art_speed_scale()`、没有 `global_position`、没有 `cell_at()`。
   Move 的形态与之不同。
4. **语义成本**：位置一旦进数组，就必须保证 `global_position` 的**每一次**读取都看到同 tick 的值
   （植物索敌在僵尸之前、投射物在之后、深度排序在最后、`_sync_grid_pos` 在中间）。
   这要求"数组权威 + 节点镜像在同一 tick 内同步"，等价性验证必须逐 tick 配对（T28 那套方法可复用），
   而性能收益的上限（上面三段的时间）已经说明**主要收益不来自这里**。

**因此本轮不写"MoveBatch"脚本**，判定 `NO-GO`；把力气留给 §6 列出的三处
（缓存速率链、缓存棋盘常量、位置写入合并），它们的收益是**可加总**且**不改数据权威**的。

> 若要重开 T33，前置条件是：先做完 §6 的三项，把 Move 从 12.7µs 压到 8µs 以下；
> 若那时剩余成本仍以"每单位属性访问"为主，再做 SoA 才可能有意义。

---

## 8. T34 — 无逻辑帧时间归因（本轮最大发现）

`tools/_perf_r4_frame.tscn`，1000 僵尸 + 45 植物，同一场景逐步叠加关闭项，每档 3s 且 ≥25 帧：

| 模式（到底改了什么） | avg ms | p50 | fps | 步/帧 | canvas | draw |
|---|---:|---:|---:|---:|---:|---:|
| `empty` 空战斗（无单位） | **1.22** | 0.64 | 823 | 0.07 | 49 | 26 |
| `full` 全开 | 461.01 | 443.10 | 2 | 8.00 | 546 | 282 |
| `no_tick` 停 ctx 逻辑（clock 不推进） | 16.03 | 15.02 | 62 | 0.96 | 551 | 285 |
| `no_anim` 再把**全部 AnimationPlayer `active=false`** | **6.25** | 6.13 | 160 | 0.37 | 551 | 285 |
| `no_nodeio` 再关 `entity_root` 下所有节点 `_process/_physics_process` | 4.32 | 3.96 | 232 | 0.26 | 551 | 285 |
| `no_vis` 再隐藏实体树（节点与处理保留） | 1.19 | 0.57 | 843 | 0.07 | **49** | 26 |
| `no_box` 再关全部 Area2D 碰撞层 | 0.56 | 0.33 | 1778 | 0.03 | 49 | 26 |
| `removed` 最后把实体子树摘掉 | 0.64 | 0.40 | 1564 | 0.04 | 49 | 26 |

场景计数（铺好负载时）：`nodes=26012  canvas=402  AnimationPlayer=271（其中 266 个 active）  GPU 槽=156  draw=200`。

**归因（16.03ms 的构成，逐项相减）**：

| 成分 | 耗时 | 依据 |
|---|---:|---|
| 引擎 / 窗口底噪 | **1.22 ms** | `empty`，无单位 |
| **AnimationPlayer 采样** | **≈ 9.8 ms** | `no_tick` 16.03 → `no_anim` 6.25 |
| 节点处理（`_process`/`_physics_process` 分发） | ≈ 1.9 ms | `no_anim` 6.25 → `no_nodeio` 4.32 |
| 可见绘制（550 canvas items / 285 draw calls） | ≈ 3.1 ms | `no_nodeio` 4.32 → `no_vis` 1.19 |
| Area2D 物理 | ≈ 0.6 ms | `no_vis` 1.19 → `no_box` 0.56 |

**三条可直接用于决策的结论**：

1. **`AnimationPlayer` 是零逻辑成本的第一大头（≈9.8ms/帧）**。1000 只僵尸已经是 standalone
   （AP 已删），这 266 个 AP 全来自 **45 株植物及其 FX 子场景**。
   → 与 `PROJECT_STATE` §7 的"把剩余单位切 standalone / GPU 独立时钟"是同一件事，
   现在有了价签：**每砍掉一半 AP，帧时间下限降低约 5ms**。
2. **绘制约 3.1ms（不是 13–18ms 的全部）**：R3 把"隐藏后剩 13ms"当成绘制成本是**过归因**；
   隐藏后 canvas items 从 551 掉到 49，真正省下的只有 3.1ms，剩下的 1.2–4.3ms 是节点处理与底噪。
3. **Area2D 只值 0.6ms**，与 R3 的"关 2000 个 Area2D 没变化"一致，不再是方向。

**最小可验证的下一步**（不是立刻重构渲染）：把这 266 个 AP 按"是否有 standalone 烘焙数据"分类，
先对**植物**做一次 standalone 抽样（例如 5 株向日葵），量 AP 数下降与帧时间下降的对应关系。

---

## 9. T35 — 多负载综合（部分）

| 负载 | 模式 | avg | p50 | std | Δ | 备注 |
|---|---|---:|---:|---:|---:|---|
| queued（R3 基准） | M0 | 46.195 | 46.393 | 3.415 | — | 5 轮 |
| | M1 | 36.203 | 36.075 | 2.793 | −21.63% | |
| | M3 | **33.995** | 34.809 | 1.155 | **−26.41%** | |
| "静止"（见下） | M0 | 53.533 | 52.219 | 2.390 | — | 3 轮 |
| | M1 | 44.077 | 44.338 | 0.765 | −17.66% | |
| | M3 | **43.178** | 43.306 | 0.459 | −19.34% | |
| eating（啃食） | — | — | — | — | — | `NOT RUN` |
| 混合单位（路障/铁桶/读报/巨人） | — | — | — | — | — | `NOT RUN` |
| 效果负载（冰冻/闪白/击退） | — | — | — | — | — | `PARTIAL`：击退已在 T32 的 knockback 档量过 Move 侧；批量路径对冰冻/闪白由 T28 覆盖 |

**"静止"负载的语义必须写清楚**：`_setup` 里对每只僵尸调用 `move.stop()`，
但 `ZombieBase.state_update` 的 walk 分支会在下一 tick 执行
`elif move != null and not move.moving: move.start()`（既有设计：啃完自动恢复行走），
所以本档实际是**"每帧重启移动"**的抖动负载，不是真正静止 —— 这也解释了它为什么比 queued 更慢
（53.5 vs 46.2：`start()` 每次都会 `_bind_ground_motion` 重新绑定）。
真正静止需要额外的"不给 start"开关，本轮没做，记 `PARTIAL`。

---

## 10. T36 — 回归与开关决策

### 10.1 回归（headless，本次实际执行）

| 套件 | 本次 | 退出码 | 基线 |
|---|---|---:|---|
| `armor_flag_test` | **26/26** | 0 | 一致 |
| `newspaper_test` | **27/27** | 0 | 一致 |
| `flag_zombie_test` | **13/13** | 0 | 一致 |
| `level_event_test` | **20/20** | 0 | 一致 |
| `smoke_test` | 11/13 | 1 | 同基线两条（植物开火 0 发 / 投射物走对象池）`BASELINE-RED` |
| `gargantuar_state_test` | 49/59 | 1 | 同基线 10 项 `BASELINE-RED` |
| `_perf_r4_batch_test`（新增） | 32/34 | 1 | 新增套件，2 条未通过（§3.2） |
| `_perf_r3_roster_check` | 20/20 | 0 | 一致 |

**新增失败 = 0**（R4 新增套件自身的 2 条失败不计入"回归失败"，但已在 §3.2 如实列出）。
未运行：`validate` / `check` / `import` / `sun` / `flow` / `data_catalog` / `stage` / `console`
—— 本轮未触碰数据包、关卡 JSON、UI 与导入设置；按任务包 §四.11 不修无关失败。状态 `NOT RUN`。

### 10.2 四个开关的独立决策

| 开关 | 决策 | 证据 |
|---|---|---|
| **VisualBatch** (`visual_batch.enabled`) | **`EXPERIMENTAL`（继续默认关闭）** | 收益 −17.7% ~ −26.4%（两种负载、5/3 轮，方向一致）；正确性 32/34，非循环动画收尾未验证；R4 新发现 `batch_ready` 缺 `enabled` 已修。按任务包"边界覆盖不足 → EXPERIMENTAL" |
| **`use_typed_frames`** | **`EXPERIMENTAL`（默认关闭）** | 隔离 push −11.4%（超出 5.1% 噪声）；输出逐实例一致；尚未在整 tick 上做 ≥5 组 A/B（push 只占 tick ~15%，预期 ~1.5–2%） |
| **`use_direct_ref`** | **`NO-GO`** | −4.6% 落在噪声（对照 v3 与 v2 差 5.1%） |
| **`slot_major`** | **`NO-GO`** | −2.7%（噪声内）+ 遍历中被换槽改写的结构性风险（实测越界） |
| **MoveBatch / Move SoA** | **`NO-GO`（未实现，有证据）** | §7 |

**没有任何开关在本轮被改为默认启用。** 生产行为与 R4 开工时一致：
`ZombieSystem.mode=MODE_COMPONENT`、`visual_batch.enabled=false`、两个 push 开关 false。

---

## 11. 新增 / 修改文件

| 文件 | 性质 |
|---|---|
| `script/core/stage_probe.gd` | 新增：固定槽位分段计时（无分配、无字符串） |
| `script/art/gpu_unit_anim.gd` | 追加：push 8 段计时 + `use_typed_frames` / `use_direct_ref` + `UnitRef.start/count/fps` + attach/detach 维护 `visual.gpu_ref` |
| `script/components/visual_component.gd` | 追加：`gpu_ref` 字段；`batch_ready()` 补 `enabled`（缺陷修复）；`_gpu_release` 清 `batch_driver` |
| `script/components/move_component.gd` | 追加：8 段计时 + 分支命中计数（`stat_*`，默认不累加） |
| `script/battle/battle_context.gd` | 追加：`step_probe` / `stat_steps` / `stat_usec` + `_physics_step()` 拆分（关闭时零成本） |
| `script/battle/zombie_visual_batch.gd` | 追加：`slot_major` 槽位遍历原型（默认关，判定 NO-GO，保留为对照） |
| `tools/_perf_r4_calib.gd/.tscn` | 新增：T27 三口径校准 + T35 多负载 A/B |
| `tools/_perf_r4_push.gd/.tscn` | 新增：T29 分段 + T30/T31 隔离 A/B + 输出等价 |
| `tools/_perf_r4_move.gd/.tscn` | 新增：T32 Move 分段（4 种负载） |
| `tools/_perf_r4_frame.gd/.tscn` | 新增：T34 八档帧时间归因 |
| `tools/_perf_r4_batch_test.gd/.tscn` | 新增：T28 边界/回退/生命周期自动化 |

全部改动为追加式；`move_component.gd` 的计时全部包在 `if StageProbe.move_enabled:` 内，
关闭时逻辑与改动前逐行相同（回归 6 个套件逐项一致可作旁证）。

---

## 12. `PARTIAL` / `NOT RUN` / 未验证清单

- **T28 用例 3**：非循环动画"夹取 + `_sa_done`"两条断言失败，根因未定位 → `PARTIAL`。
- **T29 分段精度**：计时下限 0.33µs/段，`Transform2D 组装`、`custom 比较`、`set_custom` 落在下限内，
  只能给上界 → 这三段标 `~0`。
- **T30 整 tick 收益**：只做了隔离 push，没有做 ≥5 组整 tick A/B（push 占 tick 15%，需更多样本）→ `PARTIAL`。
- **T31**：`NO-GO`，未做"延迟换槽"的正确实现。
- **T33**：`NO-GO`，未写原型代码（有 §7 证据链）。
- **T34 GPU frame time**：后端/引擎不提供可靠的 GPU 帧时间读数 → 未采集，**不用 CPU 帧时间冒充**。
- **T34 Debug vs Release 导出对比**：未做（未在本轮构建导出包）→ `NOT RUN`。
- **T35**：`eating` / 混合单位 / 完整效果负载 `NOT RUN`；"静止"负载语义与命名不符（§9）→ `PARTIAL`。
- **T36**：`validate` / `check` / `import` / `sun` / `flow` / `data_catalog` / `stage` / `console` `NOT RUN`。

---

## 13. 下一轮最值得做的 4 项（按证据强度排序）

1. **植物的 `AnimationPlayer` 收口（≈9.8ms/帧）**：T34 已给出价签。先做 5 株向日葵的 standalone 抽样，
   量 AP 数下降 → 帧时间下降的对应关系。这是目前**唯一**能同时改善"无逻辑帧时间下限"和"实际帧率"的方向，
   且不改变任何逻辑频率。
2. **Move 速率链与棋盘常量缓存（≈5.6µs/单位 → 上限 5.6ms）**：`_cal_accumulate` 里复用视觉本 tick 的速率、
   `lawn_right()/defeat_x()` 绑定时缓存。改动局限在 `move_component.gd`，可逐 tick 配对验等价。
3. **`typed_frames` 上整 tick 验证并推进默认启用**：隔离 −11.4% 已确认、输出逐实例一致；
   补 5 组整 tick A/B（1000 档）即可决策。这是本轮最容易落袋的一项。
4. **位置写入合并（2.2µs/单位）**：只在"每 tick 只写一次 transform"这个约束下做，
   先测"写 `position` 而不是 `global_position`"与"合并 `_sync_grid_pos` 的重复读"的收益，
   不引入第二份位置权威。

**为什么不选其它候选**：`slot_major`（噪声内 + 结构性风险）、`direct_ref`（噪声内）、
Move SoA（成本不在存储形态，等同 T47）、深度排序增量（上限 5%、穿模风险，R3 已判推迟）、
整槽 `MultiMesh.buffer`（R1 已证更慢，任务包明令不得重试）。
