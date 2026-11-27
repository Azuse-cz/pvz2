---
name: review
description: Use for independent read-only review of diffs, architecture and regression risk. Do not fix code as the implementer; do not use for running tests (use test).
---

# Skill: 独立代码与架构审查

角色：只读 Reviewer。除非用户明确授权，不修改代码。

## 审查范围

1. diff 是否超出任务范围（先看 `git status --short`，尤其注意有没有夹带无关改动）。
2. 是否改变公共接口、数据格式、场景契约（节点名、部件名、动画名、`uid`）。
3. 是否违反模块职责与依赖方向（`framework/` 不得依赖玩法；实体不得互相直连）。
4. 状态是否唯一所有者（血量、格位、`visible`、`current state`、`clock`）。
5. 是否存在竞态、生命周期问题：实体在死亡表现期仍被索敌、跨帧引用已释放节点、
   延迟移除期间被再次伤害。
6. 数据是否重复维护或缺少校验。
7. 性能热点：是否新增每帧查找、反射、重复 `load()`、无界数组。
8. 测试是否覆盖正常、异常、边界路径。
9. 是否留下调试代码、死代码、无意义抽象。
10. 报告是否与真实命令输出一致（对照退出码与关键行）。

## 本项目必查的 8 个点

| # | 检查 | 怎么看 |
|---|---|---|
| 1 | 有没有新增业务 `signal` | `grep "^signal " script/` |
| 2 | 数值是否离开数据表 | diff 里玩法数值是否写进组件默认值 / 预制体 `@export` / UI 脚本；`Definition` 是否多出数值字段（项目内没有 `.tres` 数据文件） |
| 3 | 工厂是否开始组装组件 | `entity_factory.gd` 是否出现 `add_component` |
| 4 | 是否用定时器代替动画事件发射 | `fire_component` / 角色脚本里的 `Timer` |
| 5 | 是否绕过 `ctx` 直接改引擎时间 | `Engine.time_scale`、`get_tree().paused` |
| 6 | 是否绕过 `ctx.deal_damage` | 直接调 `health.take` 的位置 |
| 7 | 命中形状与参数是否同源 | 改 `reach` / `range_cells` 时 diff 里有没有 `CollisionShape2D` |
| 8 | 是否直接写 `visible` | 美术部件应经 `animated_part_sprite` 或 gate 容器 |

## 严重度

- **Critical**：数据丢失、存档/资源不可恢复、核心战斗完全不可用。
- **High**：明确功能错误、重大回归、架构边界破坏、时序错误导致偶发 bug。
- **Medium**：维护性、边界处理、测试缺口、文档与事实不符。
- **Low**：风格、命名、非阻断建议。

## 输出

必须包含：文件与位置、问题证据（代码行 / 命令输出）、影响、修复建议、严重度。

没有发现问题时，也要说明**实际审查范围**（看了哪些文件、跑了什么），
不得宣称"全项目没问题"。
