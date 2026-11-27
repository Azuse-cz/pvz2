# AI Skills 来源与整合规则

本文件记录五个外部仓库在 PVZ2 项目中的用途。它们是参考源，不是五套要一起运行的框架。

## 外部仓库角色

| 仓库 | 主要价值 | 本项目采用方式 | 不采用方式 |
|---|---|---|---|
| [awesome-gamedev-agent-skills](https://github.com/gamedev-skills/awesome-gamedev-agent-skills) | 跨 Agent 游戏技能格式、Godot 专项技能和技能路由 | 按任务挑选 Godot 资源、动画、UI、Shader、测试等缺口；先验证 Godot 4.7 API | 不整库复制，不用它的 Router 覆盖项目入口 |
| [universal-modder](https://github.com/rehan-remade/universal-modder) | 游戏侦察、多来源研究、源码核实、Field Notes | 新增 `research` Skill；优先复用 `D:/PVZ/同人/资料库/` | 不搬整个 Mod 工具链，不引入未必要的付费服务 |
| [game-dev-skills](https://github.com/Yuki001/game-dev-skills) | 游戏设计评审和数值平衡 | 新增 `gameplay-review` Skill；平衡分析作为按需方法 | 不把 `game-architect` 当强制架构模板 |
| [game-dev-workflow](https://github.com/Tangchen2016/game-dev-workflow) | 规则→资源→实现→实际游玩→交付的功能闭环 | 对照现有 `WORKFLOW.md` 检查遗漏 | 不再引入第二套 12 阶段工作流，不照搬示例游戏规则 |
| [open-game-skills](https://github.com/jammyfu/open-game-skills) | 大型跨引擎技能目录 | 备用检索源；有明确缺口时才检索 | 不默认加载、不批量安装 |

## 本项目现有六个 Skill

`audit`、`design`、`data-architecture`、`implement`、`review`、`test` 全部保留。它们含有本项目特定目录、状态所有权、资源保护和测试命令等知识，外部通用技能不能替代。

## 新增技能

- `research`：外部游戏/原版机制/参考工程调查。与 `audit` 的边界是“外部资料 vs 本项目当前实现”。
- `gameplay-review`：玩家规则、信息、决策、动作、反馈、后果、关卡和机制评审。与 `design` 的边界是“游戏设计质量 vs 技术实现方案”。

## 采用新 Skill 的门槛

加入任何新 Skill 前，必须记录：

1. 触发条件与要解决的具体游戏开发问题。
2. 与现有六个 Skill 的重复关系。
3. 适用引擎和版本；Godot 版本差异需核实 API。
4. 工具、外部服务、费用和权限依赖。
5. 输入、输出和停止条件。
6. 如何验证其结果；不能只以 Skill 文件存在或模型自评作为质量证明。

新 Skill 应保持核心指令短小；较长资料放 references，按需读取。不要在 Skill 中复制项目当前状态或大段架构文档。
