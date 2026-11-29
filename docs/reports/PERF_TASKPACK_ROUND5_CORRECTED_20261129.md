# 普通僵尸 GPU 动画与模拟热路径收敛 · 第五轮（修订）执行报告（2026-11-29）

> 任务包：`PERF_TASKPACK_ROUND5_CORRECTED_20261129`（T37–T45）。工作区 `D:\godot\工程\pvz2同人gpu动画版`。
> **未做任何 Git 写操作**（无 add / commit / push / stash / checkout / switch / reset / clean）。
> 开工 HEAD `936467ae3316110504ffa948d58bce3caf24d18b`（`main`），工作区 116 条未提交改动**全部原样保留**。
> 标注：**实测** = 本机本次输出；**历史** = R1–R4 报告；**微基准** = 隔离计时；**推断** = 未直接测量。

---

## 0. 一页总览

| ID | 任务 | 状态 | 结论 |
|---|---|---|---|
| T37 | AnimationPlayer 逐实例归因 | **`DONE`** | **推翻 R4 的推断**：9.8ms 来自 **262 个僵尸侧 `PlantFoodUniversal/AnimationPlayer`（叶绿素携带者电弧）**，不是植物。禁用僵尸侧 AP：**16.19 → 5.10 ms** |
| T38 | WOC 对照研究 | **`DONE`** | 13 项映射：`MATCH` 7 / `GAP` 6 / `NOT_APPLICABLE` 3；3 个候选（帧号下放 shader、区间 per-slot uniform、阴影/电弧批次化） |
| T39 | `typed_frames` 整 Tick 验证 | **`EXPERIMENTAL`** | 整 tick 5 轮配对 **−4.35%**（43.682 → 41.783，逐轮一致），未达 5% 门槛 → 不默认启用 |
| T40 | Move 速率链重复计算 | **`NO-GO`** | 唯一安全的复用窗口（无 buff 时）本身已被 R2 的空表快路覆盖；跨 Buff tick 复用会改到期帧语义 |
| T41 | 棋盘常量缓存 / 位置访问 | **`NO-GO`（A）+ `NOT RUN`（B）** | 已实现缓存（默认关）+ 失效链；整 tick 收益 ≈0.2ms（噪声内） |
| T42 | VisualBatch 非循环收尾 | **`DONE`（测试假设错误，非缺陷）** | 根因：R4 用例绕过状态机直接 `_sa_start(die)`，收尾回调把视觉切回 walk。改走生产路径后 **37/37 PASS** |
| T43 | 真实负载矩阵 | **`PARTIAL`** | true idle（moved=0）/ eating（170 只进 eat）/ mixed（仅 3 类、600 只，见 §8）已建；effects 与伤害数值证据缺 |
| T44 | 综合 A/B 与启用决策 | **`DONE`** | queued M0 43.68 / M1 37.11 / M2 41.78 / M3 **35.03（−19.8%）**；idle −19.9%、eating −16.5%、mixed −17.6% |
| T45 | 回归与交接 | **`DONE`** | 6 套件逐项同基线、Roster 20/20、BatchTest **37/37**，**新增失败 0** |

**本轮最重要的一件事**：R4 报告里"266 个 AP 全来自植物"是**未经查证的推断，已证伪**。
真正的成本是**每只叶绿素携带者僵尸一个 FX 子场景 + 一个持续播放的 160 轨 AnimationPlayer**，
1000 只里有 262 只带它，合计 ≈11ms/帧（`no_tick` 口径）。这条结论改变了下一轮的方向。

---

## 1. 开工状态与环境

```
$ git rev-parse HEAD                    936467ae3316110504ffa948d58bce3caf24d18b
$ git branch --show-current             main
$ git ls-remote origin refs/heads/main  936467ae3316110504ffa948d58bce3caf24d18b
$ git status --short                    116 条（R1–R4 全部新增/修改都在，未清理）
```

| 项 | 值 |
|---|---|
| 引擎 / 渲染 | `4.7.stable.official.5b4e0cb0f` / `D3D12 12_0 - Forward+` |
| GPU / 窗口 | `AMD Radeon RX 6750 GRE 10GB` / `1280×720`、VSync 关、`max_fps = 0` |
| 物理 | 60Hz，`max_physics_steps_per_frame = 8` |
| 负载 | `level_1` 45 株向日葵 + N 只僵尸（除 T43 外均为草坪外排队、全部 moving） |
| 实验开关开工值 | `ZombieSystem.mode=0`、`visual_batch.enabled=false`、`typed_frames=false`、`direct_ref=false`、`slot_major=false`、`board_cache=false`（本轮新增） |
| 性能运行纪律 | 每个计时运行单独启动 Godot 进程，未与其它 Godot 进程并行 |

---

## 2. T37 — AnimationPlayer 逐实例归因（**本轮核心**）

### 2.1 逐实例清单（`tools/_perf_r5_ap_audit.tscn`，1000 僵尸 + 45 向日葵，`no_tick`）

完整 312 条记录写入 `docs/reports/AP_AUDIT_R5_20261129.json`（含 NodePath / 所属实体 / 场景 / active /
`is_playing` / 当前动画 / autoplay / speed_scale / process_mode / 轨道数）。聚合如下：

| 类别 | 路径模式（尾部） | 数量 | active | `is_playing` | **实际推进** | 轨道 |
|---|---|---:|---:|---:|---:|---:|
| **僵尸** | `PlantFoodUniversal/AnimationPlayer`（场景 `res://scenes/effects/plant_food_universal.tscn`） | **262** | 262 | 262 | **262** | 160 |
| 植物 | `PlantFoodFx/AnimationPlayer` | 45 | 45 | **0** | **0** | 43 |
| 其它实体 | `Mower/MowerModern/AnimationPlayer` | 5 | 5 | 5 | 5 | 431 |
| **合计** | | **312** | 312 | 267 | 267 | |

**三个字段必须分开看（本轮实测的差别）**：
- `active = true` 有 312 个（植物那 45 个也是）；
- `is_playing() = true` 有 267 个；
- **真的在推进**（前后两次采样 `current_animation_position` 变化）只有 267 个，
  且**全部是僵尸电弧 + 推车**；植物那 45 个 `is_playing()=false`，禁用后对帧时间**没有影响**。

### 2.2 分组隔离测量（每组 3 次长窗，2.5s / ≥25 帧）

| 组 | rep0 | rep1 | rep2 | avg ms | 说明 |
|---|---:|---:|---:|---:|---|
| `<all>` 全开 | 16.19 | 16.06 | 16.33 | **16.19** | 与 R4 的 16.03 一致（复现） |
| **禁用僵尸侧 AP** | **5.32** | **5.41** | **4.56** | **5.10** | **−11.1 ms** |
| 禁用植物侧 AP | 16.16 | 17.62 | 16.40 | 16.73 | 无变化（它们本来就没在播） |
| 禁用推车 AP | 15.83 | 15.70 | 16.05 | 15.86 | 5 个实例，噪声内 |
| 禁用 UI / stage / unowned | 15.7–17.1 | — | — | ≈16.1–16.4 | 无变化（这些组为空） |

**结论（可复现）**：R4 的 ≈9.8ms 不是"植物动画"，而是**叶绿素携带者的电弧特效**：
`plant_food_universal.tscn` 每实例一个 `AnimationPlayer`，160 条轨道持续播放，
1000 只僵尸中 262 只携带（≈26%，与 `tuning.plantfood_carrier_chance` 一致）。

### 2.3 纯 GPU 路径不依赖 AP（本轮程序化证明）

```
纯 GPU 证明：僵尸 1000/1000 走 standalone 且无主 AP；植物 45/45 同样
```
判据是 `visual._sa == true and visual._art_ap == null`。也就是说向日葵与普通僵尸的**主**动画
确实完全由 GPU 逐帧数据驱动；僵尸侧残存的 AP 全部属于**附属 FX 子场景**（电弧），
不是主美术。

---

## 3. T38 — WOC 对照研究

见 `docs/reports/WOC_GPU_ARCH_COMPARE_20261129.md`。摘要：

| 判定 | 项 |
|---|---|
| `MATCH` | 资产=图集+帧表；实例批=MultiMesh；固定步长+补步上限；可观测性埋点；"只按变化写"的脏标记思路 |
| `GAP` | ① 帧号在 CPU 算 ② 无 GPU 侧插值/时钟 ③ 深度排序是"校验+重建"而非带上一帧键的稳定排序 ④ 每单位一个阴影 `Sprite2D`、一个电弧子场景（非"一帧一批"） ⑤ 没有退役缓冲（且不打算补） ⑥ 调度按组件而非工作位掩码 |
| `NOT_APPLICABLE` | `OnPerformCulling` 自写绘制命令、draw phase 拍平、per-frame draw segment（我们用 mesh 变体 + 顶点顺序替代） |

三个候选（详见该报告 §2）：C1 帧号下放 shader（成本证据 0.96µs/单位）、
C2 状态区间 per-slot uniform、C3 阴影/电弧批次化（成本证据 ≈11ms/帧，来自 T37）。

---

## 4. T39 — `typed_frames` 整 Tick 验证

`tools/_perf_r5_final.tscn`，1000 queued，**5 轮轮换**、每轮重建、120 tick：

| 组 | avg | p50 | p95 | std | min | max | Δ |
|---|---:|---:|---:|---:|---:|---:|---:|
| A `M0` 原始 | 43.682 | 42.323 | 48.373 | 2.394 | 42.002 | 48.373 | — |
| B `M1` 视觉批量 | 37.109 | 37.084 | 39.678 | 1.627 | 35.153 | 39.678 | −15.05% |
| **C `M2` 只换 `typed_frames`** | **41.783** | 41.394 | 42.650 | 0.638 | 41.129 | 42.650 | **−4.35%** |
| D `M3` 批量+typed+棋盘 | **35.025** | 35.046 | 37.467 | 1.368 | 33.621 | 37.467 | **−19.82%** |

- **逐轮配对**（同一轮内 C 与 A）：41.1/42.7 vs 42.0/48.4、42.5/42.3、41.1/42.0、41.3/43.4、41.4/42.3
  → 每一轮 C 都低于 A，**方向稳定**；剔除 rep0 的 A 异常值（48.4）后差值约 1.2–2.0ms。
- **判定**：−4.35% 未达任务包建议的 5% 门槛，但方向稳定、C 的 std（0.64）远小于 A（2.39），
  → `EXPERIMENTAL`，**不默认启用**。
- **帧数据陈旧性检查**：动画切换时 `u.start/count/fps` 在 `push` 的 `anim != u.anim` 分支内更新
  （与 `u.frames` 同一处），`attach` 首次 push 必然写入；`_rewrite_instance` 已兼容字段为空
  （T30 的实现约束）。输出逐实例一致已在 R4 T30 验证（1000 单位 Transform/custom 0 不一致），
  本轮未重复。

---

## 5. T40 — Move 速率链：`NO-GO`

审计（`script/components/move_component.gd::_cal_accumulate`）：

```
rate = v.art_speed_scale()                    # _current_speed() = max(0.1, clock.speed) × motion_scale() × walk_scale
clock_speed = host.ctx.clock.speed            # 又一次读 clock
_cal_anim_time += rate × (delta / clock_speed)
```

- **稳定因子**：`time_scale`（个体差异，出生后不变）、`speed_boost`（只在草坪边界切换）、`walk_scale`（慢变量）；
- **每 tick 因子**：`clock.speed`、`delta`；
- **Buff 状态因子**：`host.motion_rate() → buffs.move_multiplier()`。

任务包 §6 的关键约束成立：Visual 在 `buff.tick` **之前**、Move 在**之后**执行，
所以"把 Visual 本 tick 算出的倍率直接给 Move"会在 **Buff 到期那一帧**改变
`_cal_anim_time` 的累加值（进而影响 `walk_scale` 标定）。要满足"逐 tick 结果一致"，
只能在**无 buff** 时复用 —— 而"无 buff"正是 R2 已经加过空表快路的情形
（`move_multiplier()` 空表直接返回 1.0，实测 0.21µs），复用它省不到 0.2µs/单位。

**结论 `NO-GO`**：不新增 tick-local 缓存，不改变 Visual/Move 的观察时点。
若将来要重开：前置条件是"把 `_cal_accumulate` 的速率来源改成显式参数，
并由调用方在同一 tick 内传入，且对 Buff 到期帧强制走慢路径" —— 那是语义改造，不是缓存。

---

## 6. T41 — 棋盘常量缓存与位置访问

### 6.1 A. 棋盘常量（已实现，默认关闭）

`MoveComponent` 新增 `board_cache`（static，默认 `false`）+ `_lawn_right_c/_defeat_x_c/_board_ctx`，
在首次使用或 `_board_ctx != host.ctx` 时 `refresh_board_cache()` 计算一次；`_on_unbind()` 清空。

**失效链（写进代码注释）**：
1. 组件解绑（实体销毁/复用）→ `_on_unbind` 清标记；
2. `host.ctx` 换实例 → 首帧检测 `_board_ctx != host.ctx` 重算；
3. 显式 `refresh_board_cache()`（测试夹具 / 将来换地图）。

**为什么可以缓存**：`lawn_right()` / `defeat_x()` 只读 `BattleGrid.origin/columns/cell_size/defeat_offset_cells`，
而 `grid` 在 `BattleContext.setup()` 创建后，战斗期间没有任何写入入口（`reset()` 也不重建 grid）。

**等价性**：缓存值与被替换的 `grid` 函数值**逐位相同**（同表达式、同输入），
所以替换是"同一 float 参与同一比较"，不引入数值差。**未做**独立逐 tick 位置对照（见 §11）。

**性能（D 组相对 B+typed 的差额）**：≈0.2ms（35.03 vs 37.11−1.9≈35.2），**在噪声内** → `NO-GO`，
保留代码但默认关闭（回退只需把 `board_cache` 置回 `false`）。

### 6.2 B. 位置读写（`NOT RUN`）

- 未实现"用局部 `position` 替代 `global_position`"：需要先证明父节点恒等变换，
  而 `Entities` 挂在 `Stage` 下（相机在 `Stage/Camera2D`，实体根不随相机变换）——
  这条要实测父链 transform 才能成立，本轮授权时间不够。
- 未实现"合并 `_sync_grid_pos` 的重复坐标读取"：属同一次改动，随上一条一起推迟。
- 两条都记 `NOT RUN`，不写成"已评估"。

---

## 7. T42 — VisualBatch 非循环收尾：**测试假设错误，非缺陷**

### 7.1 根因（`tools/_perf_r5_die_probe.tscn` 实测）

```
初始：sa=true anim=walk len=3.000000 loop=true
切 die 后：anim=die len=1.833333 loop=false done=false
跳到结尾前：time=1.832333 driver=null enabled=true art_ap=null
一次 tick 后：time=0.000000 len=3.000000 done=false  当前动画=walk
```

R4 的用例直接调 `_sa_start(&"die")`，但 **`chart.current` 仍然是 `walk`**。
`die` 播到末尾 → `_on_art_anim_finished(&"die")` → 状态机节点 `anim == &"walk" != "die"`
→ 走"状态已切走（竞态）：立刻切到新状态的动画"分支 → `_play_art_anim(&"walk")`
→ `_sa_time = 0`、`_sa_len = 3.0`、`_sa_done = false`。
**于是"夹到 `_sa_len`、`_sa_done=true`"这两个断言在外部永远观测不到** —— 组件行为本身是对的。

### 7.2 修正与结果

用例 3 改走生产路径（`z.chart.change(&"die", true)`，与 `begin_death()` 一致），断言改为：

| 断言 | 结果 |
|---|---|
| die 非循环 → 不可批量 | `ok` |
| 当前动画就是 die | `ok` |
| 时间**从不越过** `_sa_len`（`overshoot = 0.000000000`，不回绕） | `ok` |
| 到结尾后 `_sa_done` 置位 | `ok` |
| 到结尾后停在末帧（`time == len`） | `ok` |
| 结束后动画仍是 die（不被 idle 兜底抢走） | `ok` |

```
== 结果：checks=37 fails=0 -> PASS ==
```

**分类**：R4 的两条失败 = **测试假设错误**（绕过状态机），**不是批量路径引入的回归**，
也不是原路径缺陷。批量路径对非循环动画始终 `batch_ready() == false` → 走原路径，
这一点在 R4/R5 都是通过的。

---

## 8. T43 — 真实负载矩阵（`PARTIAL`）

`tools/_perf_r5_final.tscn`，每档 3 轮 × 100 tick，A（M0）vs D（M3）：

| 负载 | 负载自检（实测） | A ms/tick | D ms/tick | Δ |
|---|---|---:|---:|---:|
| **true idle**（`move.enabled=false`，位置确实不变） | 僵尸=1000 **移动过的=0** eat=0 植物 45→45 | 28.030 | **22.463** | **−19.86%** |
| **eating**（站在植物上） | 僵尸=999 **处于 eat=170** 移动过的=999 植物 45→45 | 39.079 | **32.615** | **−16.54%** |
| **mixed** | 僵尸=**600** 类型 `{basic:200, cone:200, bucket:200}` | 24.496 | **20.191** | **−17.58%** |

**必须写明的三条限制**：
1. **eating 只有 170 只真的在啃**（30 tick 内只有前排走到植物），不是 1000 只同时啃食；
   `植物总血` 列本次读到 0（探针用了不存在的属性 `health.current`，实际字段是 `hp`，
   已修工具但**未重跑**）→ "啃食造成伤害"的数值证据本轮缺失，只能靠 `armor`/`smoke` 套件覆盖。
2. **mixed 只成功生成 3 类**：`zombie_modern_newspaper` / `tutorial_gargantuar` 的 id 在本项目里
   不是这两个字符串（读报在测试里用的是别的 id），生成返回 null → 实际 600 只，
   读报与巨人**未纳入**本轮 mixed。数量已如实记录，不用"600"冒充"1000 混合"。
3. `true idle` 的口径：**关闭 `move.enabled`**（Move.tick 不执行、位置不变），
   视觉与状态机仍在跑。这**不是**生产状态，是为了量"固定调度 + 视觉推进"而造的夹具；
   它替代了 R4 那个"每帧被 `walk` 状态重启"的错误命名负载。

---

## 9. T44 — 综合 A/B 与叠加关系

| 指标 | 结论 |
|---|---|
| queued（5 轮） | M0 43.682 → M1 37.109（−15.05%）→ M2 41.783（−4.35%）→ **M3 35.025（−19.82%）** |
| 其他负载（3 轮，A vs D） | idle −19.9%、eating −16.5%、mixed −17.6%（方向一致） |
| 叠加性 | 视觉批量与 `typed_frames` **可叠加**（M3 ≈ M1 − typed 的 1.9ms）；`board_cache` 增量 ≈0.2ms（噪声内） |
| 真实帧时间 | 本轮未重测（T43/T44 都是手动 tick 口径）；R4 的 `frame = 8 × step + ≈44ms` 关系仍适用，**不用帧时间当判据** |

---

## 10. T45 — 回归与开关决策

### 10.1 回归（headless，本次实际执行）

| 套件 | 本次 | 退出码 | 基线 |
|---|---|---:|---|
| `armor_flag_test` | **26/26** | 0 | 一致 |
| `newspaper_test` | **27/27** | 0 | 一致 |
| `flag_zombie_test` | **13/13** | 0 | 一致 |
| `level_event_test` | **20/20** | 0 | 一致 |
| `smoke_test` | 11/13 | 1 | 同基线两条 `BASELINE-RED` |
| `gargantuar_state_test` | 49/59 | 1 | 同基线 10 项 `BASELINE-RED` |
| `_perf_r3_roster_check` | **20/20** | 0 | 一致 |
| `_perf_r4_batch_test` | **37/37** | 0 | 上轮 32/34 → 本轮用例修正后全绿 |

**新增失败 = 0。** 未运行（`NOT RUN`）：`validate` / `check` / `import` / `sun` / `flow` /
`data_catalog` / `stage` / `console` —— 本轮未触碰数据包、关卡 JSON、UI、导入设置。

### 10.2 开关决策

| 开关 | 决策 | 依据 |
|---|---|---|
| **VisualBatch**（`visual_batch.enabled`） | **`EXPERIMENTAL`（继续默认关闭）** | 正确性 **37/37**、4 种负载 −16.5%~−19.9%、5 轮 queued −15.05%；**缺**：真实帧时间确认、effects 负载（冰冻/闪白/击退混合）、读报/巨人纳入 mixed |
| **`typed_frames`** | **`EXPERIMENTAL`（默认关闭）** | 整 tick −4.35%（<5% 门槛），方向稳定；隔离 push −11.4% |
| **`board_cache`（T41-A）** | **`NO-GO`** | 整 tick 增量 ≈0.2ms（噪声内）；代码保留、默认 `false` |
| **Move 速率链复用（T40）** | **`NO-GO`** | 安全窗口只在不带 buff 时，而该情形已被 R2 空表快路覆盖；跨 Buff tick 复用会改到期帧语义 |
| **`direct_ref` / `slot_major`** | **`NO-GO`（沿用 R4）** | 本轮未重试（任务包明令） |
| **Move SoA** | **`NO-GO`（沿用 R4）** | 本轮未重试 |

**生产默认值与本轮开工时完全一致**；本轮新增的唯一运行时开关 `board_cache` 也是 `false`。

---

## 11. 未验证 / `PARTIAL` / `NOT RUN` / `BLOCKED`

- **T37**：`AP_AUDIT_R5_20261129.json` 的 `track_types` 字段写成了空串（轨道类型统计的
  文本化有 bug），不影响"轨道总数=160/43/431"的结论；未修（下一轮顺手补）。
- **T39**：未做"真实帧时间"口径确认；逐实例输出一致性沿用 R4 T30 的证据（未重跑）。
- **T40**：只做审计与判定，没有实现 tick-local 缓存（`NO-GO`，§5）。
- **T41**：A 已实现 + 判定 NO-GO；**B（`position` vs `global_position`、合并重复读）`NOT RUN`**，
  未证明父链恒等变换。
- **T43**：eating 的伤害数值证据缺失（工具属性名 bug，已修未重跑）；mixed 只覆盖 3 类 600 只；
  **effects 负载（冰冻/闪白/击退/Buff 到期）`NOT RUN`**（T28 只覆盖了冰冻 tint 与闪白回退）。
- **T44**：未测真实帧时间；未做 `M1+M2` 的交叉消融（只有 M0/M1/M2/M3 四点）。
- **T38**：WOC 侧"推断"标签的方法内部算法未验证，候选 C1/C2 都只在方案层，**未实现**。
- **BLOCKED**：无（AP 归因、WOC 文档、探针都可访问）。

---

## 12. 下一轮最值得做的 4 项（按证据强度）

1. **叶绿素电弧批次化 / GPU 化（≈11ms/帧，T37 实测）**：262 个 `plant_food_universal.tscn`
   实例各带一个 160 轨 AP。最小实验：把电弧改成"1 个 MultiMesh + per-instance time"
   （或干脆复用现有的 GPU 单位层机制），只测帧时间与画面一致性。这是目前**唯一**被量到两位数毫秒的单点。
2. **阴影合批（1000 个 `Sprite2D`）**：canvas items 551 / draw 285，阴影是"每单位一节点"的典型；
   与 WOC 的 `TowerShadow+FrameBatch` 对应。先量"把阴影换成 1 个 MultiMesh"的收益。
3. **C1 帧号下放到 shader**（T38）：成本证据 0.96µs/单位（≈1ms/1000），与 `typed_frames`（−4.35%）
   是同一段工作的两半，可合并做一次 A/B。
4. **VisualBatch 的真实帧确认 + effects 负载**：补一次 1000 单位真实渲染循环（8 步/帧）与
   冰冻/闪白/击退混合负载，满足后即可从 `EXPERIMENTAL` 升 `SHIP`。

**为什么不选其它**：Move SoA / `slot_major` / `direct_ref` / 整槽 buffer（都已有否决证据）；
Move 速率链复用（语义边界，§5）；深度排序增量（上限 5%、穿模风险）。

---

## 13. 本轮新增 / 修改文件

| 文件 | 性质 |
|---|---|
| `tools/_perf_r5_ap_audit.gd/.tscn` | 新增：T37 AP 逐实例审计 + 分组隔离测量 + JSON 输出 |
| `tools/_perf_r5_die_probe.gd/.tscn` | 新增：T42 非循环收尾根因探针 |
| `tools/_perf_r5_final.gd/.tscn` | 新增：T39/T43/T44 四组 × 四负载整合 A/B + 负载自检 |
| `docs/reports/AP_AUDIT_R5_20261129.json` | 新增：312 条 AP 逐实例清单 |
| `docs/reports/WOC_GPU_ARCH_COMPARE_20261129.md` | 新增：T38 对照 |
| `tools/_perf_r4_batch_test.gd` | 修：用例 3 改走生产路径（`chart.change(&"die")`）+ 断言改为"不回绕/停末帧" |
| `script/components/move_component.gd` | 追加：T41-A `board_cache` + `refresh_board_cache()` + 解绑失效；失败线判断恢复短路语义 |
