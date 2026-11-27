# 项目当前状态

> 只记**当前**状态：里程碑、活动任务、阻塞、最近实际验证。稳定架构见 `docs/PROJECT_PROFILE.md`，
> 事实该写哪里见 `docs/AI_MEMORY.md`。**旧报告与历史快照不得覆盖本页**。
> 最后核对：**2026-11-27 21:30（GMT+8）**。

## 1. 本地基线（实测）

| 项 | 值 |
|---|---|
| 项目根 | `D:\godot\工程\pvz2同人gpu动画版` |
| 分支 / HEAD | `main` / `ca6435c`（`GPU 单位记录合并、动画数据缓存`） |
| 工作区 | **不干净：环境记忆整改的在途改动未提交**（全部是文档 / Skill / 配置，无游戏代码；具体 M/?? 条数随时变动，以 `git status --short` 实测为准，不在此固定数字）。基线锚点是 HEAD `ca6435c`，**改动前先跑 `git status --short`，不要假设干净** |
| Godot | `4.7.stable.official.5b4e0cb0f`（`dev.ps1 doctor`） |
| 执行策略提示 | 本机默认策略禁止直接跑 `.ps1`，需 `Set-ExecutionPolicy -Scope Process Bypass` |

> **工作区状态是动态事实**：本页写的是核对时刻的快照，任何时刻以 `git status --short` 实测为准。
> 冷启动验收（2026-11-27）曾因本页旧版写"干净"而判定 FAIL，已按此更正。

## 2. 当前阶段

**GPU 动画迁移期**（`CONFIRMED`）：12 个单位都有烘焙数据并经 manifest 自动接线，但
**只有向日葵用 XML 直烘数据、只有普通僵尸是 standalone（删 AP）**，其余单位仍是
"GPU 画、AnimationPlayer 继续跑方法轨/根运动"的混合路径。细节见
`docs/GPU动画_总览_20261122.md`。

## 3. 活动任务（最多 3 项）

| # | 任务 | 状态 | 依据 |
|---|---|---|---|
| 1 | **1000 单位性能目标**（90–120fps） | `目标未达成`。100 僵尸 4.23ms/tick（397fps）；1000 僵尸 **43.12ms/tick、约 2fps** | 2026-11-27 21:03 压测，见 §5 |
| 2 | 把剩余 11 个单位切到 `gpu_xml` 烘焙（僵尸坐标未标定） | `未开始` | `docs/GPU动画_总览_20261122.md` §7 |
| 3 | 测试红项收口（10 套红，根因见 §4） | `未开始` | §4 证据 |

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

## 5. 最近实际验证（2026-11-27）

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

> **优先级口径**：§3 的 #1 是**持续目标**（性能，长期跟踪），但"下一步具体先做什么"以本节为准——
> 先清阻塞（测试红项），再谈性能冲刺。两处不矛盾：目标 ≠ 下一个动作。

## 6. 近期完成

| 日期 | 内容 | 证据 |
|---|---|---|
| 2026-11-27 | GPU 动画单位记录合并（`UnitRef`）+ 类型数据缓存；`push` 每单位 ≈3µs | `ca6435c`、`tools/_perf_bench.gd` 的 `_push_cost` |
| 2026-11-27 | 烘焙数据进程级共享缓存 + 启动预热（746ms → 重开 0ms） | `docs/GPU动画_性能与缓存_20261127.md` |
| 2026-11-27 | 环境记忆整改：`docs/AI_MEMORY.md`、接手文档收敛、3 个新 Skill | `docs/reports/ENVIRONMENT_MEMORY_REBUILD_20261127.md` |

## 7. 下一步（按优先级）

1. 修 3 个植物预制体的 `.tres` 解析错误（先判断是不是烘焙中断留下的半成品）。
2. 决定 `level_1.json` 满格向日葵的去留：保留测试场 → 那 4 套测试改用专门 fixture 关卡；
   恢复正式关卡 → 改回原预置株数。
3. 性能：`ent _on_tick`（状态机 1.09ms/100 只）与 `vis 动画时钟`（0.73ms）是下一批热点；
   1000 档需要"降频 tick"或整批 tick 搬出 GDScript 量级的改动（`DECIDED` 未实施）。
4. 僵尸 XML 坐标标定，之后批量把 `gpu/` 换 `gpu_xml/`。

## 8. 状态语义（避免把目标写成结果）

- **已实现**：代码/数据里存在。
- **已实测**：指定日期用明确命令跑过，附退出码/输出。
- **目标未达成**：有目标值且实测差距明确（如 1000 单位 fps）。
- **仅支持压测**：脚本有能力跑到该档位，不代表已跑过或达标。
- **已决定未实施** / **未验证**：写清楚，别混进"完成"。
