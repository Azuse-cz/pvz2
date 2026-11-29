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

## 6. 近期完成

| 日期 | 内容 | 证据 |
|---|---|---|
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

## 7. 下一步（按用户 GPU / 性能主线，**保持逻辑计算频率**）

1. 性能（主线）：**生产默认路径已含 VisualBatch**。K0 基线：1000 僵尸 tick **38.623 ms**（4 轮配对）；
   100 僵尸 + 45 植物真实帧 **2.24 ms**（远优于 120Hz 门槛）。1000 档距 16.67ms 目标仍差 2.3 倍。
   下一轮三件事（按证据强度）：
   （a）**解除原生内核阻塞**——准备 `godot-cpp` + SCons，对"Move 速率链 + 位置写入"做单次跨边界批处理 Spike
   （GDScript 侧已被 R3–R6 证明只剩个位数百分比，这是唯一能到 16.67ms 的路径）；
   （b）**Shader Clock 方案 B**（不动材质共享，0.96µs/单位 ≈ 1ms/1000），先做逐实例帧号等价 harness；
   （c）K0 补 1000 档 10 秒长窗真实帧曲线（把"帧 ≈ 8×tick"从推断变成可复核数据）。
   **不重做**：ShadowBatch（draw call 不变）、FX 烘焙（生产密度 0）、Move SoA、`slot_major`、`direct_ref`、
   整槽 `MultiMesh.buffer`、Move 速率链复用、`board_cache`。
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
