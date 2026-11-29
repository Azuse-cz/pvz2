# GPU 动画 CPU 热路径 · G60–G66 执行报告（2026-11-28）

> 任务包：`pvz2_gpu_anim_hotpath_pack`。连续执行 G60 → G66。
> 工作区：`D:\godot\工程\pvz2同人gpu动画版`，HEAD `936467ae3316110504ffa948d58bce3caf24d18b`（`main`）。
> **Git 写操作 = NONE**（无 add/commit/push/stash/branch/tag/reset/clean/checkout）。
> 基线：T40/T49 的 `level_1` 压力场（45 株向日葵 + N 只 `zombie_basic`，全部行走、0 啃食），
> 当前 1000 档 bare tick = **36.007 ms**（7 次重建，`docs/reports/PERF_DISPATCH_T43_T50_20261128.md`）。

## 0. 结论：**PARTIAL GO**

| 项 | 结论 | 处置 |
|---|---|---|
| G60 本地审计 | `DONE` | 见 §1 |
| G61 统一帧号（复用 `_sa_tick` 已算的帧） | `KEEP` | 生产默认；等价性 125,345 次 push 0 不一致 |
| G62 shader 时钟原型 | **`NO-GO` / 未实现** | 白名单为空；可移除上限仅 **0.636 ms/tick（1.8%）**，低于 5% 门槛 |
| G63 transform 脏写 | **`NO-GO`，已回退** | 1000 档 **+0.66%**（100 档 −6.24%），动态单位比较成本 > setter 成本 |
| G64 AP/GPU 双路径 | **`NO-GO`** | 读报僵尸全部状态都带 Ground，关闭 AP 会破坏根运动；且不在官方压力负载里 |
| G65 A/B 与语义 | `PASS` | 无新增测试失败（§5） |
| G66 收敛 | `DONE` | 只留 G61；其余实验代码已精确删除 |

---

## 1. G60 — 本地事实与分类

### 1.1 代码路径（实测）

`VisualComponent.tick()`：

```
_sa_tick(delta)                         # 仅 standalone：_sa_time += delta×_current_speed()
                                        #   frame = int(_sa_time × fps)   ← 第 1 次换算
                                        #   事件帧 / _sa_ground[frame] 地面采样 / 完成回调
_tick_gpu(delta, skip_ap=_sa, advance_time=not _sa)
   └ push(visual, anim, t=_sa_time, tint, dirty)   # ← 旧代码在这里再算 int(anim_time×fps)
        ├ set_instance_transform_2d()               # 每单位每 tick 必写
        └ frame/tint 变化才 set_instance_custom_data()
```

### 1.2 负载分类（代码 + 烘焙数据 + 运行计数）

| 单位 | 烘焙数据 | 运行路径 | AP 是否存活 | 每 tick 调用 |
|---|---|---|---|---|
| `zombie_basic`（1000 只） | `standalone: true`，4 状态，walk/eat/idle 循环、die 一次性 | `_sa` 自驱，美术树/AP 已删 | 否 | `_sa_tick` + `_tick_gpu` + `push` |
| 向日葵（45 株） | `standalone: false`，6 状态 | **预制体没有主 AnimationPlayer** → `_can_self_drive()` 成立 → 也是 `_sa` 自驱 | 否 | 同上 |
| 读报僵尸（不在本压力负载） | `standalone: false`，7 状态 | 非 `_sa`：AP + GPU 同时工作 | 是 | AP 采样 + push |

实测写入计数（1000 僵尸 + 45 植物，120 tick）：

```
xf=125,343   custom=121,131   frame_calcs=125,343
```

→ **所有 1045 个单位每 tick 各 push 一次**；custom 写入 96.6%（帧号每 tick 都在变）。

### 1.3 烘焙数据（决定能否 shader 化的硬条件）

| 单位 | 状态数 | 带 Ground 的状态 | methods |
|---|---:|---|---|
| sunflower | 6 | **6/6**（idle 也有 60 个样本） | 仅 `special` 1 条 |
| zombie_tutorial | 4 | 4/4（walk 90） | 0 |
| zombie_modern_newspaper | 7 | 7/7（walk 90） | 0 |

**结论：在 `level_1` 负载里，没有任何"纯视觉效果状态"同时满足"无 Ground / 无 methods / 无一次性回调"**；
僵尸 walk 必须保留 CPU 帧（Ground→Move 根运动），植物 idle 虽无 Move 消费 Ground，但它本身也只是 45 个单位。

本地与远程描述一致；无差异需要处理。

---

## 2. G61 — 统一帧号（保留）

### 2.1 改动

- `VisualComponent._sa_tick()` 把本 tick 的 `frame` 存进 `_sa_frame`；
- `_tick_gpu()` 在 `_sa` 路径把 `_sa_frame` 作为 `frame_hint` 传给 `GpuUnitAnim.push()`；
- `push(..., frame_hint = -1)`：`frame_hint >= 0` 时直接用它，否则按 `anim_time` 现算
  （非 standalone / 预览 / 死亡 tween 保持旧行为）。
- 绝对帧定义不变：`push` 仍然负责 `start + (posf % count)` / 非循环 clamp；hint 只提供 `posf`。

### 2.2 等价性（必须为 0）

在 `push` 内部同一瞬间比较 hint 与"按时间重算"（不受状态机在 push 之后重置 `_sa_time` 的影响）：

```
push 次数=125,345   未复用帧号的换算次数=0   hint/重算不一致=0 -> PASS
```

> 曾先用外部断言（读取 tick 之后的 `_sa_time` 重算）得到 5/62,700 不一致；
> 定位为**断言时机错误**（`_sa_start` 在 push 之后重置了时间），不是帧号错误。已改为 push 内同瞬间比较。

### 2.3 独立 A/B（7 次重建、模式轮换、探针关闭）

| 档 | base avg / p50 / std | frame_hint avg / p50 / std | Δavg |
|---:|---|---|---:|
| 100 | 4.230 / 4.246 / 0.210 | 3.955 / 3.911 / 0.153 | −6.49% |
| 300 | 11.584 / 11.520 / 0.448 | 11.196 / 11.172 / 0.133 | −3.35% |
| 500 | 18.819 / 18.706 / 0.273 | 18.646 / 18.557 / 0.255 | −0.92% |
| 1000 | 36.762 / 36.724 / 0.285 | 36.680 / 36.674 / 0.216 | **−0.22%** |

判定：1000 档收益在噪声内（条文允许"确定的重复工作消除、无可测收益也可保留，但不得引入显著成本"）。
100/300 的 −6.5%/−3.4% 与"每单位只省一次 int 换算"不成比例，判为运行漂移，**不作为收益宣称**。

---

## 3. G62 — shader 时钟：NO-GO（未实现）

按任务包给出的六条准入条件逐条核对 `level_1` 实际使用的状态：

| 条件 | 结果 |
|---|---|
| 烘焙数据包含该状态 | 满足 |
| 稳定循环 | 满足（walk/idle） |
| 无 method event | 僵尸/植物 idle 满足；植物 special 不满足 |
| 无 Ground 根运动轨道 | **不满足：所有状态都有 ground 样本**（僵尸 walk 必须由 Move 消费） |
| 不依赖 AP 结束回调 | 僵尸 idle/walk 满足 |
| 每单位速率可由少量参数表达 / 暂停倍速正确 | 需要新增"全局时间 uniform + 每实例 (a,b,count,start)"并处理重锚 |

**白名单 = ∅（僵尸）**。唯一可考虑的是"向日葵 idle（无 Move 消费 Ground）"，其收益上限可精确测量：

```
[45 株向日葵单独]  bare = 0.706 ms/tick
  visual 14.124 µs/次 × 45 = 0.636 ms/tick（占 90%）
```

即：**把 45 株植物整个 Visual tick 全部搬到 GPU，最多省 0.636 ms/tick = 1000 档的 1.8%**（5% 门槛未达）。
而实现它需要把 `INSTANCE_CUSTOM.yzw`（当前 tint）迁到 `INSTANCE_COLOR` 并新增全局时间 uniform，
影响所有单位/所有 tint 通路 —— 风险与 1.8% 的上限不成比例。

**决定：不实现**，保留现有 CPU 时钟。若未来把"纯视觉循环"扩展到僵尸（例如允许 GPU 侧只算画面帧、
Move 仍读 CPU 采样帧），仍需先解决"双时钟"约束，本轮不做。

---

## 4. G63 — transform 脏写：NO-GO（已回退）

实现过（`use_transform_dirty` + `UnitRef` 缓存 xf 的位置/缩放 + 三处失效点），7 次重建 A/B：

| 档 | base | xf_dirty | Δ |
|---:|---:|---:|---:|
| 100 | 4.230 | 3.966 | −6.24% |
| 300 | 11.584 | 11.269 | −2.72% |
| 500 | 18.819 | 18.596 | −1.18% |
| 1000 | 36.762 | 37.003 | **+0.66%** |

写次数：`xf 125,352 → 116,616`/120 tick，即每 tick 只省 **73 次**（45 株植物 + 少量静止单位）。
与本项目第一轮结论一致（移动单位脏检查 +10~18%）。按 G63 自身规则"动态单位脏检查成本超过 setter 收益 → 完整回退"，
**代码已删除**（`use_transform_dirty`、`UnitRef.xf_*`、三处失效点全部移除）。

---

## 5. G64 — AnimationPlayer / GPU 双路径：NO-GO

- 读报僵尸 `Visual` 成本 **36.9 µs/次** vs 普通僵尸 **15.9 µs/次**（T42，300 只同型、3 次重建）：
  差在 **AP 仍在逐帧采样整棵 Sprite 树**（隐藏但仍在写属性），不是部件数。
- 但它的 7 个状态**全部带 Ground 样本**（walk/walk_newspaper 各 90），`_gpu_can_skip_ap()` 因此拒绝跳过 AP；
  跳过就必须自己驱动根运动（`_gpu_ground_step()` 存在，但只用于 `_sa` 路径），属于"改动根运动归属"的高风险改动。
- 且读报僵尸**不在 `level_1` 压力负载**里（负载只用 `zombie_basic`），端到端收益为 0。

按 G64 的准入条件（"GPU bake 已完整覆盖且没有 Ground/回调依赖"）→ **不满足，维持现状**。
若未来要救这一类单位，正确方向是推进"剩余单位切 standalone / 删 AP"（PROJECT_STATE §7 的 GPU 覆盖任务），不是逐状态关 AP。

---

## 6. G65 — 语义回归与真实帧时间

### 6.1 测试（与基线逐项一致，新增失败 0）

| 套件 | 本轮 | 退出码 | 对照 |
|---|---|---:|---|
| `smoke` | 11/13 | 1 | 同基线两条（`植物开火 0 发`、`投射物走对象池`） |
| `newspaper` | 27/27 | 0 | 一致（狂暴 ×4 / 步幅重标定 / 断臂） |
| `sun_flow` | 35/40 | 1 | 同基线（F4 档位 5 条，TD-015） |
| `armor` | 26/26 | 0 | 一致 |

语义覆盖：standalone（全部负载单位）与 non-standalone（读报，未改）；loop/one-shot（`_sa_tick` 未改）；
method events（special 1 条，未改）；Ground 根运动（`_sa_ground` 未改）；暂停/倍速（`_current_speed` 未改）；
tint/chill/flash（未改）；attach/detach/尾交换/扩容（`_attach_slot` 语义未改）；预览（hint=-1 路径）。

### 6.2 10 秒窗口（最终代码）

| 负载 | avg | p50 | p95 | fps | 结束时植物 |
|---|---:|---:|---:|---:|---:|
| +300 | 60.26 ms | 49.15 | 106.08 | 17 | 33 |
| +500 | 191.76 ms | 191.58 | 214.72 | 5 | 35 |
| +1000 | **360.03 ms** | 359.58 | 385.76 | **3** | 40 |

窗口内僵尸走进草坪开始啃食（植物 45→33/35/40），与上一轮同条件（71.20 / 189.82 / 355.00）属同一量级波动；
**帧率没有量级变化**，结论仍以 bare tick 为准。

---

## 7. G66 — 最终边界与热点

### 7.1 CPU 每 tick 仍要做的事（每个 GPU 单位）

1. `_sa_tick`：推进 `_sa_time`（`delta × _current_speed()`，含 clock/buff/walk_scale）、
   循环回绕、事件游标比较、按帧写 `GpuRootMotion.position`（僵尸 walk 必需）；
2. `_tick_gpu`：状态可用性缓存、attach/detach、变体脏标记；
3. `push`：一次 `set_instance_transform_2d`（**每单位每 tick 必写**）+ 帧号/tint 变化时的 custom 写入；
4. `VisualComponent.tick` 末尾的 tint 计算（`is_chilled` + modulate 比较）。

### 7.2 直接回答问题

1. **能否完全不做逐单位视觉时钟的单位？** 当前负载里 **0 个**（所有状态带 Ground）。
2. **必须 CPU 驱动的**：全部 1045 个单位（僵尸 walk 的 Ground、植物的 `_sa_ground`/special 事件）。
3. **是否存在 AP 与 GPU 同时无效工作的状态？** 读报僵尸 7 个状态都是 AP+GPU 同时工作，但 AP 的 Ground 仍被 Move 消费，
   不属于"无效"；真正可省需要 state-level 根运动重构（未做）。
4. **1000 档本轮改善**：G61 单独 −0.22%（噪声内，≈0.08 ms）；其余实验已回退。
5. **距 120 FPS**：目标 tick/frame 预算 8.33 ms；当前 36.007 ms → 仍差 **4.3 倍**（60Hz 预算 16.7 ms 则差 2.2 倍）。
6. **下一步**：本轮证明"GPU 动画的 CPU 提交侧"已接近下限（push 只写一次 transform，custom 已按变化写，
   帧号已复用）。剩余主体仍是 `visual 17.5 ms + move 10.3 ms + 状态机 8.5 ms`；
   真正有量级空间的是**把剩余单位切 standalone/GPU 覆盖**（读报 36.9µs→~17µs）与 Move/StateChart 的调用数，
   不是继续抠 push。

### 7.3 最终改动文件

| 文件 | 改动 |
|---|---|
| `script/art/gpu_unit_anim.gd` | `push(..., frame_hint)` 参数；`use_frame_hint` A/B 开关；`count_writes` 诊断计数（默认关） |
| `script/components/visual_component.gd` | `_sa_frame` 记录 + 在 `_sa` 路径传 hint |
| `tools/_perf_gpu_hotpath_ab.gd/.tscn` | 新增探针：G61 A/B、帧号等价性、写入次数诊断 |
| 本报告 | — |

**已回退**：G63 脏写（开关/字段/失效点全删）。**未实现**：G62 shader 时钟。**未改**：G64 相关路径。
