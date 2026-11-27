# 阳光系统与 HUD

> 适用范围：阳光实体/天降/产出/收集链路、HUD 按钮与手持状态机。
> 最后核实：2026-11-27（对照 `script/entities/drop/*`、`script/modules/`、`script/ui/battle.gd`、`battle_hud.tscn`）。
> 权威代码：`SunField`（规则）、`SunDrop`（表现）、`ProduceComponent`（产出）、`BattleHand`（手持）。
> 本文由 `docs/接手文档.md` §阳光系统 + 紧随其后的 HUD 段落迁移而来。

---

## 阳光系统（组件化 + 数据驱动）

| 部分 | 实现 |
| --- | --- |
| 阳光实体 | `scenes/drop/sun.tscn` + `script/entities/drop/sun_drop.gd`（`SunDrop`）：下落 → 待收集 → 飞向 HUD → 加值。**价值由生成方通过 `SunSpawn` 带进来**（场景里不写）；场景自带 `CollectButton`（透明热区）——点击收集内聚在阳光自己，不经过 battle.gd 的输入分发 |
| 天降阳光 | `SunRainModule`（关卡 JSON 的 `modules` 里启用 `sun_rain` 才有）。**不再依赖 battle.tscn 的节点**；只管"何时何地生成"，默认参数读 `tuning_all.gd`，关卡可逐项覆盖 |
| 向日葵产出 | `Produce` 到点 → `chart.change(&"produce")` → **播 special 动画**（1.97s）+ 进入状态那刻掉可收集阳光 → auto 回 idle |
| 种植反馈 | battle.gd 预检查：草坪外 / 已占用 / 阳光不足 都有 toast（权威判定仍在 `spawn_plant`） |
| 收集 | 点击 CollectButton → `SunDrop.collect()` → 飞向 `ctx.sun_target_world`（HUD 图标世界位，battle 每帧更新）→ 到达 `wallet.add_sun(sun_value)` + `hud.flash_sun()` |
| 数值 | **全在数据表**：小阳光 `tuning.sun_value` / 天降间隔·价值·速度 `tuning.sun_rain_*` / 过期·淡出·飞行 `tuning.sun_*` / 弹出高度·散布 `tuning.sun_pop_*`+`sun_scatter` / 向日葵大阳光 `plants_all.produce_amount`。场景与组件里没有第二份 |

HUD（battle_hud.tscn 手绘 UI）：

- 阳光计数条**常显**；收集到阳光时 `SunDown`（高亮图）显示 0.5 秒切回普通图（`flash_sun()`）；
- 铲子按钮 = **TextureButton**（toggle）：手持铲子 = pressed（down 图），平时 normal 图；
- **暂停按钮**：选卡阶段就显示，点击 = `get_tree().paused = true`（和打开指令栏一样完全冻结动画 / tween / 所有 `_process`）；按钮自身 `process_mode = ALWAYS`，冻结后还能再点一次恢复；
- **加速按钮**：开打后才显示，1× / 2× toggle；`texture_pressed`（down 图）= 加速生效。逻辑走 `ctx.clock`，**不用 `Engine.time_scale`**；切换时全屏闪白（参考《超级对决》的点击反馈）；
- 手持状态机（battle.gd）：`Hand { NONE, SHOVEL, SEED }` + `seed_id`——
  输入分发按手持状态走（SHOVEL 铲除 / SEED 种植 `seed_id`）；
  铲子按钮点击在 `SHOVEL ↔ SEED` 间切换。卡槽做完后卡槽点击改 `seed_id` 即可。
