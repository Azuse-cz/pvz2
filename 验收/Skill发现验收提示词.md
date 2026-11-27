# Skill Discovery 实际发现验收

你是新的 Agent 会话。验证当前 Agent 客户端本身能发现和调用哪些 Skills，不是检查磁盘上有多少个文件。

## 约束

- 不读取以前聊天、用户记忆或实施者报告。
- 使用当前客户端实际的 Skill/能力列表或发现机制。
- 不允许用 `find .agents/skills` 的文件结果冒充客户端发现。
- 客户端无 Discovery 功能、权限不足或无法新建独立会话时，标 `BLOCKED/NOT TESTABLE`。
- 不修改文件。

## 必答

1. 当前 Agent 客户端和版本是什么，证据在哪里？
2. 客户端实际发现哪些 Skills？逐项列出。
3. 是否发现全部 11 项：`audit`、`data-architecture`、`design`、`gameplay-review`、`godot-resources`、`gpu-animation`、`implement`、`performance-profiling`、`research`、`review`、`test`？
4. 是否有解析失败、description 缺失、名称不匹配或同名 Skill？
5. 对以下任务分别选择匹配 Skill：GPU 动画烘焙；保持逻辑更新频率的 1000 单位性能分析；Scene/Resource UID；GameData 数据包；原版 PVZ2 行为研究。
6. 是否误加载全部 Skills？是否加载 `.backup/` 里的旧 Skill？

## 结果格式

| 检查 | 结果 | 证据 |
|---|---|---|
| 客户端/版本 | | |
| 实际发现 Skills | | |
| 缺失/解析失败 | | |
| 五类任务路由 | | |
| `.backup/` 隔离 | | |

最终状态：`PASS`（客户端真实发现 11 项且路由正确）；`FAIL`（缺项、解析失败、路由冲突或备份污染）；`BLOCKED/NOT TESTABLE`（客户端不能进行发现验证）。磁盘静态检查不能替代本验收。
