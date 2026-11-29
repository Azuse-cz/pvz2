# VisualBatch 正式化验收（Ship Gate）· R6 T51（2026-11-29）

## 1. 结论：**`SHIP`** —— `visual_batch.enabled` 生产默认已改为 **true**

```gdscript
# script/battle/zombie_visual_batch.gd
const DEFAULT_ENABLED := true      # 改这一处即可整体回退
var enabled: bool = DEFAULT_ENABLED
```
`BattleContext.reset()` 也改成恢复 `DEFAULT_ENABLED`（原来硬编码 `false`，会把重开一局后的批次静默关掉
——这是本轮发现的一个**潜在缺陷**，已修）。

## 2. 正确性：45/45

`tools/_perf_r4_batch_test.tscn`（同状态配对法：存状态 → 走原路径 → 还原 → 走批量 → 逐字段精确比较）：

| # | 用例 | 结果 |
|---|---|---|
| 1 | 稳态 walk：**12000 个配对样本**（200 单位 × 60 tick） | 时间/帧号/根运动/tint 全一致 |
| 2 | 批量期间切动画 | 当帧退出，原路径刷一帧后恢复，新动画从 0 开始 |
| 3 | 非循环 die | 资格 false；时间**从不越过** `_sa_len`、结束停末帧、`_sa_done` 置位、不被 idle 兜底抢走 |
| 4 | 方法轨事件 | 有事件轨即不可批量，移除后恢复 |
| 5 | 闪白 / 冰冻 | 闪白期间不可批量；冰冻期间可批量且配对一致（`tick_batched` 自己算 `CHILL_TINT`） |
| 6 | 变体脏标记 | 脏 → 不可批量，一次 push 后恢复 |
| 7 | attach / detach | detach 后不可批量、`gpu_ref` 清空、原路径可推进、重新 attach 后恢复 |
| 8 | 死亡 / 移除 / 同 tick 出生 | 已移除不推进；出生后名单立刻 +1 |
| 9 | 特殊单位（读报） | `_sa=false` → 不可批量，走原路径 |
| **10** | **减速 Buff 到期（R6 新增）** | **30 tick 逐 tick 配对全部一致**（含到期前/到期/后一帧） |
| **11** | **击退期间（R6 新增）** | 20 tick 配对一致；击退不影响资格 |
| **12** | **walk→eat→walk（R6 新增）** | 切换当帧退出、刷新后恢复、eat 与 walk 两态配对都一致 |
| 额外 | "只走一条路径"证明 | 批量推进后、驱动标记仍在时调 `tick()` 不会再推进 |

`== 结果：checks=45 fails=0 -> PASS ==`

## 3. 性能

**K0 核心基准（载体 FX 固定 0，`tools/_perf_r6_k0.tscn`，4 轮交替）**

| 负载 | 口径 | M0 生产路径 | M4 + VisualBatch | Δ |
|---|---|---:|---:|---:|
| 100 僵尸屏内 + 45 植物（用户真实规模） | 真实帧 avg | 2.66 ms（p50 2.77） | **2.24 ms**（p50 2.01） | −16%（帧）、−18.95%（tick） |
| 1000 僵尸屏外排队 | 手动 tick | 44.408 | **38.623** | **−13.03%**（4 轮：44.27–44.50 vs 38.17–39.13，逐轮配对稳定） |

多负载（R5 T43，3 轮）：true idle −19.9%、eating −16.5%、mixed −17.6%。

## 4. 回归（**批次已默认开启**状态下执行）

| 套件 | 结果 | 对照 |
|---|---|---|
| `armor_flag_test` | 26/26 | 一致 |
| `newspaper_test` | 27/27 | 一致 |
| `flag_zombie_test` | 13/13 | 一致 |
| `level_event_test` | 20/20 | 一致 |
| `smoke_test` | 11/13 | 同基线两条 `BASELINE-RED` |
| `gargantuar_state_test` | 49/59 | 同基线 10 项 `BASELINE-RED` |
| `_perf_r3_roster_check` | 20/20 | 一致 |
| `_perf_r4_batch_test` | 45/45 | 一致 |

**新增失败 = 0。**

## 5. 回退办法

1. 把 `DEFAULT_ENABLED` 改回 `false`（一行）；
2. 或运行时 `ctx.visual_batch.set_enabled(false)`（会清空所有驱动标记，安全）。

## 6. 遗留风险（明确列出）

- 未在**真实物理回调单步**口径下单独测 M4（本轮用"手动 tick + 真实帧"两组替代；
  R5 已证回调单步 ≈ 手动 tick × 1.09，方向一致）。
- 未覆盖"读报/巨人 参与 mixed 负载"的规模化 A/B（它们走 fallback，行为由回归套件保证）。
- `batch_ready()` 的资格是**每单位每 tick**判定的，因此新增的特殊单位如果**没有**方法轨、
  是 standalone、循环动画，就会被批量接管 —— 这是设计意图，但新增单位时仍需跑一次 batch test。
