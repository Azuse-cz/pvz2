# 技术债登记簿

只记录**有证据**的问题，不把所有待办都叫技术债。
每条都要能指向文件/命令输出，并带一个可执行的下一步。

| ID | 类别 | 问题 | 证据 / 位置 | 影响 | 严重度 | 建议处理 | 状态 |
|---|---|---|---|---|---|---|---|
| TD-001 | Tooling | 提交守卫空转：pre-commit 调用已删除的 `tools/restamp_scene_hash.py`，适配器自检还指向重构前的 `assets/art/peashooter/`、`assets/art/zombie_tutorial/` | `.githooks/pre-commit`；`ls tools/` → 目录不存在（工作区已删除） | 场景与部件清单哈希漂移不会被拦；编辑器"播放动画后保存"造成的节点基值污染可静默进入提交 | High | 恢复脚本并改为扫 `scenes/character/**`；短期内在文档与 `docs/WORKFLOW.md` 明示"守卫未生效"，提交前人工核对场景 diff | OPEN |
| TD-002 | Maintainability | 文档与代码漂移 | `docs/接手文档.md`、`config/dev-workflow.json`、`.agents/skills/*` 曾写 plants 3 条 / `game\|framework` 路径 / `catalogs/*.tres` / "数值写组件导出参数"；实测脚本在 `script/`、数据在 `*_all.gd`、无 `.tres` 数据文件 | 新人按旧文档改会改错位置，或按已废弃的数据形态写代码 | Medium | 2026-11-15 已修 `.agents/skills/*` 与主要规则文档；以 `AGENTS.md` §4/§5 与实测为准；`dev-workflow.json` 仍有历史段落待逐条核对 | PARTIAL (2026-11-15) |
| TD-003 | Migration | 目录重构未提交：413 个删除 + 155+ 个未跟踪 + 50 个修改 | `git status --short`（2026-11-15，HEAD `0fcfa5a`） | diff 噪声极大，容易误提交、误回滚；基线不稳定 | High | 由用户确认后单独提交"重构"一个 commit；在此之前所有任务只做局部改动，不 `git add -A` | OPEN |
| TD-004 | Tooling | 美术转换器不在本仓库，美术场景无法从源重建 | 仓库无转换器脚本；`docs/` 与提交历史只提到外部转换器（C20.x 系列的"菜单1 / 外置模式"） | 产物只能手改，改动不可复现；无法验证"同一源能否生成同一场景" | High | 明确转换器所在工程与版本并在档案里登记；产物入库时记录源清单哈希 | OPEN |
| TD-005 | Correctness | `level_1.pre_plants` 含 `snow_pea`，但 `snow_pea` 没有 prefab | `data/levels/modern/level_1.json` + `plants/plants_all.gd`；冒烟实测预置 3 株（配置 4 株），`entity_factory._warn_once` 只警告一次 | 关卡预置数量与配置不一致，容易被误判为 bug | Low | 美术接入后自然修复；或在 `data_validator` 里对"关卡预置引用了无 prefab 的植物"给显式 warning | OPEN |
| TD-006 | Maintainability | 防具命中音效未接 | `script/components/armor_component.gd:413` 已调 `AudioManager.play(layer.data.hit_sfx)` | 无功能影响 | Low | 已接：数据 `hit_sfx` 缺失时静默；补音频文件即可 | CLOSED (2026-11-15, 代码核对) |
| TD-007 | Correctness | 向日葵 / 双子向日葵的 StateChart 只有 `idle`，`Produce` 组件却 `change(produce)` → 每次产出报错且从不产出 | `scenes/character/plant/sunflower.tscn` 原 StateChart 仅 Idle；`produce_component.tick` 调 `chart.change(&"produce")` | 向日葵完全不出阳光（功能缺失） | High | 已加 `Produce` 状态（`anim=special`、`auto_to=idle`、2s）；`tests/sun_flow_test.tscn` 覆盖 | CLOSED (2026-10-31, test_sun 35/35) |
| TD-008 | Correctness | `ctx.reset()` 只清注册表实体，阳光不在注册表 → 重开后旧阳光残留 | `battle_context.reset()` 原实现未处理 `sun_drops` | 重开/换关时脏状态 | Medium | `reset()` 调 `clear_sun_drops()` | CLOSED (2026-10-31, reset 路径人工核对) |
| TD-009 | Tooling | `dev.ps1` 用 `& exe` 取 `$LASTEXITCODE`，Godot console 版在输出被重定向时会让调用方提前返回 → 测试失败仍判 PASS | `tools/dev.ps1` 原实现；探针 quit(7) 被报成 exit 0 | 验收结论失真（4/6 也显示 PASS） | High | 改为 `System.Diagnostics.Process` + `WaitForExit` + `ExitCode`；探针验证 exit 7 正确判 FAIL | CLOSED (2026-10-31, 探针 exit 7) |
| TD-010 | Verification | 选卡面板 / 底部种子栏 / 卡片预览的**视觉**未做人工验收（位置、遮挡、缩放） | headless 只验证了结构与流程 | 可能出现卡片被裁、预览悬空、按钮与卡槽重叠（当前：左侧竖排卡槽、面板内预览、HUD 右下开始按钮） | Medium | 打开 battle.tscn 跑一局：选卡 → 开始 → 种一株 → 胜负各看一次，按截图调 `card_scale` / `preview_scale` / HUD 坐标 | OPEN |
| TD-011 | Maintainability | 数据唯一性审计：玩法数值写在预制体导出 / 组件默认值里（已修小推车 + 投手 ARC 参数） | 2026-11-07 审计：`lawn_mower.gd` 有 `speed_cells=2.0 / despawn_pad_px / entry_slide_px / entry_time / entry_stagger` 五个玩法/节奏导出，碾压伤害 `9999` 硬编码，且该类**没有任何数据表条目**；`fire_component.gd` 的 `arc_range_cells/arc_height/arc_time` 默认值 6/160/1.1 与 `plants_all.gd` 的 ROWS 重复（双真相） | 改一个数字要改两处，且预制体默认值会静默盖过数据（小推车数值一度只存在于预制体里） | High | 小推车六个数全部移进 `tuning_all.gd` 的 `mower_*`（实体只留 0 缓存字段）；`fire_component` 的 arc 默认值归零（数据表现有两株投手的 6/160/1.1）。回归：validate / stage / con / cabbage 全 PASS | CLOSED (2026-11-07, 六套回归全 PASS) |
| TD-012 | Maintainability | 组件与公共入口各存一份默认参数（`apply_chill(duration=10.0, move_mult=0.5)` 在 `character_base.gd` 与 `buff_component.gd` 各写一份；`apply_slow(factor=0.5)` 同理） | 审计 2026-11-07 | 改默认减速要改两处，且两处不一致时行为取决于调用路径 | Low | 只保留 `character_base` 的公共入口默认值，`buff_component` 改成必传参数（或转发时不写默认）；改完跑 smoke 的减速三条 | OPEN |
| TD-013 | Maintainability | 表现/技术阈值约定未成文（`flash_strength=0.8`、`ground_jump_threshold=40`、`death_delay=0.35`、`play_death` 淡出 0.35、`_pierce_lock=0.12`、`head_point` 的 0.35 身宽比例都散在代码里） | 审计 2026-11-07 | 同一条规则"哪些数字允许留在代码里"没有书面边界，后续容易被新 agent 当成违规或反过来被滥用 | Low | AGENTS §5 已写明三类允许项与自检命令；这一条留作"是否进一步收进 tuning"的讨论，不急 | OPEN |
| TD-014 | Maintainability | 玩法数值仍写在 UI/场景脚本导出：`battle.gd:14 max_pick = 3`（选卡上限，应属关卡规则 → `level_*` ROWS）；`lawn.gd:8/12/41` 的 `columns/rows/defeat_offset_cells` 与舞台数据重复（lawn 被 `_apply_stage` 覆盖，导出值只是编辑器预览） | 审计 2026-11-07（AGENTS §5 数据唯一性） | 选卡上限改关卡要改场景脚本；lawn 的默认值容易让人以为改它有用 | Medium | `max_pick` 搬进 `level_definition` + 关卡 JSON（`data/levels/<世界>/<关卡>.json`），`battle.gd` 只读数据；lawn 的导出值标注"仅编辑器预览，运行时被舞台数据覆盖" | OPEN |
| TD-015 | Verification | 三套场景测试存在既有失败：`sun 35/40`（5 条 F4 档位断言）、`flow 86/87`（"可选植物 6 种（实际 7）"）、`giant 52/59`（7 条待查） | 2026-11-15 `dev.ps1 all` 实测，`all` 总退出码 1 | 交付时容易把既有红项误判为本次回归，或反过来把 `all` 失败当成全盘失败 | Medium | 逐条定位是"测试断言过期"还是"功能回归"；`sun` 先核对 DebugOverlay 档位数，`flow` 先核对可选植物数量来源，`giant` 先看 7 条失败明细；修复前在报告中显式列为既有 FAIL | OPEN |

## 分类

- **Architecture**：边界、依赖方向、状态所有权问题。
- **Correctness**：已知错误或边界条件缺陷。
- **Performance**：有测量或可复现依据的性能问题。
- **Maintainability**：重复逻辑、难以理解的流程。
- **Tooling**：测试、构建或开发工具缺失。
- **Migration**：历史格式或兼容包袱。

## 规则

1. 记录事实、证据和影响，不记录模糊抱怨。
2. 区分历史债务与本次引入（新增条目写在表格底部，标注引入来源）。
3. 不因追求零技术债而做无价值重写。
4. 每处理一条，先定义回归方式（跑哪条测试、看哪个现象），再动代码。
5. 关闭时把"状态"改为 `CLOSED (日期, 验证方式)`，不要直接删行。
