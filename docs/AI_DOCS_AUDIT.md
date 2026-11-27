# PVZ2 同人：AI 文档与工作环境审计（历史）

> **已被本轮整改取代（2026-11-27）。** 本文件是第一阶段的只读审计快照，记录的 HEAD、
> 工作区条数、Skill 数量与测试基线均为**当时**的值，**不再作为现状依据**。
> 当前权威见 `docs/AI_MEMORY.md`；当前状态见 `docs/PROJECT_STATE.md`；
> 本轮整改的完整证据见 `docs/reports/ENVIRONMENT_MEMORY_REBUILD_20261127.md`。

> 审计时间：2026-11-27  
> 审计对象：`Azuse-cz/pvz2` 的远程 `main` 分支文件。  
> **边界：本报告不是本地工作区实时状态。** 本地应用后必须重新检查 HEAD、`git status`、Godot 版本和测试结果。

## 结论

项目已经具备 Agent 工作环境，不应重建平行体系。当前已有：

- `AGENTS.md`：项目级规则和任务开始协议。
- `.agents/skills/`：`audit`、`data-architecture`、`design`、`implement`、`review`、`test` 六个专属 Skill。
- `docs/WORKFLOW.md`：开发、美术、数据、运行时工作流程。
- `docs/PROJECT_PROFILE.md`：项目事实、模块地图、风险和测试基线。
- `docs/ACCEPTANCE.md`：验收等级、状态定义和报告格式。
- `docs/TECH_DEBT.md`：已知问题。
- `config/dev-workflow.json` 与 `tools/dev.ps1`：机器执行配置和命令入口。
- 项目外已有参考资料库：`D:/PVZ/同人/资料库/`。

本轮应做的是修正文档边界和明显冲突、补足缺失的游戏研究能力，而不是引入一套全新的 Agent 框架。

## 已发现的问题

### 1. `AGENTS.md` 的数值规则冲突

`AGENTS.md` §1 有旧句“数值在预制体组件导出参数里；`Definition` 只放条目信息”，但同一文件 §4/§5、`data-architecture/SKILL.md`、当前 README 和 `script/data/packs.gd` 的实现说明：

- 玩法数值权威来源是 `script/data/**/*_all.gd` 的 `ROWS`。
- 跨单位共用数值位于 `script/data/tuning/tuning_all.gd`。
- 关卡局部数值位于 `data/levels/**/*.json`。
- 组件默认值为 0，由工厂灌表。
- 预制体 `@export` 只承载结构、技术或表现参数；Inspector 镜像是受开关与测试保护的开发期例外。

修订原则：保留 §4/§5 的详细规则，将 §1 旧句改为同一事实的简短摘要，不再出现第二种解释。

### 2. “当前状态”仍引用旧快照

远程文档中 `AGENTS.md`、`PROJECT_PROFILE.md`、`WORKFLOW.md` 和 `config/dev-workflow.json` 仍包含 2026-11-15 的核对时间、测试基线或工作区统计。远程提交历史已经出现 2026-11-20 快照和 2026-11-27 提交。

处理原则：旧数据可以保留为历史记录，但不能继续作为当前基线。当前基线必须由本地 Agent 重新执行检查后填写；未执行的项目标记 `NOT RUN` 或 `BLOCKED`。

### 3. `tools/dev.ps1` 帮助文本和报告模板有旧测试数字

文件头与 `Invoke-Report` 模板仍出现 validate 15 项、test 6 项、sun 38 项等旧数字。应以实际测试脚本输出为准，删除易过期的硬编码计数，改成“以本次运行输出为准”。

脚本当前 `all` 分支执行的是：

`import`、`test_data`、`test_smoke`、`test_sun`、`test_stage`、`test_console`、`test_flow`、`test_events`、`test_cabbage`、`test_armor`、`test_gargantuar`、`test_newspaper`、`test_wallnut`、`test_bonkchoy`、`test_flag`。

`test_world` 有单独命令，但当前 `all` 分支没有调用它。文档不能声称 `all` 覆盖了 world，除非实际修改并验证了命令分发；本次整理不改变命令行为。

### 4. `WORKFLOW.md` 与 JSON 的职责描述不准确

`WORKFLOW.md` 开头声称它是 `config/dev-workflow.json` 的人类可读版本，且两者必须同步。但当前 `tools/dev.ps1` 明确读取 JSON 的 `environment` 和 `commands`；JSON 其他字段是否还有消费者，必须全文搜索后才能确定。

建议边界：

- `WORKFLOW.md`：人类可读流程的权威来源。
- `config/dev-workflow.json`：供脚本或其他工具实际读取的机器配置。
- 两者只需在实际命令、参数和验收语义上保持一致；不要为“同步”而复制整套流程或贸然删除未确认的字段。

### 5. `docs/接手文档.md` 承担过多职责

接手文档同时包含快速启动、项目现状、目录地图、纪律、内容接入食谱、美术管线、系统细节、测试、历史坑和待办，并与其他文件重复。

处理原则：逐步收敛为导航页。每一段独有技术知识必须先迁移到已有专题或确认其已有权威归属，再移除重复内容。不要一次性删除或整篇重写。

## 文档权威地图

| 文件 | 唯一职责 |
|---|---|
| `AGENTS.md` | Agent 入口、不可违反的保护规则、任务启动协议、Skill 路由 |
| `docs/接手文档.md` | 快速导航、启动方式、阅读顺序 |
| `docs/PROJECT_STATE.md` | 当前里程碑、活动任务、下一步、阻塞、最近验证 |
| `docs/PROJECT_PROFILE.md` | 经核实的项目事实、模块地图、最近基线 |
| `docs/WORKFLOW.md` | 开发、美术、数据、运行时流程 |
| `docs/ARCHITECTURE_RULES.md` | 架构评估标准和模块边界 |
| `docs/ACCEPTANCE.md` | 验收状态、证据范围和报告模板 |
| `docs/TECH_DEBT.md` | 未关闭问题、证据、影响和关闭条件 |
| `.agents/skills/*/SKILL.md` | 专项工作方法，不保存第二份项目状态 |
| `.agent-reports/` | 单次任务的实际执行证据 |

## 五个外部仓库的整合决定

| 仓库 | 角色 | 决定 |
|---|---|---|
| `gamedev-skills/awesome-gamedev-agent-skills` | 跨 Agent 游戏专项技能、Godot 技能 | 主要技能来源；只挑项目缺口，核实 Godot 4.7 兼容性，不整库复制 |
| `rehan-remade/universal-modder` | 游戏侦察、多来源研究、源码核实、Field Notes | 优先借鉴研究闭环；先查项目现有资料库，不建立重复知识库 |
| `Yuki001/game-dev-skills` | 游戏设计评审、数值平衡 | 精选 gameplay review；与技术架构 `design` 明确区分 |
| `Tangchen2016/game-dev-workflow` | 游戏功能生产闭环 | 作为流程漏项检查，不引入第二套流程 |
| `jammyfu/open-game-skills` | 跨引擎技能目录 | 备用检索源；只有缺少具体能力时再取用 |

### 现有六个 Skill 必须保留

- `audit`：调查本项目当前实现、依赖、Git 状态和风险；不负责外部研究。
- `design`：技术问题定义、现有机制检查、方案比较和架构纠错；不代替玩家规则评审。
- `data-architecture`：项目数据来源、Definition、数据包、GameData 和验证约束。
- `implement`：最小范围、安全实施；不擅自扩大修改范围。
- `review`：只读独立审查；不代替实施者修代码。
- `test`：选择测试层级、执行回归、记录证据；不把 headless 当作视觉验收。

建议只新增两个项目技能：

1. `research`：吸收 universal-modder 的多来源研究、源码追踪、证据冲突记录与研究笔记方法。第一步必须查 `D:/PVZ/同人/资料库/`。
2. `gameplay-review`：吸收 Yuki 的游戏设计评审方法，分析规则、玩家信息、决策、动作、反馈和后果。

awesome-gamedev-agent-skills 用于按需补充 Godot 动画、资源、UI、Shader、测试等专项知识。Tangchen 和 jammyfu 不默认成为运行时工作流或技能依赖。

## Skill 选择原则

| 任务 | 必要 Skill | 按需附加 |
|---|---|---|
| 查清项目内部实现和影响范围 | `audit` | `data-architecture` |
| 查外部项目、原版实现、逆向资料 | `research` + `audit` | `design` |
| 设计植物/僵尸行为、机制、关卡规则 | `design` + `gameplay-review` | `research`、`data-architecture` |
| 修改数据定义、数据包、GameData、关卡 JSON | `data-architecture` + `implement` + `test` | `audit`、`review` |
| 修改场景、组件、状态机、动画接线 | `audit` + `implement` + `test` | `design`、`review` |
| 数值、经济、节奏、难度分析 | `gameplay-review` | `data-architecture`、`test`、`research` |
| 独立审查实现 | `review` | `test` |

Skills 是工作方法，不代表必须启动多个 Agent。同一个 Agent 可以按阶段加载多个 Skill。

## 事实与验证状态

重要项目结论使用：

- `CONFIRMED`：有代码、测试、实际运行或一手来源支持，必须记录证据路径和验证日期。
- `DECIDED`：已选定方案，但不代表已经实现。
- `ASSUMED`：暂时假设，不能作为高风险修改依据。
- `DEPRECATED`：历史方案，注明替代方案。
- `UNKNOWN`：尚未确认。

测试结果另用 `PASS / FAIL / BLOCKED / NOT RUN / NOT CONFIGURED`。PASS 只对报告中明确的测试范围有效。

## 本地实施顺序

1. 重新核对本地 HEAD、`git status --short`、Godot 版本、`dev.ps1 help` 和实际命令。
2. 搜索 `config/dev-workflow.json` 所有字段的消费者；未查明前不删字段。
3. 修复 `AGENTS.md` 中的数值来源冲突。
4. 对照实际测试脚本修订帮助文本、报告模板和过期命令说明。
5. 新增并维护 `PROJECT_STATE.md`，不复制远程旧基线。
6. 将接手文档逐步收敛为导航页，先迁移独有知识再去重。
7. 审查五个外部仓库的 Skill、版本、依赖、费用、输入输出和验证方式。
8. 保留六个现有 Skill，只补充 research 和 gameplay review 两个缺口。
9. 执行文档链接检查、JSON 解析、`dev.ps1 help` 和本次修改涉及的测试。

本次文档整理不得修改游戏玩法代码、场景、美术资源、转换器产物或测试断言；不得升级 Godot、插件或渲染后端。任何本地既有改动必须原样保留。
