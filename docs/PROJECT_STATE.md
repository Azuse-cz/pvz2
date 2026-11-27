# 项目当前状态

> 本页只记录**当前**项目状态，不代替 `PROJECT_PROFILE.md`（模块地图与档案）、
> `WORKFLOW.md`（流程）或 `TECH_DEBT.md`（未关闭问题）。
> 本文件初始由文档整合包创建；下列内容已在本地重新核对，**不得沿用远程快照**。

## 最近核对

- 日期：**2026-11-27**
- 本地 HEAD：`fddd783`（`first commit`，分支 `main`，跟踪 `origin/main`）
- 工作区状态：**不干净** —— `git status --short` 实测 365 条：206 `D` / 87 `M` / 72 `??`。
  这属于仓库长期状态（美术/目录重构未提交），动手前必须先记录、不得覆盖。
- Godot 版本：`4.7.stable.official.5b4e0cb0f`（`dev.ps1 doctor` 实测，Forward+ / d3d12）
- 引擎路径：`D:/godot/本体/Godot_v4.7-stable_win64_console.exe`

## 当前里程碑

- 阶段：**迁移期** —— 框架 + 数据 + 美术管线已就位，正在把"美术 → 实体"从
  `Sprite2D + AnimationPlayer` 换成 GPU 逐帧动画（MultiMesh + 顶点着色器）。
- 目标：单位数量上去后不掉帧；美术源统一走 XFL 烘焙，不再依赖转换器 prefab 当输入。
- 完成判据：全部单位切到 `gpu_xml/` 数据且逐帧对照通过；100 僵尸 + 45 植物的帧时间
  达到设定目标（当前实测 4.4ms/帧 ≈ 228fps，见下）。

## 正在进行

- 任务：GPU 动画性能优化（分段已定位，尚未实施代码改动）
- 状态：`IN PROGRESS — 诊断完成，优化待做`
- 任务记录：`docs/GPU动画_性能与缓存_20261127.md`

## 最近完成

| 日期 | 工作 | 状态 | 证据 |
|---|---|---|---|
| 2026-11-27 | GPU 动画性能实测：定位到 60Hz 逻辑帧的每单位 GDScript 开销（5.9ms/tick，145 单位），排除渲染 / 物理 / 隐藏节点 | `CONFIRMED` | `tools/_perf_bench.tscn` 实测输出；`docs/GPU动画_性能与缓存_20261127.md` |
| 2026-11-27 | 烘焙数据改进程级共享缓存（`GpuUnitAnim._shared` + `warm_up()`），启动画面预热；重开战斗不再重解析（746ms → 0） | `CONFIRMED` | `tools/_perf_load.tscn`：冷 746ms / 命中 0.56µs；`boot.gd` 日志「预热 12 份烘焙数据」 |
| 2026-11-27 | 文档整合：新增 `docs/PROJECT_STATE.md`、`docs/AI_DOCS_AUDIT.md`、`docs/AI_SKILL_INTEGRATION.md` 与 `research` / `gameplay-review` 两个专项 Skill；`AGENTS.md` 数值来源规则去重、补 Skill 路由 | `CONFIRMED` | 本目录文件；`git diff` 已逐一核对 |

## 下一步

1. 实施 `docs/GPU动画_性能与缓存_20261127.md` §7 的 P0（`push` 改整槽写 `MultiMesh.buffer`
   + 去掉每帧 `String()` 转换），再复测 §2 的两条命令。
2. 僵尸坐标标定（XML 数据已烘好但未标定，`gpu_xml` 仍回退到旧 `gpu/` 数据）。
3. 逐帧对照把 `gpu_xml` 推广到其余单位。
4. 修 `tests/zombie_stage_test.tscn` 与预制体的脱节（详见"当前阻塞"）。

## 当前阻塞

- `tests/zombie_stage_test.tscn` 第一条断言即失败（"容器节点齐全"）：`zombie_tutorial.tscn`
  里已经没有 `Point/part_*` 美术子树，测试仍按旧结构找节点。**与 GPU 动画改动无关**，是既有问题。
- 启动时 `.tres` 解析报错：`assets/anim/plant/bonkchoy/bonkchoy/idle2.tres`、
  `assets/anim/zombie/modern/zombie_modern_newspaper/.../walk.tres`，连带
  `scenes/character/zombie/tutorial_gargantuar.tscn` 加载失败。既有状态，未修。
- `dev.ps1` 在本机默认执行策略下无法直接运行，需
  `Set-ExecutionPolicy -Scope Process Bypass`（已在本次核对中使用）。

## 最近验证

| 检查 | 状态 | 日期 | 证据 |
|---|---|---|---|
| `dev.ps1 doctor` | `PASS` | 2026-11-27 | godot 4.7.stable.official.5b4e0cb0f；guard `NOT CONFIGURED`（TD-001） |
| `dev.ps1 help` | `PASS` | 2026-11-27 | 打印命令列表，中文正常 |
| `validate`（数据目录） | `FAIL` 64/65 | 2026-11-27 | 唯一失败：`level_1 波次/最大波/旗帜间隔/预置植物`（既有，非本轮改动引入） |
| `test`（战斗冒烟） | `FAIL` 11/13 | 2026-11-27 | 失败：`植物开火（0 发）`、`投射物走对象池（proj:pea）`（既有） |
| `sun`（阳光流程） | `FAIL` 35/40 | 2026-11-27 | 失败集中在 F4 调试档位循环（既有） |
| `stage`（僵尸阶段） | `FAIL` 4/5 | 2026-11-27 | 停在第一条"容器节点齐全"，测试提前返回（既有，见阻塞） |
| 其余命令（con/flow/events/cabbage/armor/giant/newspaper/nut/choy/flag） | `NOT RUN` | — | 本轮未改相关系统 |
| 人工图形验收 A5 | `NOT RUN` | — | 本轮只有性能与缓存改动；建图产物与旧实现逐像素一致已校验 |

> `PASS` 只对表中写明的范围有效；`FAIL` 后面的括号是本轮实测判断，不是历史抄写。

## 接手提醒

- 本地工作区可能有用户未提交内容（当前 365 条）；修改前必须记录 `git status --short`。
- 不得把 `PROJECT_PROFILE.md`、`WORKFLOW.md` 中较早日期的基线自动视为当前状态。
- `headless` 通过不代表动画、图层、视觉和手感通过；GPU 动画相关改动必须开窗口看。
- 性能测量必须开窗口跑（headless 无渲染，读数不可信），且**每档重建场景**，
  否则僵尸走进草坪开始啃食会让同一配置从 276fps 掉到 145fps。
- 当前任务结束时，只更新与本次工作相关的条目，并附真实命令、退出码和证据路径。
