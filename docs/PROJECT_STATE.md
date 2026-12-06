# 项目当前状态

> 只记**当前**状态：里程碑、活动任务、阻塞、最近实际验证。稳定架构见 `docs/PROJECT_PROFILE.md`，
> 事实该写哪里见 `docs/AI_MEMORY.md`。**旧报告与历史快照不得覆盖本页**。
> 最后核对：**2026-11-29 19:05（GMT+8）**（仅指下方已记录快照的时间，不代表当前 Git 状态）。
> 当前技术主线：**用户明确要求 GPU 动画 / 1000+ 单位性能**（`CONFIRMED`，2026-11-27）。
> 逻辑步长：**60 Hz**（`CONFIRMED`，2026-11-29 22:44 由 30 Hz 改回；用户判定 30 Hz 下位移采样太粗、
> 手感与动画都怪。改回时同步把 `MoveComponent.ground_jump_threshold` 80 → 40，见 `AGENTS.md` §5、
> `docs/角色位移与速率.md`）。
> 性能硬约束见 `AGENTS.md` §0 规则 11——**不得降低逻辑计算频率**，以当前 `project.godot` 配置为准。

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

**GPU 动画迁移期**（`CONFIRMED`）：12 个单位都有烘焙数据并经 manifest 自动接线。
**用 XML 直烘数据的是向日葵与菜问**（菜问 2026-12-06 迁入，见排错链路 §28）；
**2026-12-06 起全部植物 + 普通僵尸 + 巨人僵尸都是 standalone
（删 AP，组件用烘焙数据自驱）**——植物与僵尸同一条路径；读报僵尸这类仍保留
"GPU 画、AnimationPlayer 跑状态机"的混合路径。选卡预览（展示台 / "即将来袭"）已由图层的
渲染帧驱动，不再是一张定格图。细节见 `docs/GPU动画_总览_20261122.md` 与
`docs/GPU动画_排错链路_20261122.md` §16–§18。

## 3. 活动任务（最多 3 项，**按用户当前技术主线排序**）

**用户当前主线**：GPU 动画迁移 + 1000+ 单位性能提升，**且必须保持原有逻辑计算频率**
（`AGENTS.md` §0 规则 11）。测试红项**不一律**是性能工作的前置门槛，按是否真正阻塞当前工作分类。

| # | 任务 | 状态 | 依据 |
|---|---|---|---|
| 1 | **1000 单位性能目标**（90–120fps，保持逻辑频率） | `目标未达成`。**当前基线**（2026-11-28 T49，7 次重建）：1000 僵尸 **36.007 ms/tick**（p50 35.873、std 0.312）；同配置 A/B 相比旧通用调度 **−4.71%**。距 90–120 fps 要求 tick ≤4–6 ms，即还需再降 **6–9 倍**。见 §5.3 |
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
5. ~~`dev.ps1 guard` 空转：`tools/restamp_scene_hash.py` 不存在（TD-001）~~ →
   **2026-12-04 守卫整体删除（TD-001 CLOSED）**，不再计入阻塞；场景 diff 改为人工核对。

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

### 5.3 集中调度 / 数据导向批处理 T43–T50（2026-11-28）

完整证据见 `docs/reports/PERF_DISPATCH_T43_T50_20261128.md`（上一阶段 T40–T42 见
`docs/reports/PERF_DISPATCH_T40_T42_20261128.md`）。

- **保留**：`EntityBase` 在组件登记时编译 `_run_order`（`_tick_order` 的有序子序列，去掉
  Health/Armor/Attack/DamageStage 四个空 tick 组件）；同配置 A/B（7 次重建、模式轮换）
  100/300/500/1000 分别为 **−2.66% / −2.47% / −3.87% / −4.71%**。
- **否决并已删除**：操作码 + 类型化直调（实测 **+9~13%**）；Move 的 PackedArray 后端
  （实测 **+11~17%**，`move_component.gd` 已还原为检查点版本，`MoveDataStore` 已删）。
- **phase-major**：`NO-GO / NOT IMPLEMENTED`（6 个语义反例，见 T41）。
- **T49 四档 bare tick（7 次重建）**：3.780 / 11.055 / 18.321 / **36.007 ms**（std 0.124/0.185/0.201/0.312）。
  与 T40 基线（3.742 / 10.529 / 18.022 / 36.677）属同量级，跨运行漂移 3–6.5% 大于本次收益，
  **结论只认同进程 A/B**。
- **T48 回归**：`smoke 11/13`、`sun 35/40`、`newspaper 27/27`、`armor 26/26`、`gargantuar 49/59`、
  `stage 4/5`、`events 20/20`——与基线逐项一致，**新增失败 0**。
- **决策**：`PARTIAL GO`（只保留执行记录层）。
- 已知未解决：`_perf_move_equiv` 轨迹探针本身不确定（同代码两次差 114/360 行），不可作等价性证据。

### 5.4 GPU 动画 CPU 热路径 G60–G66（2026-11-28）

完整证据见 `docs/reports/PERF_GPU_HOTPATH_G60_G66_20261128.md`。

- **保留**：`VisualComponent._sa_tick` 已算出的帧号直接传给 `GpuUnitAnim.push()`（G61），
  不再用同一份时间重算一次。push 内同瞬间比较：**125,345 次 push、0 次不一致**。
  A/B（7 次重建）1000 档 **−0.22%**（噪声内），100/300 档 −6.5%/−3.4%（判为运行漂移，不宣称）。
- **否决**：transform 脏写（G63）：1000 档 **+0.66%**，每 tick 只省 73 次 setter，已完整回退。
- **未实现**：shader 时钟（G62）——`level_1` 负载里所有烘焙状态都带 Ground，白名单为空；
  可移除上限实测 **0.636 ms/tick（1.8%）**（45 株植物整个 Visual tick），低于 5% 门槛。
- **维持现状**：读报僵尸 AP+GPU 双跑（G64）——7 个状态全带 Ground，关闭 AP 会破坏根运动，且不在压力负载。
- 测试：`smoke 11/13`、`newspaper 27/27`、`sun 35/40`、`armor 26/26`，与基线一致，新增失败 0。
- 10 秒窗口：300 60.26 ms / 500 191.76 ms / 1000 **360.03 ms（3 fps）**，无数量级变化。
- **结论 `PARTIAL GO`**：只留 G61。GPU 提交侧已接近下限（transform 每单位每 tick 一次、custom 只按变化写）。



### 5.5 普通僵尸集中式运行时 ROUND3（2026-11-29，T19–T26）

完整证据见 `docs/reports/PERF_TASKPACK_ROUND3_20261129.md`（开工 HEAD `936467a`，未做任何 Git 写操作）。

- **基线（实测，5 次重建）**：1000 僵尸 **38.441 ms/tick**（p50 37.490、std 1.498），
  100/300/500 档 3.902 / 11.350 / 19.425；≈38µs/单位，线性无 O(N²)。
- **口径纠正（本轮最重要的发现）**：饱和区**窗口帧时间 ≈ 8 × tick**（引擎
  `max_physics_steps_per_frame = 8` 补偿），停掉逻辑 tick 后 425ms → 16.6ms。
  渲染（隐藏 1000 单位）与物理（关 2000 个 Area2D）都测不出影响。
  **零逻辑时的帧时间地板 13–18ms（55–76fps）** → 120fps 不是"tick 归零"就能到。
- **组件级成本（T42 探针，1000 档）**：`visual` 21.1µs/单位（54%）、`move` 12.7µs（31%）、
  `_on_tick`（状态机）14.9ms/1000、深度排序 3.0ms/1000。
- **T21 Shadow Roster**（`script/battle/zombie_roster.gd`，已接入、只镜像）：紧凑数组 +
  swap-remove + generation Handle，注册表 `on_add/on_remove` 钩子同步；**不变量自检 20/20 PASS**。
- **T22 集中直调**（`script/battle/zombie_system.gd`，默认 `MODE_COMPONENT`）：
  同进程模式轮换 A/B **−3.85%**（1000 档），300 档冒烟 +2.65% → `PARTIAL`，仅作实验路径。
- **T23 视觉批量推进**（`script/battle/zombie_visual_batch.gd` + `VisualComponent.tick_batched`，
  默认关闭）：1000 档 **−12.74%**；叠集中调度 **−19.61%**（44.296 → 35.610 ms/tick）。
  **等价性 1000/1000 单位逐位相同**（同状态 A/B：动画时间 / 帧号 / 根运动位置 / tint / MultiMesh custom）。
- **T24 根运动脱离 Node2D**：单独做只值 0.28ms/1000（0.65%，低于噪声）→ `NO-GO`；
  其价值只能通过批量循环兑现（已在 M1/M3 内）。
- **T25 深度排序**：`bucket_of` 替代 `of_kind` 的数组复制 = −1.5%（噪声内），`z_index` 逐单位一致
  → 保留但**不宣称提升**；增量排名/行内有序数组**未实现**（收益上限 5%、穿模风险，等 tick < 20ms 再谈）。
- **回归**：`armor 26/26`、`newspaper 27/27`、`flag 13/13`、`events 20/20` 全绿；
  `smoke 11/13`、`gargantuar 49/59` 与基线逐项一致，**新增失败 0**。
- **微基准（本轮新增证据）**：纯数值循环里数组比对象字段快 37%（289 vs 462 ns/单位/8 读写）；
  `Node2D.position` 写 197ns、`global_position.x +=` **405ns**、`Dictionary[Object].get` 116ns、
  `MultiMesh.set_instance_transform_2d` 80ns；批量视觉循环理论上限 **0.389µs/单位**（现状 21.1µs）。
- **判定**：集中式 OOP 保留（宿主）、SoA 有条件（只能整段数值化）、组件不退出运行时、
  特殊单位继续 OOP、**暂不评估 C++**（门槛：做完 push 槽位批量化 + move 位置进数组后 tick 仍 > 12ms）。

### 5.6 普通僵尸批量运行时 · 第二阶段热点（2026-11-29 R4，T27–T36）

完整证据见 `docs/reports/PERF_TASKPACK_ROUND4_20261129.md`（开工 HEAD `936467a`，无 Git 写操作）。

- **计时口径（本轮校准）**：手动连调 `ctx._physics_process`、引擎真实回调单步、渲染帧时间**三者必须分开**。
  1000 僵尸 queued 档：真实回调单步 **44.75ms**、手动 M0 **40.99~46.39ms**（比 1.09）、
  帧 **402.16ms = 8 步 + ≈44ms 非步进**。**R3 的 `425/8=53.16` 是错误推导**（把每帧一次的
  渲染/引擎开销摊进了物理步），不得再引用。
- **同进程 A/B（5 轮轮换）**：M0 46.195（std 3.42）/ M1 36.203（−21.6%）/ M3 **33.995（−26.4%，std 1.16）**。
  另一种负载（"每帧重启移动"）M0 53.533 / M1 44.077 / M3 43.178（−19.3%）。
  **批量路径更快且波动更小**；但 M0 自身跨轮极差 26% > 任何差值，幅度只能给区间（−13%~−26%）。
- **`push()` 分段（1000 档，含 0.33µs/段计时下限）**：入口守卫 1.20µs、帧号换算 0.96、
  记录获取 0.79、绑定取用 0.72、`set_transform` 0.50、`set_custom` 0.40、Transform 组装 0.19、
  custom 比较 0.23；直接 push 7.41µs/单位。**前四段才是真目标**。
- **T30 隔离 push A/B**：6.243 → `typed_frames` **5.530（−11.4%，超出 5.1% 噪声）** →
  `direct_ref` 5.275（−4.6%，**噪声内**）。输出逐实例一致（Transform/custom 0 不一致）。
  **`slot_major` 判 `NO-GO`**：−2.7%（噪声内），且实测到 `push` 会在遍历中途换槽并改写正在遍历的数组
  （越界 20+ 次），正确实现需延迟换槽，不值得。
- **T28 边界测试（新增 `tools/_perf_r4_batch_test.tscn`）**：34 条断言 **32 pass / 2 fail**。
  **发现并修复真实缺陷**：`VisualComponent.batch_ready()` 未判 `enabled`（死亡/禁用单位仍报"可批量"）。
  未通过的是"非循环动画时间夹取 + `_sa_done`"两条，**根因未定位**，记 `PARTIAL`。
  已证明"批量推进后同一 tick 的 `tick()` 不会再推进"（只走一条路径）。
- **T32 Move 分段（1000 档 walk，含计时下限）**：**步幅标定 3.17µs**、off-lawn boost **2.43**、
  位置写入 **2.22**、格位同步 **1.83**、地面采样 1.29、失败线 0.90、速度平滑 0.55、动画名 0.54、入口 0.23。
  分支命中：`ground=998 / speed=0 / boost=998 / 跨格=9`（每帧）。
- **T33 Move SoA：`NO-GO`（有证据）**：Move 成本集中在"重算速度链 / 读写节点位置 / 格位查询"，
  没有一段是"对象字段访问"；数组化不动这三段（与 T47 的 +11~17% 反例一致）。未写原型代码。
- **T34 无逻辑帧时间归因（本轮最大发现）**：`full 461ms → no_tick 16.03ms`，这 16ms 拆开是
  **AnimationPlayer ≈ 9.8ms**、节点处理 ≈ 1.9ms、可见绘制 ≈ 3.1ms、Area2D ≈ 0.6ms、引擎底噪 ≈ 1.2ms。
  场景计数 `nodes=26012 / canvas=551 / AnimationPlayer=271（266 active）/ GPU 槽=156 / draw=285`。
  **266 个 AP 全来自 45 株植物及其 FX 子场景** → "植物切 standalone"有了价签（≈5ms/半数 AP）。
  R3 把"隐藏后剩 13ms"全算成绘制是**过归因**（隐藏只省 3.1ms）。
- **回归**：`armor 26/26`、`newspaper 27/27`、`flag 13/13`、`events 20/20` 全绿；
  `smoke 11/13`、`gargantuar 49/59` 与基线逐项一致，**新增失败 0**。
- **开关决策**：VisualBatch / `typed_frames` = `EXPERIMENTAL`（继续默认关闭）；
  `direct_ref` / `slot_major` / Move SoA = `NO-GO`。**本轮没有任何开关改为默认启用**。
- **下一步（证据最强）**：① 植物 AP 收口（≈9.8ms/帧，先做 5 株抽样）；② Move 速率链 + 棋盘常量缓存
  （≈5.6µs/单位）；③ `typed_frames` 补整 tick A/B 后推进默认启用；④ 位置写入合并（2.2µs/单位）。

### 5.7 GPU 动画与模拟热路径 · R5 修订轮（2026-11-29，T37–T45）

完整证据见 `docs/reports/PERF_TASKPACK_ROUND5_CORRECTED_20261129.md`，
WOC 对照见 `docs/reports/WOC_GPU_ARCH_COMPARE_20261129.md`（开工 HEAD `936467a`，无 Git 写操作）。

- **T37 推翻 R4 的推断（重要）**：R4 说"266 个 AP 全在植物侧"未经验证，已证伪。
  实测 312 个 AP：**262 个是僵尸侧 `PlantFoodUniversal/AnimationPlayer`**（叶绿素携带者电弧，
  `scenes/effects/plant_food_universal.tscn`，160 轨，持续播放）、45 个植物 `PlantFoodFx`（**未在播**，
  禁用无影响）、5 个推车。`no_tick` 下禁用僵尸侧 AP：**16.19 → 5.10 ms（−11.1ms）**。
  逐实例清单 `docs/reports/AP_AUDIT_R5_20261129.json`。纯 GPU 已证：僵尸 1000/1000、
  植物 45/45 都 `_sa=true` 且无主 AP —— 残存 AP 全是**附属 FX**，主美术确实纯 GPU。
- **T38 WOC 对照**：`MATCH` 7 / `GAP` 6 / `NOT_APPLICABLE` 3。三个候选：
  ① 帧号下放 shader（成本 0.96µs/单位）② 状态区间 per-slot uniform ③ 阴影/电弧批次化（≈11ms/帧）。
  **不移植** `GraphicsBuffer`/`OnPerformCulling`/draw phase 拍平（Godot 无对等 API）。
- **T39 `typed_frames` 整 tick**：5 轮配对 M0 43.682 → 41.783（**−4.35%**，逐轮一致）→ 未达 5% 门槛，
  `EXPERIMENTAL` 继续默认关闭。
- **T40 Move 速率链 `NO-GO`**：唯一安全复用窗口是"无 buff"，而 R2 的空表快路已覆盖；
  跨 Buff tick 复用会改到期帧的 `walk_scale` 标定 → 不改。
- **T41 棋盘常量缓存 `NO-GO`**：已实现（`MoveComponent.board_cache` 默认 `false`，带解绑/换 ctx 失效链），
  整 tick 增量 ≈0.2ms（噪声内）。位置读写局部优化 `NOT RUN`（未证父链恒等变换）。
- **T42 非循环收尾 = 测试假设错误，非缺陷**：R4 用例绕过状态机直接 `_sa_start(die)`，
  收尾回调按"状态已切走"把视觉切回 walk。改走 `chart.change(&"die")`（生产路径）后
  **BatchTest 37/37 PASS**，并证明"时间从不越过 `_sa_len`、结束后停末帧、不被 idle 兜底抢走"。
- **T43 负载矩阵（PARTIAL）**：**true idle**（`move.enabled=false`，移动过的=0）28.03→22.46（−19.9%）；
  eating（170 只真在 eat）39.08→32.62（−16.5%）；mixed（仅 basic/cone/bucket 600 只）24.50→20.19（−17.6%）。
  eating 的伤害数值证据缺（探针属性名 bug 已修未重跑）；effects 负载未跑；读报/巨人未纳入 mixed。
- **T44 综合**：queued M0 43.682 / M1 37.109（−15.1%）/ M2 41.783（−4.35%）/ M3 **35.025（−19.8%）**；
  四负载方向一致。真实帧时间本轮未重测。
- **T45 回归**：`armor 26/26`、`newspaper 27/27`、`flag 13/13`、`events 20/20` 全绿；
  `smoke 11/13`、`gargantuar 49/59` 同基线；Roster 20/20、BatchTest 37/37，**新增失败 0**。
- **开关决策**：VisualBatch / `typed_frames` = `EXPERIMENTAL`；`board_cache` / T40 / `direct_ref` /
  `slot_major` / Move SoA = `NO-GO`。**生产默认值未变**。
- **下一步（证据最强）**：① 叶绿素电弧批次化/GPU 化（≈11ms/帧）② 阴影合批（1000 个 Sprite2D）
  ③ 帧号下放 shader（0.96µs/单位）④ VisualBatch 真实帧 + effects 负载确认后升 SHIP。

### 5.8 GPU 动画 / FX / 阴影 · R6（2026-11-29，T46–T55）

完整证据见 `docs/reports/PERF_TASKPACK_ROUND6_20261129.md` 及四份子报告。开工 HEAD `936467a`，无 Git 写操作。
**用户本轮把 `tuning_all.gd` 的 `plantfood_carrier_chance` 改为 0**，K0 基准天然为 0 载体。

- **T51 `SHIP`（本轮唯一默认值变更）**：`ZombieVisualBatch.DEFAULT_ENABLED = true`。
  正确性 **45/45**（新增 Buff 到期 30 tick、击退 20 tick、walk→eat→walk 三组配对）；
  K0 真实帧 100 僵尸屏内 2.66→**2.24ms**（−16%）、1000 僵尸 tick 44.408→**38.623（−13.03%）**；
  回归（批次开启状态下）新增失败 0。顺带修掉 `ctx.reset()` 硬编码 `set_enabled(false)` 的潜在缺陷。
- **T46 FX 审计**：`plant_food_universal.tscn` = 20 节点 / **16 Sprite2D** / 1 AP / 2 动画（0.7s 非循环，
  step 0.033）/ **160 轨**（transform/modulate/visible/texture/z_index 各 32）/ **0 条 method 轨** /
  6 纹理 / 0 材质。逐轨 JSON `docs/reports/PLANT_FOOD_FX_TRACKS_R6.json`。
- **T47/T48 `NOT RUN`（有理由）**：生产载体概率 = 0 → 烘焙/批量收益为 0；实现路径已固定
  （与 `GpuUnitAnim._anim_image()` 同构，每实例只需 `anim_time`），载体概率恢复即可接。
- **T49 ShadowBatch `NO-GO`**：原型可用（CanvasItem **304→160**），但 **draw call 137→137 不变**，
  帧时间差异在噪声内（"阴影全关"对照组甚至更慢）→ Godot 2D 已合批，减少节点数不减少提交。
  代码保留、默认关闭。
- **T50 Shader Clock `PARTIAL`**：成本证据 0.96µs/单位、两种编码方案（per-slot uniform 需复制材质 /
  per-instance custom+color）与语义清单已成文；**未改 shader**（预算不足以做双方案 + 等价性 + 整 tick A/B）。
- **T52 `BLOCKED`**：无 `godot-cpp`、项目非 .NET（机器有 dotnet）→ 不冒充 Godot 集成结果。
- **T53/T54 `PARTIAL`/`NOT RUN`**：K0 两档完成；K1/K2/K3 因载体概率=0 与 mixed id 缺失未跑；300–1500 未测。
- **目标差距**：100 单位档已远优于 120Hz 门槛（帧 2.24ms）；**1000 单位单 tick 38.62ms vs 16.67ms 目标，
  差 2.3 倍**，且全部是 GDScript 逐单位工作 —— 唯一增长路径（原生内核）被工具链挡住。

### 5.9 WOC 参考实现迁移 · 逻辑步长 30 Hz（2026-11-29）

完整证据见 `docs/reports/WOC_MIGRATION_20261129.md`。开工 HEAD `5f4c854`，未做 Git 写操作。
**用户本轮明确授权两件事**：以可读换性能（放弃组件化封装）、逻辑步长改为参考实现的 30 Hz。

- **逻辑步长 60 → 30 Hz**（`project.godot` 的 `common/physics_ticks_per_second`）。
  依据：参考实现 `50 dmg / 15 ticks = 100 dps` 与其 `_meleeDamagePerSecond = 100` 互证。
  **同 tick 率绑定的三个量已同步**：`ZombieBase` 索敌间隔由"3 帧"改成
  `ATTACK_SCAN_INTERVAL = 0.05` 秒；`MoveComponent.ground_jump_threshold` 40 → 80
  （每 tick 位移翻倍）；`BattleContext.BOX_WARMUP` 补注释（必须 ≥ 1 步长）。
  `tools/` 下三个常用探针的手动步长改为读 `Engine.physics_ticks_per_second`。
- **1000 单位真实帧时间（30 Hz，单次测量，已作废）241.22 → 76.26 ms**。
  **以 §7 的 3 次重复为准**：55 / 43 / 43 fps，`p50` 27.6–29.9 ms。
  零逻辑地板 **1.90–2.00 ms（500–527 fps）**。
- **口径纠正（重要）**：R4 的"零逻辑地板 13–18 ms"是 `plantfood_carrier_chance` 改成 0
  **之前**的快照（262 个叶绿素电弧 AP）。现在地板只剩 2 ms，**瓶颈 100% 在 GDScript 逐单位逻辑**。
  因此"帧 ≈ 8 × tick"只是"慢到跑满追帧上限"的症状，**不是天花板**。
  **体感门槛按 p50 算**：带步帧 = 帧地板 3.6 + tick，要进 16.7 ms 需 `tick ≤ 13 ms`；
  要 120 fps 体感需 `tick ≤ 7 ms`（1000 单位、30 Hz 逻辑）。
- **M1 Move 热路径**：`_perf_r4_move` 分段 **15.425 → 12.737 µs/单位（−17.4%）**。
  棋盘常量缓存 + 去掉标定里 `clock.speed` 读一次再除回去的往返 + 失败线先比较再求值 +
  格位内联 + boost 幂等短路 + 局部坐标（`_perf_m1_check` 5/5 证明父链恒等）。
  **后续 M3 再降到 10.950（见 §7）**。
- **M2 视觉推进 SoA**（`ZombieVisualBatch.MODE_SOA`，生产默认）：
  同进程 A/B（5 次重建、交替顺序）**1000 档 31.548 → 27.474 ms（−12.92%）**、
  100 档 3.426 → 3.072（−10.33%）。逐位等价 **16 字段 × 60 单位（`_perf_m2_equiv` 17/17）**。
  入门准入拆 `_verify`（4 次廉价读）+ `_append`（只处理新单位）；全量重建实测 4.1 ms 被换掉。
- **修掉一个真缺陷**：`BattleContext.reset()` 没清 SoA 数组 → 残留失效引用，
  1000 单位**每 tick 多 6 ms**。
- **回退一项**：`batch_ready()` 结果缓存（测试夹具直接改字段会让缓存失步，7 条断言红）。
- **回归**：17 套逐项与基线一致，**新增失败 0**。`_perf_gpu_invariant` 的 25 条 FAIL 为既有红项
  （`git stash` 后在改前代码上重跑同样 25 条）。
- **第二轮追加**（同日）：walk 索敌改格子索引（`_perf_scan_attr` 实测物理盒每 tick 499 次查询
  **0 命中**）→ `chart 宿主回调` 6.334→5.206；`StateChart` 缓存当前 `StateNode`；
  深度排序局部坐标（只 −1%，噪声内）。
- **第三轮追加**（同日，M3 系统内字段共享）：Move 的 `host.position.x` 四处读、
  `_vis()` 三处取压成各一次 → Move **12.685 → 10.950 µs/单位（−13.7%）**，
  1000 档 bare tick **26.66 → 24.605 ms（−7.7%）**。21 套回归新增失败 0
  （`potatomine 43/46` 用 `git stash` 对照确认是既有红项）。
- **第四轮追加**（同日，四块一起做系统内字段共享，M4/M5/M6）：
  - M5 深度排序：一次扫描拍 `_zx`/`_zline`/`_zvalid`，行内数组存 bucket 下标
    → **4.275 → 2.103 ms（−51%）**
  - M6 状态机：`PerfProbe.begin/end` 提到调用点（每 tick 省 4000 次静态调用）；
    `time_in_state` 只在 `auto_to` 非空时推进 → `chart 时间倍率` **1.455 → 0.718 ms**、
    `chart 转移检查` 1.098 → 0.747 ms；`_bleeds` 出生时缓存
  - M6 视觉批：`motion_scale()` 的前两项（`time_scale × speed_boost`）摊进 `_tsb` 数组
  - **1000 档 bare tick 24.605 → 22.575 ms**；真实帧 **6.58/6.59/7.78 ms → 152/152/129 fps**，
    p95 **29.4–29.9 ms**（卡顿幅度由 tick 决定，仍可感知）
  - `zombie_walk_test` 5 次重复 3 次红 → 是我自己的断言写错（90 tick = 3 秒 = 一个 walk 循环，
    `_sa_time` 回绕），改成看峰值 + 固定 `seed(777)`，之后 5/5 全绿
- **补测试空档**：新增 `tests/zombie_walk_test.tscn`（10/10 PASS）——`tests/` 里原本**没有**
  "僵尸确实在前进"的断言，本项目真实发生过"只播动画、人不动"的故障。
- **三条被实测否定的方向**（不要重试）：把行走并进视觉批（只有 `d.x` 可搬，0.28 ms）；
  深度排序坐标读取（−1%，瓶颈是 O(n) 校验本身）；phase-major 重排
  （`PERF_DISPATCH_T40_T42` §3.6 的 6 个语义反例，跨系统顺序不能动）。
- **环境修正**：`.godot/extension_list.cfg` 残留已删除的 `native/r9_probe/*.gdextension`，
  导致全部 Godot 进程退出码为 1、污染测试判定；已清空（备份 `.bak`）。
- **下一步（证据最强）**：① 把僵尸行走并进视觉批循环（位移直接读 `_gpts`，省 Node2D 往返，
  预计 −8 ms）② 状态机 enum switch 化（−4 ms）③ 深度排序 O(n) 校验廉价化（−1.5 ms）。

### 5.10 modern 第一天 + 1000 僵尸 · 编辑器内实测（2026-12-04，未提交工作区）

完整证据与口径见 `docs/reports/PERF_GOAL_MODERN1_20261204.md`。

- **口径**：编辑器二进制（debug）、D3D12、vsync 关、1280×720；**不是 release**（按用户要求不导发布版）。
  复现入口 `tools/_perf_goal.tscn`。
- **压测配置（用户指定）**：`level_1` 预置 45 株**向日葵**，`max_hp = 999999`、不产阳光
  （阳光掉落是帧率噪点）。预制体镜像已同步。
- **结果**：本体 **990 fps**（p50 0.78 ms）；**+1000 僵尸 217 fps**（排队/行走，p50 2.56）
  / **137 fps**（堆叠/啃食且全部可见，p50 4.23）；**+500 僵尸稳态 315 fps**。**两种 1000 档都过了 120**。
- **本轮修的真缺陷**：① `Trying to assign invalid previously freed instance` —— 啃食目标植物被释放后
  仍被赋给带类型局部变量，`_verify`/`_advance` 两处改成先判 `is_instance_valid` 再转类型；
  ② 每 tick 写 1000 个 `Node2D.position` 实测 **24 ms/帧**（每次移动要把 HurtBox/HitBox 两个
  Area2D 提交给物理服务器）→ 改成**分 4 相错开提交** + 远区不提交，逻辑位置 `_x` 仍逐 tick 精确。
- **顺带砍掉的非必要开销**：站桩单位不再因"全 0 的地面轨道"被迫走 AnimationPlayer（2.0→1.6 ms）；
  静止时整段跳过深度排序（1.2→0 ms）。
- **明确不做**：按可见性省略**逻辑**（规则 11）；"重叠砍纹理"（重叠判定本身 O(n)，收益抵不过维护）。
- **`level_2` 已改成同构压测关**：45 株向日葵、1000 只 `zombie_basic` 在 **0.1–20.0 s** 放完
  （5 波 × 200，5 行轮转），去掉 `sun_rain` / `flag_zombie` 以保持"精确 1000 只 + 低噪点"。
  实测（45 s 窗）：释放期最重（1000 只都在走）≈30–50 fps；**全部贴上向日葵后 145–190 fps**
  （整窗平均 161.4 fps，p50 3.63 ms，tick 6.9 ms）。游戏内实测 147/142 fps @ 1050 单位，一致。
  深度排序在"有人在走"时限到 30 Hz（出怪/死亡仍立刻排），1000 只省 1.6 ms/tick。

## 6. 近期完成
| 日期 | 内容 | 证据 |
|---|---|---|
| 2026-12-06（15:xx） | **菜问转 XFL 直烘（与向日葵同一管线）**：`tools/bake_xfl_xml.gd` + `merge_xml_segments.gd` 加 `bonkchoy` 条目（12 段 = XFL 主轴命名帧，产物落 `assets/anim/plant/bonkchoy/bonkchoy/gpu_xml`），`manifest.json` 指过去。坐标用**逐帧可见部件包围盒**标定：缩放恒 1.000、平移恒 (507,507)，补完后 7 个状态中点帧 `d=(0,0)` 且宽完全相同。**§27 的"on 缺失"根因确认 = prefab 采样把 30 帧采成 7 帧**：XFL 直烘 `plantfood_on` = 30 帧/1.0 s 且 30/30 部件全程在动。为控时长新增 `tuning.plantfood_on_max_time=0.6`（`_pf_on_rate()` 改成把片段塞进 [min,max] 窗口），菜问 on 实播 **0.61 s**、双子 0.46 s。顺带给 merge 补 `default_vkey` 沿用、`ground` 按新帧数重排、`standalone/strip_tree` 可覆盖 | `plant_gpu_anim_test **44/44**`；`data_catalog 63/65`、`smoke 11/13`、`zombie_stage 4/5`、`debug_console 77/78`、`sun 35/40` 与基线逐条一致；埃及第 2 天浸泡 60 s（13 株、23 次叶绿素）**0 WARNING / 0 ERROR**；A2 exit 0、0 SCRIPT ERROR；截图 `ai_workspace/shot_01_idle.png`(+`_old`)、`shot_atk_attack_0.png` 位置/遮挡对齐。**代价**：部件 64→553、逐帧数据 1.18→9.55 MB、`data.json` 3.0→10.8 MB、启动预热 358→461 ms（TD-030）；两份 release exe 已重导（2026-12-06 **14:09**，349,041,304 bytes，SHA256 `83AAC46F…`） |
| 2026-12-06（14:xx） | **菜问 on "看不见"排查 + 复现路径清 0 警告**：① 逐 tick 探针证伪"on 被跳过"——`_pf_phase=0`、`plantfood_on` 真在播；真因是烘焙片段只有 **7 帧 / 0.233 s**、且 7 帧里只有 2 帧有矩阵变化、姿态与 `idle` 差 <6 px，肉眼读不出（窗口截图 `shot_01_idle.png` / `shot_02_on.png` 对照）。新增调参 `plantfood_on_min_time=0.45` + `PlantBase._pf_on_rate()`（只放慢不加速，guard 同步换算），菜问/双子 on 由 0.33 s → **0.47 s**，on 仍不出伤害、不改 `_pf_left`。② 复现路径上三条输出全部消掉：`snow_pea 没有 prefab` → 新增 `CharacterDefinition.art_pending`（已知待美术不再报警，漏配照旧警告）；两条 `DamageStage: 掉落锚点找不到精灵` → 新增 `VisualComponent.is_standalone()`，独立 GPU 下不查已删除的精灵、不报警（兜底锚点行为不变） | `plant_gpu_anim_test **44/44**`（on 断言改为"短片段必须铺满 min_time、长片段保持调参倍率"）；埃及第 2 天真实关卡浸泡 60 s（13 株、24 次叶绿素、波次出怪与击杀）日志 **0 WARNING / 0 ERROR**（`ai_workspace/_probe_soak.log`）；修复前同路径探针有上述 3 条；`data_catalog 63/65`、`smoke 11/13`、`zombie_stage 4/5`、`bonkchoy 0/1`、`debug_console 77/78` 与基线逐条一致（红项均为用户改的满格关卡 / `wallnut.max_hp`，见 TD-021）；A2 `--editor --quit` exit 0、0 SCRIPT ERROR；两份 release exe 已用当前代码重导（`build/pvz2_release.exe` 与根目录，2026-12-06 **13:46**，334,594,304 bytes，SHA256 `3E787D3E…`），导出前已清 `.godot/exported/`（TD-022 的必做步骤） |
| 2026-12-06（13:12） | **大招卡住真因：烘焙片段的静态尾帧 + UI 点击跑位**：豌豆/双子/菜问的 `plantfood` 烘焙片段都是 75 帧，但逐部件矩阵只在开头 13/15/30 帧变化，剩下是静止尾帧；循环在跑但发生在看不见的静止段，肉眼就是"播一遍卡住"。三份 `data.json` 只裁掉 `states.plantfood[1]` / `lengths.plantfood`（备份 `.backup/plantfood_loop_trim_20261206/`），删掉 `PlantBase._apply_pf_food_rate()` 的倍率补偿，改为原速 `play_action_loop()`：时长 > 片段一直回绕到结束截断，时长 < 片段播到时长截断；on/off 保持放慢演出。另修 `UiMotion`：暂停/加速按钮自带 0.4/0.45 缩放，按下时改 `pivot_offset` 会让矩形原点跳 42/34px；改为绑定时一次固定轴心并补偿位置 | `tests/plant_gpu_anim_test` 39 → **44/44**（新增双子序列 / 原速 / ≥3 次回绕 / 最长停顿 ≤3 tick）；只读探针实测豌豆/双子/菜问 FOOD 内回绕 4/4/4 次，窗口截图 `ai_workspace/pf_loop_a.png` / `pf_loop_b.png` 姿态不同；新增 `tests/ui_button_test` **9/9**；A2 `check` exit 0、0 SCRIPT ERROR；`smoke 11/13`、`validate 63/65`、`flow 96/98`、`debug_console 77/78` 与既有红项逐条一致；两份 release exe 已重导（13:14，SHA256 `46d50a92…705a91`） |
| 2026-12-06（12:47） | **发布包重导 + 大招正片保证可见循环**：用户按真实关卡路径复现仍见旧行为，查明 `build/pvz2_release.exe` 是 11-29 的旧包（TD-022），今日所有脚本修复都不在其中；用当前代码重导 `build/` 与根目录两份 exe（12:47）。同时把正片倍率从"片段÷时长"改成"片段÷时长×1.5"（片段短于时长时 1.0 自然循环），豌豆/双子的大招现在在**窗口中段**可见回绕，而不是在最后一瞬 | `tests/plant_gpu_anim_test 39/39`；真实路径探针：豌豆本地帧 133.8→67.3（中段回绕），随后继续播到窗口结束；两份 exe 时间戳 2026-12-06 12:47 |
| 2026-12-06（晚） | **大招三段精确拼接 + 土豆雷出土修复**：① 用户澄清豌豆/双子/菜问说的是大招序列；真因是逻辑 `plantfood_time`（2.0/4.0s）与烘焙片段（2.5s）从未对齐 —— 时长短就演一半被切、时长长就末帧夹住等计时。新增 `VisualComponent._rate_override` + `PlantBase._apply_pf_food_rate()`（正片倍率=片段÷时长，恰好铺满窗口）；`plantfood_transition_rate=0.7` 放慢 on/off，guard 与特效时长同步换算。② 土豆雷永远不出土 = `_try_standalone()` 把尚未播的 `play_action_once(plant)` 回调当过期清掉；切独立前保存待办，只有"待办片段==当前状态动画"才续上。③ 跨状态姿态补间仍未上（TD-026），本轮消掉的是时间误差导致的卡顿 | `tests/plant_gpu_anim_test` 28 → **39/39**（新增大招三段 / 倍率复位 / FOOD 帧单调 / 土豆雷出土）；实测 on 0.33s、off 0.38s、正片逐帧无停顿；土豆雷序列 plant→plant_idle→recover→armed idle |
| 2026-12-06（下午） | **菜问卡顿 3 修 + 待机轮播重做 + 掉落落点有界**：① 清掉 `_sa_start` 换动画时残留的 `_once_action`（菜问待机轮播彻底失效的真因），新增声明式 `VisualComponent.idle_playlist`，菜问/坚果不再自己管一次性回调；② `PunchComponent` 挥拳时长改成 `max(interval, 片段长度)`，菜问在 attack 状态里原地连击，不再每拳之间闪 1 tick idle；③ 核对 plantfood on/off：实测完整播放 0.217/0.267s，短是**烘焙片段长度**，不是本次改造引入；④ 审计动画补间：状态内浮点帧插值已有，跨状态是有意硬切（跨状态帧基底不同，硬插会部件错位），给出幽灵实例淡出方案但未上线；⑤ WOC 掉落：从 `il2cpp_dump.jsonl` 读到 `PvzDamagePartFlight` 的落点表 / 弹跳 / 影子字段，源码为 IL2CPP 剥离不可读，按可验证语义补 `drop_dist_max_px` 落点上限 + 落地投影，保留上勾拳 / 灰烬特色 | `tests/plant_gpu_anim_test` 由 22 → **28/28**（新增待机轮播 / 连击不回 idle / 掉落距离有界 + 投影）；菜问实测 3s 起手 10 次、回 idle 0 次；掉落 20/1100 点首落 103/690px；全套回归与基线逐项一致（红项仍为用户改的满格关卡 / level_2 波次） |
| 2026-12-06 | **植物并入僵尸那条独立 GPU 路径 + 动画循环语义统一 + 选卡预览可见/在动**：① 8 株植物烘焙数据 `standalone=true`，`_try_standalone` 删主 AP 与 `Point/anim/**` 下的 Sprite2D，时钟/循环/方法事件（`Fire.launch` / `Produce.emit_at`）/地面样本全走 `_sa_tick`——与僵尸同一套；② `_sa_start` 的循环优先级改成 `force_no_loop()` > `play_action_loop()` 请求 > 数据 `loops`，并让 `push()` 认这条升级（植物 plantfood 现在从头循环到逻辑结束，不再"演一遍定格"）；③ `GpuUnitAnim` 新增预览名单与渲染帧推进（`_preview_step` / `preview_advance`），选卡展示台改用 `ensure_local()` 的**本地坐标系图层**，向日葵不再空白、"即将来袭"僵尸会播 idle；④ 核对掉落：`bake_drop_group()` 对四类僵尸（基础/旗帜/读报/巨人）都能从图集拼出整组并归一化 0.781，不是巨人专用钩子 | 新增 `tests/plant_gpu_anim_test.tscn` **22/22**（8 株全部 `_sa`+状态覆盖+idle 回绕+plantfood 循环+两种预览在动）；`gpu_pose_iv 31/31`、`gpu_preview_alpha 20/20`、`armor 26/26`、`newspaper 27/27`、`events 24/24`、`world 56/56`、`music 13/13`、`gargantuar 59/59`、`zombie_walk 10/10`、`data_catalog 63/65`、`flow 96/98`、`smoke 11/13`、`sun 35/40`、`cabbage 9/10`、`potatomine 42/46`、`wallnut 0/1`、`bonkchoy 0/1` 与既有基线逐项一致（红项均为用户改的满格关卡/level_2 波次）；窗口截图：展示台向日葵/豌豆正常、草坪 45 株 + 巨人/普通僵尸无异常 |
| 2026-12-05 | **巨人节奏与普通僵尸拉平 + 槽位统一 + debug 帧率改窗口统计**：① 一次性动作**整只接管实体 tick**（`_oneshot`：非循环 + `auto_to` 已按烘焙长度校准），结束在本循环内补 `_on_art_anim_finished` 后**就地重填**（不退出批次 → 不再触发 `_append` 全名单扫描与 1–2 tick 慢路径）；② `state_orders` 类型（巨人）把每状态的绘制顺序合并成**一条带适用帧区间的顶点序列**（`_merge_state_orders`，`CUSTOM1.zw` 存帧区间，shader 用帧号把不适用的副本压成零面积），槽 key 去掉状态 → 巨人与普通僵尸同一语义（到达顺序）、切态不换槽；③ 一次性动作不写地面节点；④ debug 帧率改成 `最高/当前`：**最高 = 动态性能上限**（`process_frame` → `frame_post_draw` 的每帧实际占用 + 本帧物理步，`1000/占用`；不切 vsync，所以随负载实时变化，实测 341 单位 368 → 1045 单位 40），当前 = 240 帧均值，另给平均/最差帧与 `tick` 耗时 | `level_2` 混合（500 普通 + 500 巨人压草坪、全部在吃/砸）：headless debug 单 tick **14.62 → 7.67 ms**；同场景 1000 普通 **7.42** / 混合 **7.68（+3.5%）** / 1000 巨人 **7.18 ms**（各 2–3 次重建）；窗口 `level_2` 自然出怪 14 s 窗 **233 fps（p50 2.02ms）**；无逻辑地板 **3.08ms p50 / draw 83 / slots 22**（此前 2.62ms / 98 / 37）。**实测否决**"每单位一个 MultiMeshInstance"：draw 37→958、地板 2.6→9.1ms。测试：`gargantuar_state_test 59/59`（新增"不同状态共用一个 MultiMesh + 先到下标更高"）、`_perf_r4_batch_test 48/48`、`gpu_pose_iv_test 31/31`、`zombie_walk_test 10/10`、`armor_flag_test 26/26`、`newspaper_test 27/27`；截图核对巨人部件顺序无异常 |
| 2026-12-05 | **一次性动作也进僵尸批（巨人性能）**：`batch_ready()` 不再要求"循环 + 无方法事件"，只排除"已播完的一次性动作"；`ZombieVisualBatch._advance` 按 `_loop` 分支处理末帧夹取、播放速率（一次性动作**不乘 `walk_scale`** = `_play_rate`）、按帧号触发方法事件（`smash_cell` / `emit_at`），播完在本循环内补 `_on_art_anim_finished`（顺序与慢路径一致：视觉先于 `chart.update`）并交还原路径。`_drop` 交还事件游标（不重复结算）；换动画改为**每 tick 判**（原本只在画面内每 2 tick）。啃食接管加"只接管循环 eat"——否则巨人的 eat 会被当成普通僵尸的持续啃咬，`chart.update` 被跳过、永远切不到 `smash_left`。`tutorial_gargantuar._try_auto_throw` 先判状态再读数据表 getter | `level_2`（500 普通 + 500 巨人，45 向日葵）headless debug 单 tick **14.62 → 10.43~11.78 ms**（`_perf_goal`，同机同命令，改前一次/改后三次）；巨人 “eat / smash_left” 阶段由每 tick 23µs 的慢路径改走批量推进；`_perf_r4_batch_test 48/48`（新增 [13]：批内砸击伤害恰好 1800 一次）、`gargantuar_state_test 57/57`、`gpu_pose_iv_test 31/31`（契约更新：巨人走路/一次性动作都在批内）、`zombie_walk_test 10/10`、`armor_flag_test 26/26` |
| 2026-12-05 | **巨人彻底脱离精灵树 + 掉落改"直接拿图集纹理"**：`tutorial_gargantuar.tscn` 删除整棵 `Point` 美术树与全部纹理引用（903 → 124 行，节点 -120）；掉落不再依赖 Sprite2D 锚点——`VisualComponent.bake_drop_group(group)` **优先取 `ParticleDrops` 烘制备份**（断臂=小臂+手掌、掉头=整头），没有粒子组才退到身体同名组；按烘焙图集当前帧拼组（15 float/帧，几何与 shader 同口径），`DamageStageComponent._spawn_drop` 在精灵缺失时走这条兜底；`_on_imp_thrown` 改成 `set_part_visible(&"imp", false)` 走数据组变体（扔出后骑手真的从 GPU mesh 消失） | 实测：基础僵尸断臂 = 2 件（小臂+手掌）、巨人掉头 = 9 件，均带图集纹理；`gargantuar_state_test 57/57`、`armor_flag_test 26/26`、`_perf_r4_batch_test 45/45`、`zombie_walk_test 0 FAIL`、`smoke 11/13`（既有红）；TD-023 CLOSED |
| 2026-12-05 | **动画切换不再"卡一帧"（全单位）**：① 独立 GPU 的两段式动作在**动画播完当 tick** 就推进状态机（`_on_art_anim_finished`，仅对 `auto_after` 已按烘焙长度校准的状态生效，植物 produce 的业务节奏不受影响）；② `_sa_start` / `_play_ap` 在换动画后**立刻按第 0 帧推一发**（`_tick_gpu(0, ...)`），因为状态切换发生在视觉推进之后（`chart.update` 在组件 tick 之后），不补就会重复上一状态最后一帧；推完把 `_state_anim` 标脏，保持"换动画当帧不可批量"的原契约。植物（AP+GPU）与巨人（standalone）都走同一处理 | 本轮实测；`_perf_r4_batch_test 45/45`、`gargantuar_state_test 57/57`、`zombie_walk_test 0 FAIL`、`smoke 11/13`（既有红） |
| 2026-12-05 | **巨人电线杆层级：GPU 与 Sprite 树逐帧对照一致**。同一场战斗并排画「GPU 巨人」与「临时挂 AP 播 walk/eat@0 的预制体」，两张对照图里电线杆、手、手臂、头的位置与遮挡完全相同 → 不是 GPU 渲染/层级回归；用户截图里的"杆不在手中"来自某个动作帧或切换瞬间的旧姿态，切换补帧已在本日上一条修掉。对照方法与截图在 `ai_workspace/`（已随本轮清理删除） | 本轮实测（窗口截图，两种状态各一张）；对比图已删，结论记于此 |
| 2026-12-05 | **巨人僵尸转彻底 GPU（standalone，与普通僵尸同一路径）**：删掉 `tutorial_gargantuar.tscn` 的 `AnimationPlayer`（连同 animation_library 引用），`_can_self_drive()` 立刻判为独立 GPU，组件用烘焙数据自驱；`ZombieBase._calibrate_auto_after` 增加**烘焙长度兜底**（没有 AP 时 `auto_after` 取 `data.json` 的 `lengths`，否则 eat→smash_left / fire→cannon_fire 两段式动作会卡在第一段）；`tutorial_gargantuar` 的 `$Point/anim/imp` 改为 `get_node_or_null`（精灵树运行时会被删），并删掉"巨人 z 额外 +48"的旧补偿（GPU 单位是单实例，不需要）。实测（headless 探针）：走路 x 445→374.5 / 帧 1→61 / `_sa=true` / 无 AP / GPU 已挂；砸击事件游标 1/1 且植物 300→0 死亡；投掷生成 `ThrownZombie` 运载器。回归 `gargantuar_state_test 57/57`（顺带把与数据不符的旧断言——0.5 掉臂、AP 信号驱动——改成当前契约"死亡掉头 + 烘焙 auto_after"） | 本轮实测；`tests/gargantuar_state_test`、`tests/zombie_walk_test 10/10`、`tools/_perf_r4_batch_test 45/45`、`smoke 11/13`（既有红）；缺口记 `docs/TECH_DEBT.md` TD-023 |
| 2026-12-05 | **僵尸 z 规则改为「绝对 x 分带（空间）+ 同带按到达顺序（时间）」**：删掉"行内相对排名 + 相邻两只错开 48"整套逻辑（前提是 Sprite 部件树会互相穿插；GPU 单位是**一个 MultiMesh 实例**，两只同 z 也不可能穿插）。`Z_RANK_STEP / Z_MAX_RANK / Z_SORT_GAP` 与排名/排序/快照代码一并删除，改成 `z_zombie(line, band) = base + 96 + band × 8`（一行 30 条带，带宽 ≈49px，只由自己的 x 决定）。同带内 z 相同 → 由 GPU 槽实例顺序决定前后：`_attach_slot` 改成"先来在前"（新单位插槽底、被搬动的实例当场重画），`ZombieVisualBatch._verify` 遇到同槽换下标直接跟随、不再掉批。另补 `ctx._depth_moved`：`MoveComponent` 自己走的单位（击退 / 未接管）也要触发深度排序，原来只有批次接管才算"动了"。实测（headless）：1000 只同一 x 站定 120 tick → **z 变化 0、槽 21**；跨一个带宽 z 差 8；完全同位置两只同 z 且先来的实例下标更高。**修了插槽顺序**：扩容必须先于整槽搬移，否则满槽（128）时新下标越界（modern2 实测 `index out of bounds`）；修复后同一场景最大槽 200 单位 / 容量 256，无报错 | 本轮实测（临时探针跑完已删）；`zombie_walk 10/10`、`_perf_r4_batch_test 45/45`、`_perf_m1_check 5/5`、`smoke 11/13`（既有红）、`gpu_pose_iv 30/30`（3 次里 1 次"闪白掉批"用例抖动、2 次全绿，既有 parity 问题）；`zombie_stage_test` 仍停在既有"容器节点齐全"红项，§9 未被执行（等价断言用探针验过） |
| 2026-12-05 | **啃食目标死亡后批次空转修复（用户观察到的"僵尸停在同一啃咬距离、一直切槽位"）**：`ZombieVisualBatch._fill` 的啃食接管前提只判 `is_instance_valid`，而 `_verify` 要求目标 `is_targetable()`；植物被啃死进入死亡表现后，单位每 tick 被 `_verify` 丢掉、又被 `_fill` 收回，`_advance` 再次置 `_swarm_owned` → 实体自己的 `tick()` 永远早退、状态机卡在 `eat`。实测（debug 编辑器二进制、headless 手动 tick、`level_2` 千尸档）**每 tick 1000 次 drop + 1000 次 append（300 tick 各 300000 次）**，tick 6.4–8.1 → **18.8–22.3 ms**；`_fill` 补 `tgt.is_targetable()` 后空转归零（植物死亡段仅 2005 次/300 tick），tick 回到 7.8 ms，僵尸恢复行走去啃下一株。数字是 debug 相对值，**不是 release 性能结论**。顺带把 `tools/_perf_r4_batch_test` 用例 [5] 的过期断言（"冰冻仍可批量"）改成当前契约"活跃 buff 交回原路径"，45/45 PASS | 本轮实测（临时探针跑完已删）；`tests/zombie_walk_test 10/10`、`tools/_perf_r4_batch_test 45/45` |
| 2026-12-05 | **预览层级 + 寒冰减速修复**：格子吸附预览改 `z_index = Z_CURSOR_FIXED - 1`（4007），手头植物仍在 4008，GPU 槽位 z 同源，重叠时手持实像完整盖住半透明虚影。寒冰效果：带活跃 buff 的单位不再进僵尸快批（`batch_ready()` 加 `buffs.enabled` 判定），交回慢路径后按 `motion_rate=0.5` 推进且冰蓝 `CHILL_TINT` 不再被隔帧洗回；`cabbagepult_test` 新增 2 条断言 | 本轮实测；`ai_workspace/_zorder_overlap.png`、`_chill_probe_after.log`；根因记入排错链路 §13；`cabbagepult_test 9/10`（1 红为满格预置植物占位）、`flow 96/98`、`gpu_preview_alpha 20/20`、`gpu_pose_iv 26/26`、`smoke 11/13`、`check` exit 0 |
| 2026-12-05 | **GPU 单位发黑修复 + 手头/预览透明度重分工**：shader 不再把整个 incoming `COLOR` 乘进结果（普通槽位 instance color 的 RGB 不可靠），改为只取 `COLOR.a` 做虚影透明度、RGB 仍 `texture × v_tint`。手头植物改为**不透明 1.0**（贴卡时仍按距离衰减到 0.1），格子吸附预览改为**半透明 0.35**。窗口截图埃及关卡豌豆/向日葵亮度恢复正常；`gpu_preview_alpha_test 20/20`、`gpu_pose_iv 26/26`、`check` exit 0，`flow 96/98`/`smoke 11/13` 与基线一致 | 本轮实测；`ai_workspace/_color_fixed_egypt.png`、`_color_near_card.png`；根因记入 `docs/GPU动画_排错链路_20261122.md` §12 |
| 2026-12-05 | **手持虚影靠近来源卡片渐隐**（接上当日 GPU 半透明适配）：手持 alpha = 0.35 × 距离倍率，卡片内/重叠 0.1 倍（实际 0.035），约 2.5 个卡高恢复 1.0（0.35），指数快衰减；吸附虚影仍 0.8。卡片矩形从 HUD 屏幕坐标按相机 zoom 换算到世界坐标，取点到矩形距离；取不到卡（空矩形）时跳过渐隐。新增 `battle.seed_card_world_rect()` / `PlantPreview.card_proximity_alpha()` / `rect_distance()`；`gpu_preview_alpha_test 20/20`，窗口探针 near=0.035 / far=0.35 且截图近卡几乎不可见、远处草坪可见半透明 | 本轮实测；`ai_workspace/_preview_near_card.png`、`_preview_far_card2.png`；`check` exit 0，`validate 63/65`、`flow 96/98`、`smoke 11/13` 与基线一致 |
| 2026-12-05 | **手持 / 吸附预览虚影半透明适配 GPU 动画**：原实现只设节点 `modulate.a`，GPU 单位由 MultiMesh 绘制且 shader 覆盖 COLOR → 虚影不透明；改为预览槽位走 MultiMesh instance color、shader 乘进 incoming COLOR，并在 VisualComponent 的 tint 段保留预览 alpha（CPU 兜底）。新增 `tests/gpu_preview_alpha_test`（12/12）；`flow` 由 95/98 → 96/98（预览断言转绿，余 2 红为用户数据改动）；`gpu_pose_iv 26/26`、`smoke 11/13`、`validate 63/65` 均与既有基线一致；窗口运行无 shader 错误 | 本轮实测；`ai_workspace/_preview_alpha_hand_only.png`（手持虚影明显半透明） |
| 2026-12-05 | **僵尸死亡动画"一死就躺平 + 高频闪烁"修复**：死掉的单位还留在渲染帧姿态补间名单 `_pose_units` 里，`pose_interpolate()` 拿死前最后一帧的局部帧号去写已经切到 die 的实例（`min(局部帧, count-1)` → 恒为末帧），和死亡 tween 的逐帧 `push()` 抢同一个实例。实测击杀后 90 帧：tween 写的 `uframe` 412→430，而实例 `custom.r` **恒为 466**（= die `start`+54）。修法：`play_death()` 调 `GpuUnitAnim.forget_pose()` 摘名单 + 复位双缓冲；`pose_interpolate()` 加 `not enabled` 兜底。修后 `shown != uframe` 的帧数 0 | 本轮实测（开窗口探针）；`docs/GPU动画_排错链路_20261122.md` §10；`tests/gpu_pose_iv_test.tscn` 30/30 |
| 2026-12-05 | **批次数组容量判定修复（重开战斗后批次失效）**：`ZombieVisualBatch.release_all()` 会把对象数组 `clear()` 成 0，但 Packed 数组保留旧长度；`_ensure_capacity()` 按 `_idx.size()` 判容量 → 提前返回，`_fill()` 往空 `_vis` 写下标 0 报 `Invalid assignment of index 0`。改为按 `_vis.size()` 判（两者本来一起 resize）。触发场景：关卡流程测试"重开"后第一只僵尸进批 | 本轮实测：修复前 `flow` 日志出现 2 条 SCRIPT ERROR；修复后 0 条、`flow 96/98`（2 条既有红：可选植物 7/8、铲子手感）、`_perf_r4_batch_test 45/45` |
| 2026-12-05 | **掉落件尺寸归一化 + 巨人肩片层级**：`bake_drop_group()` 为 `ParticleDrops` 副本补上归一化 —— 按**同名部件**在本体组 / 粒子组里的烘焙矩阵缩放比取中位数（实测 0.781），写进 `drop_uniform_scale`，`_spawn_drop` 传给 `DropPiece.spawn_group`；修掉"掉落部件比本体大约 1.28 倍"。巨人 8 个状态的顺序里把 `tutorial_gargantuar_98x102`（肩片）移到 `outerarm_upper` 之前，让大臂遮住肩片（美术意图优先于 `.tres` 的 z 轨道） | 本轮实测：两类僵尸归一化都 = 0.781；`gargantuar_state_test 57/57`、`armor_flag_test 26/26`；截图探针已删 |
| 2026-12-05 | **死亡动画补间 + 周期性掉帧两处根因**：① `_sa_death_step` 改 `push(..., pose_blend=true)` —— 死亡 tween 每渲染帧都在推，但原来写整数帧，30 fps 数据在 60–144 Hz 上一顿一顿（巨人最明显）。② 帧率显示每秒关 0.25s vsync 采样 → 每次切回都丢几帧；改成**只采样一次**（实测开着显示时 10s 内 7 次 52–65ms 尖峰，改后 2 次）。③ `battle.gd` 出怪改**一帧最多一只**：同 `at` 整波同帧实例化（实测 5 只=40ms）摊到相邻帧，剩余尖峰降到 11–17ms。测法：窗口 10s 逐帧 delta + 关掉落/空场景/headless 对照（headless 最大 9ms；60fps+vsync 最大 17.2ms） | 本轮实测（临时探针跑完已删）；`smoke 11/13`（既有红）、`gargantuar_state_test 57/57`、`zombie_walk_test 10/10`、`_perf_r4_batch_test 45/45` |
| 2026-12-05 | **GPU 绘制顺序按 `.tres` 的 z_index 轨道全量重算（11 份 data.json）**：`state_orders` 原先不是按动画 z 轨道生成的（巨人外臂/电线杆/手用了静态节点序号），同一状态内固定顺序 → 电线杆的 4 个横担画在手前面（用户"穿模手掌"）、eat 里袖子画在手/小臂前面（用户"袖子挡住手臂"）、投掷 fire 里骑手与身体穿插（用户"图层完全崩坏"）。按 `assets/anim/**/<state>.tres` 的 `:z_index` 轨道（只统计同帧都可见的部件、时间加权多数派、无环拓扑）重写 `state_orders`；**只改这一个键**（逐份与 HEAD 比对其余字段 0 差异）。对照：用 HEAD 原预制体 + AnimationPlayer 渲染 walk/eat/fire 与修复后的 GPU 实机同帧截图，遮挡关系一致 | 本轮实测（截图对照后已删探针）；`gargantuar_state_test 57/57`、`armor_flag_test 26/26`、`_perf_r4_batch_test 45/45`、`zombie_walk_test 10/10`、`smoke 11/13`（既有红）。备份：`.backup/gpu_state_orders_20261205/state_orders_backup.json`。**更正 2026-12-05 上文"电线杆层级逐帧对照一致"**：那次对照是 AP 与 AP 自比，没有覆盖烘焙 `state_orders` |
| 2026-12-05 | **掉头不隐藏防具修复**：`ZombieBase._on_death` 原来只在灰烬/爆炸击杀时调用 `armor.drop_layers_on_death`，穿透伤害或"掉头阈值先到"的死亡会留下完整路障/铁桶，无头僵尸顶着它演完整段 die。改为**死亡时无条件**结算未碎护甲；`drop_layers_on_death` 处理完把该层血量置 0 并刷新变体，重复调用不会掉两份。实测：路障僵尸被 `pierce` 一击打死（护甲满血）→ 变体位里路障组归 0，窗口截图无浮空路障；`armor_flag_test 26/26` | 本轮实测（临时探针跑完已删）；`armor_flag_test 26/26`、`gargantuar_state_test 57/57` |
| 2026-12-05 | **首次攻击"极其仓促 / 动画不完整"修复（根因：批次退出时写回旧动画时钟）**：`ZombieVisualBatch._advance` 索敌成功后先 `chart.change(&"eat")`，`_sa_start` 已把新动画时钟置 0，随后 `_drop()` 又把数组里**准入时那段 walk 的 `_sa_time`** 写回组件 —— eat 从 walk 的中途相位开始，相位大时直接越过 `_sa_len`，下一 tick 就判"播完"并切 smash_left（实测：把 walk 时钟人为推到 2.0s 后，首次 eat 在**一 tick 内被整段跳过**，第二次起恢复 76 tick）。修法：`_drop` 只在 `vd.current_anim_name == _anim[i]` 时写回时钟；`_sa_start` 同时把 `_sa_frame` 归零（否则换动画首帧会用上一段的帧号当 hint，直接夹到末帧） | 本轮实测（临时探针：修复前首次 eat 0 tick、修复后 75–76 tick，跑完已删）；`gargantuar_state_test 57/57`、`_perf_r4_batch_test 45/45`、`zombie_walk_test 10/10` |
| 2026-12-04 | **僵尸"抖动 / 乱飘"四个根因修复**（用户原话："接入补间之后就这样了"）：① 插值相位取 `Engine.get_physics_interpolation_fraction()` **实测不是** "本 tick 已过去多少"（本项目 62.5 fps / 60 Hz 下是 `time_accum/physics_step`，会在 0.92→0 之间**倒着走**、12 帧一个循环）→ 位置每帧倒退 0.4 px、周期性"走两帧停两帧"、极端帧 -5.07/+2.96 px；改为自算墙钟相位（一个 tick 内严格 0→1）。② 掉批重登时**姿态双缓冲没复位**（`write_pose_interpolated` 只清了 `pose_registered`）→ 实测偏差最大 **10.4 帧姿态 / 20.7 px 位置**（被打一下抽一下）；进批/摘名单两侧都复位。③ 根运动按物理 tick 铺开 → **实测 `dx=0` 连续两帧**（30 Hz 顿感）；改成按动画帧进度铺开（batch 与 pose 两条路径），身体与姿势同源。④ **`walk_scale` 被套到一次性状态上**：`paper_break`（42 帧 / 1.4 s）在狂暴读报僵尸身上 **3.16 倍速**播完、冻在原地约 1 s 才接 `walk`；一次性动作（砸击/投掷/破报纸/大招 on-off/die）改回原速，与状态机 `auto_after` 对齐。回归 `gpu_pose_iv_test 26/26`（新增 6 条：原速倍率 / alpha=1 归位 / 闪白重登不插旧帧）、`zombie_walk_test 10/10`、`newspaper_test 27/27`、`_perf_r4_batch_test 45/45`、`_perf_m1_check 5/5`、场景 14 套与基线逐项一致（`smoke 11/13`、`flow 95/98` 等既有红不变） | 本轮实测（开窗口探针）；`docs/GPU动画_排错链路_20261122.md` §9 |
| 2026-12-04 | **进关卡不再卡顿**。实测（debug，`battle.tscn`）卡点三个：① `change_scene_to_file()` 内部同步 `load()` **344 ms**（`instantiate` 只要 4 ms）→ `SceneSwitch` 改成菊花 `play_in()` 之后 `load_threaded_request` + 每帧查状态 + `change_scene_to_packed`（`load_threaded_get` 定型 0 ms）；② `Boot` 的"预热"是假预热 —— `load_threaded_get()` 返回值没人持有，引擎下一帧就释放，首次进关 `Definition.prefab` 仍同步 `load()` **230+ ms** → 新增 `CharacterDefinition.bind_prefab()`，让常驻的 Definition 拿住引用；③ 预置植物生成 247 ms → **7 ms**。改后 `battle._ready` 总耗时 **21 ms**（原 258 ms），主线程只剩几十毫秒 | 本轮实测；`tools/_tmp_enter_battle.tscn`、`docs/踩坑记录.md` 第 27/28 条 |
| 2026-12-04 | **启动初始化的菊花不再被预热冻住**。`GpuUnitAnim.warm_up()` 一次性在主线程解析 12 份烘焙数据，debug 实测 **800ms**（这段时间菊花完全静止）。改为 `warm_up_begin()` + `warm_up_step(budget=3ms)`：JSON 解析与逐帧 `Image` 填充丢给 `WorkerThreadPool`，主线程只做 `ImageTexture` 上传 + 材质，每帧限 3ms；`Boot._poll_inflight` 的 `load_threaded_get` 同样按 3ms 预算收，不再一帧收 8 份。**实测（`--quit-after 700`，3 次）：加载代码单帧最大 3.5~10.6 ms，累计 28.7~42.7 ms**（原来单帧 800ms）。回归 `gpu_pose_iv_test 20/20`、`data_catalog_test 63/65`（2 红是既有 `level_1.json` 满格预置 + `wallnut.max_hp` 用户数据改动） | 本轮实测；`script/ui/boot.gd`、`script/art/gpu_unit_anim.gd`、`docs/踩坑记录.md` 第 26 条 |
| 2026-12-04 | **1000 僵尸达标**：修"啃食目标被释放"崩溃；**每 tick 写 1000 个 Node2D.position 实测 24 ms/帧 → 分相提交**；站桩单位跳过 AnimationPlayer；静止时短路深度排序。结果：本体 **990 fps**、+1000 僵尸 **217 fps（排队）/ 137 fps（堆叠）**、+500 稳态 **315 fps**（编辑器 debug，向日葵压测档） | `docs/reports/PERF_GOAL_MODERN1_20261204.md` |
| 2026-11-29 | **逻辑步长 30 → 60 Hz 改回**（用户判定 30 Hz 位移采样太粗）；同步 `ground_jump_threshold` 80 → 40、`zombie_walk_test` 的 tick 数改成 `3.0 s × 引擎步长`（180 tick）。回归：`zombie_walk_test 10/10`（3 秒 134.74 px、跨一格）、`gpu_pose_iv_test 20/20`、`_perf_m2_equiv 17/17`、`_perf_m1_check 5/5`、`_perf_r4_batch_test PASS`、`smoke 11/13`（既有红）、`pam_anim 32/32`；1000 档 tick 成本与 30 Hz 同量级（`_perf_m2_ab`：SOA 首轮 19.7 ms），**但每秒 tick 数翻倍 → 每秒 CPU 开销约 ×2** | 本轮实测，命令见报告 §5 |
| 2026-11-29 | **姿态插值三处渲染缺陷修复**：① 隐藏帧在纹理里是"零尺寸矩阵 + visible=1"，参与 `mix` 会让部件在显隐边界缩小并滑向单位原点（僵尸手脚/坚果眼皮/巨人绳子）→ 隐藏帧改 `(0,0,0,0)` + shader 按可见性硬切；② 末帧 blend 越过状态边界（纯数据实测：zombie `eat` **339.53 px**、gargantuar `die` 710.71 px、gargantuar `eat` 279.97 px 且正是电线杆 part 92）→ 三处统一夹到 `count-1`；③ 预览虚影（手持/吸附）不参与姿态补间 + 位移超 2 格不插值（防横穿画面残影） | `docs/reports/POSE_IV_PERF_20261129.md` §3.6 |
| 2026-11-29 | **GPU 姿态插值扩展到非批单位（菜问 / 巨人僵尸）**：`GpuUnitAnim.push(pose_blend)` 写浮点帧位置（末帧夹取，避免 mix 到下一状态第 0 帧）；`VisualComponent` 帧双缓冲 + 渲染帧 `pose_interpolate()`；`GpuUnitAnim._pose_units` 名单由 `BattleContext._process()` 驱动，进批即摘并复位缓冲。实测：菜问 `custom.r=108.689`、巨人 `346.078`（带小数），alpha=0.5 → 107.72 / 345.23；成本 0.70 µs/tick/单位、1.24 µs/渲染帧/单位、整趟 **3.1 µs/渲染帧**。新增 `tests/gpu_pose_iv_test`（20/20）；`_perf_m2_equiv` 17/17；18 套场景测试与基线逐套一致；`_perf_gpu_invariant`（开窗口、同一探针）260 → **248** fails。同时核查 WOC 剩余技术：3 条未实施候选（排序增量 / 同 tick 采样缓存 / 帧数据纹理格式）均无端到端收益数字，未动代码 | `docs/reports/POSE_IV_PERF_20261129.md` |
| 2026-11-29 | **WOC 迁移**：逻辑步长 60→30 Hz；M1 Move −17.4%；M2 视觉推进 SoA −12.92%；M3 系统内字段共享（Move −13.7%）；M5 深度排序快照 −51%；M6 状态机探针条件化 + 时钟按需推进（时间倍率 −51%）；索敌去物理盒（walk 稳态 499 次/tick 全落空）；修 `reset()` 残留引用（每 tick −6 ms）；新增 `tests/zombie_walk_test`（10/10）补"僵尸确实在前进"的空档；**tick 41.7 → 22.575 ms，平均帧 4 → 129–152 fps，p95 241 → 29.4 ms**；回归新增失败 0 | `docs/reports/WOC_MIGRATION_20261129.md` |
| 2026-11-29 | R6（T46–T55）：**VisualBatch 转正式默认路径**（45/45，1000 档 −13.03%）；FX 审计（16 精灵/160 轨/0 方法轨）；ShadowBatch 判 NO-GO（draw call 不变）；Shader Clock / FX 批量 / 原生内核 分别 PARTIAL / NOT RUN / BLOCKED | `docs/reports/PERF_TASKPACK_ROUND6_20261129.md` |
| 2026-11-29 | R5 修订轮（T37–T45）：**推翻 R4 的 AP 归因**（11ms/帧来自叶绿素电弧 AP，非植物）；BatchTest 修到 37/37；`typed_frames` 整 tick −4.35%；WOC 对照成文 | `docs/reports/PERF_TASKPACK_ROUND5_CORRECTED_20261129.md` |
| 2026-11-29 | 性能任务包第四轮（T27–T36）：计时三口径校准（帧 ≈ 8 步 + 44ms 非步进）、push 分段与 `typed_frames`（隔离 −11.4%）、Move 分段（标定 3.17µs 为最大项）、**帧时间归因：AnimationPlayer 占 9.8ms**、Move SoA 判 NO-GO | `docs/reports/PERF_TASKPACK_ROUND4_20261129.md` |
| 2026-11-29 | 性能任务包第三轮（T19–T26）：Shadow Roster + 集中直调 + **视觉批量推进**，1000 档同进程 A/B **44.30→35.61 ms/tick（−19.6%）**，批量路径逐位等价；并纠正帧时间口径（帧 ≈ 8×tick，渲染/物理非瓶颈，零逻辑地板 13–18ms） | `docs/reports/PERF_TASKPACK_ROUND3_20261129.md` |
| 2026-11-28 | GPU 动画热路径 G60–G66：复用 `_sa_tick` 帧号（G61 保留）；transform 脏写、shader 时钟、AP 双跑修正均按实测否决/不做 | `docs/reports/PERF_GPU_HOTPATH_G60_G66_20261128.md` |
| 2026-11-28 | 集中调度 T43–T50：采用编译执行记录（空 tick 组件不调度，A/B −2.5~−4.7%）；typed dispatch 与 Move PackedArray 后端按实测否决并回退 | `docs/reports/PERF_DISPATCH_T43_T50_20261128.md` |
| 2026-11-28 | 性能任务包第二轮（T10–T18）：buff 空表快路 + ground 预编译 + `_vis` 缓存，1000 档同时段 A/B **42.41→36.98 ms/tick（−12.8%）** | `docs/reports/PERF_TASKPACK_ROUND2_20261128.md` |
| 2026-11-28 | 性能任务包第一轮：push 引用缓存（T03）+ 两处热路径缓存（T05/T06），1000 档 42.2→40.8 ms/tick；`buffer` 与 Transform 脏检查均按实测否掉 | `docs/reports/PERF_TASKPACK_ROUND1_20261128.md` |
| 2026-11-27 | GPU 动画单位记录合并（`UnitRef`）+ 类型数据缓存；`push` 每单位 ≈3µs | `ca6435c`、`tools/_perf_bench.gd` 的 `_push_cost` |
| 2026-11-27 | 烘焙数据进程级共享缓存 + 启动预热（746ms → 重开 0ms） | `docs/GPU动画_性能与缓存_20261127.md` |
| 2026-11-27 | 环境记忆整改：`docs/AI_MEMORY.md`、接手文档收敛、3 个新 Skill | `docs/reports/ENVIRONMENT_MEMORY_REBUILD_20261127.md` |

## 7. 下一步（用户主线：性能，**逻辑步长已定为 30 Hz**）

> 2026-11-29 修订：用户明确同意把逻辑步长改为参考实现的 30 Hz，并在 §5.9 落地。
> `AGENTS.md` §0 规则 11 的"不得降低逻辑计算频率"按**已生效的 `project.godot` 配置**执行
> （即不得低于 30 Hz），不再以 60 Hz 为前提。

1. 性能（主线）：**必须用 release 构建验收**（`OS.is_debug_build()` 在编辑器二进制下为 true，
   debug 比 release 慢 1.29×，且方法调用慢 2.22×）。
   **release 实测**：500 僵尸（实战档）**8.954 ms/tick**、1000 僵尸 **18.254 ms**。
   debug 对照：11.616 / 23.260 ms。
   **120 fps 判定**：带步帧 = 0.98 + tick。500 档 9.93 ms > 8.33 预算，**差 1.6 ms**。
   **60 fps 判定**：预算 16.7 ms，500 档余量 **7.7 ms，完全达标**。
   可玩 release 版：`build/pvz2_release.exe`（314 MB）。
   **release 暴露并已修的两个真实缺陷**：`ZombieVisualBatch` 的 `Array[VisualComponent]` /
   `Array[Node2D]` 等 TypedArray 在 release 下拒绝写入已释放引用 → `_drop()` 尾交换
   被静默跳过、数组错位、1000 档在 `_setup()` 中断；`ObjectPool.register()` 的
   `Array[Node]` 同因导致池子静默丢项。两者都已改成无类型 `Array`。
   **已做且有效的**（按 release 收益排序）：
   - **切 release 构建**：11.616 → 8.954 ms（−23%），零代码改动。
   - **M3 系统内字段共享**：Move 的 `host.position.x` 四处读、`_vis()` 三处取压成各一次。
   - **M5 深度排序快照**：一次扫描拍 `_zx`/`_zline`/`_zvalid`（debug −51%）。
   - **M6 状态机**：探针条件化 + `time_in_state` 按需推进。
   - 索敌从物理盒改格子索引（walk 稳态每 tick 499 次查询 0 命中）。
   **M7（art_scale 缓存 + motion_scale 直算）**：debug −10.6%、**release 零收益**
     —— 它省的是方法调用，release 下只有 66 ns。保留但不算收益。
   **M8/M9（手感修复，2026-11-29）**：逻辑 30 Hz + 渲染 60–144 fps 时，位置与动画帧号
     每 33 ms 才变一次，中间帧是重复的 → "位置跳格、动画一顿一顿"。
     Godot 内置 `physics_interpolation` 只插值 `Node2D.transform`，而 GPU 层直写
     `MultiMesh`，绕过 Node2D，管不到。所以自己做：
     - **M8 位置插值**：双缓冲 + `BattleContext._process` 按
       `Engine.get_physics_interpolation_fraction()` 插值写实例变换；
     - **M9 姿态插值**：`INSTANCE_CUSTOM.x` 传浮点帧位置（整数=帧号、小数=blend），
       shader 用 `floor`/`fract` 拆开，在相邻两帧矩阵间 `mix`；
       **UV / visible / 逐帧 modulate 必须硬切**（插了会花或半透明）。
     代价：每渲染帧 500 单位约 0.07 ms；物理 tick 影响在噪声内
     （debug 500 档 10.386 → 10.476 ms）。等价性 17/17、回归 12 套无新增失败。
   **已实测否定的四条路**（不要重试）：
   - C# 搬 move / 视觉批：真实循环里 91% 是引擎 API，跨语言一次 1422 ns；
     move 的 12 段逻辑本身只占 818 ns/单位，填数组要 700 ns，净省 3.6%。
   - phase-major 重排：`PERF_DISPATCH_T40_T42` §3.6 的 6 个语义反例。
   - 把行走并进视觉批：只有 `d.x` 一句可搬，0.28 ms。
   - 深度排序改坐标读取：−1%。
   **下一步（唯一剩下的）**：ECS 式数组化（每单位状态搬出组件对象住进数组），
   release 下对象访问 96 ns → 数组访问 50 ns。代价是数天重构 + 逐位对拍，
   收益比 §13 估的更小。**建议先锁 60 fps**（已达标且有 7.7 ms 余量）。
2. GPU 覆盖：僵尸 XML 坐标标定，之后批量把 `gpu/` 换 `gpu_xml/`。
   **植物已全部切独立 GPU（2026-12-06）**，但它们的 `gpu/data.json` 是 prefab 采样产物；
   换 `gpu_xml` 直烘时记得重新把 `standalone` 置 `true`（见 `docs/TECH_DEBT.md` TD-025）。
3. 与主线相关的测试阻塞：`zombie_stage_test` 若挡住 GPU 回归验证则优先修。
4. 其它红项（3 个植物 `.tres` 解析、`level_1.json` 满格测试场、写死断言）按独立任务排期，
   **不作为性能工作的统一前置门槛**。决定 `level_1.json` 去留时保留现有真实关卡作为压力负载，
   不为测试独立而另建工程。
5. **待修文档**：`docs/战斗判定与发射.md:158` 声称投手落点预测读 `MoveComponent.actual_speed_px`，
   但代码里该字段**没有 gameplay 读取点**（只有轨迹探针读），投手实际走逐帧活体追踪
   （`projectile_base.gd` 的 `track_target.head_point()`）。按过期文档处理，修前不要据此做设计。

## 8. 状态语义（避免把目标写成结果）

- **已实现**：代码/数据里存在。
- **已实测**：指定日期用明确命令跑过，附退出码/输出。
- **目标未达成**：有目标值且实测差距明确（如 1000 单位 fps）。
- **仅支持压测**：脚本有能力跑到该档位，不代表已跑过或达标。
- **已决定未实施** / **未验证**：写清楚，别混进"完成"。
