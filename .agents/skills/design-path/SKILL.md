---
name: design-path
description: Use when the question is "what is this thing, which responsibility dimension owns it, where should it live, who owns the truth, and which path should investigate next" — classification of a mechanic/state/data/effect/entity into concept, domain, state ownership, execution/scheduling, storage, lifecycle, and presentation, with an evidenced YES/NO/PARTIAL/CROSS_LAYER/NO_EXISTING_OWNER/CONFLICTING/UNRESOLVED verdict. Do not use for final architecture trade-offs (design), current-implementation facts (audit), player experience judgment (gameplay-review), diff review (review), or implementation (implement).
---

# Design Path：分类、责任归属与路径定位

**定位**：设计前置的判定 Skill。它回答"这是什么 / 属于谁 / 证据在哪 / 该交给谁继续"，
**不**做最终技术方案决策，不实现代码，不替代 `audit` / `design` / `gameplay-review` / `review`。
一个分类结论不是许可证——它不能自动授权改代码。

## 触发与不触发

**触发**：用户问"X 到底属于玩法 / 状态 / 数据 / 能力 / 调度 / 生命周期 / 表现吗？"、
"它应该放在数据表 / 组件 / 状态机 / BattleContext / 独立实体 / 场景 / 渲染层吗？"、
"谁拥有这份状态、谁能改、谁创建销毁？"、"这是不是属于植物系统？有什么反证？"、
"多个模块都在碰它，责任边界是不是错位了？"。

**不触发**：单纯"当前代码怎么实现的"（`audit`）、"哪个方案更好、成本多少"（`design`）、
"玩家是否能理解/是否公平"（`gameplay-review`）、"这个 diff 有没有破坏边界"（`review`）、
"帮我实现"（`implement`）、"跑测试"（`test`）。这些在判定完成后作为**后续路径**交出去。

## 七维度：不要混成一个"归属"

每个维度可以属于不同责任方，**不得为了得到一个 Owner 而合并**：

| # | 维度 | 要回答的问题 |
|---|---|---|
| 1 | 概念类别（What is it） | 玩法语义上是什么：规则 / 能力 / 互斥状态 / 数据定义 / 运行时状态 / 事件 / 实体 / 资源 / 表现 / 调度策略 / 生命周期机制 |
| 2 | 领域责任（Which domain） | 哪个玩法/系统领域解释规则并决定结果：植物行为 / 僵尸行为 / 伤害结算 / 关卡模块…… |
| 3 | 权威状态/事实所有者（Who owns the truth） | 唯一权威值存在哪、谁有权改、是否被重复维护 |
| 4 | 执行者与调度者（Who executes / schedules） | 谁执行行为、谁决定顺序/tick，两者是否分离 |
| 5 | 数据来源与存储位置（Where defined / stored） | 静态定义 / 关卡 JSON / 运行时字段 / 场景结构 / 动画轨道 / 生成数据；**代码位置不自动决定概念归属** |
| 6 | 生命周期责任（Who creates / resets / destroys） | 创建、激活、暂停、重置、死亡、释放、持久化各归谁 |
| 7 | 表现与消费端（Who presents / consumes） | 动画 / HUD / 音频 / 渲染 / 调试工具是否只读投影，而非状态所有者 |

简单问题可以只写相关维度 + `N/A` 解释；不要假装每个对象都需要七层分析。

## "属于 X 吗"判定集

结论必须**针对某个维度**给出，并附证据：

| 判定 | 含义 |
|---|---|
| `YES` | X 是该责任维度的主要归属 |
| `NO` | X 不是该维度归属，给出正确候选 |
| `PARTIAL` | X 只负责明确的一部分，不能声称整体属于 X |
| `CROSS_LAYER` | 不同维度分属不同层，必须拆分说明（**不等于错误**） |
| `NO_EXISTING_OWNER` | 当前没有合适责任方，可能需要新边界；不可偷偷塞进最相似模块 |
| `CONFLICTING` | 规则文档 / 写入点 / 调用链 / 数据源 / 测试之间冲突 |
| `UNRESOLVED` | 证据不足，无法可靠判定；列出缺什么信息 |

不能只写"属于植物系统"——必须说清是概念、状态、执行、数据还是生命周期层面。

## 证据顺序（冲突时同时记录，不许择一）

1. **项目当前有效硬约束、接口契约、数据权威规则**（`AGENTS.md`、`docs/AI_MEMORY.md` 定位的权威）。
2. **实际权威数据源、读写点、写入入口与调用链**（需要时用 `audit` 或手动读取其方法）。
3. 工厂、调度器、状态机、生命周期代码（`entity_factory.gd`、`BattleContext`、`StateChart`、`EntityBase`）。
4. 场景结构、动画轨道、资源清单、消费端（`scenes/character/**`、`assets/anim/**`、`manifest.json`）。
5. 能区分目标行为的自动化测试 / 可重复验证（`docs/TEST_MATRIX.md` 找入口）。
6. 当前设计文档与历史报告（**可能过期**，带核实日期使用）。
7. 文件名、类名、目录名、既有模式（**仅作搜索线索，不可单独作为证据**）。

> 文档可能过期、实现可能违反规则。冲突时同时写"规定应当怎样"和"当前实际怎样"，
> 留给后续设计决定；**不要把实现现状自动合法化**。

## 决策流程

1. **归一化请求**：对象是什么？用户要判断它是否属于哪个候选层/模块？最终要做什么决策？
2. **拆分维度**：用户问的是哪个维度？多个问题分开列，别混答。
3. **识别候选归属**：给少数候选（不要先选最熟悉的模式），说明每个为何值得检查。
4. **读约束与现状**：按证据顺序查；当前实现不清时调用 / 手动读取 `audit`，沿真实数据入口、写入点、调用链、生命周期确认。
5. **构建责任关系**：谁定义规则、谁持有权威事实、谁修改、谁调度、谁创建/销毁、谁只消费。
6. **给出判定**：逐维度给 `YES/NO/PARTIAL/CROSS_LAYER/NO_EXISTING_OWNER/CONFLICTING/UNRESOLVED` + 证据路径。
7. **反证检查**：搜不一致的写入者、第二数据源、反向依赖、越权调用、同一职责的第二个 Owner；
   视觉相似 / 命名相近**不是**同责证据。
8. **选后续路径**：
   - 现状不清 → `audit`；需要外部/原版证据 → `research`；
   - 归属清楚要比较方案 → `design`；玩法规则本身有争议 → `gameplay-review`；
   - 已有改动要查边界 → `review`；方案确认后 → `implement` + `test`。
9. **定义验收**：写能证明责任边界的断言/检查（谁写权威值、谁只读、冲突时哪条规则生效）；
   "结构看起来合理"不算验收。

## 输出格式

```text
判定对象：
用户提出的候选归属：
本次判定维度：
最终判定：YES / NO / PARTIAL / CROSS_LAYER / NO_EXISTING_OWNER / CONFLICTING / UNRESOLVED

概念类别：
领域责任：
权威状态/事实所有者：
执行者：
调度者：
数据来源/存储位置：
生命周期责任：
表现/消费端：

确认的证据（路径/符号/写入点/调用链/测试）：
推断（INFERRED）：
反例与排除项：
冲突（CONFLICTING）：
未知项（UNKNOWN）：
置信/证据状态：CONFIRMED / INFERRED / UNKNOWN / CONFLICTING
推荐的下一步 Skill / 调查路径：
验收条件：
```

## 典型误判防护

- **执行者 ≠ 状态所有者**：集中调度器遍历单位，不因此拥有每个单位的血量/规则/状态。
- **数据定义 ≠ 运行时状态**：静态 ROWS 与战斗内变化值属于不同切面。
- **动画表现 ≠ 玩法规则**：动画事件负责时序/触发，伤害规则与目标选择未必归它。
- **被消费 ≠ 被拥有**：HUD / 渲染器 / 音频读状态，不因此成为状态所有者。
- **文件位置 ≠ 领域归属**：路径与类名只是线索。
- **跨层不是错误的同义词**：跨层对象可以有清晰接口和单一事实源；问题在边界不清或事实重复。
- **不为架构整齐强行拆分**：现有边界有效时，不为了分类表漂亮就新增 Manager / Service / 基类 / 全局事件系统。
- **不把未知伪装成"应该属于"**：证据不足就停在 `UNRESOLVED`，列明缺什么。

## 输入与证据

- 对象描述、候选归属、用户真正要做的决策。
- 本次实际读过的项目文件 / 符号 / 调用链 / 写入点 / 测试入口（带核实日期）。
- 至少一条被排除的候选及反证；有冲突时双方证据都列。

## 输出与停止

- 逐维度判定 + 证据 + 不确定性 + 下一步路径，不做越权实施建议。
- 停止条件：证据不足 → `UNRESOLVED` 并列出所需信息；规则与实现冲突且涉及不可逆改动 → 标 `CONFLICTING` 并停，
  交 `design` 或用户决策；用户只要"给个看起来对的分类"而不给证据路径 → 拒绝猜测。
