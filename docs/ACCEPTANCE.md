# 验收标准

> 只规定"什么算通过、要什么证据、报告怎么写"。**某次的具体结果不写在这里**，
> 见 `docs/PROJECT_STATE.md` 与 `docs/reports/`。
> 最后核实：2026-11-27。

## 1. 状态定义

| 状态 | 含义 |
|---|---|
| `PASS` | 命令真实执行，退出码与结果**同时**满足本文件 §2 的条件 |
| `FAIL` | 真实执行但不满足条件 |
| `BLOCKED` | 因环境、依赖、权限或外部条件无法完成 |
| `NOT RUN` | 未执行 |
| `NOT CONFIGURED` | 项目尚未配置该检查 |

`PASS` 只对**报告中写明的**日期、命令、范围、配置（HEAD + 工作区状态）有效。
**headless 通过不等于视觉正确。**

## 2. 判定规则（本项目测试不是同一个格式，别套一个模板）

| 类型 | 判定 | 说明 |
|---|---|---|
| 场景测试（`tests/*_test.tscn`） | 退出码 0 **且** 无 `FAIL ` 行 **且** 末尾 `=== N/M ===` 的 N == M | 多数套件自己 print `=== n/(n+fail) ===` 并 `quit(0/1)` |
| 断言数随内容浮动（`flow` / `world`） | 退出码 0 **且** 无 `FAIL` 行 **且** `N/N` 两侧一致 —— **不允许**写死数字 | `flow` 的"可选植物 N 种"会随卡池变 |
| 无头编辑器（A2） | 退出码 0，输出无 `SCRIPT ERROR` / 资源解析失败 | `--headless --editor --quit` |
| 数据校验（A4） | 退出码 0、`errors=0`；warning 逐条解释 | 如"某植物缺 prefab"是已知预期 warning |
| 性能 | 必须写清机器 / 引擎版本 / 分辨率 / vsync / 预热 / 样本规模 / 均值与 p50/p95 | **支持某档 ≠ 实测该档** |
| 图形（A5） | 场景 + 操作步骤 + 观察到什么；只写"看起来正常"不算 | 人工 |

> 历史教训：`config/dev-workflow.json` 的 `expect` 曾写成 `=== 64/64 ===` 这种固定串，
> 断言数一变（或本来就是红的）就永远判 FAIL。统一改为"退出码 + FAIL 行 + N/N 自洽"。

## 3. 验收层级

| 层级 | 检查 | 命令 | 通过证据 | 不代表 |
|---|---|---|---|---|
| A0 | Git / 文件 / 引用结构 | `git status --short`、路径检查 | 状态与引用结果 | 代码可运行 |
| A1 | 静态检查 | 由 A2 的 SCRIPT ERROR 覆盖（无独立 lint） | 无解析错误 | 运行时正确 |
| A2 | 无头编辑器加载 | `dev.ps1 check` | 退出码 0 + 无 SCRIPT ERROR | 所有脚本路径都执行过 |
| A3 | 场景冒烟与子系统回归 | `dev.ps1 test` / `sun` / `stage` / `con` / `flow` / `events` / `cabbage` / `armor` / `giant` / `newspaper` / `nut` / `choy` / `flag` / `world`；另 `dev.ps1 test_music`（直接传配置命令名，无 alias）| 见 §2 | 视觉正确 |
| A4 | 数据 / 集成 | `dev.ps1 validate` | 见 §2 | 未覆盖功能正确 |
| A5 | 图形与人工验收 | 手动跑 `scenes/battle.tscn` | 场景 + 步骤 + 截图/观察记录 | 其它平台正确 |
| A6 | 构建与回归 | 导出（`export_presets.cfg`） | 构建日志 + 目标平台 | 未测平台正确 |

> **独立可调用测试全表见 `docs/TEST_MATRIX.md`**（21 场景 / 16 配置测试 / 14 进 `all`）。
> `world` 与 `test_music` 可单独运行，**不属于 `all`**；`all` = 1 个 `import` 检查 + 14 个场景测试。
> 5 个未登记场景（`drop_collect` / `pam_anim` / `plant_food_fx` / `potatomine` / `shovel_fx`）
> 只能直接用 Godot 跑 `.tscn`，见矩阵 §3。
> 口径来源：上述数量来自 `docs/TEST_MATRIX.md` 2026-11-27 的核对快照；若 `dev.ps1` / config / tests
> 有变化，以重新核对后的矩阵为准。

当前配置状态：A1 由 A2 覆盖；A6 未配置为常规检查（`NOT CONFIGURED`）。

## 4. 改到这些文件时，测试是强制的

| 改动位置 | 必跑 |
|---|---|
| `script/framework/**`、实体基类、`script/components/**`、`damage_system.gd` | `test`（冒烟） |
| `script/data/**`、`GameData`、关卡 JSON | `validate`（数据） |
| `scenes/character/**`、`scenes/bullet/**`、`scenes/battle.tscn` | `check` + `test` + 人工 A5 |
| `script/art/gpu_unit_anim.gd`、GPU 烘焙产物、`manifest.json` | `stage` + 一次开窗口的图形验证（headless 读不到 MultiMesh 实例数据） |
| `tools/_perf_*.gd`（压测脚本） | 压测自身结果；**不得**为了让数字好看而改玩法或降频 |
| `project.godot`、autoload | `check` + `validate` + `test` |

## 5. 完成门槛

- Critical / High 审查问题：0。
- 与本次改动相关的必需测试：全部 `PASS`；无法执行必须由用户接受 `BLOCKED`。
- **既有红项**：不计入本次回归，但必须在报告里逐条列为既有 `FAIL`，不得写成 PASS。
- 已知回归：0 个未解释。
- 工作区里用户原有的改动：完整保留（改动前后各记一次 `git status --short`）。
- 交付报告：完整（见 §6）。
- Medium / Low：修复或登记到 `docs/TECH_DEBT.md`，不允许悄悄忽略。

## 6. 报告模板

```text
任务：
基线（HEAD / 工作区状态 / 本次实测的测试与性能）：
修改文件：
架构影响：

检查：
- [PASS/FAIL/BLOCKED/NOT RUN/NOT CONFIGURED] 命令：
  退出码：
  证据（关键输出行）：
- ...

未验证：
剩余风险：
技术债登记（新增/更新 TD-xxx）：
最终结论：
```

填写要求：

1. 证据写**关键输出行**，不要贴整段日志；日志文件路径可以写。
2. 未执行的检查必须显式列出，不能从清单里省略。
3. 结论只陈述"在哪些范围内验证过"，不写"全部正常"。
4. 纯文档改动：不得声称 Godot 测试通过；只报实际跑过的检查（如 `git diff --check`、链接检查）。
