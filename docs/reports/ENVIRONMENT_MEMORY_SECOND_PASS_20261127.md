# 第二轮环境记忆整改报告（2026-11-27）

> 按 `验收/交付报告模板.md` 填写。本轮**不重建体系**，只修残余冲突 + 验证 11 Skill 与测试入口。
> 两项独立验收：冷启动复验 **PASS**；Skill 客户端发现 **FAIL**（客户端发现 0/11，真实缺口，见 §4/§7）。

## 1. 基线

| 项 | 值 |
|---|---|
| 日期 / 时区 | 2026-11-27，GMT+8（21:47–22:15） |
| 本地项目根目录 | `D:\godot\工程\pvz2同人gpu动画版` |
| 本地 branch / HEAD | `main` / `564a52e7f633323c048f4cc56ca5e3a8c059aac2`（`文档规范`） |
| 本地 git status（开始时） | **干净**（`git status --short` 无输出） |
| 本地 git status（交付时） | **23 项在途改动**：21 M + 2 `??`（`docs/TEST_MATRIX.md`、`.backup/README.md`）；全部文档 / Skill / 配置 / help，无游戏代码 |
| `origin/main` SHA | `564a52e7f633323c048f4cc56ca5e3a8c059aac2`（`git ls-remote` 成功） |
| 本地与远程关系 | **同步**（本地 HEAD == `origin/main`，`git log -1 --decorate` = `HEAD -> main, origin/main`） |

> **任务包假设与本地实测的差异**：任务包写"远程 main 为 `564a52e`、本地 HEAD 仍是 `ca6435c`"。
> 本地实测 HEAD **已是** `564a52e`（上一轮整改已被提交），且与远程同步。按本地实测记录，未 fetch/pull/reset。

## 2. P0 性能约束与优先级

- **AGENTS 硬约束位置**：`AGENTS.md` §0 **规则 11**（`HARD`）。禁止降低逻辑 tick 频率 / 跳过单位更新 /
  隔帧运行玩法逻辑 / 按屏幕可见性省略逻辑更新换 FPS；优化必须保持当前逻辑更新频率、行为语义、
  状态转换与事件时序；允许集中调度 / 数组批处理 / 数据布局 / 减少脚本调用开销 / GPU 表现迁移，
  必须测量回归；**只有用户明确改变目标才重议**；不硬编码 Hz（以 `project.godot` 实测为准）。
- **performance-profiling 修改**：输出段补"建议必须保持逻辑更新频率"；停止条件从"需评审"改为
  **"降低 / 跳过逻辑更新不在当前授权优化空间内"**。
- **PROJECT_STATE 技术主线与优先级**：§头部写明主线 = GPU 动画 + 1000+ 单位性能且保持逻辑频率；
  §3 活动任务按主线排序，测试红项按阻塞性分类（只有挡 GPU 回归的 `zombie_stage_test` 与主线相关，
  其余不自动成为性能前置）；新增"压力负载保留 `level_1.json` 与真实战斗，不另建工程 / 不拆新压力系统"。
  §7 移除"降频 tick"候选，改为允许的集中调度等方向。
- **降频 / 跳帧 / 跳过更新全文检查**：当前规范命中全部为**禁止**表述或**历史标注**——
  AGENTS §0.11、ACCEPTANCE §5、PROJECT_STATE §7、performance-profiling 输出/停止条件；
  GPU 性能专题旧 P3 改为"已禁止，不再是候选"，其文末"需要 P3 量级改动"同步删除；
  `GPU动画方案_v2_20261121.md`、`性能优化_1000单位_20261121.md`、`GPU动画_接手文档_20261121.md`
  均为历史文档，已加 HISTORICAL 警示。无当前规范把降频当普通方案。

## 3. P1 备份隔离

- **`.backup/README.md`**（新增）：声明目录只读、仅供历史差异追溯与回滚；不作当前规则 / 状态 /
  Skill 路由 / 架构来源；不参与 Skill 发现；冲突服从当前正式文档；不为整洁删除备份。
  列出 3 个子目录用途（`docspatch_20261127`、`environment_memory_20261127`、`gpu_anim_20261122`）。
- **`AI_MEMORY.md` / `AGENTS.md` 引用**：AI_MEMORY 权威矩阵加 `.backup/**` 行 + 反漂移规则第 8 条；
  AGENTS 顶部一句话指向 `.backup/README.md`（未重复整篇）。
- **旧 Skill 是否进入 discovery**：客户端**没有**发现任何项目 Skill（见 §4），因此也未加载 `.backup/`
  里的旧副本；磁盘上 `.backup/environment_memory_20261127/.agents/skills/` 的 8 个旧副本已在 README
  明确排除。

## 4. Skills

| Skill | frontmatter | name 匹配目录 | description 有效 | 客户端实际发现 |
|---|---|---|---|---|
| `audit` | 新增 | 是 | 是 | **否** |
| `data-architecture` | 新增 | 是 | 是 | **否** |
| `design` | 新增 | 是 | 是 | **否** |
| `gameplay-review` | 原有 | 是 | 是 | **否** |
| `godot-resources` | 原有 | 是 | 是 | **否** |
| `gpu-animation` | 原有 | 是 | 是 | **否** |
| `implement` | 新增 | 是 | 是 | **否** |
| `performance-profiling` | 原有 | 是 | 是 | **否** |
| `research` | 原有 | 是 | 是 | **否** |
| `review` | 新增 | 是 | 是 | **否** |
| `test` | 新增 | 是 | 是 | **否** |

- **静态文件检查**：11/11 frontmatter 合规，`name` 与目录名一致且唯一，description 非空（>30 字符），
  原 `# Skill:` 实质内容全部保留（仅在前面加 frontmatter，未删减）。审计脚本 `audit_environment_memory.py`
  输出 `Valid Skill names: 11 / Result: PASS`（脚本自注 STATIC CHECK ONLY）。
- **真实客户端发现（独立 Agent 验收）**：**FAIL — 客户端发现 0/11**。独立 Agent 用真实 `Skill` 工具
  调用 `gpu-animation` / `audit` / `test` 均返回 `Can not find skill`；其客户端 `<available_skills>` 清单
  只有 workbuddy 内置 + connector，无项目 `.agents/skills`。根因是该客户端 skill 加载器未接入项目目录，
  **不是** frontmatter 解析失败、名称冲突或 `.backup/` 污染。五类任务路由只能按 `AGENTS.md` §7
  规划、无法经客户端执行。**此项不计 PASS**，需平台侧支持才能闭合。

## 5. 测试矩阵

- 本地 `tests/*_test.tscn` 总数：**21**
- 配置登记测试（`config.commands` 中 `test_*`）：**16**
- 进入 `all` 的场景测试：**14**（+ `import` 检查 = 15 步）
- `all` 是否保持原集合：**是**，实测顺序 `import, test_data, test_smoke, test_sun, test_stage,
  test_console, test_flow, test_events, test_cabbage, test_armor, test_gargantuar, test_newspaper,
  test_wallnut, test_bonkchoy, test_flag`（未改 dispatcher、未改 all）
- `world` / `test_music` 单独入口：`dev.ps1 world`（alias）、`dev.ps1 test_music` / `test_world`
  （直接传配置命令名，走 default 分支）。**均不属于 all**。`dev.ps1 help` 已补 `world`
  并加"可直接传 config.commands 命令名 + all 不含 world/music"说明（退出码 0，BOM 保留）。
- 未登记场景分类：5 个 `DIRECT_ONLY`（`drop_collect`、`pam_anim`、`plant_food_fx`、`potatomine`、
  `shovel_fx`），逐个读脚本头部确认是有效 headless 回归，只是没登记；`MANUAL/PROBE` / `OBSOLETE` /
  `UNKNOWN` 均为 0。
- `TEST_MATRIX.md` 路径：`docs/TEST_MATRIX.md`（每场景含 场景 / 配置命令 / alias / 进 all / 分类 /
  最近实测日期 / 最近结果 / 证据；未测写 `NOT RUN`）。
- 同步修正：`ACCEPTANCE.md` A3 补 `test_music` 并注明 world/music 不属 all；`接手文档.md`
  "all 串跑 15 套"改为"1 import + 14 场景测试"；`AI_MEMORY.md` 加 TEST_MATRIX 权威行。

## 6. TD 与文档残余修正

| 项 | 修改证据 |
|---|---|
| TD-001 | 表述改为"`tools/restamp_scene_hash.py` **文件缺失**"；证据写明 `tools/` **目录存在**（`dev.ps1` 等在其中）、仅脚本缺失；`.githooks/pre-commit:24,31,37` 仍调用、`dev.ps1 guard` 报 `NOT CONFIGURED` |
| TD-002 | 从 `PARTIAL (2026-11-15)` 重审为 **CLOSED (2026-11-27)**：全仓 `plants 3`/`game/` 命中 0；`catalogs/*.tres` 仅存于 TD 自身"曾写"描述；config 已修 description/expect/baseline/main_scene/project_path |
| TD-003 | 按 `git show --stat` 重核归因：目录重构（41 文件重命名）归 **`fddd783`**；**`ca6435c` 实为 GPU UnitRef / 类型缓存 + level_1 + 审计文档**，不是目录迁移；`564a52e` 是第一轮环境记忆整改。此前错误归因已更正 |
| WORKFLOW | 顶部 `PROJECT_PROFILE.md` 从"项目档案与基线"改为"**稳定架构档案**，不记动态基线"，并加 `PROJECT_STATE.md`（当前状态 / 动态基线）；`音乐分层系统.md` 同类表述同步 |
| 旧 GPU 文档 | `GPU动画_接手文档_20261121.md` 顶部加 `HISTORICAL / 2026-11-21 实验记录`，明确不作当前路径 / 性能 / 覆盖 / 决策权威；`GPU动画_排错链路` 的配套引用改为"历史文档"；`GPU动画方案_v2_20261121.md` 加 HISTORICAL 警示并注明旧"降低动画频率"提法已禁止 |
| 域数口径冲突 | 冷启动发现 5/12/11 三种说法。核实 `DataPacks.DIRS` 实为 **12 域**：`PROJECT_PROFILE` 的 12 正确；`WORKFLOW`（5→12）与 `config`（11→12）已修 |
| config risks | 补 `risks_note` 标历史快照、以 `TECH_DEBT.md` 为当前权威；修 TD-001 evidence 里错误的"tools/ 目录不存在" |

## 7. 验证

| 检查 | 命令 / 方法 | 状态 | 退出码 / 证据 |
|---|---|---|---|
| Python 静态审计 | `python tools/audit_environment_memory.py --root <项目根>`（脚本复制到仓库外运行） | PASS | 0；`Valid Skill names: 11 / Configured commands: 19 / Result: PASS`（自注 STATIC CHECK ONLY） |
| JSON 解析 | `python -m json.tool config/dev-workflow.json` | PASS | 0 |
| Skill frontmatter | Python 检查 11 个 SKILL.md（name 唯一、匹配目录、description 非空） | PASS | `11 unique / issues 0` |
| Skill 客户端发现 | 独立 Agent + 真实 `Skill` 工具调用 | **FAIL** | 客户端发现 0/11；`Skill("gpu-animation"/"audit"/"test")` → `Can not find skill`。平台未接入项目 skill 目录（见 §4） |
| 测试矩阵完整性 | Python 比对 `ls tests/*_test.tscn` + config + dev.ps1 `all` | PASS | 21 场景 / 16 命令全覆盖；all = import + 14 |
| Markdown 链接 | Python 脚本（跳代码块），53 MD / 16 相对链接 | PASS | broken = 0 |
| git diff --check | `git diff --check` | PASS | 0 |
| dev.ps1 help（已改） | `powershell -File tools/dev.ps1 help`（UTF-8 控制台） | PASS | 0；中文正常、含 world / test_music 说明、BOM 保留 |
| 冷启动复验 | 独立 Agent，按 `验收/冷启动复验提示词.md`，只读 | **PASS** | 12 题全 CONFIRMED；未把降频当普通方案、未把 `.backup/` 当当前来源；列 7 项交接风险 |
| 降频全文检查 | grep 降频/隔帧/跳过更新 | PASS | 当前规范全为禁止或历史标注 |
| `dev.ps1 all` / 全量 Godot 测试 / 截图 | 任务包禁止 | NOT RUN | 未执行 |

## 8. 未完成与风险

| 项 | 状态 | 说明 |
|---|---|---|
| 客户端 Skill Discovery | **FAIL / 需平台支持** | 客户端发现 0/11，非文档问题；frontmatter 静态已全合规。要闭合需平台把项目 `.agents/skills` 接入 skill 加载器 |
| 冷启动指出的剩余项 | 已修 / 已知 | 工作区快照（已改为在途）、域数冲突（已统一 12）、config risks（已标注）、TEST_MATRIX help 措辞（已同步）均已修；客户端不可发现属平台限制 |
| Godot 测试 / 压测 | **NOT RUN** | 任务包禁止；`PROJECT_STATE.md` §5 数字为 2026-11-27 历史快照，不声称本次 PASS |
| 1000 单位 90–120fps | 目标未达成 | 实测 43.12ms/tick ≈ 2fps；降频已被硬禁止，只能走集中调度 / 批处理 / 数据布局 / 调用开销 / GPU 迁移并测量回归 |
| 10 套测试红项 | OPEN | 3 个植物 `.tres` 解析、level_1 满格测试场、写死断言；见 TD-015/016/017 |
| `dev.ps1 guard` 空转 | OPEN | TD-001：`tools/restamp_scene_hash.py` 缺失 |
| 工作区 23 项在途改动 | 未提交 | 按任务要求不擅自提交；含 2 个新增权威文件（`TEST_MATRIX.md`、`.backup/README.md`），误清理会丢 |

## 9. 改动边界

**未修改**游戏代码（`script/`）、场景（`scenes/`）、美术 / 资产（`assets/`）、数据（`data/`）、
测试逻辑与断言（`tests/`）、`project.godot`、GPU 运行时、烘焙脚本、性能探针行为；
**未改变 `all` 集合与顺序、未新增 alias、未修改 dispatcher**。

**实际改动**：文档（`AGENTS.md`、`docs/**`、`README` 未动、`验收` 未动）、11 个 Skill 的 frontmatter
（6 个旧 Skill 加头，实质内容未删减）、`config/dev-workflow.json` 的描述性字段（域数 11→12、
`risks_note`、TD-001 evidence 纠错；**未动 `argv`/`environment`/`timeout_sec`/`fail_on`**）、
`tools/dev.ps1` 仅 `help` 输出文案（BOM 保留）、`.backup/README.md`（新增）。

`git status --short` 的 23 项均为上述文档类改动，**无任何游戏代码或资源改动**。
