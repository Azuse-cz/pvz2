# 项目当前状态

> 只记**当前**状态：里程碑、活动任务、阻塞、最近实际验证。稳定架构见 `docs/PROJECT_PROFILE.md`，
> 事实该写哪里见 `docs/AI_MEMORY.md`。**旧报告与历史快照不得覆盖本页**。
> 最后核对：**2026-11-28 12:15（GMT+8）**（仅指下方已记录快照的时间，不代表当前 Git 状态）。
> 当前技术主线：**用户明确要求 GPU 动画 / 1000+ 单位性能**（`CONFIRMED`，2026-11-27）。
> 性能硬约束见 `AGENTS.md` §0 规则 11——**不得降低逻辑计算频率换 FPS**。

## 1. Git 状态：最近一次**已记录快照**（历史，非当前）

> ⚠️ 下表是 **2026-11-27 21:47–21:50 的历史快照**，保留原值与原核对时间作为证据。
> **本页不保证当前本地 HEAD / 工作区 / `origin/main` 与该快照一致**——远程已继续前进。
> **每次新任务开工必须现场执行并报告以下四条命令**，不得把本表当当前状态，也不得从报告推断工作区干净：

```powershell
git rev-parse HEAD
git branch --show-current
git status --short
git ls-remote origin refs/heads/main
```

| 项 | 快照值（2026-11-27 21:47–21:50） | 核对命令 / 时间 |
|---|---|---|
| 项目根 | `D:\godot\工程\pvz2同人gpu动画版` | `git rev-parse --show-toplevel` |
| 本地分支（快照） | `main` | `git branch --show-current` |
| **本地 HEAD（快照，完整 SHA）** | `564a52e7f633323c048f4cc56ca5e3a8c059aac2`（`文档规范`） | `git rev-parse HEAD`，21:47 |
| 本地工作区（快照） | 当时不干净：第二轮环境记忆整改在途改动未提交（文档 / Skill / 配置 / 验收 / backup 说明，无游戏代码） | `git status --short`，21:50 |
| Godot | `4.7.stable.official.5b4e0cb0f` | `dev.ps1 doctor` |
| 执行策略提示 | 本机默认策略禁止直接跑 `.ps1`，需 `Set-ExecutionPolicy -Scope Process Bypass` | — |

**远程状态（快照，单列，不覆盖本地 HEAD）**

| 项 | 快照值 | 核对命令 |
|---|---|---|
| `origin/main` SHA（快照） | `564a52e7f633323c048f4cc56ca5e3a8c059aac2` | `git ls-remote origin refs/heads/main` |
| 本地与远程关系（快照） | 当时同步（本地 HEAD == `origin/main`） | `git log -1 --oneline --decorate` + `git ls-remote` |
| 提交状态 vs 工作区 | 已提交部分与未提交改动分开判断，不与提交状态混为一谈 | `git status --short` |

> **动态事实声明**：不得用远程 SHA 替代本地 HEAD；不得从报告推断当前工作区干净；不得自动
> fetch/pull/reset 强行对齐。远程不可访问写 `UNKNOWN/BLOCKED`。若未来更新本快照，必须同时记录
> **核对时间、完整 SHA、工作区摘要、远程读取是否成功**。
> 上一轮曾因本页写"工作区干净"与实测冲突导致冷启动 FAIL，故明确此处为带时间戳的历史快照。

## 2. 当前阶段

**GPU 动画迁移期**（`CONFIRMED`）：12 个单位都有烘焙数据并经 manifest 自动接线，但
**只有向日葵用 XML 直烘数据、只有普通僵尸是 standalone（删 AP）**，其余单位仍是
"GPU 画、AnimationPlayer 继续跑方法轨/根运动"的混合路径。细节见
`docs/GPU动画_总览_20261122.md`。

## 3. 活动任务（最多 3 项，**按用户当前技术主线排序**）

**用户当前主线**：GPU 动画迁移 + 1000+ 单位性能提升，**且必须保持原有逻辑计算频率**
（`AGENTS.md` §0 规则 11）。测试红项**不一律**是性能工作的前置门槛，按是否真正阻塞当前工作分类。

| # | 任务 | 状态 | 依据 |
|---|---|---|---|
| 1 | **1000 单位性能目标**（90–120fps，保持逻辑频率） | `目标未达成`。**当前基线**（2026-11-28 第二轮同时段 A/B）：1000 僵尸 **36.984 ms/tick**（42.414→36.984，−12.8%）、100 档 3.799 ms/tick；距 90–120 fps 要求 tick ≤4–6 ms，即还需再降 **6–9 倍**。1000 档窗口 407→377 ms（2→3 fps）只作方向证据。见 §5.2 |
| 2 | 把剩余 11 个单位切到 `gpu_xml` 烘焙（僵尸坐标未标定） | `未开始` | `docs/GPU动画_总览_20261122.md` §7 |
| 3 | 测试红项按阻塞性分类处理（见 §4） | `未开始`；其中 `zombie_stage_test` 直接挡 GPU 回归验证 → 与主线相关，优先；其余（关卡预置 / `.tres` 解析 / 写死断言）按是否阻塞排期，**不自动成为性能工作前置** | §4、`docs/TEST_MATRIX.md` |

**压力负载**：保留现有 `level_1.json` 关卡与真实战斗场景作为压测负载（`tools/_perf_bench.tscn`
复用关卡的 `pre_plants` 铺植物 + 手放僵尸）。**不另建工程、不拆出新的压力测试系统**，
也不为"测试更独立"改动关卡/真实战斗。

## 4. 阻塞与已知问题

1. **3 个植物预制体加载失败**：`bonkchoy.tscn` / `potatomine.tscn` / `wallnut.tscn` 首行
   `Parse Error: Failed`，连带 `animation_library.tres` / `idle.tres` / `plantfood.tres` /
   `water.tres` 共 18 条资源错误（启动日志实测）。→ `wallnut_test` / `bonkchoy_test` 第 1 条断言即中断。
2. **`level_1.json` 被改成满格向日葵测试场**（`pre_plants` 覆盖 9×5 全部 45 格）：
   `data_catalog_test` 断言"预置 4 株"→ 红；`debug_console_test`「2 列 2 行本来是空的」、
   `cabbagepult_test`「能生成（1 列 1 行）」、`gargantuar_state_test`「初始是 eat」都是
   "出生格已被占"的连锁反应。
3. **测试断言写死数量**：`flow_test`「可选植物 7 种（实际 8）」是卡池加了寒冰卷心菜。
4. `zombie_stage_test` 停在「容器节点齐全」：`zombie_tutorial.tscn` 已无 `Point/part_*` 美术子树。
5. `dev.ps1 guard` 空转：`tools/restamp_scene_hash.py` 不存在（TD-001）。

## 5. 历史验证快照（2026-11-27，**历史基线 / 非当前**）

> ⚠️ 本节是 **2026-11-27 的历史基线**，保留原值供追溯；**当前性能基线以 §5.2（2026-11-28 第二轮）为准**。
> 其中的 `43.12ms / 约 2fps` 与第一轮 `40.751ms` 都是已被后续轮次取代的历史值，不得再当"当前"引用。

逐套 `Godot_v4.7-stable_win64_console.exe --headless --path . res://tests/<x>.tscn`：

| 套件 | 结果 | 套件 | 结果 |
|---|---|---|---|
| `armor` | **26/26 PASS** | `data_catalog` | 64/65 FAIL |
| `newspaper` | **27/27 PASS** | `smoke` | 11/13 FAIL |
| `flag` | **13/13 PASS** | `sun` | 35/40 FAIL |
| `events` | **20/20 PASS** | `stage` | 4/5 FAIL（中断） |
| `world` | **38/38 PASS** | `console` | 76/77 FAIL |
| `music` | **13/13 PASS** | `flow` | 95/98 FAIL |
| `import`（A2） | **exit 0，0 SCRIPT ERROR** | `cabbage` | 9/10 FAIL（中断） |
| — | — | `gargantuar` | 49/59 FAIL |
| — | — | `wallnut` / `bonkchoy` | 0/1 FAIL（中断） |

性能（`tools/_perf_bench.tscn`，1280×720、vsync 关、RX 6750 GRE 10GB、Godot 4.7）：

| 场景 | 帧时间 avg / p50 | fps | 60Hz tick 成本 |
|---|---|---|---|
| 45 株向日葵 | 0.39 / 0.32 ms | ~2569 | 0.85 ms |
| +100 僵尸（草坪外排队） | 2.52 / 1.73 ms | **397** | **4.23 ms** |
| +100 僵尸（已在啃） | 3.77 / 2.46 ms | 265 | — |
| +300 / +500 / +1000 僵尸 | 92 / 209 / **407 ms** | 11 / 5 / **2** | 13.6 / 22.2 / **43.1 ms** |

> 目标（1000 只 90–120fps，帧预算 8.3–11.1ms）**未达成**；上表是实测，不是外推。
> `ca6435c`（UnitRef 合并 + 类型缓存）把 100 僵尸档从 4.39ms/228fps 提到 2.52ms/397fps，
> tick 从 5.89ms 降到 4.23ms。

> **优先级口径（2026-11-27 修订）**：用户当前技术主线是 **GPU 动画 + 1000+ 单位性能**。
> §7 的下一步按此主线排；测试红项只处理真正阻塞当前工作的（如挡 GPU 回归验证的
> `zombie_stage_test`），其余按独立任务排期，**不再作为性能工作的统一前置门槛**。

### 5.1 性能任务包第一轮（2026-11-28，HEAD `cf399fd`）

证据与全部原始数据见 `docs/reports/PERF_TASKPACK_ROUND1_20261128.md`。同一台机器、
同一负载（`level_1` 的 45 株向日葵 + 草坪外排队僵尸），每档 5 次重建：

| 负载 | 改前 ms/tick（两次跑） | 改后 ms/tick | 备注 |
|---|---:|---:|---|
| +100 | 4.536 / 4.440 | 4.225 | 跨运行噪声 2% |
| +300 | 13.600 / 12.711 | 12.316 | 同代码两次差 6.5%，不可单点归因 |
| +500 | 21.481 / 21.317 | 20.456 | 同上 |
| +1000 | 41.894 / 42.405 | **40.751** | −3.3%，超出噪声；仍约 3 fps |

- 成本线性（≈43 µs/僵尸），无 O(N²) 征兆；`push` 实测 5.7 µs/单位，其中两次渲染 API 调用只占
  **0.37 µs** → 93% 在 GDScript 侧。
- `MultiMesh.buffer` 整块写入在真实分槽拓扑（155 槽 × capacity 128、平均 6.7 单位/槽）下
  **比逐实例 Setter 慢 5.1–25.7 倍**，已结论 `NOT_WORTH_DOING`。
- 保留的生产改动只有 3 处（`UnitRef.mm` / fallback 状态缓存 / 草坪外 tuning 缓存，+43 −7 行）；
  Transform 脏检查实测对移动单位 +10~18% push，**已回退**。
- 正确性闸门：新增 `tools/_perf_gpu_invariant.tscn`（2900 项不变量，含"全部停下后位置必须精确一致"）。
- 测试红项与 11-27 完全一致（`validate 64/65`、`test 11/13`、`gargantuar 49/59`、`stage 4/5`），
  无新增回归；`armor 26/26`、`newspaper 27/27`、`flag 13/13` 全绿。

### 5.2 性能任务包第二轮（2026-11-28，T10–T18）

证据见 `docs/reports/PERF_TASKPACK_ROUND2_20261128.md`。**同时段 A/B**（1000 僵尸 + 45 向日葵，
每档 5 次重建，改前/改后连续两轮）：

| 档 | 改前 ms/tick | 改后 ms/tick | Δ |
|---|---:|---:|---:|
| +100 | 4.463 | 3.799 | −14.9% |
| +300 | 12.705 | 10.853 | −14.6% |
| +500 | 21.267 | 18.604 | −12.5% |
| +1000 | 42.414 | **36.984** | **−12.8%** |

- 主要来源：`BuffComponent.move_multiplier()` 在**零 buff** 时仍构造 lambda `Callable` +
  `_buffs.values()` 拷贝（0.75µs/次、每单位每 tick 调 2 次）；加空表快路后 1000 档 −3.0ms。
- 其余保留项：`_sa_ground` 预编译为 `PackedVector2Array`（5425 样本逐项精确等价）、
  `MoveComponent._vis()` 生命周期缓存、`EntityBase` 组件分发去掉每帧 `is_instance_valid`（不可归因）。
- 明确不做：全局速率按 tick 缓存、push 入口检查瘦身、tint 快路（都低于噪声且有语义/风险代价）。
- `_sweep_dead` 双容器疑点已排除：旁路 `queue_free`（摘掉 registry）后 `_exit_tree` 仍把
  `_units` 与 `slot["units"]` 同时摘干净（425→294，0 项不一致）。
- 窗口帧时间：1000 档 407.16→376.52 ms（2→3 fps）、300 档 82.00→65.67 ms（12→15 fps）。
  **帧率仍不可用**；距 90–120 fps 还需 tick 再降 6–9 倍。窗口探针是 1.5s 定窗，1000/500 档
  只有 3–8 帧样本，**只作方向证据，不得当精确 FPS 达标依据**。
- 分段是**含式计时、禁止重复相加**：`ent 组件` 32.562 ms 已包含 `vis GPU` 8.965 ms；`vis GPU`
  又包含 `push` 5.479 ms 与动画时钟 4.848 ms。占比只能在同一层级内比较。



## 6. 近期完成

| 日期 | 内容 | 证据 |
|---|---|---|
| 2026-11-28 | 性能任务包第二轮（T10–T18）：buff 空表快路 + ground 预编译 + `_vis` 缓存，1000 档同时段 A/B **42.41→36.98 ms/tick（−12.8%）** | `docs/reports/PERF_TASKPACK_ROUND2_20261128.md` |
| 2026-11-28 | 性能任务包第一轮：push 引用缓存（T03）+ 两处热路径缓存（T05/T06），1000 档 42.2→40.8 ms/tick；`buffer` 与 Transform 脏检查均按实测否掉 | `docs/reports/PERF_TASKPACK_ROUND1_20261128.md` |
| 2026-11-27 | GPU 动画单位记录合并（`UnitRef`）+ 类型数据缓存；`push` 每单位 ≈3µs | `ca6435c`、`tools/_perf_bench.gd` 的 `_push_cost` |
| 2026-11-27 | 烘焙数据进程级共享缓存 + 启动预热（746ms → 重开 0ms） | `docs/GPU动画_性能与缓存_20261127.md` |
| 2026-11-27 | 环境记忆整改：`docs/AI_MEMORY.md`、接手文档收敛、3 个新 Skill | `docs/reports/ENVIRONMENT_MEMORY_REBUILD_20261127.md` |

## 7. 下一步（按用户 GPU / 性能主线，**保持逻辑计算频率**）

1. 性能（主线）：**当前基线 36.984 ms/tick（1000 档）**。剩余热点的约 81% 是"每单位每 tick
   走一遍 GDScript 对象图"（`ent 组件` 32.562 ms 含式、`ent _on_tick` 8.016 ms），
   小缓存类微优化已到边际收益递减。
   统一执行顺序（依据 `docs/reports/PERF_TASKPACK_ROUND2_20261128.md` §12.5）：
   **现场重测 → 组件级成本拆解 → 执行顺序 / 副作用审计 → shadow roster → entity-major dispatch A/B
   → 只在时序被证明安全时做 phase-major batch → 单一数据权威的局部数组批处理原型**。
   允许方向：集中调度、紧凑执行记录、数组批处理、数据布局、减少 GDScript 调用开销、GPU 表现迁移；
   每项都要测量与回归，低于噪声底的变化不得宣称收益。
   **降频 / 隔帧 / 按可见性跳过玩法更新已禁止**（`AGENTS.md` §0 规则 11），不再列为候选。
   **不重做** `MultiMesh.buffer` 整槽写入与 Transform 脏检查：两者已有明确否决证据（第一轮报告）。
   低风险可选补项（各自 <2%，需 A/B 确认）：PerfProbe 调用点门控、StateChart 缓存当前 `StateNode`。
2. GPU 覆盖：僵尸 XML 坐标标定，之后批量把 `gpu/` 换 `gpu_xml/`。
3. 与主线相关的测试阻塞：`zombie_stage_test` 若挡住 GPU 回归验证则优先修。
4. 其它红项（3 个植物 `.tres` 解析、`level_1.json` 满格测试场、写死断言）按独立任务排期，
   **不作为性能工作的统一前置门槛**。决定 `level_1.json` 去留时保留现有真实关卡作为压力负载，
   不为测试独立而另建工程。

## 8. 状态语义（避免把目标写成结果）

- **已实现**：代码/数据里存在。
- **已实测**：指定日期用明确命令跑过，附退出码/输出。
- **目标未达成**：有目标值且实测差距明确（如 1000 单位 fps）。
- **仅支持压测**：脚本有能力跑到该档位，不代表已跑过或达标。
- **已决定未实施** / **未验证**：写清楚，别混进"完成"。
