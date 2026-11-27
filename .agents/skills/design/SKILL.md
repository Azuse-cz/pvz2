---
name: design
description: Use when comparing technical approaches, deciding architecture boundaries, costs and alternatives before coding. Do not use for player-facing balance review (use gameplay-review) or external research (use research).
---

# Skill: 架构设计与方案纠错

目标：在写代码前判断需求与方案是否值得做，并给出最小可行改动。

## 步骤

1. **一句话定义问题**（不是"要实现什么"，而是"哪里不对/缺什么"）。
2. **三分法**：区分用户目标、用户提出的实现方案、你的推断。三者常常混在一起。
3. **查现有机制**（按这个顺序，命中就停）：
   - `script/data/**/*_all.gd` 的 `ROWS` 里能否加字段/条目？（跨单位共用进 `tuning_all.gd`，关卡数值进关卡 JSON）
   - `script/components/` 里是否已有能力组件？
   - `StateChart` 能否用新状态表达？
   - 动画事件帧能否解决（多发、多口、时序）？
   - `Lawn` / 数据表能否直接调（数值类问题；组件导出参数不承载玩法数值）？
   - `BattleContext` 是否已有对应查询/生成/移除方法？
4. **比较方案**：最小改动 vs 结构性改动。只在确有实质差异时给备选。
5. **七问**：谁拥有状态？谁能改它？数据怎么进来、怎么验证？模块间接口是什么？
   生命周期谁负责？怎么测？新增抽象的成本是什么？
6. **对照不变量**（`docs/WORKFLOW.md` §7）逐条检查，违反要说明为什么这次是例外。

## 本项目的高频误判

| 症状 | 常见错误方案 | 正确方向 |
|---|---|---|
| 想给单位加数值 | 另建一份数值表 / 改预制体导出参数 | 改对应域 `*_all.gd` 的 `ROWS`（共用的进 `tuning_all.gd`，关卡数值进 JSON） |
| 想加一种植物 | 复制脚本 | 复制预制体场景 + 在 `plants_all.gd` 的 `ROWS` 加一行 + 卡片表登记 |
| 想发多发/多行 | 在组件里加循环和延迟 | 加动画 Call Method 关键帧 |
| 想统一更新顺序 | 各节点自己 `_process` | 由 `ctx` 固定顺序 tick |
| 想暂停/倍速 | `Engine.time_scale` | `ctx.clock` |
| 想全局通知 | 加 signal / 事件总线 | `ctx` 显式调用返回值 |
| 想做混合单位 | 加继承层 | 并行能力用组件，互斥状态用状态机 |

## 必须指出

- 方案是否解决根因，还是把症状挪了位置；
- 是否引入新耦合或反向依赖（尤其 `framework/` → 玩法）；
- 是否重复了现有能力；
- 是否造成数据双重事实来源；
- 是否让"编辑器里可见可调"退化成"只能改代码"。

## 禁止

为了"架构优雅"建议大规模重写。重大迁移必须分阶段、带回滚与验证方式。
