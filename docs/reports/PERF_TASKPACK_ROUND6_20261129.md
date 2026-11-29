# PVZ2 1000+ 单位性能攻坚 · 第六轮执行报告（2026-11-29）

> 任务包：`PERF_TASKPACK_ROUND6_CORRECTED_20261129`（T46–T55）。
> 工作区 `D:\godot\工程\pvz2同人gpu动画版`，开工 HEAD `936467ae3316110504ffa948d58bce3caf24d18b`（`main`），
> `git status --short` 132 条（R1–R5 全部改动保留）。**未做任何 Git 写操作。**
> 用户本轮已把 `tuning_all.gd` 的 `plantfood_carrier_chance` 改为 **0**，因此不再需要修正测试概率
> —— 本报告按此前提组织（K0 天然为 0 载体）。
> 标注：**实测** = 本机本次输出；**历史** = R1–R5；**推断** = 未直接测量。

---

## 0. 一页总览

| ID | 任务 | 状态 | 结论 |
|---|---|---|---|
| T46 | FX 结构与时间轴审计 | **`DONE`** | 20 节点 / **16 Sprite2D** / 1 AP / 2 动画（0.7s，非循环，step 0.033）/ **160 轨**（transform 32、modulate 32、visible 32、texture 32、z_index 32）/ **0 条 method 轨** / 6 纹理 / 0 材质 |
| T47 | FX 离线烘焙 | **`NOT RUN`（有理由）** | 生产载体概率 = 0 → 烘焙收益为 0；数据形状已由 T46 固定（与单位动画烘焙同构），实现路径写进审计报告 §6 |
| T48 | `GpuEffectBatch` | **`NOT RUN`（同上）** | 同上；不做"用正确性风险换 0 收益"的实现 |
| T49 | Zombie ShadowBatch | **`NO-GO`** | 原型可用：CanvasItem **304→160**，但 **draw call 不变**、帧时间差异落在噪声内（对照组"阴影全关"甚至更慢） |
| T50 | GPU 动画时钟（Shader Clock） | **`PARTIAL`** | 成本证据与两种编码方案、等价性判据已定；**未改 shader**（per-slot uniform 需要复制材质，成本未测；预算不足） |
| T51 | VisualBatch 正式化 | **`SHIP`** | 正确性 **45/45**；K0 真实帧 100 单位 −16%、1000 单位 tick **−13.03%**（4 轮逐轮配对稳定）；回归新增失败 0 → **`DEFAULT_ENABLED = true`** |
| T52 | 原生批处理内核 Spike | **`BLOCKED`** | 无 `godot-cpp`，项目非 .NET（只有机器上有 `dotnet`）；不把独立 C++ 控制台冒充 Godot 集成结果 |
| T53 | 分层基准 K0/K1/K2/K3 | **`PARTIAL`** | K0 完成（100 屏内 / 1000 屏外）；K1/K2/K3 `NOT RUN` —— 因为生产概率为 0，K1 的"生产期望密度"与 K0 重合 |
| T54 | 多规模扩展 | **`NOT RUN`** | 只测了 100 与 1000（K0 两档） |
| T55 | 回归与决策 | **`DONE`** | 6 套件 + 2 自检，**新增失败 0**；决策见 §6 |

**本轮唯一的正式变更**：`visual_batch.enabled` 默认 **false → true**（可一行回退）。
**本轮唯一被证伪的假设**：阴影合批（减少节点数 ≠ 减少 draw call ≠ 更快）。

---

## 1. 开工状态与环境

```
$ git rev-parse HEAD                    936467ae3316110504ffa948d58bce3caf24d18b
$ git branch --show-current             main
$ git status --short                    132 条（未清理、未暂存）
$ grep plantfood_carrier_chance script/data/tuning/tuning_all.gd
   102:  "plantfood_carrier_chance": 0,        # 用户本轮改动
```

| 项 | 值 |
|---|---|
| 引擎 / 渲染 | `4.7.stable.official.5b4e0cb0f` / `D3D12 12_0 - Forward+` |
| GPU / 窗口 | `AMD Radeon RX 6750 GRE 10GB` / `1280×720`、VSync 关、`max_fps = 0` |
| 物理 | 60Hz，`max_physics_steps_per_frame = 8` |
| 新增实验开关 | `ZombieShadowBatch.enabled`（默认 **false**）、`visual_batch.enabled`（本轮改为 **true**） |
| 工具链 | `dotnet` 存在；**无 `godot-cpp`**、项目无 `.csproj` → T52 `BLOCKED` |

---

## 2. T46 — FX 审计（`docs/reports/PLANT_FOOD_FX_AUDIT_R6.md`）

- 场景：`scenes/effects/plant_food_universal.tscn`，20 节点（3×Node2D、**16×Sprite2D**、1×AnimationPlayer）；
- 动画：`animation` / `animation2`，各 0.7s、**非循环**、step 0.033（30fps），共 **160 轨**：
  `:transform` 32、`:modulate` 32、`:visible` 32、`:texture` 32、`:z_index` 32；
- **`TYPE_METHOD` = 0** → 纯视觉数据，没有任何必须留在 CPU 的事件语义；
- 6 张不同尺寸纹理、0 材质、z 从 -4095 到 3；
- 逐轨 JSON：`docs/reports/PLANT_FOOD_FX_TRACKS_R6.json`（160 条）。
- 生产概率已为 **0**：schema 仍写 0.25，运行时以 `tuning_all.gd` 的 0 为准；
  R5 的 `262/1000` 是 p≈0.25 时的一次抽样，**不是固定期望值**。

---

## 3. T47 / T48 — 为什么本轮不做（`NOT RUN`，非 `NO-GO`）

1. **生产密度 = 0**：正常游戏不会再生成载体，烘焙资产的运行时收益是 0 而不是"小"。
2. 本轮把有限预算投给了**对所有单位生效**的两项（T51 正式化、T49 原型），它们有真实收益/真实结论。
3. 正确性成本不低：6 张不同尺寸纹理（要么离线拼 atlas，要么 6 个批）、`:texture` 是离散切换轨，
   而收益在 p=0 时为 0 —— 属于"拿正确性风险换 0 收益"。
4. **实现路径已固定**（审计报告 §6）：16 部件 × 21 帧 × (transform, modulate, visible, texture, z)
   与 `GpuUnitAnim._anim_image()` 的"每部件每帧 3–4 texel"同构，可直接复用现有烘焙器；
   每实例只需 `anim_time`（无方法轨、非循环 → shader 里 `min(f, count-1)`）。
   一旦载体概率恢复，这条路径可以立刻接上。

---

## 4. T49 — ShadowBatch：`NO-GO`

（详见 `docs/reports/ZOMBIE_SHADOW_BATCH_R6.md`）

| 负载 | M0 原路径 | M2 批次 | M6 阴影全关（上限） |
|---|---:|---:|---:|
| 100 僵尸屏内（帧 avg） | 3.60 ms | 3.14 ms | **3.32 ms** |
| 1000 僵尸屏外（帧 avg） | 391.78 ms | 387.55 ms | 392.76 ms |

计数：CanvasItem **304 → 160**；**draw call 137 → 137（不变）**；节点 +1。

判据：完全对照（M6）并没有更快，M0 自身极差 32% → 差异在噪声内。
结论：Godot 的 2D 渲染器本来就把这些小精灵合批了，**减少节点数不减少提交批次**，
阴影的真实成本在填充率而不在节点数。代码保留、默认关闭。

---

## 5. T50 / T52 / T53 / T54

### T50 Shader Clock：`PARTIAL`（未改 shader）

- **成本证据（R4 T29 实测）**：`push()` 的帧号换算段 0.961µs/单位（含 0.33µs 计时下限），
  1000 单位 ≈ **0.96 ms/tick**；`typed_frames` 已吃掉其中一部分（整 tick −4.35%，R5）。
- **两种编码方案（按任务包要求都列出）**：
  - **A. per-slot uniform**：`(start, count, fps, loop)` 升为槽位 uniform，实例只传 `anim_time`。
    障碍：本项目**每个 gpu_data 只有一份 ShaderMaterial**（`type_shared` 进程级缓存），
    同类型不同状态动画的槽位会串写同一份 uniform → 必须**按槽复制材质**；
    复制后的材质/参数切换成本本轮**没有实测**，因此不能宣称 A 更优。
  - **B. per-instance**：`custom.r = anim_time`，`custom.gba = tint`，
    另用 `MultiMesh.set_instance_color` 传 `(start, count, fps, loopFlag)`。
    不需要复制材质，但 `set_instance_color` 的 half 精度对 `start`（≤ ~230）安全、需要验证。
- **语义保持清单**：loop / non-loop（die 停在末帧）、start/count/fps、pause、speed_scale、
  全局 clock、换动画/attach/detach/换槽、method track 与 finished 回调仍在 CPU 原时点。
- **未做的原因**：改 shader 会动到**所有单位**的画面契约，而本轮剩余预算不足以完成
  "方案 A/B 双实现 + 逐实例帧号等价 + 整 tick A/B"这一整组；按任务包"收益低于噪声或成本不明则 NO-GO/
  不宣称"的规矩，本轮**不提交半成品 shader**，只交付成本证据、方案与判据。
- 下一步最小实验：先只做**方案 B**（不动材质共享），用 1000 个单位按不同相位导出 CPU 参考帧号，
  在 shader 里把计算出的帧号写进一个 debug 通道回读比对，再做整 tick A/B。

### T52 原生内核：`BLOCKED`

- 检查结果：机器有 `dotnet`（`/c/Program Files/dotnet/dotnet`），但
  **项目没有 `.csproj`**、**没有 `godot-cpp`**；
- 任务包禁止把主项目改成 .NET、禁止升级引擎；GDExtension 需要 godot-cpp 与 SCons 工具链（均缺失）；
- 不做"独立 C++ 控制台程序冒充 Godot 集成结果"。
- 缺失清单：`godot-cpp`（对应 4.7 分支）、`scons`、C++ 编译器；准备好后可直接复用本轮的
  `StageProbe` 分段数据选定的热子阶段（Move 的速率链 + 位置写入）做 Spike。

### T53 分层基准：`PARTIAL`

- **K0 完成**（载体固定 0）：
  - `k0_100_visible`（100 僵尸屏内 + 45 植物，**用户真实规模**）：真实帧 M0 2.66ms → M4 2.24ms；
  - `k0_1000_queued`（1000 僵尸）：手动 tick M0 44.408 → M4 38.623（−13.03%）。
- **K1（FX 密度扫描）`NOT RUN`**：生产概率为 0，`100×0 = 0`、`1000×0 = 0`，
  K1 的"生产期望密度"档与 K0 完全重合；其余 5%/10%/50%/100% 档只能测"一个当前产品里不存在的效果"，
  而 T47/T48 未实现，扫描没有可比较的新路径。**如实记 `NOT RUN`，不编数据。**
- **K2（确定性复合）`NOT RUN`**：mixed 负载在 R5 只跑出 basic/cone/bucket 三类（读报/巨人的 id 在本项目里
  不是那两个字符串，生成返回 null）。补 manifest 前需要先确认可用 id 清单。
- **K3（随机波动）`NOT RUN`**：载体概率为 0 → 20 个种子的载体数恒为 0，波动研究无意义。

### T54 多规模：`NOT RUN`

只做了 100 / 1000 两档（K0）。300/500/1200/1500 未测，不做外推。

---

## 6. T51 — VisualBatch 正式化：`SHIP`（本轮唯一的默认值变更）

（详见 `docs/reports/VISUAL_BATCH_SHIP_GATE_R6.md`）

- **正确性 45/45**（新增：Buff 到期 30 tick 逐 tick 配对、击退 20 tick、walk→eat→walk）。
- **性能**：
  - 100 僵尸屏内（真实帧）：2.66 → **2.24 ms**（−16%，p50 2.77 → 2.01）；
  - 1000 僵尸：tick 44.408 → **38.623**（**−13.03%**，4 轮逐轮配对：M0 44.27–44.50 / M4 38.17–39.13）；
  - 多负载（R5）：true idle −19.9%、eating −16.5%、mixed −17.6%。
- **回归（批次默认开启状态下执行）**：armor 26/26、newspaper 27/27、flag 13/13、events 20/20、
  smoke 11/13（基线）、gargantuar 49/59（基线）、roster 20/20、batch test 45/45 —— **新增失败 0**。
- **改动**：`ZombieVisualBatch.DEFAULT_ENABLED = true`；并修掉一个潜在缺陷 ——
  `BattleContext.reset()` 原来硬编码 `set_enabled(false)`，会让重开一局后批次静默失效，
  现在恢复 `DEFAULT_ENABLED`。
- **回退**：改一行 `DEFAULT_ENABLED = false`，或运行时 `set_enabled(false)`。

---

## 7. 决策表

| 项 | 决策 | 代码路径 | 默认值 | 正确性证据 | 整 tick / 真实帧 | 回退 |
|---|---|---|---|---|---|---|
| VisualBatch | **`SHIP`** | `zombie_visual_batch.gd` + `VisualComponent.tick_batched` | **开** | 45/45 | −13.03% / −16% | 改 `DEFAULT_ENABLED` |
| ShadowBatch | **`NO-GO`** | `script/art/zombie_shadow_batch.gd` | 关 | 计数级（CanvasItem 304→160），无逐实例画面比对 | 噪声内 | 保持关 |
| `typed_frames` | `EXPERIMENTAL` | `GpuUnitAnim.use_typed_frames` | 关 | R4 逐实例一致 | −4.35%（<5% 门槛） | 保持关 |
| Shader Clock | `PARTIAL` | 未实现 | — | — | 成本证据 0.96µs/单位 | — |
| FX 烘焙 / 批 | `NOT RUN` | 未实现 | — | — | 生产密度 0 | — |
| Native Spike | `BLOCKED` | 未实现 | — | — | — | — |
| `board_cache`（R5） | `NO-GO` | `MoveComponent.board_cache` | 关 | 逐位等值 | ≈0.2ms（噪声） | 保持关 |

---

## 8. 回归（T55）

| 套件 | 本次 | 退出码 | 基线 |
|---|---|---:|---|
| `armor_flag_test` | **26/26** | 0 | 一致 |
| `newspaper_test` | **27/27** | 0 | 一致 |
| `flag_zombie_test` | **13/13** | 0 | 一致 |
| `level_event_test` | **20/20** | 0 | 一致 |
| `smoke_test` | 11/13 | 1 | 同基线两条 `BASELINE-RED` |
| `gargantuar_state_test` | 49/59 | 1 | 同基线 10 项 `BASELINE-RED` |
| `_perf_r3_roster_check` | **20/20** | 0 | 一致 |
| `_perf_r4_batch_test` | **45/45** | 0 | R5 37/37 → 本轮 +8 条 |

**新增失败 = 0。** `NOT RUN`：`validate` / `check` / `import` / `sun` / `flow` / `data_catalog` / `stage` / `console`
（未触碰数据包、关卡 JSON、UI、导入设置）。

---

## 9. 目标差距（60Hz 逻辑 / 120Hz 渲染）

| 目标 | 现状（K0） | 差距 |
|---|---|---|
| 1000 单位单 tick p95 ≤ 16.67ms | 38.62 ms（VisualBatch 开） | **2.3 倍** |
| 120Hz 渲染帧 p95 ≤ 8.33ms | 100 单位 2.24 ms；1000 单位 ≈ 8×tick ≈ 310ms | 100 单位已达标；1000 单位被逻辑 tick 的 8 步补偿拖死 |

**结论**：在 100 单位规模，渲染与模拟都已远优于 120Hz 门槛；
瓶颈**只剩 1000 单位档的单 tick 成本**（38.6ms），而它 100% 是 GDScript 逐单位工作。
T52（原生内核）被工具链挡住的正是这条唯一的增长路径。

---

## 10. 新增 / 修改文件

| 文件 | 性质 |
|---|---|
| `tools/_perf_r6_fx_audit.gd/.tscn` | 新增：T46 FX 结构与逐轨审计（写 JSON） |
| `docs/reports/PLANT_FOOD_FX_TRACKS_R6.json` | 新增：160 条逐轨清单 |
| `docs/reports/PLANT_FOOD_FX_AUDIT_R6.md` | 新增：T46 报告 + T47/T48 实现路径 |
| `script/art/zombie_shadow_batch.gd` | 新增：T49 阴影批次原型（默认关） |
| `tools/_perf_r6_shadow.gd/.tscn` | 新增：T49 A/B（100 屏内 / 1000 屏外） |
| `docs/reports/ZOMBIE_SHADOW_BATCH_R6.md` | 新增：T49 报告（NO-GO） |
| `script/battle/zombie_visual_batch.gd` | 改：`DEFAULT_ENABLED = true`（T51 SHIP） |
| `script/battle/battle_context.gd` | 改：`reset()` 恢复 `DEFAULT_ENABLED`；创建 `shadow_batch` + 每 tick 同步（默认关时零成本） |
| `script/components/visual_component.gd` | 改：`_ensure_shadow_batch()` / `_exit_tree_shadow()`（T49，默认关） |
| `tools/_perf_r4_batch_test.gd` | 改：+3 组用例（Buff 到期 / 击退 / walk→eat→walk），45/45 |
| `tools/_perf_r6_k0.gd/.tscn` | 新增：K0 核心基准 + 真实帧 A/B |
| `docs/reports/VISUAL_BATCH_SHIP_GATE_R6.md` | 新增：T51 ship gate |

---

## 11. 下一轮最值得做的 3 项

1. **解除 T52 的阻塞**：准备 `godot-cpp` + SCons，做"Move 速率链 + 位置写入"的单次跨边界批处理 Spike。
   这是唯一能触及 16.67ms 门槛的路径（GDScript 侧已被 R3–R6 反复证明只剩个位数百分比）。
2. **Shader Clock 方案 B**（不动材质共享）：0.96µs/单位 ≈ 1ms/1000，且与 `typed_frames` 互补；
   必须先做"逐实例帧号等价"harness，再谈整 tick 收益。
3. **1000 单位档的真实帧**：现在只能给"8×tick"的推断值。建议在 K0 里加一次 10 秒长窗采样，
   把"逻辑 tick 8 步补偿"这个事实在报告里变成可复核的曲线（R4 已有方法，只是没在 VisualBatch 开启后重测）。
