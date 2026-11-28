# GPU / 1000 单位性能任务包 · 第一轮执行报告（2026-11-28）

> 任务包来源：`D:/pvz2_gpu_perf_taskpack.zip`（T00–T09）
> 执行者：单 Agent 串行（T01/T02 先测量 → T03/T04 串行改同一文件 → T05/T06 → T09）
> 工作区：`D:\godot\工程\pvz2同人gpu动画版`，HEAD `cf399fdc85249a96b81b716d60897c73b19fe90a`（`main`）
> **未做任何 Git 写操作**（无 add / commit / stash / checkout / reset / clean / 分支切换）。

---

## 0. 一页总览

| ID | 任务 | 状态 | 生产文件 | 结论一句话 |
|---|---|---|---|---|
| T00 | 基线审计与工作区保护 | `DONE`（只读） | — | HEAD/工作区/探针清点完成，保留上一轮 4 个文档改动 + 3 个未跟踪实验文件 |
| T01 | 1000 单位性能拆解 | `DONE` | `tools/_perf_bench.gd`（上一轮已扩展，本轮直接复用） | 成本线性：43µs/僵尸；1000 僵尸 41.9–42.4 ms/tick，实测 3 fps |
| T02 | `MultiMesh.buffer` A/B | `EXPERIMENT_ONLY` / `NOT_WORTH_DOING` | `tools/_perf_buffer_probe.gd`（新建，已修一处崩溃 bug） | 真实分槽拓扑下 buffer 比 Setter **慢 5.1–25.7 倍**，不进正式代码 |
| T03 | `UnitRef.mm` 强类型引用 | `IMPLEMENTED_AND_MEASURED` | `script/art/gpu_unit_anim.gd` | push µbench：单独 T03 −7.6%~−12.4%（按模式）；T03+T05+T06 合计 −5.5%~−10.6%。整 tick 合计 −3.3%~−6.4% |
| T04 | Transform 脏检查 | `IMPLEMENTED_NO_GAIN` → **已回退** | `script/art/gpu_unit_anim.gd` | 移动单位 push **+16%**，静止只省 ~0.1µs/单位 → 净负，按 T04 自身验收口径回退 |
| T05 | GPU fallback 状态缓存 | `IMPLEMENTED_NO_GAIN`（本负载） | `script/components/visual_component.gd` | 本负载下兜底分支不触发；改动自包含、零风险，保留 |
| T06 | Move tuning 缓存 | `IMPLEMENTED`（收益在噪声内） | `script/components/move_component.gd` | 先审计确认调参表战斗内不可变，再缓存；量级约 0.6%，不可单独归因 |
| T07 | 热路径生命周期审计 | `DONE`（只读） | — | 4 条「可删的防御检查」+ 1 条**索引不同步缺口**（`_sweep_dead` 只清半边） |
| T08 | 逻辑热点地图 | `DONE`（只读） | — | 非视觉组件占 55%、状态机 17.4%、动画时钟 11.9%、push 11.8%；主因是每单位 GDScript 分发 |
| T09 | 集成验收 | `DONE` | 同上 | 新增程序化不变量探针（末次 `checks=2905`，随场上单位数浮动）全过；相关套件与基线逐项一致，无新增回归 |

**最终保留的生产改动**：3 个文件，+43 / −7 行（T03 + T05 + T06）。

---

## 1. 环境与口径

| 项 | 值 |
|---|---|
| 引擎 | `4.7.stable.official.5b4e0cb0f` |
| 渲染 | `D3D12 12_0 - Forward+` |
| GPU | `AMD Radeon RX 6750 GRE 10GB` |
| 窗口 / vsync / max_fps | `1280×720` / off / `0` |
| 负载 | `level_1` 的 `pre_plants`（45 株向日葵）+ 普通僵尸 100/300/500/1000，全部停在草坪外排队 |
| 每档 | 重建场景；`T01` 扩展套件每档 **5 次重复**，报 avg/p50/std/min/max |
| 命令 | `PERF_SCALE=1 PERF_TIERS_ONLY=1 PERF_T01=1 Godot_v4.7-stable_win64_console.exe --path . res://tools/_perf_bench.tscn` |

测量纪律：分段（`PerfProbe`）只用于**占比**，绝对值一律看关掉分段的 bare tick；帧时间与 tick 成本分开记；headless 数字不当 FPS。

---

## 2. T00 — 基线审计（只读）

| 项 | 实测（2026-11-28 10:24） |
|---|---|
| `git rev-parse HEAD` | `cf399fdc85249a96b81b716d60897c73b19fe90a` |
| `git branch --show-current` | `main` |
| 工作区已有改动（**全部保留**） | `M AGENTS.md`、`M docs/AI_MEMORY.md`、`M docs/AI_SKILL_INTEGRATION.md`、`M docs/reports/ENVIRONMENT_MEMORY_DOCS_CLOSEOUT_20261127.md`、`M tools/_perf_bench.gd` |
| 未跟踪（**全部保留**） | `docs/reports/PERF_TASKPACK_BASELINE_AUDIT_20261127.md`、`tools/_perf_buffer_probe.gd`、`tools/_perf_buffer_probe.tscn` |
| 生产代码改动 | 0（`script/` 干净）→ 上一轮基线数值对本轮仍可比 |

发现：上一轮（11-27 23:45）已完成 T00 并按 T01/T02 写好了探针，但**没有留下 T01/T02 的结果**；`tools/_perf_buffer_probe.gd` 从未成功跑过（见 T02）。

---

## 3. T01 — 1000 单位性能拆解

### 3.1 单 tick 成本（bare，5 次重复均值 / p50 / std）

| 档位 | 基线 run1（10:26） | 基线 run2（11:16 复跑） | 帧时间（run1） | fps |
|---:|---:|---:|---:|---:|
| 45 植物 | 0.86 | — | 0.71 ms | 1408 |
| +100 | 4.536 / 4.534 / 0.112 | 4.440 / 4.394 / 0.130 | 2.79 ms | 358 |
| +300 | 13.600 / 13.911 / 0.509 | 12.711 / 12.626 / 0.206 | 56.62 ms | 18 |
| +500 | 21.481 / 21.660 / 0.388 | 21.317 / 21.148 / 0.296 | 196.84 ms | 5 |
| +1000 | 41.894 / 41.721 / 0.516 | 42.405 / 41.884 / 0.794 | 391.58 ms | 3 |

> 同样代码两次跑，300 档差 6.5%、1000 档差 1.2%。**跨运行噪声必须写进结论**：小于 ~2% 的整 tick 差异不足以归因。

### 3.2 分段占比（1000 档，probe 含式 50.216 ms；计时器自身 8.3 ms）

| 分段 | ms/tick | 占比 | 调用数 |
|---|---:|---:|---:|
| `zombie` | 46.781 | 93.2% | 1 |
| `ent 组件` | 36.834 | 73.4% | 1040 |
| `vis GPU` | 9.437 | 18.8% | 1040 |
| `ent _on_tick` | 8.760 | 17.4% | 1040 |
| `vis 动画时钟` | 5.960 | 11.9% | 1040 |
| `gpu push 合计` | 5.911 | 11.8% | 1040 |
| `ctx 僵尸深度排序` | 2.174 | 4.3% | 1 |
| `vis tint` | 1.834 | 3.7% | 1040 |
| `plant` | 1.093 | 2.2% | 1 |

线性度：100→300→500→1000 的 bare tick 为 4.5/13.6/21.5/41.9 ms，**≈43µs/僵尸**，没有超线性项（无 O(N²) 征兆）。

**负载健康度（必须记）**：4 档的 `plants=45→45`、`zombies` 等于档位、`moving=100%`、`eating=0` —— 全程是"排队推进"状态，没有因啃食/死亡改变构成。

### 3.3 push 四模式（1000 单位 / 155 槽，单位 µs/unit）

| 模式 | 基线 |
|---|---:|
| stationary（位置不变，帧号推进） | 3.130 |
| moving（每轮改世界坐标） | 5.229 |
| animation_only（位置固定，只换帧号） | 3.009 |
| static_all（全不变） | 2.922 |

> 旧 `_push_cost()` 固定位置，只代表 stationary；本轮已补齐 moving。**moving 比 stationary 贵 67%**，差额不是 MultiMesh 写入（见 T02：两次引擎调用合计仅 0.37µs/单位），而是 `host.global_position` setter 与 `Transform2D` 构造。

---

## 4. T02 — `MultiMesh.buffer` vs 逐实例 Setter

探针：`tools/_perf_buffer_probe.tscn`（新建，独立，不改正式路径）。**先修了一处必崩的 bug**：`_verify_correctness()` 里残留 `mm.get_parent()`（`MultiMesh` 不是 `Node`），首次运行 `SCRIPT ERROR` + `CORRECTNESS_CHECK=FAIL`；删掉该行后 `CORRECTNESS_CHECK=PASS`。

### 4.1 单槽（同槽 N 实例，30 轮均值，ratio = BufReuse / Setter，<1 表示 buffer 更快）

| N | all_moving | anim_only | static_all |
|---:|---:|---:|---:|
| 10 | 1.02× | 1.51× | 1.88× |
| 100 | 0.65× | 0.79× | 0.92× |
| 300 | 0.74× | 0.82× | 0.91× |
| 500 | 0.75× | 0.78× | 0.87× |
| 1000 | 0.75× | 0.74× | 1.00× |

### 4.2 真实分槽拓扑（45 植物 10 槽 + 僵尸 155 槽，capacity=128）

| 负载 | Setter | buffer | ratio |
|---|---:|---:|---:|
| 45+100 | 53.7 µs | 1382.2 µs（fill 32.6 / set 1349.6） | **25.7×** |
| 45+300 | 112.8 µs | 559.6 µs | **5.0×** |
| 45+500 | 161.9 µs | 904.3 µs | **5.6×** |
| 45+1000 | 319.8 µs | 1643.1 µs | **5.1×** |

**结论：`NOT_WORTH_DOING`**。buffer 只在"单个大槽"（N≥100 且槽数少）时赢；真实拓扑是 155 个 capacity=128 的槽里平均 6.7 个单位，整块提交等于每次上传 128×12 个 float，**17 倍浪费**。fill 很便宜（32.6µs），贵的是 `mm.buffer = b`（每槽约 8.2µs）。

附带事实（本轮最有用的一条）：混合 Setter 一档 145 单位只花 53.7µs = **0.37µs/单位**；而 `push()` 实测 5.7µs/单位 → **~93% 的 push 成本在 GDScript 侧，不在渲染 API**。

---

## 5. T03 — `UnitRef` 缓存 MultiMesh 引用（保留）

改动（`script/art/gpu_unit_anim.gd`，唯一写入者）：

- `UnitRef` 新增 `var mm: MultiMesh = null`；`_attach_slot()` 写入、`_detach_slot()` 清空。`mm == null` 即"未附着"。
- `push()` 不再 `u.slot.is_empty()` + `slot["mm"]` 两次字典操作，改读 `u.mm`。

生命周期覆盖：初次 attach（`_attach_slot` 内 `mm` 与 `idx` 同时写）、换槽（detach→attach）、尾交换（`_rewrite_instance` 仍用 `slot["mm"]`，非热路径）、扩容（`_ensure_capacity` 同样用 slot）、销毁（`_gpu_release` → `detach` → `_detach_slot` 清空）。

| 指标 | 基线 | T03 | Δ |
|---|---:|---:|---:|
| push 1000 stationary | 3.130 | 2.892 | −7.6% |
| push 1000 moving | 5.229 | 4.579 | −12.4% |
| push 1000 animation_only | 3.009 | 2.932 | −2.6% |
| push 1000 static_all | 2.922 | 2.723 | −6.8% |

---

## 6. T04 — Transform 脏检查（实测净负，已回退）

实现过（`last_pos` / `last_vs` / `xf_valid` + 三处失效点），实测：

| 指标（1000 单位） | T03 | T03+T04 | Δ |
|---|---:|---:|---:|
| push stationary（p50） | 2.876 | 2.850 | −0.9% |
| push static_all（p50） | 2.715 | 2.610 | −3.9% |
| push moving（p50） | 4.657 | 5.141 | **+10.4%** |
| push moving（avg） | 4.579 | 5.416 | **+18.3%** |

原因：写入路径上多了 3 次字段写（`last_pos` / `last_vs` / `xf_valid`），GDScript 属性写不免费；而本任务的负载是**1000 只全部在走**的僵尸，省下的只有 45 株静止植物 + 停下啃食的单位。

按 T04 自己的验收口径（"如果移动场景几乎没有收益、静止场景收益也很小，可以不保留"）→ **回退**，diff 已完全还原（`git diff script/art/gpu_unit_anim.gd` 只剩 T03）。

---

## 7. T05 — GPU fallback 状态缓存（保留，本负载无可测收益）

改动（`script/components/visual_component.gd`）：`idle` → `walk` → 无兜底 的三选一只确定一次（`_fallback_state`），稳态下不再每 tick 调两次 `has_state()`。

理由链：兜底结果只取决于该类型的 `states` 表，而类型数据是**进程级静态缓存**（`type_shared`）。`gpu_data` 与该表一一对应，`_gpu_data_resolved` 解析后不再变（与既有 `_state_ok` / `_type_data` 同一生命周期假设）。

**为什么本负载没有收益**：实测各僵尸类型的烘焙状态已覆盖状态机全部诉求（`zombie_tutorial`：`die/eat/idle/walk`；`zombie_modern_newspaper`：含 `walk_newspaper`/`idle_newspaper`；`gargantuar`：含 `fire`/`smash_left`/`stun`），兜底分支在压测里不进入。保留是因为它严格减少工作、行为等价（`idle`→`walk` 顺序不变，无兜底时仍走 detach），留给将来缺状态的单位。

---

## 8. T06 — MoveComponent 草坪外 tuning 缓存（保留，收益在噪声内）

先审计后实现（任务要求）：

1. `GameData.get_tuning()` 实现：`_ensure_loaded()` + 空检查后返回 `catalog.tuning`（`script/autoload/game_data.gd:272`）。
2. 写入点：只有 `GameData.reload()` 会重建 `catalog`；全仓 `reload()` 调用点仅 `_init` / `_ready` / 3 个测试（`tests/data_catalog_test.gd:27`、`level_event_test.gd:27`、`world_level_test.gd:30`）。
3. 因此**战斗期间调参表不可变**，无运行期改写入口 → 可以缓存。
4. 实现：首次读到后写入 `_off_lawn_boost_cached`，注释里写明"若将来出现战斗内热重载，必须在 reload 处清这里"。

代价/收益：每次省 2 次脚本调用 + 2 次属性读；1000 只草坪外僵尸约 0.2–0.4 ms/tick（≈0.5–1%），**落在跨运行噪声内，不可单独归因**。

---

## 9. T07 — 热路径生命周期审计（只读，未改代码）

| # | 位置 | 可依赖的不变量 | 结论 |
|---|---|---|---|
| 1 | `gpu_unit_anim.gd:180` `push()` 的 `visual == null / is_instance_valid / host == null` | 调用者只有 `VisualComponent._tick_gpu`（`self`，随宿主 tick）与 `_sa_death_step`；`_gpu_release` 在 `_on_unbind` / `_exit_tree` 兜底 | 可删，省 ~0.2µs/单位；**本轮不动**，风险是"宿主已 free 但仍被外部 push"（目前无此调用者） |
| 2 | `framework/entity_base.gd:134` 组件循环的 `c != null and is_instance_valid(c) and c.enabled` | `_add_component` 是唯一注册入口，`mark_removed` 只置 `enabled=false` 不摘数组 | 可删 1 次空判，5 组件 × 1000 单位 ≈ 1ms/tick 上限；需先证明没有裸 `queue_free()` 组件的路径 |
| 3 | `gpu_unit_anim.gd:353` `_sweep_dead()` **只清 `_units`，不清 `slot["units"]`** | 依赖"所有销毁都走 `_exit_tree` → detach" | **不建议删**，反而是缺口：一旦某单位绕过 detach 被释放，槽数组留下失效对象且仍计入 `visible_instance_count` → 幽灵实例。建议后续让 `_sweep_dead` 同时做尾交换清理 |
| 4 | `move_component.gd:94` `_vis()` 每次 3–4 次调用都做 `is_instance_valid` | 组件与 host 同生命周期 | 可在 `start()` 缓存一次引用；每 tick 省 3–4 次调用（见 T08 P1） |
| 5 | `move_component.gd:123` `_ground_node` 的 `is_instance_valid` | `_setup_ground` 是唯一赋值点，`_sa` 切换时 rebind | 可保留，成本 1 次/单位/tick，风险不对称 |

---

## 10. T08 — 逻辑热点地图（只读，最多 5 条，按可做性排序）

调用链：`BattleContext._physics_process` → `_tick_entities` → `EntityBase.tick`（遍历 `_tick_order`）→ 各组件 `tick` → `_on_tick`（`StateChart.update` → `state_update`）。

| # | 候选点 | 现状与证据 | 频率/稳定性 | 方案 | 预计 | 风险 |
|---|---|---|---|---|---|---|
| P0 | `visual_component.gd:587` `_sa_tick` 的地面采样 | 每 tick `_sa_ground[gi]`（`Array` of `Array`）+ 两次 `float()` + `Vector2` 构造；`vis 动画时钟` 5.96 ms/1000（11.9%） | 每单位每 tick；数据不变 | 加载时把 `_sa_ground` 预编译成 `PackedVector2Array`，tick 里一句 `position = pts[gi]` | 0.5–1.5 ms/1000 | 低（纯数据布局，逐帧值等价） |
| P0 | `visual_component.gd:1224` `_current_speed()` | 每 tick 每单位：`host.ctx.clock.speed` + `motion_scale()` + `buffs.move_multiplier()`（`character_base.gd:117`）+ `walk_scale` | 每单位每 tick；全局倍率同帧对所有单位相同 | `ctx` 每帧算一次全局倍率，单位只读字段；`buffs` 为空时走常量快路 | 0.3–1 ms/1000 | 低-中（要保证改后时序等价） |
| P1 | `move_component.gd:94` `_vis()` | `tick()` 内被调 3–4 次，每次都做缓存判空 | 每单位每 tick | `start()` 缓存引用；`_motion_scale()` 复用同一次结果 | 0.3–0.8 ms/1000 | 低 |
| P1 | `entity_base.gd:134` 组件分发 | 每单位 5 个组件 × 3 次判空 + 虚调用 | 每单位每 tick | 数组化 + 位掩码 enabled；或合并 `visual`/`move` 的一次分发 | 0.5–1 ms/1000 | 中（动框架基类，需回归） |
| HOLD | 每单位 ~30 µs 的 GDScript 分发本体 | 1000 僵尸 bare 41.9 ms ≈ 43 µs/单位；非视觉组件合计 27.4 ms（55%） | — | 集中调度 / 数组批处理 / SoA | 数量级 | 高，**不在本轮授权范围** |

---

## 11. T09 — 集成验收

### 11.1 最终 diff 范围（只动声明的文件）

```
script/art/gpu_unit_anim.gd             +10 −3     (T03)
script/components/visual_component.gd   +24 −2     (T05)
script/components/move_component.gd     +16 −2     (T06)
```
`git diff --check` 退出码 0（只有 CRLF 归一化警告）。

### 11.2 正确性：新增程序化不变量探针

`tools/_perf_gpu_invariant.tscn`（新文件，开发期探针，不进游戏）。逐场景检查：槽内 `visible_instance_count`、容量、索引唯一性、`u.idx` / `u.slot_key` / `u.mm` 与槽一致、实例 Transform 与宿主位置关系、实例 custom.r 与 `u.frame` 一致、`_units` 总数与槽内单位数一致。

场景：首帧 → 前进 60 tick → 停 30 tick → 切 eat / 强制换变体 → 随机销毁 40 只（尾交换）→ 追加 300 只（扩容重写）→ **全部停下 20 tick 后要求精确一致** → 全部销毁（槽位应为空）。

```
[basic ...] 槽=151 单位=145  [move ...]  [anim ...]  [swap ...]  [grow ...]  [stop ...]  [teardown ...]
== 结果：checks=2905 fails=0 -> PASS ==
```

改前文件（`git show HEAD:`）跑同一探针同样 PASS（`mm`/`xf_valid` 字段不存在时自动跳过对应项）。

**已知既有现象（非本轮引入）**：移动中的单位，实例位置相对宿主存在 1 tick 以上的滞后，个别单位可达 10–12 px；改前改后都能复现、数值随运行波动。滞后方向与"`visual` 组件在实体 tick 顺序里排在 `move` 之前"一致。探针因此对"移动中"放宽到 16 px，而"停住不动"要求精确相等——后者才是脏检查类改动真正会翻车的地方。

### 11.3 性能（同机同时段，每档 5 次重建）

| 负载 | 基线 ms/tick | 改后 ms/tick | Δ | 基线 fps | 改后 fps |
|---|---:|---:|---:|---:|---:|
| 45 植物 | 0.86 | 0.86 | 0 | 1408 | — |
| +100 | 4.488（4.536 / 4.440） | 4.225 | −5.9% | 358 | — |
| +300 | 13.156（13.600 / 12.711） | 12.316 | −6.4% | 18 | — |
| +500 | 21.399（21.481 / 21.317） | 20.456 | −4.4% | 5 | — |
| +1000 | 42.150（41.894 / 42.405） | 40.751 | **−3.3%** | 3 | — |

口径说明：**只有 1000 档的差异（−3.3%）超出跨运行噪声**（同代码两次基线差 1.2%，档内 std 0.42–0.79）；100/300/500 的 −4%~−6% 与基线自身 6.5% 的波动同量级，**不作为单点归因依据**。

> **改后窗口帧时间（2026-11-28 补测，第二轮 T00 复核同一代码状态，`PERF_SCALE=1` 完整档）**：
> 45 植物 0.67 ms（1498 fps）／+100 4.17 ms（240 fps）／+300 82.00 ms（12 fps）／
> +500 203.13 ms（5 fps）／**+1000 407.16 ms（2 fps，avg；p50 418.49、p95 419.72）**。
> 与改前（390.66 ms / 3 fps）同量级——**帧率由 40 ms 级 tick 决定，本轮改动没能改变这一点**。
> 该档 1.5 s 采样窗在 2–3 fps 下只有 3–8 帧，帧率只作方向参考，不以它作验收依据。

### 11.4 回归（与 2026-11-27 基线逐项对照，均无新增失败）

| 套件 | 本轮 | 基线 |
|---|---|---|
| `check`（导入 / 全局类） | exit 0 `PASS` | exit 0 `PASS` |
| `validate` | exit 1，**64/65**（`level_1 波次/最大波/旗帜间隔/预置植物`） | exit 1，64/65（同一条） |
| `test` | exit 1，**11/13**（`植物开火 0 发`、`投射物走对象池`） | exit 1，11/13（同两条） |
| `test_armor` | **26/26** exit 0 | 26/26 |
| `test_newspaper` | **27/27** exit 0 | 27/27 |
| `test_flag` | **13/13** exit 0 | 13/13 |
| `test_gargantuar` | 49/59 exit 1 | 49/59 |
| `test_stage` | 4/5 exit 1（`容器节点齐全`） | 4/5 |

---

## 12. 结论与下一轮

### 12.1 本轮到底拿到了什么

1. **可复现的基线**（100/300/500/1000 + 四模式 push），以及"同代码跨运行 ±1.2%~6.5%"这个必须先知道的噪声底。
2. **`MultiMesh.buffer` 被证据否掉**：真实分槽拓扑下慢 5 倍，不是"没试过"。
3. **push 的 93% 成本在 GDScript 侧**（引擎两次调用 0.37µs vs push 5.7µs/单位）——这决定了后面该往哪打。
4. **一个可保留的小优化**（T03：单独测 push −7.6%~−12.4%，与 T05/T06 合计 −5.5%~−10.6%）+ **一个被实测否掉的**（T04，已回退）+ 两个零风险但本负载无感的（T05/T06）。
5. **一个可复用的正确性闸门**（`_perf_gpu_invariant`，末次 2905 项不变量），以及"停住必须精确"这条真正防脏检查翻车的判据。

### 12.2 必须说清的差距

1000 僵尸 **40.8 ms/tick**，tick 固定 60 Hz → 单核 245%，理论上限约 23 fps。目标 90–120 fps 要求 tick ≤ 4–6 ms，即还要再降 **7–10 倍**。本轮的 −3.3% 离目标两个数量级；**任何"缓存小对象"的路子都不足以补上这个差距**。

### 12.3 下一轮 3 个方向（按实测收益 / 风险排序）

1. **`_sa_tick` 地面采样数据布局**：5.96 ms/1000（11.9%）里大部分是 `Array` 套 `Array` + 两次 `float()`。改 `PackedVector2Array` 后逐帧值不变，可程序化比对（同帧同值）→ 预计 0.5–1.5 ms，风险低。
2. **全局倍率每帧缓存**：`_current_speed()` 每人每 tick 读 `ctx.clock.speed` + `buffs.move_multiplier()`。把"本帧全局倍率"在 `ctx` 算一次，单位只读字段 → 预计 0.3–1 ms，需保证时序等价。
3. **组件分发开销**：`EntityBase.tick` 的 `is_instance_valid + enabled` × 5 组件，加上 `MoveComponent._vis()` 每 tick 3–4 次判空 → 合计 0.8–1.8 ms，属"框架层小改 + 回归测试"级别的活。
4. （结构性，需单独授权）要跨数量级只能换执行模型：按数组集中调度同类组件的 tick、减少每单位虚调用；不是缓存能解决的，也不是本轮授权范围。

---

## 13. 工作区残留（按任务包要求一律保留）

| 文件 | 说明 |
|---|---|
| `tools/_perf_bench.gd`（M，上一轮 +155 行） | T01 扩展套件，`PERF_T01` 门控 |
| `tools/_perf_buffer_probe.gd` / `.tscn`（新，上一轮） | T02 探针；本轮修掉 `mm.get_parent()` 一处必崩 |
| `tools/_perf_gpu_invariant.gd` / `.tscn`（本轮新增） | T09 程序化不变量探针 |
| `docs/reports/PERF_TASKPACK_BASELINE_AUDIT_20261127.md` | 上一轮 T00 报告，保留未改 |
| 本文件 | 本轮报告 |

原始日志保存在会话临时目录（`t01_baseline.log` / `t02_buffer.log` / `t03.log` / `t03_t04_t05_t06.log` / `baseline_rerun.log` / `final.log`），关键数字已全部抄进本报告。
