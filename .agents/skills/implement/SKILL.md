---
name: implement
description: Use for minimal, safe implementation after audit has defined scope and acceptance. Do not use for independent review (use review) or for expanding task scope.
---

# Skill: 安全实施

前置：已完成审计，改动范围与验收条件明确。

## 步骤

1. **再看一次 Git**：跑 `git status --short` 确认没有夹带他人改动；工作区现状是动态事实，看 `docs/PROJECT_STATE.md`。禁止 `git add -A`。
2. **确认允许改的文件范围**，超出就停下来问。
3. **按切片实施**：一片 = 一个可描述的问题 = 一次可独立验证的改动。
4. **先写最简正确版本**，不提前泛化（不做"以后可能要用"的接口）。
5. **结构摆在预制体里，数值摆在数据表里**：
   - 组件节点放在 `anim` 之前；
   - 状态用 `StateChart` + `StateNode`，不用代码 new；
   - 玩法数值只写 `script/data/**/*_all.gd` 的 `ROWS`（共用进 `tuning_all.gd`，关卡写 JSON）；
     组件默认值 0，由工厂灌表；预制体 `@export` 只放结构 / 技术 / 表现三类；
   - 碰撞形状与组件参数同源。
6. **动画事件驱动发射**：新增发射时机只加 Call Method 关键帧，不写定时器发射。
7. **手改 `.tscn` 后规范化**：`load()` + `ResourceSaver.save()` 过一遍补 `unique_id`；
   会丢 `uid`，需手工补回 `[gd_scene format=3 uid="..."]`。
8. **看完整 diff**：排除调试残留、意外资源重写、被编辑器烘焙进节点基值的当前帧数值。
9. **跑对应检查**：`.\tools\dev.ps1 check` / `validate` / `test`（按改动位置选，见 `docs/ACCEPTANCE.md`）。

## 本项目专属注意事项

| 场景 | 注意 |
|---|---|
| 改组件 | 组件不自己 `_process`；初始化写 `_on_bind()`，不写 `_ready()` |
| 改实体 | 生命周期走 `_on_spawn` / `_on_character_spawn` / `_on_death`，不要覆盖 `_ready` |
| 改命中 | 物理盒分支 + 数学兜底分支都要成立；`BOX_WARMUP` 内只走数学 |
| 改移除 | 用 `ctx.request_remove` / `schedule_remove`，不直接 `queue_free` |
| 改 UI | 每帧 pull，不订阅业务信号 |
| 改数据 | 只经 `GameData`；条目加在对应域 `*_all.gd` 的 `ROWS`（新域在 `packs.gd` 登记）；关卡改 `data/levels/**/*.json` |
| 改美术场景 | 不动节点名、不改 gate 容器、不动 `anim.position` 之外的对齐值 |

## 禁止

- 大范围自动格式化、重排 import、批量改换行；
- 未经确认的批量重命名/移动；
- 为通过测试删断言、放宽条件；
- 空 catch、吞错、用默认值掩盖异常；
- 仅靠注释解释脆弱设计；
- 未查引用就编辑 `.tscn` / `.tres`。
