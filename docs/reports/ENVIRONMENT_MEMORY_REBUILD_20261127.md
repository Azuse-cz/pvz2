# 环境记忆整改交付报告（2026-11-27）

> 本轮任务：重建 PVZ2 项目的环境记忆体系，让新会话不看聊天历史也能准确接手。
> 按 `验收/交付报告模板.md` 填写。冷启动验收以第 3 次独立 Agent 结果为准（PASS）。

## 1. 本地基线

| 项 | 值 |
|---|---|
| 日期 / 时区 | 2026-11-27，GMT+8（21:00–21:55） |
| 项目根目录 | `D:\godot\工程\pvz2同人gpu动画版` |
| Branch / HEAD | `main` / `ca6435c1693c3d05106c77ba24b6aa329fbba391` |
| 工作区（任务开始时） | 干净（`git status --short` 无输出，21:00 核对） |
| 工作区（交付时） | **34 项在途改动：21 M + 13 `??`**，全部为文档 / Skill / 配置 / 验收提示词，**无游戏代码 / 场景 / 资源 / 数据 / 测试改动** |
| 原始快照 / 备份 | `.backup/environment_memory_20261127/`（含 `AGENTS.md`、`README.md`、`dev-workflow.json`、`docs/` 的改前副本） |
| 原有脏文档 / Skill 修改 | 任务开始时工作区干净；无他人未提交改动需保护 |
| Godot 版本及命令 | `4.7.stable.official.5b4e0cb0f`；`D:/godot/本体/Godot_v4.7-stable_win64_console.exe`（`dev.ps1 doctor` 确认） |

## 2. 权威记忆结构

| 事实类型 | 整改前来源 | 整改后唯一权威来源 | 动作 |
|---|---|---|---|
| 硬规则 / 启动协议 / Skill 路由 | `AGENTS.md`（混有动态工作区数字、只路由 8 Skill） | `AGENTS.md`（短入口，路由 11 Skill） | 重写、去动态数字 |
| 事实该写在哪 | 无统一索引，散在各文档 | **新增** `docs/AI_MEMORY.md` | 新建权威矩阵 + 标签体系 + 反漂移规则 |
| 冷启动导航 | `接手文档.md` 1142 行百科 | `README.md` + `接手文档.md`（139 行导航页） | 收敛，独有知识迁移到专题 |
| 当前状态 | `PROJECT_STATE.md`（旧 HEAD `fddd783`/365 条） | `PROJECT_STATE.md`（当前 HEAD、活动任务、实测） | 重写；经两轮冷启动纠错 |
| 稳定架构 | `PROJECT_PROFILE.md`（混入测试基线、`scenes/stage/`） | `PROJECT_PROFILE.md`（真实目录 + 模块边界） | 重写 |
| 流程 | `WORKFLOW.md`（§9 基线过期、写死 595 删除） | `WORKFLOW.md`（只管流程） | 去动态数字、修主场景/路径 |
| 验收口径 | `ACCEPTANCE.md`（写死 `13/13`、`64/64`） | `ACCEPTANCE.md`（退出码 + 无 FAIL + N/N 自洽） | 改动态规则 |
| 技术债 | `TECH_DEBT.md`（TD-003 过期、缺新条目） | `TECH_DEBT.md`（TD-003 OBSOLETE，新增 TD-016/017/018） | 更新；TD-018 已 CLOSED |
| Skill 清单与来源 | `AI_SKILL_INTEGRATION.md`（5 仓库、缺 SHA） | `AI_SKILL_INTEGRATION.md`（11 Skill、外部来源 `UNKNOWN`） | 重写 |
| 日期事件日志 | `.workbuddy/memory/*.md`（无说明，被误当状态） | 同文件 + **新增** `README.md` 声明非权威 | 新建说明 |
| 机器命令配置 | `config/dev-workflow.json`（description 称"唯一来源"、expect 写死数字） | 同文件（明确只读三字段、expect 自洽正则） | 精确改元数据，不动 argv |
| GPU 动画现状 | `GPU动画_总览_20261122.md` §5 旧覆盖表 | `PROJECT_STATE.md` §2 + `manifest.json`（总览加历史标注） | 标历史 + 指向当前权威 |

## 3. 文档修改

| 文件 | 修改目的 | 迁移 / 标历史 / 删除内容 | 证据 |
|---|---|---|---|
| `docs/AI_MEMORY.md`（新增） | 建立唯一记忆地图 | — | 70 行，权威矩阵 + 标签 + 触发器 + 反漂移 |
| `AGENTS.md` | 收敛为短入口 | 删动态工作区数字；路由 8→11 Skill | §顶部指向 AI_MEMORY/接手/PROJECT_STATE |
| `docs/接手文档.md` | 1142→139 行导航页 | 独有知识迁出到 6 个专题 | `git diff --stat`: −1217 行 |
| `docs/战斗舞台与网格.md` 等 6 篇（新增） | 承接接手文档迁移的专题 | 舞台网格/判定发射/位移速率/美术管线/阳光HUD/踩坑 | 均为 `??` 新增 |
| `docs/防具标志位.md` | 避免收敛时丢知识 | 追加原接手文档"防具系统"章节 | +53 行 |
| `docs/PROJECT_STATE.md` | 反映真实当前状态 | 旧 HEAD/测试数字清除；经两轮冷启动纠错（工作区状态、优先级口径） | 21:30 核对 |
| `docs/PROJECT_PROFILE.md` | 稳定架构地图 | 删测试基线、修正不存在的 `scenes/stage/` | 真实目录树 |
| `README.md` / `docs/WORKFLOW.md` | 更新导航与流程 | 删 595 删除/旧工作区数字；修主场景 `boot.tscn`、项目路径 | §1、S1、等价命令 |
| `docs/ACCEPTANCE.md` | 动态 PASS 规则 | 删 `13/13`/`64/64` 硬编码 | §1–§2 |
| `docs/TECH_DEBT.md` | 债务状态更新 | TD-003 OBSOLETE；新增 TD-016/017/018；TD-018 已 CLOSED | 冷启动反馈修正 TD-003"现为空" |
| `docs/AI_SKILL_INTEGRATION.md` | 记录 11 Skill + 外部来源 | 外部仓库 SHA 一律 `UNKNOWN` | 5 仓库表 |
| `docs/AI_DOCS_AUDIT.md` / `_2026-11-27.md` | 保留历史 | 顶部加"已被本轮整改取代" | 历史快照 |
| `docs/GPU动画_性能与缓存_20261127.md` | 更新 GPU 状态 | §7 标 P0/P1 已实施；§3/§8 数字标历史 | 指向 PROJECT_STATE §5 |
| `docs/GPU动画_总览_20261122.md` / `_排错链路_20261122.md` | 消除过期覆盖表误导 | §0/§5/§6 加历史标注；§6 判定改动态 | 冷启动第三轮反馈 |
| `docs/性能优化_1000单位_20261121.md` | 明确史料 | 顶部加"历史任务记录"警示 | 探针路径已失效 |
| `验收/冷启动接手验收提示词.md` / `交付报告模板.md`（新增） | 纳入仓库供冷启动使用 | 从任务包复制 | 冷启动第 2 轮曾报缺失，已补 |

## 4. Skills

| Skill | 保留/新增 | 触发条件 | 边界 | 来源 |
|---|---|---|---|---|
| `audit` | 保留（修错） | 本仓库实现 / 调用链 / Git 状态 | 不做外部研究、不实施 | 项目自有；本轮修主场景 `boot.tscn`、去"大量 D" |
| `research` | 保留 | 原版 PVZ2 / 外部项目 / 逆向 | 不做本仓库审计 | 借鉴 `universal-modder` |
| `design` | 保留 | 技术方案比较 | 不做玩法平衡 | 项目自有 |
| `gameplay-review` | 保留 | 玩家侧规则 / 节奏 / 平衡 | 不定技术方案 | 借鉴 `Yuki001/game-dev-skills` |
| `data-architecture` | 保留 | Definition / 数据包 / GameData / 关卡 JSON | 不管通用资源生命周期 | 项目自有 |
| `implement` | 保留（修） | 最小范围安全实施 | 不独立审查 | 项目自有；本轮去"长期大量未提交"表述 |
| `review` | 保留（修） | 独立只读审查 | 不替实施者改代码 | 项目自有；本轮改工作区表述 |
| `test` | 保留（修） | 测试选择 / 运行 / 状态判定 | 不把未执行写成通过 | 项目自有；本轮去掉示例里 `=== 64/64 ===` |
| `gpu-animation` | **新增** | MultiMesh / Shader / 逐帧数据 / 烘焙 / AP-GPU 混合 | 不做全局性能、通用资源 | 项目自有（2026-11-27） |
| `godot-resources` | **新增** | `.tscn`/`.tres`/PackedScene/UID/加载/共享缓存 | 不做 GPU 算法、完整性能 | 项目自有（2026-11-27） |
| `performance-profiling` | **新增** | FPS / 帧时间 / tick / 1000+ 单位 / 加载卡顿 | 不未测先优化、不替代专项实现 | 项目自有（2026-11-27） |

**路由**：唯一权威在 `AGENTS.md` §7，10 类任务路由表；不新增 `ui-design`；禁止默认加载全部 Skill。
**结构检查**：11 个 SKILL.md 全部存在、名称唯一、含触发/边界/步骤/证据/输出/停止条件；6 个旧 Skill 用 `# Skill:` 格式、5 个用 YAML frontmatter，两种格式并存且不冲突。

## 5. 旧事实处置

| 旧事实 | 处置 | 依据 |
|---|---|---|
| HEAD `fddd783` / `25253de` / `0fcfa5a`；工作区 595 / 365 / 413 | 历史文档（审计、TECH_DEBT TD-003）保留并标 OBSOLETE；WORKFLOW/Skill 中作当前陈述的逐处删除 | 逐条 `git status --short` 实测 + 冷启动反馈 |
| `PROJECT_STATE.md` "工作区干净" | 改为"不干净：整改在途"，并声明动态事实以实测为准 | 第 1 次冷启动 FAIL 的核心原因，已修 |
| 测试基线 `13/13`、`64/65`、`11/13`、`57/57` | `ACCEPTANCE.md`/Skill/总览改为动态 PASS 规则；仅在明确标"历史"处保留 | PASS 定义 = 退出码 + 无 FAIL + N/N 自洽 |
| `config/dev-workflow.json` `expect` 写死数字 | 改自洽正则 `=== (\d+)/\1 ===`；实测 64/64→PASS、35/40→FAIL | PowerShell `-match` 支持反向引用；`dev.ps1 validate` 对 64/65 正确判 FAIL |
| `scenes/stage/` | 在 README/PROJECT_PROFILE 中明确"不存在"，舞台是 `battle.tscn` 的 `Stage` 节点 | 目录树实测 |
| 主场景 `main_menu.tscn` | `AGENTS.md`/Skill/WORKFLOW/config 统一改为 `boot.tscn` | `project.godot:14`；第 2 次冷启动 FAIL 原因，已修 |
| 项目路径 `D:\godot\工程\pvz2同人` | `config` 与 WORKFLOW 等价命令改为 `...gpu动画版` | 实测项目根；历史文档中的旧路径保留并已有历史标注 |
| 性能数字 `4.39ms/228fps`、`86.47ms` | GPU 专题加"ca6435c 前快照"提示；1000 单位文档标史料；当前数字只在 `PROJECT_STATE.md` §5 | 100 僵尸现 2.52ms/397fps、1000 僵尸 43.12ms/tick≈2fps |
| GPU 覆盖表"向日葵已切/其余旧管线/僵尸回退" | 总览 §0/§5/§6、排错链路 §8 加历史标注并指向 `PROJECT_STATE.md` §2 | 当前 12 单位均接线；唯一 `gpu_xml`=向日葵、唯一 standalone=普通僵尸 |
| TD-003 / TD-018 | TD-003 OBSOLETE；TD-018 由 OPEN 改 CLOSED（expect 等已修） | 逐项核对 config 现状 |
| 旧审计报告 | 保留，顶部加"已被本轮整改取代" | — |

## 6. 验证

| 检查 | 命令 | 状态 | 退出码 | 证据 |
|---|---|---|---|---|
| Markdown 相对链接 | 自写 Python 脚本（跳过代码块），51 个 MD、16 条相对链接 | PASS | 0 | broken=0 |
| JSON 解析 | `python -c "json.load(open('config/dev-workflow.json'))"` | PASS | 0 | 解析成功；改后仍有效 |
| Skill frontmatter / 名称唯一 | Python 检查 11 个 SKILL.md（兼容双格式） | PASS | 0 | 11 个，unique=11，issues=0 |
| `git diff --check` | `git diff --check` | PASS | 0 | 无 whitespace 错误 |
| `dev.ps1 help` | `powershell -File tools/dev.ps1 help`（UTF-8 控制台） | PASS | 0 | 中文正常，BOM 完好 |
| `dev.ps1 doctor` | `powershell -File tools/dev.ps1 doctor` | PASS | 0 | Godot 4.7、git、python 可用；guard 空转=TD-001 已知项 |
| expect 判定行为 | `powershell -File tools/dev.ps1 validate` | PASS（判定正确） | 1（测试本身 FAIL，符合预期） | 64/65 → `[DETAIL] 缺少通过标记` + `[FAIL]`，未误判 PASS |
| 旧事实扫描 | grep `595/365/413/0fcfa5a/fddd783/scenes/stage/` + 写死计数 | PASS | 0 | 命中项均为已标注的历史引用或说明 |
| 冷启动验收（独立 Agent ×3） | 按 `验收/冷启动接手验收提示词.md`，只读、不看聊天历史 | **PASS**（第 3 次） | — | 第 1 次 FAIL（工作区状态错）→ 修复；第 2 次 FAIL（主场景错/路径漂移）→ 修复；第 3 次 PASS |
| 全仓 Godot 测试 / 压测 | 未执行（任务包明确不要求无关回归） | NOT RUN | — | 测试红项现状见 `PROJECT_STATE.md` §5（10 红 6 绿）；本轮未跑，不声称通过 |

> 编码提示：Windows PowerShell 5.1 控制台默认非 UTF-8 会让中文显示为乱码；脚本本身 BOM 正确，
> 设 `[Console]::OutputEncoding = UTF8` 后中文正常。

## 7. 冷启动验收

- **独立 Agent / 会话**：3 次全新 Agent（general-purpose），互不继承上下文。
- **是否禁止聊天历史**：是。提示词明确"不能访问之前聊天、摘要、用户记忆或实施者解释，只读仓库"。
- **第 1 次结果**：FAIL — `PROJECT_STATE.md` 称工作区"干净"，实测有大量在途改动。已修。
- **第 2 次结果**：FAIL — `audit/SKILL.md` 主场景写 `main_menu.tscn`（应为 `boot.tscn`）、WORKFLOW 项目路径漂移、TD-003"现为空"、GPU 覆盖表过期。已全部修。
- **第 3 次结果**：**PASS** — 13 个必答问题均 CONFIRMED；主场景 `boot.tscn`、混合 GPU 路径、1000 目标未达成、数据权威、Skill 路由、PASS 语义均准确；历史数字均标注。剩余 3 项 Medium/Low 措辞问题（排错链路 §8、总览 §6 判定基线、§1 行内注记）在终验后也已修复。
- **回答摘要**：项目为 PVZ2 同人塔防（Godot 4.7），GPU 动画迁移期，最高优先是清测试红项阻塞；1000@90–120fps 目标未达成（实测 43.12ms/tick≈2fps）；11 个 Skill 路由齐全。
- **缺陷**：见上三轮记录；终验时剩余项已清零。
- **判定**：**PASS**。

## 8. 未完成项

| 项目 | 原因 | 风险 | 下一步 |
|---|---|---|---|
| 1000 单位 90–120fps 目标 | 当前 43.12ms/tick≈2fps，需 P3 降频或整批 tick 搬出 GDScript（`DECIDED` 未实施） | 性能目标持续未达成 | 见 `PROJECT_STATE.md` §7 #3；降频属设计变更需评审 |
| 10 套测试红项 | 3 个植物预制体 `.tres` 解析失败 + `level_1.json` 满格测试场 + 写死断言 | 掩盖真实回归 | 见 TD-016/017、`PROJECT_STATE.md` §7 #1/#2 |
| 11 单位切 `gpu_xml` | 僵尸坐标未标定 | GPU 迁移未完成 | `PROJECT_STATE.md` §3 #2 |
| `dev.ps1 guard` 空转 | `tools/restamp_scene_hash.py` 不存在 | 提交守卫未生效 | TD-001 |
| 冷启动报告中的 UNKNOWN 项 | 独立 Agent 只读未逐文件核验 `standalone` 字段、未跑 Godot 测试 | 不影响文档接手判定 | 需要时由专项任务核实 |
| 工作区 34 项在途改动 | 本轮文档整改未提交（按任务要求不擅自提交） | 丢弃工作区会丢失新增文件 | 由用户确认后单独提交；提交前复查 `git status --short` |

## 9. 改动边界声明

**本轮未修改** `script/`、`scenes/`、`assets/`、`data/`、`tests/`、`project.godot`，
也未修改 GPU 运行时代码、性能探针逻辑或任何 Godot 场景 / 资源 / 数据表。
`tools/dev.ps1` 未改动（仅验证其 help/doctor 与 BOM）。

**实际改动**仅限：Markdown 文档（`AGENTS.md`、`README.md`、`docs/**`、`验收/**`）、
Agent Skills（`.agents/skills/**`）、机器命令配置的**非执行性元数据**（`config/dev-workflow.json` 的
`description`/`updated_at`/`baseline`/`profile`/`expect` 判定正则；**未动** `argv`/`environment`/`timeout_sec`/`fail_on`）、
`.workbuddy/memory/README.md` 与备份目录 `.backup/environment_memory_20261127/`。

`git status --short` 中出现的全部 34 项均为上述文档 / Skill / 配置 / 验收 / 备份文件，
**无任何游戏代码或资源改动**。
