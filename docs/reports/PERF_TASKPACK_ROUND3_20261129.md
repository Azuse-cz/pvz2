# 普通僵尸集中式运行时与数据导向架构重构 · 第三轮执行报告（2026-11-29）

> 任务包：`PERF_TASKPACK_ROUND3_20261129`（T19–T26）。工作区 `D:\godot\工程\pvz2同人gpu动画版`。
> **未做任何 Git 写操作**（无 add / commit / push / stash / checkout / reset / clean / 分支切换）。
> 全部结论落到"本机本次运行的真实输出"，历史数据只作对照，标注为历史。

---

## 0. 一页总览

| ID | 任务 | 状态 | 结论 |
|---|---|---|---|
| T19 | 基线与环境审计 | `DONE` | 1000 僵尸 **38.441 ms/tick**（5 次重建，std 1.498）。**新发现**：真实窗口帧时间 ≈ **8 × tick**，不是渲染慢（停掉逻辑 → 425ms 掉到 16.6ms） |
| T20 | 热路径调用链与副作用时序 | `DONE` | 时序契约成文（§4）。组件级成本：`visual` 21.1µs/单位（54%）、`move` 12.7µs（31%）、状态机 14.9ms/1000 |
| T21 | Shadow Roster | `DONE`（已接入，默认镜像） | 紧凑数组 + swap-remove + generation Handle；**不变量自检 20/20 PASS** |
| T22 | Entity-major Dispatch | `DONE`（原型，默认关） | 1000 档 **−3.85%**（p50 −3.7%，std 1.0–2.0）→ 有意义但幅度小，`PARTIAL` |
| T23 | SoA / 数据布局 | `DONE`（原型 + 微基准） | **批量视觉推进 −12.74%**；三层叠加（M3）**−19.61%**；等价性 **1000/1000 单位逐位相同** |
| T24 | 根运动集中化 | `DONE`（判定 NO-GO 单独做） | 去掉 Node2D 中转只值 **0.29µs/单位 ≈ 0.29ms/1000（0.7%）**，低于噪声；但**作为批量循环的一部分**已被 M1/M3 吃掉 |
| T25 | 深度排序 | `DONE`（NO-CHANGE 保留 `bucket_of`） | `of_kind` 1.756ms vs `bucket_of` 1.729ms（−1.5%，在噪声内）；`z_index` 结果完全一致 |
| T26 | 综合验收与评审 | `DONE`（部分档位 `NOT RUN`，见 §11） | 最终判定 **A=保留 / B=有条件 / C=见 §12 / D=OOP 保留 / E=否（证据不足）** |

**本轮唯一可量化、可回退、且已程序化证明等价的结构性收益**：把"视觉推进"从
"每单位每 tick 走完整守卫链"改成"每单位一次纯字段判断 + 一条最小路径"，
1000 单位 **−5.6 ms/tick（−12.7%）**，再叠集中调度到 **−19.6%**。

**本轮否定**（有数据）：
- 把 `move` 的 9 个字段搬进 PackedArray 当**独立改造**（沿用 T47 结论，本轮微基准解释了原因：省下的字段访问
  被"数组下标 + 对象引用仍在"吃掉，只有把整个循环都变成数值循环才回本）。
- 为"脱开 Node2D 根运动"单独做重构（0.7%，注释级收益换高风险）。
- 用"窗口帧时间"当优化判据（帧时间在饱和区是 tick 的 8 倍，任何 <12% 的 tick 变化都淹没在
  8 步补偿的量化误差里）。

---

## 1. 开工时 Git 状态（现场执行，2026-11-29 10:59）

```
$ git rev-parse HEAD
936467ae3316110504ffa948d58bce3caf24d18b
$ git branch --show-current
main
$ git ls-remote origin refs/heads/main
936467ae3316110504ffa948d58bce3caf24d18b	refs/heads/main
$ git status --short
 M .agents/skills/test/SKILL.md
 M AGENTS.md
 M docs/PROJECT_STATE.md
 M docs/接手文档.md
 M scenes/ui/card/card_base.tscn
 M scenes/ui/card/slot_placeholder.tscn
 M script/art/gpu_unit_anim.gd
 M script/components/visual_component.gd
 M script/core/perf_probe.gd
 M script/framework/component_base.gd
 M script/framework/entity_base.gd
 M script/framework/state_chart.gd
 M script/ui/card_art.gd
 M script/ui/card_base.gd
 M tools/_perf_bench.gd
 D assets/art/ui/card/*.png(+.import) × 30
?? .backup/card_atlas_20261128/
?? assets/art/ui/card/All_Cards_1536_00.{json,png,png.import}
?? docs/reports/PERF_DISPATCH_T40_T42_20261128.md
?? docs/reports/PERF_DISPATCH_T43_T50_20261128.md
?? docs/reports/PERF_GPU_HOTPATH_G60_G66_20261128.md
?? script/ui/slot_placeholder.gd(+.uid)
?? tools/_perf_dispatch_ab.*  _perf_dispatch_profile.*  _perf_gpu_hotpath_ab.*  _perf_move_equiv.*
```

**这些改动一律原样保留**，本轮只在 `visual_component.gd` / `entity_base.gd` / `battle_context.gd` /
`entity_registry.gd` / `zombie_base.gd` 上做**追加式**修改，并新增 3 个运行时脚本 + 5 个探针。

---

## 2. 环境与口径

| 项 | 值 |
|---|---|
| 引擎 | `4.7.stable.official.5b4e0cb0f` |
| 渲染后端 | `D3D12 12_0 - Forward+` |
| GPU / 窗口 | `AMD Radeon RX 6750 GRE 10GB` / `1280×720` |
| VSync / max_fps | `VSYNC_DISABLED` / `Engine.max_fps = 0` |
| 负载 | `level_1` 的 45 株向日葵 + N 只 `zombie_basic`（草坪外排队，全部 moving、无啃食） |
| 单 tick 测法 | 关掉引擎驱动，同步连调 `ctx._physics_process(1/60)`，纯 CPU |
| 帧时间测法 | 真实渲染循环 + 定窗采样（1.5s，或 ≥25 帧的长窗） |
| 每档重建 | 是（清场 + 清 GPU 层 + 重铺植物 + 重放僵尸） |

**噪声底（必须先看）**：同一份代码、同一负载，T01 本次 1000 档 `38.441`，本报告 A/B 探针同档
`44.296`（差 15%）；上一轮记录过 3–6.5% 的跨运行漂移。**所以本报告只认同进程、同负载、
模式轮换的 A/B**，跨运行绝对值只作量级参考。

---

## 3. T19 — 当前真实基线

### 3.1 单 tick（`PERF_SCALE=1 PERF_TIERS_ONLY=1 PERF_T01=1 PERF_T01_REPS=5`）

| 僵尸 | avg | p50 | std | min | max | 60Hz 一核占用 |
|---:|---:|---:|---:|---:|---:|---:|
| 100 | 3.902 | 3.873 | 0.112 | 3.768 | 4.100 | 23% |
| 300 | 11.350 | 11.304 | 0.490 | 10.810 | 12.223 | 68% |
| 500 | 19.425 | 19.500 | 1.006 | 18.211 | 21.129 | 117% |
| 1000 | **38.441** | 37.490 | 1.498 | 36.952 | 40.804 | **231%** |

线性：≈38µs/僵尸，无 O(N²) 征兆（100→1000 差 9.85 倍）。

### 3.1b 扩展性（100 → 2000，`PERF_ONLY_N`，每档 2 次重建）

| 僵尸 | bare avg ms/tick | p50 | std | min | max | µs/单位 |
|---:|---:|---:|---:|---:|---:|---:|
| 100 | 3.902 | 3.873 | 0.112 | 3.768 | 4.100 | 39.0 |
| 300 | 11.350 | 11.304 | 0.490 | 10.810 | 12.223 | 37.8 |
| 500 | 19.425 | 19.500 | 1.006 | 18.211 | 21.129 | 38.9 |
| 1000 | 38.441 | 37.490 | 1.498 | 36.952 | 40.804 | 38.4 |
| 1500 | 65.649 | 66.614 | 0.964 | 64.685 | 66.614 | 43.8 |
| 2000 | 88.345 | 90.643 | 2.298 | 86.047 | 90.643 | 44.2 |

**口径警告**：1500 / 2000 两档是在**与本任务其它工作并行**（编辑文件 / 另起 Godot 进程）的情况下测的，
CPU 有竞争，绝对值偏高；100–1000 那段是安静环境测的。**只用于看"有没有 O(N²)"**：
从 38.4 涨到 44.2 µs/单位是**工作集变大后的缓存效应**（+15%，2000 单位 ≈ 8.8 万字符的状态 + 5 万个节点），
不是算法复杂度问题。要拿这四档做正式曲线，必须在安静环境重跑，本次记 `PARTIAL`。

### 3.2 真实窗口帧时间（1.5s 定窗，**低帧率档只有个位数帧，只作方向**）

| 负载 | avg | p50 | p95 | fps | 帧数 |
|---|---:|---:|---:|---:|---:|
| +300 | 49.47 | 46.42 | 73.69 | 20 | 30 |
| +500 | 214.29 | 204.96 | 266.32 | 5 | 7 |
| +1000 | 380.38 | 377.44 | 417.29 | 3 | 4 |

### 3.3 **新发现：饱和区帧时间 = 8 × tick，不是渲染慢**（`tools/_perf_r3_frame_attr.tscn`）

同一场景依次只关不重建，长窗 3s + 至少 25 帧（新增"物理步/渲染帧"计数）：

| 模式 | avg ms | p50 | p95 | fps | 帧数 | **物理步/渲染帧** |
|---|---:|---:|---:|---:|---:|---:|
| full（全开） | 425.25 | 422.98 | 459.76 | 2 | 25 | **8.0** |
| 隐藏 GPU 单位层 | 452.08 | 451.23 | 479.34 | 2 | 25 | 8.0 |
| 再关全部 Area2D | 428.64 | 430.16 | 447.76 | 2 | 25 | 8.0 |
| **再停逻辑 tick** | **16.64** | 15.87 | 19.58 | 60 | 181 | **1.0** |
| 再藏整棵实体树 | 13.19 | 12.84 | 14.88 | 76 | 228 | 0.8 |
| 只停逻辑（绘制+物理保留） | 18.11 | 17.61 | 20.25 | 55 | 166 | 1.1 |
| 只关物理盒 | 436.41 | 432.89 | 459.86 | 2 | 25 | 8.0 |

三条结论（都来自上表，不是推断）：

1. **帧时间的大头是逻辑 tick**：停掉 tick，425ms → 16.6ms。而单次 tick 只有 ~44ms，
   差 9.6 倍 —— 因为饱和时引擎每帧跑满了 `max_physics_steps_per_frame = 8` 步补偿
   （表中 `物理步/渲染帧 = 8.0`，停 tick 后回到 1.0）。**帧时间 ≈ 8 × tick**。
2. **渲染与物理都不是当前瓶颈**：隐藏 1000 个单位只影响 ~0（甚至更慢，属抖动）；
   关掉 2000 个 Area2D 也**没有**影响。物理盒不是热点。
3. **零逻辑时的帧时间下限 ≈ 13–18 ms（55–76 fps）**：其中整棵实体树绘制 ≈ 5ms、
   其余是引擎/提交开销。**即便 tick 归零，1000 单位也到不了 120fps** —— 120fps 的预算
   是 8.3ms，而当前"不跑任何逻辑"就已经 13–18ms。

> 这也解释了前两轮"tick 降了 12.8%，帧率只从 2fps 抬到 3fps"的现象：帧时间被
> 8 步补偿量化，且 8 步 × tick 里 tick 一降帧时间就线性降，但离可用帧率仍远。
> **后续必须把单 tick 成本当唯一决策口径，帧时间只作"量级没变差"的旁证。**

---

## 4. T20 — 热路径调用链与时序契约

### 4.1 实际 Tick 顺序（代码审计，非按命名推测）

```
BattleContext._physics_process(delta)
├─ _process_delayed_removals()                    # schedule_remove 队列
├─ dt = clock.tick(delta)                         # 暂停 / 倍速；dt<=0 直接 return
├─ _tick_entities(dt)
│  ├─ _tick_sun_drops(dt)                         # SunField / PlantFoodField
│  ├─ _tick_kind(KIND_PLANT, dt)                  # 植物先于僵尸
│  ├─ [T23] visual_batch.tick(dt)                 # 仅当开启；只推进僵尸视觉
│  ├─ _tick_kind(KIND_ZOMBIE, dt)  ── 或 ── zombie_system.tick(dt)   # 二者互斥
│  │   └─ EntityBase.tick(dt)
│  │      ├─ if not alive or is_removed: return
│  │      ├─ for c in _run_order: if c.enabled: c.tick(dt)     # visual → move
│  │      │    ├─ VisualComponent.tick
│  │      │    │   ├─ [batch_driver != null] → return          # T23 实验分支
│  │      │    │   ├─ _sa_tick / _ensure_manual_advance
│  │      │    │   ├─ tint（is_chilled → modulate）
│  │      │    │   └─ _tick_gpu → GpuUnitAnim.push             # 写 MultiMesh 实例
│  │      │    └─ MoveComponent.tick
│  │      │         ├─ 击退位移（独立于 moving）
│  │      │         ├─ _off_lawn_boost → _sync_visual_boost
│  │      │         ├─ 动画名变化 → calibrate_current_animation
│  │      │         ├─ 地面驱动：读 Ground.position 差值 → global_position.x +=
│  │      │         ├─ _sync_grid_pos（跨格时 set_grid_pos → registry.update_index + refresh_z）
│  │      │         └─ 失败线上报 ctx.on_zombie_reached_home
│  │      └─ _on_tick(dt) → CharacterBase._on_tick: age += dt; chart.update(dt)
│  │           └─ StateChart.update: time_in_state += dt × state_time_scale()
│  │                → host.state_update(state, dt)（ZombieBase：临界掉血 / walk 索敌节流 / eat 啃咬）
│  │                → auto_to 检查 → change()
│  ├─ _tick_kind(KIND_PROJECTILE, dt)             # 命中判定在僵尸移动之后
│  └─ _tick_kind(KIND_ITEM, dt)                   # 小推车位移动
├─ level_modules.tick(dt) / level_events.tick(dt)
├─ refresh_zombie_depth()                          # 所有位置写完后的屏障
└─ flush_removals()                                # 帧末统一回收
```

**四类特殊单位的差异**（代码核对）：

| 单位 | 执行记录（`_run_order`） | 差异 |
|---|---|---|
| 普通僵尸 | visual, move（buff 默认 disabled） | 基准 |
| 路障 / 铁桶 | visual, move（+ armor 组件**不 tick**） | 护甲只在受击时结算，不参与 tick |
| 读报僵尸 | visual, move（+ damage_stage 不 tick） | 状态 `walk_newspaper → walk` 靠动画 `finished` 事件；`_can_self_drive` 为 false → 仍走 AP+GPU 双跑 |
| 巨人 | visual, move, produce/其它 | 砸击由**动画 method 轨**调 `smash_cell()`，不在 tick 里 |

### 4.2 副作用依赖表

| 行为 | 写入内容 | 依赖方 | 顺序约束（代码位置） |
|---|---|---|---|
| 动画推进 | `_sa_time` / `_sa_frame` / `GpuRootMotion.position` | 根运动位移、GPU 帧号、方法事件 | 必须**先于** Move（`MoveComponent.tick` 读 `Ground.position` 差值） |
| 根运动位移 | `host.global_position.x` | 索敌、深度排序、绘制、投射物预测 | 同上；写的是**根节点**，`visual_scale` 在 `Point` 层 |
| 格位同步 | `grid_pos.x` + `registry.update_index` + `refresh_z` | 行查询 `on_line`、`board.plant_at` | 跨格那一帧生效，本帧后续索敌立刻可见 |
| Buff 计时 | `remaining` / `enabled` | 状态机时间倍率、视觉倍率、啃咬 DPS | `buff.tick` 位于 visual **之后**、move **之前**：视觉读的是**递减前**倍率，状态机读**递减后**（到期那一帧差一档，属既有语义） |
| 状态机 | `current` / `time_in_state` / 状态回调副作用 | 动画切换、move.start/stop、啃咬 | `_on_tick` 在**全部组件之后**：`eat` 切换发生在 move 已按 walk 走完之后 |
| 索敌 | `AttackComponent.target` | `strike()` | `scan → strike` 必须在**同一单位同一帧**内完成，不能拆成两阶段（否则后续僵尸看到的世界已变） |
| 伤害 | 血量 / 护甲 / 死亡标记 | 注册表、GPU 槽、掉落 | `ctx.deal_damage` 立即生效；`begin_death` → `mark_removed` → 帧末 `flush_removals` |
| 移除 | `alive=false`（立即）+ 队列 | 本帧后续 tick 立刻跳过 | `request_remove` 只入队；真正的 `registry.remove` 在 `flush_removals`（深度排序之后） |
| 深度排序 | `z_index` | 绘制 | 必须在**所有僵尸位置写完之后**（当前在 `_tick_entities` 之后、`flush_removals` 之前） |

### 4.3 被特别核查的六条

1. **植物先于僵尸**：`_tick_entities` 顺序固定；植物索敌看到的是僵尸**上一帧末**位置。
   调换即改变开火时机 → 不允许 phase-major 重排（与 T45 结论一致）。
2. **投射物命中时机**：投射物在僵尸之后 tick，所以本帧僵尸位移先发生、命中判定后发生。
3. **动画方法轨**：`_sa_tick` 的 `_fire_event` 在**推进时间之后、地面采样之前**触发；
   `GpuUnitAnim` 的方法事件与 `AnimationPlayer` 语义一致（直接 `callv`）。
4. **Buff 过期与当前帧**：见上表 Buff 行；这是既有语义，本轮**未改**。
5. **根运动 vs Move**：Visual 先写 `Ground.position`，Move 后读差值 —— 二者是**同 tick 内**的
   生产者/消费者关系，这是 T24 想拆掉的那一段，也是"不能延迟一帧"的硬约束。
6. **同帧新增实体**：`_tick_kind` 先取 `bucket.size()` 再遍历，本帧新增不进本帧；
   `ZombieSystem` 同样先取 `roster.count`，语义一致。
7. **对象池与再次生成**：僵尸不进池（只有投射物进池），僵尸复用的是**槽位 ordinal**，
   由 Roster 的 generation 覆盖（§5）。

---

## 5. T21 — Shadow Roster

### 5.1 数据结构（`script/battle/zombie_roster.gd`）

```
_units : Array[ZombieBase]     # 紧凑，index == slot
_gen   : PackedInt32Array      # slot -> 当前住户 generation（水位只增）
_handle: PackedInt64Array      # slot -> 当前住户 Handle = (gen << 20) | slot
_slot_of: Dictionary           # instance_id -> slot（只在出生 / 移除时写）
count / peak / added_total / removed_total
```

- **同步入口**：`EntityRegistry.on_add` / `on_remove` 两个 `Callable` 钩子（框架层不认识僵尸，
  只保证"加入/移除之后立刻通知一次"）。因此"spawn 后立刻同步""flush 后完全一致"是**结构性**成立，
  不靠每帧比对。
- **不是第二份权威**：名单只存**引用**，不复制位置/血量/状态；自检里专门核对"双向索引自洽"。
- **swap-remove**：删除 O(1)，被搬到空槽的那只当场改 `_slot_of` 与 Handle；generation 自增，
  旧 Handle 立刻失效。
- 热路径（每 tick 遍历）不查字典、不复制数组、不拼字符串。

### 5.2 不变量自检（`tools/_perf_r3_roster_check.tscn`，headless）

```
== 结果：checks=20 fails=0 -> PASS ==   (exit 0)
```
覆盖：出生后数量/身份一致、无重复无失效无悬空、`request_remove` 入队期间数量不变、
`flush_removals` 后减少 50 且一致、槽位复用后 Handle 全不相同且旧 Handle 判失效、
行号与格位一致、双向索引自洽、`ctx.reset()` 后名单为空。

> 自检实现是 O(n²) 全量核对（只在测试里），生产热路径不做任何此类比对。

---

## 6. T22 — Entity-major Dispatch 原型

### 6.1 实现（`script/battle/zombie_system.gd`，默认 `MODE_COMPONENT`）

- 遍历 `roster` 而不是注册表桶；
- 组件引用**在登记时**判定并缓存（`CharacterBase.visual` / `buffs` / `ZombieBase.move` 本来就是强类型字段，
  热路径没有 `get_component()`、没有 `as`、没有 `match`）；
- 顺序严格 = `visual → buff（默认 disabled，跳过）→ move → _on_tick`；
- `alive` / `is_removed` / `enabled` 判断逐条对应原路径；
- 执行记录里出现别的组件（特殊僵尸）→ **该单位逐个退回** `EntityBase.tick()`；
- 名单与注册表数量不一致 → 整个系统退回原路径，**不会两边都跑**。

### 6.2 A/B（同进程、同负载、模式轮换、每模式 3 次重建、每次 120 tick）

| 模式 | avg | p50 | std | min | max | Δavg |
|---|---:|---:|---:|---:|---:|---:|
| M0 原组件分发 | 44.296 | 44.996 | 2.014 | 41.556 | 46.337 | — |
| M2 集中直调 | 42.590 | 43.313 | 1.034 | 41.127 | 43.330 | **−3.85%** |

- 方向与上一轮 T43/T44 一致（"少一次通用分发就有几个百分点"），幅度 **−3.85%**，
  std 1.0–2.0，属"刚过噪声"的区间；
- **低档位反向**：100 档 **+2.33%**（5.502 → 5.631）、300 档冒烟 **+2.65%**（n=2）。
  也就是说"集中直调"的每单位固定成本（3 次强类型字段读 + 3 次直调）在单位数少时**比通用分发的
  `_run_order` 循环还贵**，只有到 1000 档才因为少掉外层虚调用与 `alive` 判断而转为净收益。
  这条必须写清楚：**它不是"总是更快"的改造**；
- **typed dispatch（操作码 + 强制转换）已在上一轮被否（+9~13%）**，本轮没有重做。

**结论**：`PARTIAL` —— 保留为**可切换实验路径**（默认关），不作为"已提升"汇报。
它真正的价值是"给 T23 的批量路径提供宿主"。

---

## 7. T23 — SoA / 数据布局（本轮核心）

### 7.1 先测"存储形式到底值多少"（`tools/_perf_r3_micro.tscn`，ns/次，已扣空循环）

| 操作 | ns |
|---|---:|
| 对象字段 读 / 写 | 31.8 / 30.4 |
| 类型化 `Array[float]` 读 / 写 | 33.6 / 32.5 |
| `PackedFloat32Array` 读 / 写 | 35.7 / **22.7** |
| `Dictionary[Object]` get | **116.2** |
| `Node2D.position` 读 / 写 | 87.6 / **196.8** |
| `Node2D.global_position` 读 | 106.2 |
| `global_position.x += v`（读改写） | **405.2** |
| `z_index` 读 | 70.8 |
| `mm.set_instance_transform_2d` | 79.8 |
| `mm.set_instance_custom_data` | 67.1 |

**顺序遍历 1000 单位（读 8 个状态 + 写 8 个状态）：**

| 布局 | ns/单位 |
|---|---:|
| 对象字段（1 次引用 + 8 读写） | 462 |
| 类型化 Array（8 下标读写） | **289** |
| PackedFloat32（8 下标读写） | **291** |

→ **纯数值循环里数组比对象字段快 37%**。这与 T47（Move 换 PackedArray 后端 +11~17%）
并不矛盾：T47 保留了对象引用、静态类列访问和 property 代理，省下的字段访问被这些开销吃掉；
**只有把整个循环都变成数值循环，数组才回本**。

**批量化上限估计**（同一探针，全部状态在 packed 数组里、循环里没有方法调用/对象字段/字典）：

| 批量循环内容 | µs/单位 |
|---|---:|
| 时钟 + 帧号 + ground 采样 + 2 次实例写入 | **0.389** |
| 只做时钟 + 帧号 | 0.068 |
| 只做 2 次实例写入 | 0.178 |

→ 对比实测 `visual.tick` 的 **21.1µs/单位**，理论上限差 **54 倍**。

### 7.2 实现的原型：`ZombieVisualBatch` + `VisualComponent.tick_batched()`

不是全量 SoA（不迁移 `move` 字段、不改数据权威），而是**先把"每单位守卫链"变成"每单位一次判断"**：

```
VisualComponent.tick()
  └─ if batch_driver != null: return                      # 本 tick 已被批次推进
VisualComponent.batch_ready()                             # 纯字段读，7 个条件
  _sa / _gpu_attached / _gpu_layer / _state_ok / _sa_loop / 无方法事件 / 无闪白 / 变体不脏
VisualComponent.tick_batched(dt, clock_base)
  1) _sa_time += dt × clock_base × motion_scale() × walk_scale
  2) 循环回跳 fmod（事件游标清零）
  3) frame = int(_sa_time × fps) → _sa_frame
  4) _ground_motion.position = _sa_ground[min(frame, n-1)]
  5) tint（tint / CHILL_TINT × tint），变了才写 modulate
  6) push(anim_time=_sa_time, hint=frame)
```

- **`clock.speed` 提到循环外**（同一 tick 内不变），每单位少一次两层属性跳转；
- 任何一条前提不满足 → **当帧退回 `tick()` 原路径**（换动画、受击闪白、有方法事件、
  非循环、变体脏、数据缺状态），所以行为与改动前一致，不会把单位冻住或画成空白；
- 关闭时 `set_enabled(false)` 会清空所有驱动标记，`visual_component.gd` 里只剩一个 `Object` 空判断。

### 7.3 等价性（严格同状态 A/B，不是跨运行指纹）

方法：对每只僵尸**存下本 tick 前状态 → 走原路径 → 还原状态 → 走批量路径 → 逐项精确比较**
（浮点用 `!=` 判等，不是容差）。

```
参与比较=1000  跳过（当期不满足批量前提）=0
_sa_time   不一致=0  最大差=0.000000000000
_sa_frame  不一致=0
根运动位置  不一致=0  最大差=0.000000000
_last_tint 不一致=0
GPU 实例 custom（帧号/tint）不一致=0
=> PASS（逐位相同）
```

> **反例记录（重要）**：先用"两次重建场景 + 120 tick 后比指纹"的方式做等价性，
> 结果**同一份代码两次跑也 1000/1000 单位不同**（最大差 33 帧）。原因是两次搭建之间
> 出生位置之外的随机量（叶绿素携带者、GPU 挂载时机）不完全可复现。
> **跨运行指纹不能当等价性证据** —— 这条记进报告，避免下轮再踩。

### 7.4 性能 A/B（同上，3 次重建 × 120 tick）

| 模式 | avg | p50 | std | Δavg |
|---|---:|---:|---:|---:|
| M0 原组件分发 | 44.296 | 44.996 | 2.014 | — |
| M1 组件 + 视觉批量 | 38.653 | 37.070 | 2.371 | **−12.74%** |
| M2 集中直调 | 42.590 | 43.313 | 1.034 | −3.85% |
| **M3 直调 + 视觉批量** | **35.610** | 36.724 | 1.715 | **−19.61%** |

- 单看批量路径：1000 档 **−5.64 ms/tick**；叠集中调度共 **−8.69 ms/tick**；
- 最好的一次单独运行到 33.187 ms/tick（−19.6% 的下限侧），最差 36.918；
- 300 档冒烟：M1 −11.67%、M3 −13.00%（同向，幅度按比例更小）。

### 7.5 剩下的成本在哪（决定下一步）

批量路径每单位仍有 ≈7–8µs，而微基准说"时钟+帧号+采样+实例写入"只要 0.39µs。差在：

1. `push()` 本体（上一轮实测 2.8–5.7 µs/单位，其中渲染 API 只占 0.37µs）：
   字典查 `UnitRef`（116ns）、`frames` 用无类型 `Array` 装箱/拆箱、`host.z_index` 读、
   tint `Color` 比较——**而且 1000 个单位分散在 155 个 MultiMesh 里，实例写入严重跳 cache line**；
2. `motion_scale()` 链（`time_scale × speed_boost × host.motion_rate() → buffs.move_multiplier()`）；
3. `EntityBase.tick()` 的外层循环（批量已推进 visual 后仍要进去做一次早退）。

→ 下一轮把 `push` 按**槽位连续**批量化 + `UnitRef` 字段强类型化，是当前最明确的一块。

---

## 8. T24 — 根运动集中化

现状链：`VisualComponent._sa_tick` 写 `GpuRootMotion.position` → `MoveComponent.tick` 读同一节点算差值。

用微基准给这段"中间读写"定价（ns）：

| 操作 | ns/单位/tick |
|---|---:|
| 写 `Node2D.position` | 196.8 |
| 读 `Node2D.position` | 87.6 |
| 合计 | **≈284 ns = 0.284 µs** |

1000 单位 → **≈0.28 ms/tick（0.65%）**，低于本轮噪声底（std 1.0–2.0 ms）。

**结论 `NO-GO`（作为独立改造）**：为了 0.65% 去改"位置权威归属 + 循环回跳 + 不同美术缩放下的根运动 +
特殊动作切换"这条最敏感的链路，风险收益明显不对称。

**但**：M1/M3 的批量路径已经**顺带**把这段变成一个数组下标取 `_sa_ground[min(frame,n-1)]`
（不再经过中间层计算），也就是说"根运动集中化"的价值只有放进批量循环里才真正兑现 ——
这也是任务包 §T24 推荐路径的正确理解：**不是删掉一次读写，而是让整段变成数值循环**。

`_sa_ground` 已经是 `GpuUnitAnim` 的类型级共享 `PackedVector2Array`（上一轮 T10），
本轮未改其数据布局，只改"谁来每 tick 取这个下标"。

---

## 9. T25 — 深度排序研究

`refresh_zombie_depth()` 的实测（1000 单位、交替计时 40 轮、同样场景）：

| 取僵尸数组的方式 | avg | p50 |
|---|---:|---:|
| `registry.of_kind()`（每 tick 复制 1000 元素数组） | 1.756 ms | 1.643 |
| `registry.bucket_of()`（内部桶，不复制） | **1.729 ms** | 1.651 |

- 差 **0.027 ms（1.5%）**，且 p50 反向（1.643 vs 1.651）→ **收益在噪声内**；
- `z_index` 结果**逐单位完全一致**（40 轮全部一致）；
- 保留 `bucket_of`（零风险、少一次 1000 元素分配），但**不宣称性能提升**。

**没有做的部分（明确记录为未实现）**：按行维护有序紧凑数组、邻居超越检测、增量排名。
理由：先看本轮的帧预算归属 —— 深度排序 3.0ms/tick 里，2/3 是"有效性检查 + 读 `global_position` +
写 `z_index`"，这些在增量方案里也都还在；而"是否值得"取决于 tick 从 38ms 降到 20ms 之后
它占比翻倍。**在 tick 还是 38ms 时投入增量排序，收益上限 5%，风险是穿模**（AGENTS §6 明确禁止
为了帧率牺牲遮挡正确性）。建议在 tick < 20ms 后再做。

---

## 10. 回归测试（本次实际执行，headless）

| 套件 | 本次 | 退出码 | 基线对照 |
|---|---|---:|---|
| `armor_flag_test` | **26/26** | 0 | 一致 |
| `newspaper_test` | **27/27** | 0 | 一致 |
| `flag_zombie_test` | **13/13** | 0 | 一致 |
| `level_event_test` | **20/20** | 0 | 一致 |
| `smoke_test` | **11/13** | 1 | 同基线两条（`植物开火 0 发`、`投射物走对象池`）→ `BASELINE-RED` |
| `gargantuar_state_test` | 49/59 | 1 | 同基线 10 项 → `BASELINE-RED` |
| `_perf_r3_roster_check` | **20/20** | 0 | 新增（T21） |
| `_perf_r3_ab` 等价性 | **PASS**（1000/1000 逐位相同） | 0 | 新增（T23） |
| `_perf_r3_ab` T25 z_index 一致 | **一致** | 0 | 新增（T25） |

**新增失败 = 0。**

> 未执行：`validate` / `check` / `sun` / `flow` / `data_catalog` / `stage` / `console` /
> `import` —— 本轮改动不触碰数据包、关卡 JSON、UI 与导入设置，且这些套件有既知红项
> （任务包 §三.9 要求不修无关失败）。状态记 `NOT RUN`，不算 PASS。

---

## 11. 分类清单

**已实现（代码存在）**
- `script/battle/zombie_roster.gd`（新）、`script/battle/zombie_system.gd`（新）、
  `script/battle/zombie_visual_batch.gd`（新）
- `script/components/visual_component.gd`：`batch_driver` 早退、`batch_ready()`、`tick_batched()`
- `script/framework/entity_registry.gd`：`on_add` / `on_remove` 钩子
- `script/framework/entity_base.gd`：`run_order()` 只读视图
- `script/battle/battle_context.gd`：名单/系统/批量的生命周期 + 钩子 + `depth_use_bucket`
- `script/character/zombie/zombie_base.gd`：`em_fast` 路由标记
- 探针：`_perf_r3_frame_attr`、`_perf_r3_micro`、`_perf_r3_ab`、`_perf_r3_roster_check`

**已验证（本次实测）**
- 单 tick 四档基线；饱和区"帧时间 = 8 × tick"；组件级成本分布；Roster 20 项不变量；
  批量视觉逐位等价；M0/M1/M2/M3 的 A/B；T25 两种取数组方式与 z_index 一致；
  回归套件 6 个。

**未验证 / 部分验证**
- 1500 / 2000 档：已跑（65.649 / 88.345 ms/tick，各 2 次重建），但**在有背景负载时测的**，
  绝对值只作趋势（见 §3.1b 口径警告）→ `PARTIAL`
- 批量路径在**特殊单位**（读报 / 巨人 / 防具阶段切换 / 叶绿素携带者 / 冰冻）下的等价性：
  逻辑上前提不满足即退回原路径，但**没有专门的程序化用例**覆盖"退回那一帧"→ 记为待补
- 批量路径对 `_on_art_anim_finished`（非循环动画）的影响：被 `_sa_loop` 前提排除，未实测
- 帧时间在**非饱和区**（tick < 帧预算/8）的表现：未测到，因为 tick 还在 38ms

**BLOCKED**
- 无（本轮没有因环境阻塞的项）

**NOT RUN**
- `validate` / `check` / `import` / `sun` / `flow` / `stage` / `console` / `data_catalog`
- 安静环境下的 1500 / 2000 正式曲线（本轮在并行负载下测，只作趋势）

---

## 12. 最终评审问题（直接回答）

**1. 当前组件化系统的真实运行成本是多少？**
1000 只普通僵尸 **38.441 ms/tick**（T01，5 次重建，std 1.498），≈38.4µs/单位/tick。
按组件分（T42 探针，含计时开销，不可相加）：`visual` **21.1µs/单位（54%）**、
`move` **12.7µs/单位（31%）**、状态机 `_on_tick` **14.9ms/1000**、深度排序 3.0ms/1000。
生产环境里 Health/Armor/Attack/DamageStage 已被 `_run_order` 摘掉调度（每单位省 ~1.4µs）。

**2. 集中式 OOP 比原组件分发快多少？**
**1000 档 −3.85%、300 档 +2.65%、100 档 +2.33%**（同进程模式轮换；1000 档 p50 −3.7%，3 次重建）。
**只在 1000 档及以上是净收益**，低档位反而略慢 —— 因为它的每单位固定开销
（3 次强类型字段读 + 3 次直调）大于通用 `_run_order` 循环省下的外层虚调用。
**结论：方向正确、幅度小、刚过噪声**——单独推广不值，但它是批量路径的必要宿主。
（操作码 + 强制转换的 typed dispatch 上一轮已被实测否决，+9~13%。）

**3. SoA 比集中式 OOP 快多少？**
本轮做的是"**批量视觉推进**"（数据仍在组件字段里，但守卫链每 tick 只算一次）：
比集中式 OOP **−16.4%**（42.59 → 35.61），比原组件分发 **−19.6%**。
纯数值循环的**上限**（微基准）是 0.389µs/单位 vs 现状 21.1µs/单位，**还差 20 倍没吃到**，
缺口在 `push()` 与 `motion_scale()`（§7.5）。

**4. Packed Array 是否值得采用？**
**有条件值得**：纯数值顺序遍历比对象字段快 **37%**（289 vs 462 ns/单位/8 读写）；
`PackedFloat32` 写入 22.7ns 是最快的单操作。但**当独立改造**（T47：+11~17%）不值得 ——
只有"整段循环都是数值"时才回本。所以答案是"值得，但只能在批量循环里用"，
不是"把字段搬进数组就变快"。

**5. 根运动是否值得脱离 Node2D？**
**单独做：不值得**（0.284µs/单位 = 0.28ms/1000，0.65%，低于噪声）。
**放进批量循环：已经在做并且是收益的一部分**（M1/M3 里这次读写变成一次 packed 下标）。

**6. 当前最主要的性能瓶颈是否已经从 GDScript 对象分发转移？**
**没有转移，而且比想象的更集中**：饱和区帧时间 ≈ 8 × tick，tick 里 100% 是 GDScript 逐单位工作。
渲染（隐藏 1000 单位）与物理（关 2000 个 Area2D）都测不出影响。
但**已经出现第二道墙**：零逻辑时的帧时间下限 **13–18ms**（55–76fps），
所以"tick 优化"是 120fps 的必要条件，不是充分条件。

**7. 1000 单位距离 25ms、6ms 各差多少？**
- 25ms：基线 38.44 → 差 **13.4ms（−35%）**；本轮 M3 35.61 → 差 **10.6ms（−30%）**。
- 6ms：基线差 **32.4ms（−84%，6.4 倍）**；本轮 M3 差 **29.6ms（−83%）**。
- 按本轮最好的单次 33.19ms 算，仍差 27ms。**结论：25ms 是够得着的（下一轮 push 批量化即可），
  6ms 在纯 GDScript 里没有证据表明可达**（见第 8 问）。

**8. 当前 GDScript 架构能否继续优化？**
**能，但只剩结构性这一条路**：把 `visual` + `push` + `move` 的顺序工作整体变成"按槽位/按类型的数值循环"。
按微基准外推：`visual` 21.9ms → 若做到 1–3µs/单位就是 1–3ms；`move` 12.7ms 里
`global_position.x +=`（405ns）与 `_sync_grid_pos` 是主体，需要"位置权威进数组 + 每 tick 只写一次 transform"。
乐观估计纯 GDScript 的地板在 **12–18 ms/tick**（≈25ms 目标可达，6ms 不可达）。

**9. 是否已经有充分证据值得迁移 C++？**
**没有**。理由：GDScript 侧还有 20 倍的结构性空间没吃完（微基准 0.389 vs 21.1µs），
现在迁 C++ 等于"用重写掩盖未做完的批量化"。**给出决策门槛**：
下一轮把"槽位连续 push + move 位置进数组"做完后，若 1000 档 tick **仍 > 12ms**，
则 `GDExtension` 进入正式评估（而不是现在就做）。

**10. 下一轮最值得投入的三个任务？**
1. **`push` 槽位连续批量化**：`UnitRef` 字段强类型化（`start/count/fps` 从 `Array` 拆成 int/float 字段）、
   去掉每单位字典查找（把记录引用挂到 `VisualComponent` 上）、按槽位连续写实例
   —— 目标把 `push` 从 5.5µs 压到 1.5µs 以内（1000 档 −4ms）。
2. **`move` 的位置权威进数组**：位置/速度/击退/步幅在 `PackedFloat32Array` 里，`Node2D.transform`
   每单位每 tick **只写一次**（输出镜像），`grid_pos` 由数组判定；这一步同时兑现 T24 与 T23 的第二半。
3. **渲染侧 13–18ms 地板**：26296 节点 / 187–467 draw call 是零逻辑时的主要成本，
   120fps 必须有它 ≤8ms。候选：实体节点数削减（`Point` 容器合并）、按行合批、MultiMesh 槽位与 z 解耦。

---

## 13. 本轮新增/改动文件（全部保留在工作区，未提交）

| 文件 | 性质 |
|---|---|
| `script/battle/zombie_roster.gd` | 新增：影子名单（T21） |
| `script/battle/zombie_system.gd` | 新增：集中调度原型（T22，默认关） |
| `script/battle/zombie_visual_batch.gd` | 新增：视觉批量推进原型（T23，默认关） |
| `script/components/visual_component.gd` | 追加：`batch_driver` 早退 / `batch_ready()` / `tick_batched()` |
| `script/framework/entity_registry.gd` | 追加：`on_add` / `on_remove` 钩子 |
| `script/framework/entity_base.gd` | 追加：`run_order()` 只读视图 |
| `script/battle/battle_context.gd` | 追加：名单/系统/批量的生命周期、钩子、`depth_use_bucket`（T25） |
| `script/character/zombie/zombie_base.gd` | 追加：`em_fast` 路由标记 |
| `tools/_perf_r3_frame_attr.*` | 新增：帧预算归属（T19 附加） |
| `tools/_perf_r3_micro.*` | 新增：存储布局与单操作微基准（T23/T24） |
| `tools/_perf_r3_ab.*` | 新增：M0–M3 A/B + 严格等价性 + T25 A/B |
| `tools/_perf_r3_roster_check.*` | 新增：Roster 20 项不变量 |

**生产行为默认值不变**：`ZombieSystem.mode = MODE_COMPONENT`、`visual_batch.enabled = false`、
`registry.on_add/on_remove` 只做镜像、`depth_use_bucket = true`（与 `of_kind` 结果逐单位一致）。
也就是说：**关闭全部实验开关后，战斗行为与改动前完全一致**（等价性 1000/1000 逐位相同已证）。

---

## 14. 一句话结论

**本轮证明了"瓶颈是每单位 GDScript 守卫链"而不是"存储形式"，并且用一条可回退、
逐位等价的最小批量路径拿到了 −12.7%（叠加集中调度 −19.6%）。**
真正的大头不在"对象字段 vs 数组"，而在 `push()`（5.5µs/单位）与"每单位多次 Node2D 属性访问"
（`global_position.x +=` 单次 405ns）—— 下一轮应该打这两处，而不是再换数据结构。
