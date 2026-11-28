# Skills 与外部来源

> 本文件回答两件事：**项目有哪些 Skill、各自边界**；**借鉴的外部资料来自哪、改了什么**。
> 不记录当前测试数字/HEAD/性能结果（那些在 `docs/PROJECT_STATE.md`）。
> 最后核实：2026-11-27。

## 1. 项目 Skill 清单（12 个，2026-11-28 实测扫描）

| Skill | 负责 | 不负责 | 来源 |
|---|---|---|---|
| `design-path` | 前置分类、责任归属、证据路径定位（是什么/属于谁/放哪层/谁拥有状态） | 最终方案决策（`design`）、现状核实（`audit`）、实现（`implement`） | 项目自有（2026-11-28 新增） |
| `audit` | 本仓库实现、调用链、依赖、Git 状态、风险 | 外部研究、直接实施 | 项目自有 |
| `research` | 原版 PVZ2 / 外部项目 / 逆向资料的多来源证据 | 本仓库实现审计、架构定案 | 借鉴 `universal-modder` |
| `design` | 技术方案比较、架构边界、成本、替代方案 | 玩家体验/平衡评审 | 项目自有 |
| `gameplay-review` | 玩家信息、决策、反馈、关卡、经济、难度 | 技术架构定案 | 借鉴 `Yuki001/game-dev-skills` |
| `data-architecture` | Definition、数据包、GameData、索引、校验、关卡 JSON | 通用资源生命周期 | 项目自有 |
| `implement` | 最小范围安全实施 | 独立审查、扩大范围 | 项目自有 |
| `review` | 独立只读审查、缺陷与回归风险 | 替实施者改代码 | 项目自有 |
| `test` | 测试选择、实际运行、证据与状态判定 | 把未执行写成通过 | 项目自有 |
| `gpu-animation` | MultiMesh / Shader / 逐帧数据 / 烘焙 / AP-GPU 混合路径 | 全局性能分析、任意资源管理 | 项目自有（2026-11-27 新增） |
| `godot-resources` | Scene/Resource、PackedScene、UID、加载、共享缓存、生命周期 | GPU 动画算法、完整性能分析 | 项目自有（2026-11-27 新增） |
| `performance-profiling` | 工作负载、基线、CPU/GPU/tick 分段、压测、A/B | 未测先优化、代替专项实现 | 项目自有（2026-11-27 新增） |

路由表在 `AGENTS.md` §7（唯一权威）。**不新增 `ui-design`**：PVZ2 有既定 UI 规范，
未来工作是原版 UI 结构/素材/交互的研究与迁移，不是从零设计。

## 2. 外部来源记录

字段口径：`repo` / 具体文件路径 / commit 或 tag / 检索日期 / 采用内容 / 本地差异。
**查不到的写 `UNKNOWN`，不猜 SHA。**

| # | repo | 上游文件 | commit/tag | 检索日期 | 采用内容 | 本地差异 |
|---|---|---|---|---|---|---|
| 1 | `https://github.com/gamedev-skills/awesome-gamedev-agent-skills` | 技能目录与 Godot 专项索引（具体路径 `UNKNOWN`） | `UNKNOWN` | 2026-11-27 | 仅作**按需检索源**：需要 Godot 资源/动画/UI/Shader/测试专项知识时才去取 | 不整库复制；不用它的 Router 覆盖本项目入口；不记为本项目 Skill |
| 2 | `https://github.com/rehan-remade/universal-modder` | 研究流程 / Field Notes 模板（具体路径 `UNKNOWN`） | `UNKNOWN` | 2026-11-27 | `.agents/skills/research/SKILL.md`：多来源检索、源码核实、证据冲突记录、结论分级 | 强制先查 `D:/PVZ/同人/资料库/`，不建第二知识库；约束以本项目 AGENTS 为准 |
| 3 | `https://github.com/Yuki001/game-dev-skills` | 游戏设计评审 / 平衡分析方法（具体路径 `UNKNOWN`） | `UNKNOWN` | 2026-11-27 | `.agents/skills/gameplay-review/SKILL.md`：玩家侧规则/信息/决策/反馈/后果的评审序列 | 与 `design`（技术方案）明确分工；不引入其 `game-architect` 模板 |
| 4 | `https://github.com/Tangchen2016/game-dev-workflow` | 功能闭环阶段划分（具体路径 `UNKNOWN`） | `UNKNOWN` | 2026-11-27 | 仅用于**对照检查** `docs/WORKFLOW.md` 有无漏项 | 不引入第二套 12 阶段流程；不照搬示例游戏规则 |
| 5 | `https://github.com/jammyfu/open-game-skills` | 跨引擎技能目录（具体路径 `UNKNOWN`） | `UNKNOWN` | 2026-11-27 | 备用检索源：确认本项目缺某类能力时才查 | 不默认加载、不批量安装 |

> 检索日期是文档日期，不代表上游已核到具体版本；SHA 未确认前一律 `UNKNOWN`。
> 复核方式：打开仓库 → 定位对应文件 → 记录 `commit/tag` → 对照本表"采用内容"是否仍成立。

## 3. 采用新 Skill 的门槛

加入任何新 Skill 前必须记录：触发条件与要解决的具体问题；与现有 Skill 的重复关系；
适用引擎/版本（Godot 4.x 需核实 API）；工具/服务/费用/权限依赖；输入、输出与停止条件；
如何验证其结果（不能只以文件存在或模型自评作为质量证明）。

Skill 里**不允许**写：当前测试数字、HEAD、工作区条数、最新性能结果、当前任务；
也不允许要求默认截图或逐像素验证（只在用户要求或逻辑证据不足时才提出）。

## 4. 与项目规则的关系

外部 Skill 只提供**工作方法**，不能覆盖 `AGENTS.md`、`docs/WORKFLOW.md`、
`docs/ACCEPTANCE.md` 与数据/资源约定。冲突时以本项目文档为准，并在对应 Skill 里注明差异。

## 5. 加载状态与兼容性（五状态字段的**唯一权威定义**）

**Skill 文件规范正确 ≠ 客户端自动发现；AGENTS 路由存在 ≠ Skill 已被客户端注册；
手动读取 Skill 文件 ≠ 自动发现；读过规则 ≠ 按规则执行。** 四层是不同事实，分别记录，不能互相替代。
本节是五字段的**唯一定义**；`AGENTS.md` 只放强制执行的速查表，名称 / 含义 / 允许值必须逐项一致，
不另创语义。

| 字段 | 含义 | 允许值 |
|---|---|---|
| `SKILL_FILES` | 当前实际检查到的 Skill 文件数 | `x/y` 或 `UNKNOWN` |
| `AGENT_ROUTING` | 路由项存在且目标文件有效 | `PASS` / `FAIL` |
| `AUTO_DISCOVERY` | 当前客户端实际列出并成功调用目标 Skill | `PASS` / `FAIL` / `NOT TESTABLE` |
| `MANUAL_FILE_READ` | 本次所需 Skill 的完整 `SKILL.md` 已实际读取 | `PASS` / `BLOCKED` / `NOT NEEDED` |
| `SKILL_EXECUTION` | 本次任务是否按已读取 Skill 实际执行 | `PASS` / `BLOCKED` / `NOT RUN` |

硬规则：

- 文件数、路由存在均**不证明**自动发现或调用成功。
- `AUTO_DISCOVERY=FAIL` **不自动导致** `MANUAL_FILE_READ=FAIL`，两者分别验收。
- `MANUAL_FILE_READ=PASS` **只对本次实际读取的 Skill 成立**，不可扩大成"全部 Skill 都已发现/读取"。
- `SKILL_EXECUTION=PASS` 必须有本次任务遵循内容的行为证据（实际做了什么、改了什么）；
  **仅阅读不算执行**。
- `NOT NEEDED` 只用于确实无需 Skill 的任务；`NOT RUN` **不可**用于掩盖失败。
- 执行记录中的 `SKILL_LOAD=MANUAL_FILE_READ` / `SKILL_LOAD=BLOCKED` 只是标注**本次如何加载**的记法，
  对应 `MANUAL_FILE_READ` 字段的取值，**不是第六个状态字段**；状态字段仍只有上表五项。

- 客户端发现失败只对**被测客户端 / 会话 / 配置**成立，**不能泛化**到所有 Agent 客户端。
  不猜 Workbuddy / Codex / Claude Code 或其他客户端的目录扫描行为。
- 在能读取仓库文件的 Agent 中，`AGENTS.md` §7 的**手动读取回退**可让流程继续
  （读 `.agents/skills/<name>/SKILL.md`，记 `SKILL_LOAD=MANUAL_FILE_READ`）；
  不能读取文件时标 `BLOCKED`，不得假称已加载。
- 实测记录（2026-11-27）：客户端 = CodeBuddy Code（CLI）；版本 = `UNKNOWN`
  （会话可确认模型 Tencent Hunyuan Hy，精确客户端版本号不可观察）。
  - 第二轮独立 Agent 会话：真实 `Skill` 工具调用 `gpu-animation` / `audit` / `test`，三者均返回
    `Can not find skill`；客户端 `<available_skills>` 只含 workbuddy 内置 + connector → `AUTO_DISCOVERY=FAIL`（0/11）。
  - 本轮文档收尾会话：调用 `Skill("gpu-animation")` 仍返回 `Can not find skill` → `AUTO_DISCOVERY=FAIL`（复测确认）。
    随后按回退协议手动读取 `.agents/skills/audit/SKILL.md` 全文 → `MANUAL_FILE_READ=PASS`
    （`SKILL_LOAD=MANUAL_FILE_READ`）。两者分别成立，不互相覆盖。
- 记录客户端测试时必须写：客户端名称、版本 / 日期、测试方式、结果；未知字段写 `UNKNOWN`。
