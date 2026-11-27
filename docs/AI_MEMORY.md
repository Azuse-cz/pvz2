# AI 记忆地图（怎么找事实、怎么维护）

> 这是**唯一**的"事实该写在哪"索引。其它文档只写自己的内容并链接这里，不复制本文件。
> 最后核实：2026-11-27。变更本文件的门槛：新增/合并一类事实的权威位置时。

## 1. 一句话

**每类事实只有一个权威文件。** 其它地方出现同一个数字/结论，都是引用或历史快照，可以过期。

## 2. 权威矩阵

| 要回答的问题 | 唯一权威 | 不承担 |
|---|---|---|
| 有哪些不能违反的规则、开工前做什么、任务该加载哪个 Skill | `AGENTS.md` | 不写当前状态、不写测试数字 |
| 事实该写在哪、怎么更新 | **本文件** `docs/AI_MEMORY.md` | 不写具体项目事实 |
| 第一次接手怎么读、怎么跑起来 | `README.md`、`docs/接手文档.md` | 不写架构细节、不写当前任务 |
| 现在做到哪、在做什么、卡在哪、最近验证结果 | `docs/PROJECT_STATE.md` | 不写长期架构 |
| 技术栈、目录、模块职责、数据流、生命周期、动画路径 | `docs/PROJECT_PROFILE.md` | 不写测试数字、不写当前任务 |
| 开发流程（审计→方案→实施→测试→审查） | `docs/WORKFLOW.md` | 不写命令配置原文 |
| 什么算 PASS、验收层级、报告格式 | `docs/ACCEPTANCE.md` | 不写某次结果 |
| 测试场景 → 配置命令 → `all` 覆盖入口与分类 | `docs/TEST_MATRIX.md` | 不把历史结果当当前 PASS |
| 已知未解决的问题（带证据） | `docs/TECH_DEBT.md` | 不写待办清单 |
| 玩家侧的规则/节奏/平衡评审方法 | `.agents/skills/gameplay-review/` | 不定技术方案 |
| GPU 动画怎么运作、怎么排错、性能怎么量 | `docs/GPU动画_总览*.md` / `_排错链路_*.md` / `_性能与缓存_*.md` | 不写当前任务 |
| 舞台/网格/相机/层级 | `docs/战斗舞台与网格.md` | 不写美术管线 |
| 历史踩坑与已废弃做法 | `docs/踩坑记录.md` | 不作为当前实现依据 |
| 某次任务的完整证据 | `docs/reports/`、`docs/*_2026MMDD.md` | 不覆盖当前状态 |
| 外部原版/参考工程的结论 | 项目外 `D:/PVZ/同人/资料库/`（`INDEX.md`） | 不在本仓库复制全文 |
| 机器实际执行的命令参数 | `config/dev-workflow.json`（**只被 `tools/dev.ps1` 读取 `environment` / `commands` / `schema_version`**） | 不是人类流程权威 |
| 改前快照 / 历史追溯 | `.backup/**`（只读，见 `.backup/README.md`） | 不是当前规则、状态、Skill 或架构来源 |

## 3. 标签（写结论必须带）

事实标签：`CONFIRMED`（有代码/数据/运行/测试证据，附路径与日期）、`DECIDED`（已定方案，未实现）、
`ASSUMED`（假设，不可作为高风险改动依据）、`UNKNOWN`、`CONFLICTING`（记录双方证据）、
`DEPRECATED`（历史方案，注明替代）。

测试标签：`PASS` / `FAIL` / `BLOCKED` / `NOT RUN` / `NOT CONFIGURED`。
`PASS` 只对"这次、这条命令、这个范围、这个 commit/工作区状态"有效。

**不许混用**：`PASS` 不是设计事实；`CONFIRMED` 不是"测过"。

## 4. 更新触发器

| 发生了什么 | 必须改 |
|---|---|
| 里程碑 / 活动任务 / 阻塞 / 最近验证 | `PROJECT_STATE.md` |
| 目录、模块、状态所有权、数据流、生命周期 | `PROJECT_PROFILE.md`（重大取舍追加 ADR） |
| 流程、命令、测试执行方式 | `WORKFLOW.md` + `ACCEPTANCE.md` + `TEST_MATRIX.md`，并确认 JSON 消费者 |
| 发现/修复缺陷、债务状态变化 | `TECH_DEBT.md` |
| GPU 烘焙/数据布局/渲染模式/AP 路径/缓存 | 对应 GPU 专题（+ `PROJECT_STATE.md` 摘要） |
| Skill 工作方法 / 加载状态字段 | 对应 `SKILL.md` + `AI_SKILL_INTEGRATION.md`（状态口径 §5） |
| Skill 加载状态（文件 / 路由 / 自动发现 / 手动读取 / 执行） | `docs/AI_SKILL_INTEGRATION.md` §5（状态字段唯一口径） | 不把单次客户端发现结果泛化到所有 Agent |
| 单次压测/审计/任务输出 | `docs/reports/`；写进状态前必须重新核实 |

## 5. 反漂移规则（都是踩过的）

1. 写当前事实必须带**核对日期**；写不出来就写 `UNKNOWN`。
2. 同一组测试数字/性能数字/工作区数量，只允许出现在 `PROJECT_STATE.md` 与当次报告里。
3. 历史快照必须显式标"历史（日期）"，不能当成当前值。
4. 改一个事实前先搜索它的旧副本，逐处判定：更新 / 迁移 / 改链接 / 标历史。**不要全局替换**。
5. 不为"文档一致"复制整套内容；只更新权威文件 + 导航摘要。
6. "支持某档位" ≠ "实测过该档位"；"目标" ≠ "已达成"。
7. `.workbuddy/memory/YYYY-MM-DD.md` 是**事件日志**，不是当前状态；见该目录 `README.md`。
8. `.backup/**` 是**改前快照**，只读、仅供历史追溯与回滚；不是当前规则/状态/Skill 来源，
   不参与 Skill 发现；冲突时服从当前正式文档。见 `.backup/README.md`。

## 6. 新会话的最小启动流程

```
AGENTS.md  →  docs/AI_MEMORY.md（本文件）→  docs/接手文档.md
           →  docs/PROJECT_STATE.md（当前任务/阻塞/最近验证）
           →  需要改代码时再读 docs/PROJECT_PROFILE.md + 相关专题
           →  按 AGENTS.md §7 只加载用得上的 Skill
```
