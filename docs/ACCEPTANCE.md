# 验收标准

## 状态定义

| 状态 | 含义 |
|---|---|
| `PASS` | 命令真实执行，退出码与结果满足条件 |
| `FAIL` | 真实执行但不满足条件 |
| `BLOCKED` | 因环境、依赖、权限或外部条件无法完成 |
| `NOT RUN` | 未执行 |
| `NOT CONFIGURED` | 项目尚未配置该检查 |

`PASS` 只对报告中写明的检查范围有效。**headless 通过不等于视觉正确**。

## 验收层级

| 层级 | 检查 | 命令 | 通过证据 | 不代表 |
|---|---|---|---|---|
| A0 | Git / 文件 / 引用结构 | `git status --short`、路径检查 | 状态与引用结果 | 代码可运行 |
| A1 | 静态检查 | `.\tools\dev.ps1 check`（导入期 SCRIPT ERROR） | 无解析错误 | 运行时正确 |
| A2 | 无头编辑器加载 | `.\tools\dev.ps1 check` | 退出码 0 + 无 SCRIPT ERROR | 所有脚本路径都执行过 |
| A3 | 场景冒烟 | `.\tools\dev.ps1 test` | `=== 13/13 ===` + 退出码 0（2026-11-15 实测） | 视觉正确 |
| A4 | 数据 / 集成 | `.\tools\dev.ps1 validate` | `=== 64/64 ===` + 退出码 0（2026-11-15 实测） | 未覆盖功能正确 |
| A5 | 图形与人工验收 | 手动跑 `scenes/battle.tscn` | 场景 + 操作步骤 + 截图/观察记录 | 其它平台正确 |
| A6 | 构建与回归 | 导出（`export_presets.cfg`） | 构建日志 + 目标平台 | 未测平台正确 |

当前配置状态：A1 由 A2 覆盖（无独立 lint）；A6 未配置为常规检查。

**2026-11-15 实测基线（`dev.ps1 all`，总退出码 1）**：`import` PASS；`validate 64/64`、
`test 13/13`、`stage 64/64`、`con 77/77`、`events 20/20`、`cabbage 42/42`、`armor 26/26`、
`newspaper 27/27`、`nut 36/36`、`flag 13/13` 全 PASS；既有 FAIL：`sun 35/40`（F4 档位）、
`flow 86/87`（可选植物数量）、`giant 52/59`（7 条待查），见 `docs/TECH_DEBT.md` TD-015。
**既有红项不算本次回归，但也不得在报告里写成 PASS。**

## 各层级的必备条件

- **A2**：输出中不得出现 `SCRIPT ERROR`、资源解析失败、重复 `uid` 警告。
- **A3**：六项全 OK —— 预置植物 / 波次出怪 / 植物开火 / 投射物对象池 / 护甲链路 / 命中伤害。
- **A4**：`errors=0`；warning 必须逐条解释（当前唯一预期：`snow_pea` 缺 prefab）。
- **A5**：必须写明场景、操作步骤、观察到的现象；只写"看起来正常"不算。
- **人工检查项**：动作切换是否只在正确部件上生效、死亡是否淡出并回收、z 层次是否正确、
  行/列遮挡关系是否符合斜视角、僵尸是否滑步。

## 改到这些文件时，测试是强制的

| 改动位置 | 必跑 |
|---|---|
| `script/framework/**`、实体基类、`script/components/**`、`damage_system.gd` | `test`（冒烟） |
| `script/data/**`、`GameData`、Catalog 条目 | `validate`（数据） |
| `scenes/character/**`、`scenes/bullet/**`、`scenes/battle.tscn` | `check` + `test` + 人工 A5 |
| `project.godot`、autoload | `check` + `validate` + `test` |

## 完成门槛

- Critical / High 审查问题：0。
- 与本次改动相关的必需测试：全部 `PASS`；无法执行必须由用户接受 `BLOCKED`。
- 已知回归：0 个未解释。
- 工作区里用户原有的未提交改动：完整保留（当前有 595 个待提交删除）。
- 交付报告：完整。
- Medium / Low：修复或登记到 `docs/TECH_DEBT.md`，不允许悄悄忽略。

## 报告模板

```text
任务：
基线（HEAD / 工作区状态 / 已有测试结果）：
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
3. 结论段只陈述"在哪些范围内验证过"，不写"全部正常"。
