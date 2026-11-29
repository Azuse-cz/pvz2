---
name: test
description: Use when selecting and running tests, collecting evidence and assigning PASS/FAIL/BLOCKED/NOT RUN status. Never write an unexecuted check as passed; headless start is not visual correctness.
---

# Skill: 测试与验收

目标：用证据证明本次改动在明确范围内正确，而不是制造"测试通过"的印象。

## 步骤

1. **先记录基线**：改动前跑一次，知道"原本就红的是哪些"。
   ```
   .\tools\dev.ps1 validate
   .\tools\dev.ps1 test
   ```
2. **选层级**（见 `docs/ACCEPTANCE.md`）：
   - 改 `script/framework/**`、实体基类、组件、`damage_system.gd` → `test`
   - 改 `script/data/**`、Catalog、`GameData` → `validate`
   - 改场景 / 预制体 / 美术 → `check` + `test` + 人工 A5
3. **执行**：`.\tools\dev.ps1 all` 一次跑 A2 + A4 + 各套 A3（`check/validate/test/sun/stage/con/flow/events/cabbage/armor/giant/newspaper/nut/flag`，以 `dev.ps1 help` 为准）。
4. **记录**：命令、退出码、关键输出行（不要贴整段日志）。
5. **区分**四种失败：代码失败 / 测试本身失败 / 环境阻塞 / 未执行。
6. **检查遗漏**：改动是否引入了新的边界（空目标、同帧生成、目标在死亡表现期、跨行命中）。
7. **回归**：修完后重跑受影响测试 + 相邻职责（改伤害就回归护甲与死亡）。

## 每条命令能证明什么

| 命令 | 能证明（**能力范围，不是某次结果**） | 不能证明 |
|---|---|---|
| `check`（`--headless --editor --quit`） | 项目能加载、脚本能解析、全局类能注册 | 任何运行时行为 |
| `validate` | 数据表自洽、引用有效、查询正确、表→预制体镜像一致 | 战斗是否正常 |
| `test` | 预置植物 / 波次 / 开火 / 对象池 / 护甲链路 / 命中伤害 / 减速与冻结速率收口 | 视觉、手感、其它关卡 |
| 人工 A5 | 动作切换、部件显隐、z 层次、死亡表现 | 其它平台 |

> 本表只描述**命令能力边界**，不记录任何断言数或 PASS/FAIL 结果。断言数随测试内容变化，
> 当前结果必须在现场按 `docs/ACCEPTANCE.md` §2 的口径判定（退出码 + 无 `FAIL` 行 + `=== N/N ===` 自洽），
> 权威见 `docs/PROJECT_STATE.md` §5。
> **历史示例**（仅供理解格式，**不是当前基线，不得复制**）：早期 `validate` 曾输出 `=== 64/64 ===`、
> `test` 曾输出 `=== 13/13 ===`；这些数字来自 2026-11-15 的快照，当前测试状态与之不同。

## 特别规则

- Godot 无头编辑器成功 ≠ 游戏逻辑通过。
- 场景无头启动 ≠ 动画/渲染视觉正确。
- 数据测试通过 ≠ 关卡内容正确（例如预置了无 prefab 的植物会被静默跳过）。
- 没有图形环境时必须明确标记视觉验收 `NOT RUN`。
- 不要用 `--quit-after` 的帧数当"跑通了"的证据；以断言输出为准。

## 输出格式

```
- [PASS] test_data（exit 0）证据：=== N/N === 计数自洽、无 FAIL 行、warnings 已解释
- [FAIL] test（exit 1）证据：FAIL 护甲/本体伤害链路生效
- [NOT RUN] 人工视觉：未在桌面会话中运行
```
