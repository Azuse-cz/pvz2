# GPU / 1000 单位性能专项 · 第二轮执行报告（2026-11-28）

> 依据：`PERF_TASKPACK_ROUND1_20261128.md`（第一轮）。执行 T10–T18。
> 工作区：`D:\godot\工程\pvz2同人gpu动画版`，HEAD `cf399fdc85249a96b81b716d60897c73b19fe90a`（`main`）。
> **未做任何 Git 写操作**（无 add / commit / stash / checkout / reset / clean / 分支切换）。

---

## 0. 一页总览

| ID | 任务 | 状态 | 生产文件 | 结论 |
|---|---|---|---|---|
| T00 | 复核开工状态 | `DONE` | — | HEAD/分支/工作区与第一轮末一致；旧探针全部复用，未重建覆盖 |
| T10 | `_sa_ground` 预编译 | `PASS`（保留） | `gpu_unit_anim.gd`、`visual_component.gd` | 5425 条样本逐项精确等价；`vis 动画时钟` −0.41ms |
| T11 | 全局速率按 tick 缓存 | `NO_CHANGE` | — | 实测 `clock.speed` 读取 0.27µs/次、每 tick 1 次 → 上限 0.27ms（0.7%），低于噪声，且会引入 1 帧陈旧窗口，不做 |
| T12 | `_vis()` 生命周期缓存 | `PASS`（保留） | `move_component.gd` | 完整 tick −0.46ms（−1.2%），分段同向 |
| T13 | push 入口检查瘦身 | `NO_CHANGE` | — | 三个检查合计 ≈0.09µs/单位（push 的 1.7%、整 tick 的 0.2%），不值得拿空指针风险换 |
| T14 | Visual tint 热路径 | `NO_CHANGE` | — | 分项计价后最大可省 ≈0.25ms（0.7%），低于噪声，且要引入"隐藏期不写 modulate"的脏标记 |
| T15 | EntityBase 组件分发 | `INCONCLUSIVE`（保留） | `entity_base.gd` | 100/300 档 −2.0%/−2.5%，1000 档 ±0（std 0.73）→ 不可归因；改动是纯删检查且契约已写明 |
| T16 | StateChart / `_on_tick` 审计 | `DONE` + `T16-EXP` | `buff_component.gd` | **本轮最大收益**：`move_multiplier()` 空表时仍构造 lambda + `values()`，实测 0.75µs/次 → 1000 档 −4.0ms |
| T17 | `_sweep_dead` 双容器一致性 | `NO_CHANGE` | — | 旁路实验：摘掉 registry 后直接 `queue_free`，`_exit_tree` 仍把两侧都摘干净（425→294，0 项不一致） |
| T18 | 集成 A/B | `DONE` | — | 同时段 A/B：1000 档 bare **42.41 → 36.98 ms/tick（−12.8%）**，窗口 407→377 ms（2→3 fps） |

**保留的生产改动**：5 个文件，+137 / −27 行（T10 / T12 / T15 / T16-EXP）。

---

## 1. 环境与口径

| 项 | 值 |
|---|---|
| 引擎 / 渲染 | `4.7.stable.official.5b4e0cb0f` / `D3D12 12_0 - Forward+` |
| GPU / 窗口 | `AMD Radeon RX 6750 GRE 10GB` / `1280×720`、vsync off、`Engine.max_fps=0` |
| 负载 | `level_1` 的 45 株向日葵 + 100/300/500/1000 普通僵尸（草坪外排队，全部 moving、无啃食） |
| 每档 | 重建场景；`T01` 套件每档 **5 次重复**，报 avg/p50/std/min/max |
| 命令 | `PERF_SCALE=1 PERF_TIERS_ONLY=1 PERF_T01=1 … res://tools/_perf_bench.tscn`（T18 的 A/B 去掉 `PERF_TIERS_ONLY` 以采集窗口帧时间） |

**噪声底（必须先看）**：同一份代码两次完整复跑，1000 档 41.150 / 42.414（差 3.1%），300 档差 6.5%。所以：

- 单项优化 < ~2% 一律记 `INCONCLUSIVE`，不宣称提升；
- A/B 结论只认**同一时段、同一进程参数下连续跑的两轮**（T18）。

---

## 2. T00 — 复核

| 项 | 实测 |
|---|---|
| HEAD / 分支 | `cf399fd…` / `main` |
| `origin/main` | `cf399fd…`（只读查询，未 fetch） |
| 生产改动 | 第一轮保留的 3 个文件（`gpu_unit_anim` / `visual_component` / `move_component`） |
| 未跟踪探针 | `_perf_buffer_probe`、`_perf_gpu_invariant`、`_perf_bench` 改动、两份报告、`.workbuddy/memory/2026-11-28.md` |

复核基线（同一时段，5 次重复）：

| 档 | bare ms/tick（avg / p50 / std） | 窗口帧时间 |
|---|---:|---:|
| 100 | 4.463 / 4.374 / 0.176 | 4.17 ms（240 fps） |
| 300 | 12.705 / 12.549 / 0.264 | 82.00 ms（12 fps） |
| 500 | 21.267 / 21.283 / 0.188 | 203.13 ms（5 fps） |
| 1000 | **42.414 / 42.195 / 0.519** | 407.16 ms（2 fps） |

---

## 3. T10 — `_sa_ground` 预编译（保留）

**做法**：`GpuUnitAnim.type_shared()` 里把 `doc.ground`（每动画一份 `[[x,y],…]`）预编译成
`PackedVector2Array`（键 `ground_packed`，**类型级共享**，单位只持引用）；`_sa_tick` 从
"外层数组取元素 → `as Array` → 两次 `float()` → 构造 Vector2" 变成"packed 下标 + 赋值"。
`_ground_samples()` 保留旧路径兜底，只在缓存形态异常时走。

**等价性**（`tools/_perf_ground_check.tscn`，新增探针）：

```
类型=12 动画=84 样本=5425 缺失=0
== 结果：PASS（fails=0）==
```

逐项比较"预编译 Vector2"与"旧路径 `Vector2(float(x), float(y))`"，两边都落到 float32，**精确相等**。

**收益**（1000 档，与 T00 基线同机同时段）：

| 指标 | 改前 | 改后 | Δ |
|---|---:|---:|---:|
| `vis 动画时钟` | 6.061 ms | 5.653 ms | −0.41 ms（−6.7%） |
| bare tick | 41.150 | 40.926 | −0.22 ms（−0.5%，与噪声同量级） |

判断：分段收益明确（−0.41ms）、总 tick 收益在噪声内 → 保留（纯数据布局、无行为变化、等价性已程序化证明）。

---

## 4. T11 — 全局速率按 tick 缓存（`NO_CHANGE`）

审计：

1. `GameClock.speed` 的写入口只有 `set_speed()` / `reset()`（`script/framework/game_clock.gd`），
   调用方是 HUD 倍速按钮，不在 `_tick_entities` 内 → 理论上一轮 tick 内不变。
2. 但实测收益上限太小：`clock.speed` 读取 **0.27µs/次**（`_perf_t16_probe`，已扣掉 0.12µs 探针自身开销），
   `_sa_tick` 每单位每 tick 只读 1 次 → 1000 单位 ≈ **0.27 ms/tick（0.7%）**。
3. 缓存需要"每 tick 刷一次"的字段，语义上会把"调速后同 tick 内后续单位读到新值"变成"下一 tick 才生效"。

结论：**低于噪声、且有语义代价 → 不做**。若将来真要做，更简单无副作用的形式是先缓存
`GameClock` 引用（省两层属性跳转），但那也只有约 0.18µs/次，同样在噪声内。

---

## 5. T12 — `_vis()` 生命周期缓存（保留）

审计：`MoveComponent` 没有 `_on_bind`，`_visual_cache` 是懒加载；`tick()` 内取 3 次
（`_sync_visual_boost` / 动画名 / `_motion_scale`）。Visual 与 Move 同在实体预制体下，
没有"换 Visual 实例"的路径。

**契约**（写进代码注释）：组件随实体整棵出树；`_exit_tree → _gpu_release` 兜底；
缓存只在 `_on_unbind()` 清空。据此删掉稳态的 `is_instance_valid`。

| 1000 档 | 改前（含 T10+T16） | 改后（+T12） | Δ |
|---|---:|---:|---:|
| bare tick | 37.957 | 37.500 | −0.46 ms（−1.2%） |
| `ent 组件` | 33.315 | 32.936 | −0.38 ms |

回归：`walk / walk_newspaper` 切换、Ground 重绑定、停止/击退、减速 → `smoke 11/13`（与基线同两条已知失败）、
`armor 26/26`、`newspaper 27/27`、`flag 13/13` 全绿。

---

## 6. T13 — `push()` 入口检查（`NO_CHANGE`）

全仓重新确认调用点：生产只有 `visual_component.gd:427`（`_tick_gpu`）与 `visual_component.gd:1326`
（`_sa_death_step`），都传 `self`；其余是 `tools/_perf_bench.gd`。

计价：`is_instance_valid()` **0.06µs/次**（扣探针开销后）。三个检查合计约 **0.09µs/单位** =
push 的 1.7%、整 tick 的 0.2%。

结论：**不删**。收益在噪声以下，而删掉后一旦出现"外部 push 已释放单位"就会是空指针崩溃，
风险/收益明显不对称。

---

## 7. T14 — Visual tint 热路径（`NO_CHANGE`）

分项计价（`_perf_t16_probe`，已扣 0.12µs 探针开销）：

| 分项 | µs/次 | 1000 单位/次 |
|---|---:|---:|
| `is_chilled()`（`buffs.has(&"chill")`） | 0.34 | 0.34 ms |
| `sprite.modulate` 读 | 0.22 | 0.22 ms |
| 分段总计时 | — | 1.78 ms（其中 PerfProbe 自身约 0.3ms） |

语义约束：`is_chilled()` 必须每 tick 查（冰冻随时出现/消失），不能缓存；
`modulate` 的写只在 GPU 接管、美术层隐藏时才是"无用功"，而恢复 Sprite 路径前必须补上正确颜色。

可省上限：跳过隐藏期的 `modulate` 读/比/写 ≈ **0.25 ms（0.7%）**。

结论：**不做**。低于噪声，却要引入"隐藏期不写、恢复时 flush"的脏标记，容易让冰冻/闪白
在切回 Sprite 路径的第一帧不正确。若将来 tint 分段变大自然值得重做。

---

## 8. T15 — EntityBase 组件分发（`INCONCLUSIVE`，保留）

审计与证明：

- 组件只在 `_collect_scene_components()`（`_ready` / `spawn`，幂等）与 `add_component()` 登记，
  **没有移除 API**；`_tick_order` 只增不减。
- 组件是实体的子节点，随实体整棵出树；实体销毁前必先 `registry.remove()` + `mark_removed()`，
  后者让 `tick()` 在入口 `return`。全仓没有对组件单独 `queue_free()` 的路径。

改动：`if c != null and is_instance_valid(c) and c.enabled:` → `if c.enabled:`。

| 档 | 改前（含 T10+T16+T12） | 改后（+T15） | Δ |
|---|---:|---:|---:|
| 100 | 3.925 | 3.845 | −2.0% |
| 300 | 11.446 | 11.156 | −2.5% |
| 500 | 19.053 | 18.853 | −1.0% |
| 1000 | 37.500 | 37.562 | **+0.2%（std 0.732，不可归因）** |

结论：100/300/500 方向一致但幅度在跨运行噪声内，1000 档没有可测收益 → `INCONCLUSIVE`。
保留理由：纯删检查、契约已写进注释、回退只是三行；**不作为"已提升"汇报**。

---

## 9. T16 — StateChart / `_on_tick` 审计 + `T16-EXP`（本轮最大收益）

### 9.1 调用链

`BattleContext._physics_process` → `_tick_entities` → `EntityBase.tick`（组件循环）→
`EntityBase._on_tick` → `CharacterBase._on_tick`（`age += delta` + `chart.update`）→
`StateChart.update`（`time_in_state += delta × state_time_scale()` + `state_update`）→
`ZombieBase.state_update`（`_tick_critical_bleed` + `walk`/`eat` 分支）。

`state_time_scale()` → `host.motion_rate()` → `buffs.move_multiplier()`；
视觉侧的 `_current_speed()` 也会再走一次 `motion_scale() → motion_rate()`。
**同一份"无 buff 时报 1.0"的计算，每单位每 tick 被问 2 次。**

### 9.2 分项计价（`tools/_perf_t16_probe.tscn`，新增探针，已扣 0.12µs 探针开销）

| 调用 | 改前 µs | 改后 µs | 说明 |
|---|---:|---:|---|
| `buffs.move_multiplier()`（**零 buff**） | 0.745 | 0.21 | 原来每次都构造 lambda `Callable` + `_buffs.values()` 拷贝数组 |
| `motion_rate()` | 0.845 | 0.30 | 直接包一层 |
| `chart.state_time_scale()` | 1.02 | 0.48 | 内含 motion_rate |
| `visual._current_speed()` | 1.60 | 0.95 | 内含 motion_scale |
| 1 个减速 buff 时 `move_multiplier()` | 1.09 | 0.70 | 有 buff 时仍走真实遍历 |

### 9.3 改动（`T16-EXP`，唯一一处超出"只读审计"的实现）

`BuffComponent` 的 `move_multiplier()` / `logic_multiplier()` / `incoming_multiplier()`
增加 `_buffs.is_empty()` 快路，并把原来 `_combined(pick: Callable)` 的 lambda + `values()`
改成两个显式循环（同向取极值、异向相乘的语义逐字保留）。**没有动 StateChart。**

| 1000 档 | 改前（含 T10） | +T16-EXP | Δ |
|---|---:|---:|---:|
| bare tick | 40.926 | **37.957** | **−2.97 ms（−7.3%）** |
| `ent _on_tick` | 8.942 | 7.976 | −0.87 ms |
| `vis 动画时钟` | 5.653 | 4.863 | −0.79 ms |
| `ent 组件` | 35.993 | 33.315 | −2.68 ms |

回归：`smoke` 的减速断言（`motion_rate 0.5` / 动画速率减半 / 冻结归零）全部通过，
`armor 26/26`、`newspaper 27/27`、`flag 13/13` 不变。

### 9.4 其余候选（未实施，按收益/风险）

| 候选 | 现状 | 频率 | 方案 | 预计 | 风险 |
|---|---|---|---|---|---|
| `PerfProbe.begin/end` 常驻调用 | 每单位每 tick 6 次（`ent 组件` / `ent _on_tick` / `vis 动画时钟` / `vis GPU` / `gpu push` / `vis tint`） | 每 tick | 调用点改 `if PerfProbe.enabled:` 或编译期开关 | 0.3–0.6 ms/1000 | 低（只影响探针） |
| `chart.update` 里的 `_states[current]` 查表 | 每单位每 tick 一次字典查找 + `StateNode` 属性读 | 每 tick | 把当前 `StateNode` 缓存在 `StateChart.current_node` | 0.2–0.5 ms/1000 | 低-中（切换状态时要同步） |
| `ctx.refresh_zombie_depth` | 每 tick 行内按 x 排名 + 写 `z_index`，2.2–2.5 ms/1000 | 每 tick | 需要先证明"z 只影响画面"再做增量维护 | — | 高（AGENTS §6 有专门约束） |

### 9.5 结构性判断（下一阶段建议，本轮不做）

1000 僵尸现在 **37 ms/tick**，约 37µs/单位。其中仍属于"每单位 GDScript 分发"的部分
（组件循环 + 虚调用 + 状态机 + 视觉时钟 + push）占绝大部分。**继续做小缓存只能拿到个位数百分比**；
要再上一个数量级，只能评审"按组件类型集中调度 + 数组批处理（减少每单位虚调用次数）"这一类执行模型改动，
它不是本轮的授权范围，也不该在没有原型数据前仓促动手。

---

## 10. T17 — `_sweep_dead()` 双容器一致性（`NO_CHANGE`）

复现实验（`_perf_gpu_invariant.gd` 新增 `bypass` 场景）：把实体**从 registry 摘掉**后直接
`queue_free()`，**不走 `ctx._destroy()`**，只留 `_exit_tree → _gpu_release → detach` 一条清理路径。

```
[swap ...] 槽=148 单位=125
[grow ...] 槽=149 单位=425
[stop ...] 槽=149 单位=425
[bypass] 直接释放 127 只（registry 已摘除）
[bypass ...] 槽=149 单位=294      ← 425 − 131，两侧同时收缩，0 项不一致
[teardown ...] 槽=149 单位=0
== 结果：checks=3343 fails=0 -> PASS ==
```

结论：`_exit_tree` 可靠地同时清理 `_units` 与 `slot["units"]`，`_sweep_dead()` 只是兜底；
**不需要**给 `_sweep_dead` 增加槽侧清理。

附带记录（不是本轮引入）：如果连 registry 都不摘就 `queue_free`，报错的是
`ctx._tick_entities`（去 tick 已释放实体），而不是槽位记账——这条路径属于"绕过整个销毁协议"，
不在正常可达范围内，也不该被 `_sweep_dead` 掩盖。

---

## 11. T18 — 集成 A/B（同时段，含窗口帧时间）

方法：把本轮 5 个生产文件临时还原成 HEAD → 跑完整 bench（含窗口帧时间 + T01 套件）→
恢复改动 → 用**同样的参数**再跑一次。两轮连续、同机、同负载。

### 11.1 单 tick（bare，5 次重建）

| 档 | 改前 ms/tick | 改后 ms/tick | Δ |
|---|---:|---:|---:|
| 45 植物 | 0.84 | 1.01 | +20%（单次采样、45 单位，属噪声） |
| +100 | 4.463 | 3.799 | −14.9% |
| +300 | 12.705 | 10.853 | −14.6% |
| +500 | 21.267 | 18.604 | −12.5% |
| +1000 | **42.414** | **36.984** | **−12.8%（−5.43 ms）** |

### 11.2 窗口帧时间（真实渲染循环，vsync off / max_fps=0）

| 负载 | 改前 avg / p50 / p95 | fps | 改后 avg / p50 / p95 | fps |
|---|---:|---:|---:|---:|
| 45 植物 | 0.67 / 0.36 / 2.45 ms | 1498 | 0.69 / 0.36 / 3.27 ms | 1443 |
| +100 | 4.17 / 2.82 / 9.77 ms | 240 | 3.56 / 2.42 / 8.13 ms | 281 |
| +100 B2（已啃） | 2.36 / 1.55 / 6.43 ms | 423 | 3.71 / 2.74 / 7.27 ms | 270 |
| +300 | 82.00 / 79.16 / 116.31 ms | 12 | 65.67 / 63.80 / 87.36 ms | 15 |
| +500 | 203.13 / 201.18 / 217.20 ms | 5 | 203.62 / 202.58 / 230.83 ms | 5 |
| +1000 | **407.16 / 418.49 / 419.72 ms** | **2** | **376.52 / 381.23 / 389.21 ms** | **3** |

### 11.3 分段（1000 档，probe 含式，仅看占比）

| 分段 | 改前 | 改后 | Δ |
|---|---:|---:|---:|
| `ent 组件` | 37.243 | 32.562 | −4.68 ms（T16-EXP + T12） |
| `ent _on_tick` | 8.929 | 8.016 | −0.91 ms（T16-EXP） |
| `vis 动画时钟` | 6.093 | 4.848 | −1.25 ms（T10 + T16-EXP） |
| `gpu push 合计` | 5.862 | 5.479 | −0.38 ms（本轮未改 push，属噪声） |
| `vis tint` | 1.843 | 1.795 | −0.05 ms（未改） |
| `ctx 僵尸深度排序` | 2.316 | 2.304 | ±0（未改） |

### 11.4 回归

| 套件 | 本轮 | 基线 |
|---|---|---|
| `check` | `PASS`（exit 0） | `PASS`（exit 0） |
| `validate` | 64/65 exit 1 | 64/65 exit 1（`level_1 波次/最大波/旗帜间隔/预置植物`） |
| `test`（data+smoke） | 11/13 exit 1 | 11/13 exit 1（`植物开火 0 发`、`投射物走对象池`） |
| `test_armor` | 26/26 | 26/26 |
| `test_newspaper` | 27/27 | 27/27 |
| `test_flag` | 13/13 | 13/13 |
| `test_gargantuar` | 49/59 | 49/59 |
| GPU invariant probe | PASS（`checks=3343`） | PASS（含"停住必须精确"与旁路释放） |
| T10 等价性探针 | `PASS`（5425 样本） | — |

---

## 12. 结论

### 12.1 本轮净省

**1000 档：42.414 → 36.984 ms/tick，净省 5.43 ms（−12.8%）**；每单位从 42.4µs 降到 37.0µs。
100 / 300 / 500 档分别 −14.9% / −14.6% / −12.5%，四档方向一致。

逐项单跑的粗略分摊（不同时刻，仅作量级参考）：T16-EXP（buff 空表快路）≈ −3.0 ms、
T10（ground 预编译）≈ −0.4 ms（分段口径）、T12（`_vis` 缓存）≈ −0.46 ms、T15 不可归因。
**总量以 §11 的同时段 A/B 为准，不把逐项数字相加当结论。**

### 12.2 1000 档窗口 FPS 有没有变

有变化，但**只能当方向证据**：

- 1000 档 **407.16 → 376.52 ms（2 → 3 fps）**；300 档 **82.00 → 65.67 ms（12 → 15 fps）**；
  100 档 4.17 → 3.56 ms（240 → 281 fps）；500 档 203.13 → 203.62 ms（无变化，5 fps 档本身已抖动）；
  45 植物档 0.67 → 0.69 ms（无变化，符合预期）。
- 限制：`_frame_probe` 是 1.5s 定窗采样，1000/500 档只有 3–8 帧，p50/p95 不可靠；
  B2 档两轮场上状态不同（被吃植物数、节点数不同：3089 vs 3320），**不可比**，不作结论。

所以：**tick 成本有 −12.8% 的可重复收益；帧率只从 2 fps 抬到 3 fps，离可用帧率仍很远。**

### 12.3 距 90–120 FPS 还差多少

36.98 ms/tick 在 60Hz 固定频率下 = 单核 **222%**，理论上限约 **27 fps**（还没算渲染与引擎开销）。
目标 90–120 fps 要求 tick ≤ **4–6 ms**，即还要再降 **6–9 倍**。

按本轮量级（−12.8%/轮）线性外推，再做 5 轮同类微优化也到不了目标 —— 这不是"再找几个缓存"能解决的问题。

### 12.4 最大的剩余热点

仍然是**"每单位每 tick 的 GDScript 分发"整体**，不是某个单点：

| 1000 档分段（改后） | ms/tick | 占比 |
|---|---:|---:|
| `ent 组件`（全部组件 tick 合计） | 32.562 | 72.0% |
| ⤷ `vis GPU`（含 push） | 8.965 | 19.8% |
| ⤷ `gpu push 合计` | 5.479 | 12.1% |
| ⤷ `vis 动画时钟` | 4.848 | 10.7% |
| ⤷ 其余组件（move / buff / attack / armor / produce…） | ≈22.2 | 49% |
| `ent _on_tick`（状态机） | 8.016 | 17.7% |
| `ctx 僵尸深度排序` | 2.304 | 5.1% |

也就是说：`ent 组件` 里除 push 与动画时钟之外的 ~22 ms，是 move / buff / attack / armor 等
组件的**逐单位虚调用 + 属性读写**；再加上 `_on_tick` 的 8 ms，合计约 **30 ms（81%）** 属于
"每个单位每 tick 走一遍 GDScript 对象图"的固定成本。

### 12.5 下一阶段是否必须评审集中调度 / 数据导向批处理

**是，必须评审。** 但建议先做"最小可回退原型 + 可测量目标"，而不是直接重写：

1. **原型范围**：只把最热的 `move` + `visual` 两类组件改成"按组件类型集中遍历紧凑数组"
   （仍保持每单位每 tick 更新一次、事件时序不变），先验证能拿到多少。
2. **验收目标分阶段**：第一步先把 1000 单位 tick 压到 **≤ 25 ms**（相对现在 −32%），
   而不是一步到 6 ms；每阶段都跑 `_perf_bench` 四档 + `_perf_gpu_invariant`。
3. **同时补齐两个已量化、未实施的小项**（都在噪声边缘，但零风险）：
   `PerfProbe.begin/end` 调用点门控（0.3–0.6 ms）、`StateChart` 缓存当前 `StateNode`（0.2–0.5 ms）。
4. **不建议**再投入的方向：MultiMesh.buffer（已否）、Transform 脏检查（已否）、
   纯字段缓存类微优化（本轮已到边际收益递减）。

---

## 13. 工作区残留（全部保留）

| 文件 | 说明 |
|---|---|
| `script/art/gpu_unit_anim.gd` | 第一轮 T03（`UnitRef.mm`）+ 本轮 T10（`ground_packed`） |
| `script/components/visual_component.gd` | 第一轮 T05（fallback 缓存）+ 本轮 T10（`_sa_ground` 改 packed、`_ground_samples`） |
| `script/components/move_component.gd` | 第一轮 T06（tuning 缓存）+ 本轮 T12（`_vis` 缓存 + `_on_unbind`） |
| `script/components/buff_component.gd` | 本轮 T16-EXP（空表快路 + 去掉 lambda / `values()` 分配） |
| `script/framework/entity_base.gd` | 本轮 T15（组件分发去掉 `is_instance_valid`） |
| `tools/_perf_ground_check.gd/.tscn` | 新增：T10 等价性探针（5425 样本逐项比对） |
| `tools/_perf_t16_probe.gd/.tscn` | 新增：T11/T14/T16 调用成本计价探针 |
| `tools/_perf_gpu_invariant.gd` | 新增 `bypass` 场景（T17） |
| `tools/_perf_bench.gd` | 上一轮 T01 扩展 + 本轮 `PERF_ONLY_N` 单档开关 |
| `docs/reports/PERF_TASKPACK_ROUND1_20261128.md` | 已按第二轮要求修正三处口径（T03 区间 / 探针项数 / 补窗口帧时间） |
