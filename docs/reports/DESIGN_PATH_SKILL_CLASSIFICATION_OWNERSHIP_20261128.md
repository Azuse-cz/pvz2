# Design Path 分类判定与责任归属 Skill 任务报告（2026-11-28）

## 0. 基线 / 工作区保护

| 项 | 值 |
|---|---|
| 任务开始 HEAD | `cf399fdc85249a96b81b716d60897c73b19fe90a`（`main`） |
| 项目根 | `D:/godot/工程/pvz2同人gpu动画版`（`git rev-parse --show-toplevel` 确认） |
| 开工工作区 | **27 项在途改动**：11 M + 16 `??`，含游戏代码 `script/art/gpu_unit_anim.gd`、`script/components/{buff,move,visual}_component.gd`、`script/framework/entity_base.gd`、`tools/_perf_bench.gd`，以及 `PERF_TASKPACK_*` 报告、`.workbuddy/memory/2026-11-28.md`、上一轮模型记忆协议文档 |
| 保护声明 | 上述改动**全部视为用户资产**，未清理 / 覆盖 / 重置 / 暂存；未 `git pull`、未切分支、未提交 / 推送 / 建 PR。本任务只新增 `.agents/skills/design-path/`，并局部修改 `AGENTS.md` §7、`docs/AI_SKILL_INTEGRATION.md` §1/§5，新增本报告。游戏代码与性能报告**一字未碰** |
| 远程 | `git ls-remote origin refs/heads/main` = `cf399fd…`（开工时同步；未向其对齐） |

> 说明：`AGENTS.md`、`AI_SKILL_INTEGRATION.md`、`AI_MEMORY.md` 等 5 项 M 是**上一轮模型记忆协议任务**的未提交成果（经 `git diff` 核实为本人前序工作），非他人改动；本轮在其基础上继续局部修改，未覆盖其中的五状态字段与四阶段协议。

## 1. 阶段 A：现有 Skill 能力矩阵与缺口判定

必读文档全部存在（AGENTS / AI_MEMORY / 接手文档 / PROJECT_STATE / WORKFLOW / ACCEPTANCE / AI_SKILL_INTEGRATION）；完整读取 7 个 Skill（`design`、`gameplay-review`、`audit`、`review`、`research`、`implement`、`test`），另读 4 个（data-architecture、godot-resources、gpu-animation、performance-profiling）的 frontmatter 与职责段。实测扫描 `.agents/skills/` = **11 个有效 SKILL.md**（新增前）。

| 现有 Skill | 已覆盖能力 | 未覆盖 / 不稳定的能力 | 应保留边界 | 建议处理 |
|---|---|---|---|---|
| `design` SKILL.md:12-24 | "七问"（谁拥有状态、谁能改、数据怎么进、接口、生命周期、怎么测、新抽象成本）；三分法；查现有机制顺序 | 七问是**方案设计时的检查清单**，不是"属于 X 吗"的判定协议；无七维度拆分、无判定结果集、无证据顺序与反证步骤 | 方案比较、成本、迁移顺序 | 保留，不复制分类流程进来 |
| `gameplay-review` SKILL.md:18-33 | 玩家目的、规则、玩家循环、交互案例、**并行能力 vs 互斥状态**（:28） | 是玩家体验判断，不管责任归属/代码路径；"并行用组件、互斥用状态机"明确声明"不是实现指令" | 玩家规则、可读性、平衡 | 保留；作为后续路径 |
| `audit` SKILL.md:10-43 | 现状调用链、数据源、状态写入点、`assets/scenes/script` 三处对照、基线测试 | 回答"实际怎样"，不回答"概念是什么/该归谁"；无判定集 | 只读事实核实 | 保留；分类时按需调用 |
| `review` SKILL.md:10-49 | diff 边界、状态唯一所有者、依赖方向、必查 8 点 | 实施**后**审查，不是前置分类 | 已改代码审查 | 保留；后续路径 |
| `research` SKILL.md:10-45 | 外部证据、证据分级、来源版本、翻译不移植 | 不决定本项目内部归属 | 外部/原版证据 | 保留；后续路径 |
| `implement` / `test` / 4 个专项 | 实施、验证、数据/资源/GPU/性能专项 | 无分类归属能力 | 各自专项 | 保留 |

**结论**：真实缺口。现有 `design` 的七问与任务 A2 描述一致，**不能误报为完全没有**；但它服务于"比较方案"，缺少"先分类、再按维度判定归属、给证据与判定集、指后续路径"的前置协议。新增 `design-path` 的核心增量是**判定协议**，不是重复七问；与 `design`/`audit` 通过"只判定不决策、不核实现状（必要时转 audit）"划界。

## 2. 阶段 B：外部参考研究（只读，克隆到临时目录）

克隆目录：`/tmp/pvz2-design-research/`（系统临时目录，未进入 PVZ2 工作区）。三者许可证均为 **MIT**，仅提炼方法、未复制正文。

| 仓库 / 文件（SHA） | 解决的问题 | 有价值的方法 | 不能照搬的原因 | 对 PVZ2 的可迁移结论 |
|---|---|---|---|---|
| `abagames/agentic-gamedev-skills` @ `4ed8d751d08b5c1be14ccca02ce0b9a9bea60593`，`plugins/gameplay-debugging-toolkit/skills/auditing-gameplay-implementation-coverage/SKILL.md`、`.../localizing-game-state-divergence/SKILL.md`、`plugins/agent-workflow-engineering/skills/extracting-spec-design-ladders/SKILL.md` | 覆盖遗漏、状态偏差定位、规格/设计分层 | 证据台账（`OBL-<surface>-<n>` 编号）、先把"何时偏"写成 oracle 再谈"哪里错"、明确 `unexamined_scope`、未知记 `intent-unknown` 不当缺陷、spec 与设计层不泄漏 | 针对"已有可复现缺陷/可重放核心"，本项目分类问题多为归属未定；其 phase/input 台账粒度不适合直接套 | 判定必须有证据台账；`UNRESOLVED` 要列出缺什么；视觉/命名相似不得转为归属意图 |
| `ThiagoFdaSLopes/game-dev-skills` @ `0b57f930cee5fcb5fb4b3f90cf6e41b180e43445`，`skills/game-dev-questline/SKILL.md`、`skills/game-review/SKILL.md`、`skills/game-plan/SKILL.md` | 任务路由与最窄 Skill 接手 | 按意图推断路由不问用户；两个都适用时先走"产出证据"的那个；切换要声明；路由 Skill 不吞并专项；项目 profile 覆盖通用规则 | 其 6 模式工作流与本项目 12 Skill 路由不同；不引入其模式体系 | `design-path` 只做前置路由判定，后续明确交 `audit`/`design`/`test`；不过度设计 |
| `qiuaoru-coder/game-design-agent-skills` @ `29e8c759ca26c6bd4f337744b647dc728bf322b6`，`gameplay-mechanism-designer/SKILL.md`、`references/state-domains.md`、`game-design-reality-check/SKILL.md`、`references/reality-check-framework.md` | 机制分类、设计坐标、证据分级 | WHAT×HOW×WHERE 坐标；十状态域（存在/身份/空间/关系/量值/控制/信息/时间/权限/决定）；Observed/Sourced/Derived/Assumed/Unknown 五级证据；让设计失败的反向验证 | **十状态域是玩法设计坐标，不是代码目录/责任归属**（任务 B3 明确警告）；其网络链路/283 行 chain 表不引入 | 只借鉴"概念类别"的多维视角与证据分级；不把设计坐标映射为 PVZ2 模块；`CONFIRMED/INFERRED/UNKNOWN/CONFLICTING` 与项目标签对齐 |

追加搜索（关键词 `agent skill architecture ownership classification state ownership ...`）结果均为二手博客 / 转载，无一手 commit 可核，**未纳入正式参考表**；其中"按工件分所有权而非按项目分"与本项目"按责任维度分别归属"思路一致，仅作方法印证。

## 3. 阶段 C：新 Skill 内容与职责

`/.agents/skills/design-path/SKILL.md`（133 行）包含：frontmatter（`name` 与目录一致、`description` 含触发与排除）；触发/不触发；**七维度**（概念类别、领域责任、权威状态所有者、执行者与调度者、数据与存储、生命周期、表现消费端）；**七种判定**（YES/NO/PARTIAL/CROSS_LAYER/NO_EXISTING_OWNER/CONFLICTING/UNRESOLVED，必须注明针对哪个维度）；**证据顺序 7 级**（硬约束→数据源/写入点→调度/生命周期→场景/动画→测试→文档→文件名仅作线索；冲突时同时记录"规定"与"实际"）；**9 步决策流程**；**完整输出格式**；**8 条误判防护**；输入/输出/停止条件。

## 4. 阶段 D：7 个真实场景走查（现场审计，不预设答案）

每个场景只用现有文件与代码证据检验**判定方法**是否完整，不修改这些系统。

| # | 用户会怎么问 | 维度拆分 | 读过的关键证据 | 判定与证据 | 被反证排除的候选 | 冲突/未知 | 验收断言 |
|---|---|---|---|---|---|---|---|
| 1 | "向日葵同时攻击和生产，生产是不是攻击状态机的一部分？" | 概念/领域/执行/状态 | `script/components/produce_component.gd:7,48-60`（到点请状态机进 produce；无状态则告警并立即产出）、`script/components/fire_component.gd:48-81`、`script/framework/state_chart.gd:1-10,79-101`（互斥状态 + `change()`）、`plant_base.gd:29`（普攻 Call Method） | **整体判定=`CROSS_LAYER`**；概念=并行"能力"与互斥"演出"两类（概念维度内不套用 CROSS_LAYER 标签）；执行者=组件、状态切换=StateChart、调度=`BattleContext` | 否定了"并行能力应合并进一个状态机"——状态机语义是互斥（:79 `change`），组件自身 `tick` 才支持并行 | 无 | 向日葵同一帧可 fire 与 produce；die 状态能阻断两者 |
| 2 | "铁桶防具属于僵尸血量吗？" | 概念/权威状态/数据/生命周期/表现 | `script/components/armor_component.gd:2-30`（多层 `armors` 数组顺序=唯一层序权威；`ArmorDefinition` 给血量/标志位/阈值/阶段节点名；一击只作用最外层）、`script/components/damage_stage_component.gd:2-14`（身体阶段只进不退） | 概念=`PARTIAL`：防具是数据定义 + 组件运行时状态 + 表现 gate 的组合；权威数值在 `ArmorDefinition`，当前耐久在组件字段；领域=僵尸受击结算 | 否定"防具就是血量条"——层序与材质标志（`METALLIC` 只供查询，不参与伤害分支）语义不同 | 无 | 数组顺序即层序；投手 `armor_slots` 不含 SHIELD 跳过手持盾 |
| 3 | "部件显示属于动画还是代码？谁持有最终 visible？" | 执行/权威状态/表现 | `docs/部件阶段与容器显隐.md:46-49`（**当前转换产物没有使用** `animated_part_sprite.gd`，轨道仍写 `:visible`，容器显隐是唯一稳的做法）、`AGENTS.md:156`、`script/components/animated_part_sprite.gd`（存在但当前未参与，`visible = animation_visible AND part_enabled` 是**名义合成点**）、`damage_stage_component.gd:8-13`（必须隐藏容器不隐藏精灵） | `PARTIAL`：动画轨道写精灵 `:visible`（**执行者**）；**现行权威合成点 = gate 容器隐藏 + 动画轨道**，两者共同决定最终可见（父不可见则子不画）；`animated_part_sprite` 只是**名义/未启用**的合成点，不可当现状；HUD/渲染只读（**消费端**） | 否定"改精灵 visible 就行"——转换器导出轨道每帧覆写；也否定"显隐归动画"——gate 容器不在轨道里；**更否定把未启用的 `animated_part_sprite` 当现行权威**（独立审查纠正） | 潜在文档矛盾：`AGENTS.md:156` 要求"不把 `animated_part_sprite.gd` 合成的 `visible` 改回直接写 `visible`"，但 `部件阶段与容器显隐.md:47-49` 明确当前产物**未用**它；两者应并列记录，不合并成现状结论 | 切阶段后容器隐藏，精灵 visible 被动画覆写也不重现 |
| 4 | "豌豆发射是 FireComponent 的事还是动画的事？" | 执行/调度/生命周期/表现 | `plant_base.gd:29`（普攻 Call Method 轨道在出膛帧调 `Fire.launch`）、`:207` `_fire_plantfood_shot()`（大招例外集中一处）、`fire_component.gd:61,81`（`can_fire()`、音效）、`battle_context.gd:140-167,679-721`（统一 tick / `request_remove` / `flush_removals`） | `CROSS_LAYER`：触发时机=动画方法轨；规则与弹道=FireComponent + 数据；生成与移除=`ctx`/工厂；表现=动画/音效 | 否定"定时器发射"——项目约定 Call Method，且大招例外已单点集中 | 无 | 出膛帧才生成投射物；大招不污染普攻链路；移除走 `ctx` 帧末 |
| 5 | "植物伤害值归组件还是数据表？" | 概念/权威事实/存储/执行 | `script/data/packs.gd:75-88`（12 域 DIRS，权威是 `.gd` 包）、`entity_factory.gd:44-93,176-207`（`_apply_plant_data` 灌值，`_apply_zombie_data` 须在 `add_child` 前）、`AGENTS.md` §5（组件默认值 0） | 概念=`NO` 对"组件拥有真值"：权威值在 `plants_all.gd ROWS`，组件字段是**运行时副本**；执行者=组件 | 否定"组件默认值是权威"——默认 0 表示未配置；也否定"数据表现在 .tres"——项目内无 `.tres` 数据文件 | 无 | 改表一处生效；组件默认值不为玩法数值；表→预制体镜像由 `data_catalog_test` 守 |
| 6 | "BattleContext 是不是每个僵尸行为的所有者？" | 执行/调度/权威状态/生命周期 | `battle_context.gd:140-167`（`_physics_process` 统一驱动 + `refresh_zombie_depth` + `flush_removals`）、`:679,721`（`request_remove` 帧末统一）、`entity_base.gd`（实体/组件不自 tick）、`state_chart.gd`（状态在实体自身） | 调度=`YES` 对 `BattleContext`；行为/状态所有者=`NO`（实体与组件持有）；生命周期创建/销毁归 `ctx`/工厂，死亡表现归实体 | 否定"调度器拥有每个单位血量"——执行者≠状态所有者；也否定"各节点自己 _process" | 无 | 同一帧 tick 顺序固定；移除不直接 `queue_free`；单位状态不由 ctx 改写 |
| 7 | "test Skill 写的 64/64 是当前基线吗？" | 权威事实/冲突 | `.agents/skills/test/SKILL.md:32-33`（"2026-11-15 实测 64/64 / 13/13"）、`docs/ACCEPTANCE.md` §2（禁止写死断言数）、`docs/PROJECT_STATE.md` §5（当前 64/65 FAIL、11/13 FAIL）、`AI_MEMORY.md` §3 标签 | **`CONFLICTING`**：文档快照（历史实测）vs 当前验收规则与状态（写死数不合法且当前为红）；不静默任选，标双方证据与日期 | 否定"照抄 Skill 数字当基线"——Skill 不应承载动态数字 | 真实项目文档缺陷（非模拟）；应由后续任务修 `test/SKILL.md`（**本轮范围禁止改 Skill**） | 报告中报告边界不越界；该冲突列为剩余风险 |

**满足硬用例要求**：#3/#4 证明"视觉/命名相近≠同责"；#2/#5 证明"跨层表示但单一事实源"；#7 进入 `CONFLICTING`（真实证据冲突，未修、未冒充已解决）。#1 同时证明"并行能力 vs 互斥状态"的维度拆分。

## 5. 文件修改清单与理由

| 文件 | 修改 | 理由 |
|---|---|---|
| `.agents/skills/design-path/SKILL.md`（新增） | 完整分类判定协议 | 阶段 A 判定为真实缺口；核心增量是判定协议而非 design 七问 |
| `AGENTS.md` §7 | 11→12；新增 1 条路由（"属于什么/谁/哪层/谁拥有状态"）、1 条玩法争议并行路由；`design` 行加"归属未定时先 design-path"；边界段补 design-path 职责与"路由有条件，普通小改不必经过" | 阶段 E1/E2：路由可执行且不过度强制 |
| `docs/AI_SKILL_INTEGRATION.md` §1/§5/§3 | 清单加 design-path（用途/排除/来源）、总数 12；§5 的"不可扩大成 11/11"改为"不可扩大成全部 Skill"；保留五状态字段定义 | 阶段 E3：清单与实测数量一致，不回写历史事实 |
| 本报告（新增） | 记录研究、缺口、场景、验证、状态字段、未完成项 | 任务 §8 |

**未修改**：`docs/接手文档.md`（:11 仍写"11 个 Skill 路由"）——本轮任务范围不含该文件；它是冷启动入口，数量应后续更新，已列入"未完成项"而不越界修改。历史报告中的 11 均保留其当时事实。`script/**`、`scenes/**`、`assets/**`、`data/**`、`tests/**`、`tools/**`、`project.godot`、GPU 运行时、性能探针、测试断言**均未改动**。

## 6. Skill 数量与状态字段（实测）

| 阶段 | Skill 文件数 | 路由 |
|---|---|---|
| 修改前 | **11**（扫描 `.agents/skills/*/SKILL.md`） | `AGENTS.md` §7 11 个 |
| 修改后 | **12**（含 design-path） | `AGENTS.md` §7 12 个，新增分类路由 |

| 字段 | 本轮实测 | 证据 |
|---|---|---|
| `SKILL_FILES` | `12/12` | `ls -d .agents/skills/*/ \| wc -l` = 12；frontmatter 校验脚本 |
| `AGENT_ROUTING` | `PASS` | `AGENTS.md` §7 12 条路由 + design-path 行，目标文件存在 |
| `AUTO_DISCOVERY` | `FAIL`（上一轮复测）/ 本会话未重测=`NOT RUN` | `Skill("design-path")` 未在本轮调用；历史记录 `Can not find skill`。**不宣称 PASS** |
| `MANUAL_FILE_READ` | `PASS`（仅 design-path） | 本会话编写并完整持有其 133 行全文；`SKILL_LOAD=MANUAL_FILE_READ`。不扩大为 12/12 |
| `SKILL_EXECUTION` | `PASS` | 行为证据：按该 Skill 的七维度 / 判定集 / 证据顺序实际走查 7 个场景并写入 §4；非仅阅读 |

## 7. 验证记录

| 检查 | 命令 / 方法 | 结果 |
|---|---|---|
| 开工基线 | `git rev-parse --show-toplevel/HEAD`、`git branch --show-current`、`git status --short`、`git log -1 --oneline` | HEAD `cf399fd`，27 项在途改动完整保留 |
| Skill 盘点 | `for d in .agents/skills/*/; ...` | 改前 11、改后 12；新增 name 匹配目录 |
| frontmatter | 读取头部 + Python 校验 name/description | `name: design-path` 与目录一致，description 非空 |
| diff 检查 | `git diff --check` | 退出码 0（已执行） |
| Markdown 相对链接 | Python 脚本（跳代码块）扫描全部 MD | 本轮新增/修改段落无新相对链接；全仓 broken 0（见验证命令记录） |
| 参考仓库证据 | `git clone --depth 1` + `git rev-parse HEAD` + 读 LICENSE/目标 SKILL.md 全文 | 3 个 SHA 与 MIT 许可证已记录于 §2；未执行外部脚本、未加入项目 |
| `dev.ps1 validate` / `test` | **未执行** | 任务 F2 允许记录原因：纯文档任务，且工作区有他人在途代码改动；跑测试会混入非本任务变更，结果不可归因。**NOT RUN**，不声称玩法行为已验证 |
| 独立复核 | 见 §8 | 由独立 Agent 执行 |

## 8. 独立复核与未完成

- **独立复核**：已交未参与撰写的独立 Agent，仅提供新 Skill、路由、验收清单与场景摘要（未给撰写理由）。审查 6 点全部 PASS，但总体初判 **FAIL**，指出两处真实缺陷：
  1. 场景 #3 把当前**未启用**的 `animated_part_sprite.gd` 误称"权威合成点"，与自身引用的
     `docs/部件阶段与容器显隐.md:47-49` 矛盾（夸大/失实）。**已修**：改为 `PARTIAL`，明确现行合成点 =
     gate 容器隐藏 + 动画 `:visible` 轨道，`animated_part_sprite` 仅为名义/未启用，并点出潜在文档矛盾。
  2. `AGENTS.md:224` 仍写"不可扩大成 11/11"，与新总数 12 及 `AI_SKILL_INTEGRATION.md` §5 唯一口径冲突。**已修**：改为"不可扩大成全部 Skill 都已发现/读取"。
  另采纳其措辞建议：场景 #1 改为"整体判定=`CROSS_LAYER`"，不再把 CROSS_LAYER 误贴在单一概念维度上。
  **修正后复验**：独立复核指出的两处实质缺陷已消除；Skill 本体 6 点审查保持 PASS。
- **未完成 / 风险**：
  1. ~`docs/接手文档.md:11` 仍写"11 个 Skill"~ → **已修（2026-11-28 收尾）**：改为 12
     （数量以 `AI_SKILL_INTEGRATION.md` 实测清单为准）。
  2. ~`.agents/skills/test/SKILL.md:32-33` 写死测试数与当前状态冲突（场景 #7）~ → **已修（2026-11-28 收尾）**：
     表格只保留命令能力边界；`64/64` / `13/13` 降级为明确标注的"历史示例（不是当前基线，不得复制）"。
  3. `AUTO_DISCOVERY` 客户端自动发现仍为平台限制；新增 Skill 存在≠已发现。
  4. 本轮未跑 Godot 测试（NOT RUN），不声称运行时行为验证。
  5. 工作区原有在途改动（含他人代码与性能报告）保持原样，需用户自行决定提交/处理。

## 9. 收尾与全新会话路径测试（2026-11-28 12:19）

### 9.1 收尾修改（本次用户直接指令）
| 项 | 修改 | 验证 |
|---|---|---|
| `AGENTS.md:200,242` 两处"11 个 Skill" | 改为"本项目全部 Skill"/"所有 Skill" | 全仓当前文档 grep `11 个 Skill\|共 11\|11/11` = 0（历史报告保留其当时事实） |
| `docs/接手文档.md:11` | 11 → 12，并注明数量以 `AI_SKILL_INTEGRATION.md` 实测清单为准 | 已改 |
| `.agents/skills/test/SKILL.md` | 删除"能力表"中的动态断言数；`64/64`/`13/13` 明确降级为历史示例并标"不是当前基线、不得复制"；结果判定指向 `ACCEPTANCE.md` §2 与 `PROJECT_STATE.md` §5 | 已改 |

**一致性复查（实测）**：实际 Skill 文件 **12**；`AGENTS.md` §7 路由覆盖全部 12 个名字（13 条路由行）；
`AI_SKILL_INTEGRATION.md` §1 清单 **12** 行；`git diff --check` 退出码 0；相对链接 63 MD / 16 链接 / 0 断链。

### 9.2 全新 Agent 会话：design-path → audit → design 实测
启动**未参与撰写、无聊天历史**的独立 Agent，给出问题：
> "豌豆射手同时射击和产出阳光，想加一种'边打边产'能力。**这个东西到底属于哪个系统？是不是应该放到攻击系统里？**"

要求它按三级路径只读走查。结果：

| 检查 | 结果 | 证据 |
|---|---|---|
| Skill 加载 | `SKILL_FILES=12/12`、`AGENT_ROUTING=PASS`；`AUTO_DISCOVERY=FAIL`（`Skill("design-path")` 一次即 `Can not find skill`，未盲调）→ 按两级协议手动读三个 SKILL.md 全文，`MANUAL_FILE_READ=PASS`、`SKILL_EXECUTION=PASS` | 会话实测 |
| design-path 判定 | **整体 `CROSS_LAYER`；针对候选"攻击系统"在状态所有权维度为 `NO`**。认定为"两种并行能力组件的组合"而非互斥状态；证据 `emit_component.gd:4-8`、`state_chart.gd:31,84-85`（单 `current` 互斥）、`produce_component.gd:54-56`、`plants_all.gd:34-79`、`entity_factory.gd:54-82` | 七维度逐项附路径:行号 |
| 反证 | 排除"新状态 `attack_and_produce`"（状态机互斥会互相打断）、排除"在 FireComponent 顺手 spawn_sun"（双事实来源） | 同上 |
| audit 核实 | 现场只读核对 5 类规则（动画 method 轨、统一 tick、数值只在 ROWS、阳光只经 `ctx.spawn_sun`、无 signal）与代码**全部一致**；额外发现已确认例外未覆盖的缺口：`plant_base.gd:223-237` 大招对 fire/produce **二选一** | `battle_context.gd`、`entity_base.gd:129-145`、`attack.tres:2986-2997` 等 |
| design 边界 | 最小改动落在数据表 + 预制体 + attack 动画 method 帧；**`FireComponent` 一行不改**；验收含"同帧 projectile 与 sun 均生成""attack 状态不被 produce 截断""数值取自 ROWS" | `design/SKILL.md` 七问应用 |
| UNKNOWN | 阳光数值口径、产出动画帧位置、是否有双能力先例（未全量扫描）、基线测试 NOT RUN | Agent 主动列出，未编造 |

**测试结论**：`design-path` 准确完成"是什么、属于谁、放哪层"，并在候选"攻击系统"上给出否定判定与反证；三级之间职责清晰、无重叠、无断点，`design-path` 标记的 UNKNOWN 正常交接给 design。**该独立会话测试为 PASS**（只读，未修改文件）。
