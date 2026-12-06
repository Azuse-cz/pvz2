# WOC 参考实现 → 本项目 迁移报告（2026-11-29）

> 参考实现：`D:\PVZ\unity\PVZWOC_Restored\Assets\_Extracted\_Recovered\WOC_高性能实现分析.md`
> 与 `D:\PVZ\unity\PVZWOC0.1.0-beta16\ai_workspace\01_植物僵尸还原.md`。
> 目标：把 WOC 的高性能做法迁移到本项目；用户已明确授权「以可读换性能」，
> 且明确同意把逻辑步长从 60 Hz 改为参考实现的 **30 Hz**。
>
> 开工 HEAD：`5f4c854`（分支 `feature/card-atlas-perf-batch`，工作区干净）。
> 所有数字为本机实测，命令与复现方式逐项给出。

---

## 0. 一句话

三件事落地：**逻辑步长 60→30 Hz**（1000 单位帧时间 241 → 76 ms）、
**Move 热路径去往返**（−17.4%）、**视觉推进改 SoA 数组批**（−12.9%）；
合计 1000 单位单 tick **31.5 → 27.1 ms**。**新增测试失败 = 0**（17 套逐项比对基线）。

三个"看起来该迁"的东西实测无收益或不可行，已明确记在 §5，不要重试。

---

## 1. 迁移决策表（WOC 手段 → 本项目）

| WOC 做法 | 本项目落地 | 判定 | 证据 |
|---|---|---|---|
| 固定步长 30 Hz（`SimulationTicksPerSecond=30`） | `project.godot` 的 `physics/common/physics_ticks_per_second=30` | **已实施** | 50 dmg / 15 ticks = 100 dps 与其 `_meleeDamagePerSecond` 互证；§2 |
| 实体状态拆小结构体 + 按阶段遍历所有实体 | `ZombieVisualBatch` 的 `MODE_SOA`：每字段一个数组，准入 → 推进两段循环 | **已实施** | §4 |
| 参数摊到"槽位/批次级"，不每单位每 tick 算 | 准入把 `fps/帧区间/循环长度/根运动样本/MultiMesh+idx` 摊进数组；稳态每单位只做 4 次廉价读 | **已实施** | §4 |
| 只在变化时更新（脏标记） | `_verify` 用 `_sa_time`/`u.mm`/`current_anim_name` 三个信号判定"要不要退回" | **已实施** | §4 |
| 每阶段单独计时（ProfilerMarker） | `ZombieVisualBatch.prof` + `stat_admit_usec`/`stat_advance_usec`/`stat_drops` | **已实施** | §4 |
| 状态机是纯 enum switch（3 态无 guard 无 delay） | `StateChart` 缓存当前 `StateNode`，去掉每 tick 的 `Dictionary[StringName]` 查表 | **部分实施** | `chart 转移检查` −19%；**未**改成 enum switch（§6） |
| 不碰 Transform，位置留在自己的数组里 | 只证明"父链恒等 → 可用 `position` 代替 `global_position`"并用于 Move / 深度排序 | **部分实施** | §3；深度排序只 −1%，说明瓶颈不在坐标读取 |
| 工作位掩码 `uint[]` 每位一实体 | 未实施 | **不迁** | 本项目的压力负载是 1000 只**全部在 walk**，没有"这一阶段不工作"的单位可跳过，位掩码省不到 §5 |
| `TransformAccessArray` + Job 移动批 | 未实施 | **不可迁** | GDScript 无 Job 系统；等价物是集中循环，见 §6 第 1 项 |
| 自建 `OnPerformCulling` + draw phase 拍平 | 不移植 | **不可迁** | Godot 4 的 2D 管线没有对等入口（R5 T38 已判） |
| 退役缓冲 / 整槽 `GraphicsBuffer` 提交 | 保持现状 | **不迁** | R1 实测整槽 `MultiMesh.buffer` 比逐实例 setter 慢 5.1–25.7 倍 |

---

## 2. 逻辑步长 60 → 30 Hz

### 2.1 依据

参考实现的两个伤害数字互相验证：`_attackDamage = 50`、`_attackCooldownTicks = 15`，
`50 × (30/15) = 100.0`，与 `_meleeDamagePerSecond = 100.0` 完全相等 → 模拟 tick = 30 Hz。

### 2.2 改动与耦合常量

改一个数不够，有三个量与步长绑定，已同步：

| 位置 | 改前 | 改后 | 为什么 |
|---|---|---|---|
| `project.godot` `common/physics_ticks_per_second` | 60（引擎默认，未显式写） | **30** | 主开关 |
| `ZombieBase.ATTACK_SCAN_EVERY`（帧数） | `3` | 换成 `ATTACK_SCAN_INTERVAL = 0.05` **秒** | 帧数会随 tick 率悄悄变成 100 ms；改成秒后与 tick 率无关 |
| `MoveComponent.ground_jump_threshold`（每 tick 位移上限） | `40.0` | **`80.0`** | 每 tick 读到的 ground 位移翻倍，阈值不跟着放会把正常步幅当"循环回跳"丢掉（表现：只播动画不前进） |
| `BattleContext.BOX_WARMUP` | `0.04` | 不变，补注释 | 必须 ≥ 1 个逻辑步长（33.3 ms）；0.04 仍满足，但余量只剩 6.7 ms，写进注释防止后人改小 |
| `tools/_perf_*.gd` 的手动步长 | 写死 `1.0/60.0` | `1.0/float(Engine.physics_ticks_per_second)` | 写死会让手动 tick 跑成半速，位移与标定全部量错 |

### 2.3 实测（开窗口，1000 僵尸 + 45 植物，`tools/_perf_r3_frame_attr.tscn`）

| 模式 | 60 Hz（改前） | 30 Hz（改后） |
|---|---|---|
| full（全开） | **241.22 ms / 4 fps**，8.0 步/帧 | **76.26 ms / 13 fps**，2.3 步/帧 |
| 只停逻辑（`no_tick_only`） | 2.19 ms / 456 fps | 2.00 ms / 500 fps |

- **帧时间 −68%**（241 → 76 ms），因为每秒需要的 tick 数减半。
- **零逻辑地板 2.0 ms（500 fps）**：R4 报告的"13–18 ms 地板"是
  `plantfood_carrier_chance` 改成 0 **之前**的快照（262 个叶绿素电弧 AnimationPlayer，约 9.8 ms）。
  现在地板不再是障碍，**瓶颈 100% 在 GDScript 逐单位逻辑**。
- **纠正一条错误推导**：`帧 ≈ 8 × tick` 只在"逻辑慢到跑满追帧上限"时成立，不是天花板。
  tick 降到 8.33 ms 以下时引擎每帧只要 1 步。所以 60 fps 的真实门槛是
  `tick ≤ 7.3 ms`（1000 单位，30 Hz 逻辑），不是"6–9 倍"。
  推导：`1000 ms = 30 × tick + fps × 13 ms(非步进帧开销)`，取 `fps = 60` → `tick ≤ 7.3 ms`。

### 2.4 手感变化（逐项）

| 项 | 影响 |
|---|---|
| 索敌发起 | 保持 50 ms（改成秒制），**不变** |
| 啃食/开火起手 | 最晚晚 16.7 ms（判定只在 tick 发生） |
| 动画播放 | **更准**：烘焙数据是 30 fps 逐帧样本，30 Hz 逻辑每 tick 恰好推一帧；60 Hz 时同一帧号被写两次 |
| 根运动位移 | 一步一格样本，与画面严格同步 |
| 撞格 / 超车判定 | 最晚晚 33 ms |
| 减速 / 冰冻 / 冷却 | 不变（都乘 delta） |

原版 PvZ 系列逻辑也是 30 fps，这条对观感是**更贴原版**。

---

## 3. M1：Move 热路径去往返（`script/components/move_component.gd`）

### 3.1 分段实测（`tools/_perf_r4_move.tscn`，walk 负载 1000 僵尸）

| 段 | 改前 µs/单位 | 改后 µs/单位 | Δ |
|---|---:|---:|---|
| 入口/击退 | 0.217 | 0.212 | — |
| off-lawn boost | 2.388 | 1.523 | −36% |
| 动画名/重标定 | 0.513 | 0.660 | — |
| 地面采样 | 1.221 | 1.002 | −18% |
| 步幅标定 | 2.957 | 1.938 | −34% |
| 位置写入 | 2.026 | 2.003 | — |
| 速度平滑 | 0.522 | 0.544 | — |
| 格位同步 | 1.704 | 1.183 | −31% |
| 失败线 | 0.896 | 0.507 | −43% |
| **合计** | **15.425** | **12.737** | **−17.4%** |

### 3.2 做了什么

1. **棋盘常量缓存**（`_lawn_right_c` / `_defeat_x_c` / `_cell_origin_x` / `_cell_w`）：
   `lawn_right()` / `defeat_x()` 是纯函数，输入只有 `BattleGrid` 的四个字段，
   战斗期间没有写入入口。在 `start()` 与 `refresh_board_cache()` 取一次，`_on_unbind()` 清。
   `MoveComponent.board_cache`（static，默认 **true**）保留作 A/B 回退入口。
2. **`_cal_accumulate` 去掉 `clock.speed` 往返**：
   原来读 `art_speed_scale()`（= `clock × motion_scale × walk_scale`）再乘 `delta / clock`，
   净效果为零。直接乘 `motion_scale × walk_scale` 与之数学等价。
   **这是浮点等价、不是逐位等价**（少一次乘除，~1 ulp）；该值只用于累计标定窗口，
   窗口满后重算并 clamp 到 `[0.2, 5.0]`，1 ulp 不足以跨过 clamp 边界。
3. **失败线先比较再求值**：绝大多数僵尸离失败线还有几十格，一次 float 比较就返回，
   不必每 tick 调 `grid.defeat_x()`。
4. **格位同步内联**：`floorf((x - origin.x) / cell_w) + 1`，省掉 `Vector2` 构造与一次无用除法。
5. **boost 幂等短路**：`_off_lawn_boost()` + `_sync_visual_boost()` 合成 `_apply_boost()`，
   boost 只在跨草坪线那一次变，之后只剩一次 float 比较。
6. **局部坐标**：证明 `ctx.entity_root` 整条父链变换恒等后，位置读写用 `position`
   （`_local_pos` 在 `start()` 现场判定，不成立自动退回 `global_position`，两者结果相同）。

### 3.3 等价性证明

`tools/_perf_m1_check.tscn`（新增，5 条断言，**5/5 PASS**）：

```
entity_root.transform == IDENTITY
entity_root 的父节点（Battle）变换 == IDENTITY
全部僵尸的父节点就是 entity_root
移动 40 tick 后 position == global_position（0 例外）
```

---

## 4. M2：视觉推进改 SoA 数组批（`script/battle/zombie_visual_batch.gd`）

### 4.1 结构

两种模式，`mode` 切换，`MODE_SOA` 为生产默认：

- `MODE_CALL`：逐单位 `VisualComponent.tick_batched()`（M2 之前的实现，留作对照）
- `MODE_SOA`：每字段一个数组（`PackedFloat64Array` / `PackedInt32Array` / `Array[MultiMesh]` …），
  每 tick 两段：

**准入** 拆成两半，因为两半频率完全不同：

- `_verify()`：已在数组里的单位，只做 4 次廉价读（`enabled` / `_sa_time` / `u.mm`+`idx` /
  `current_anim_name`）与数组比对；不符就 swap-remove 交回原路径。
- `_append()`：还没进数组的单位，先看 `batch_driver == self`（一次读）跳过，
  剩下的走完整 `batch_ready()` 并填数组。稳态下这个集合是空的。

**推进** `_advance()`：一个紧凑循环，直接算时钟 → 帧号 → 根运动 → tint → 写 MultiMesh。

### 4.2 三个必须写进注释的坑

1. **`_time` / `_flen` / `_fps` 必须是 64 位**。用 `PackedFloat32Array` 会在每次存取时截断到
   32 位，120 tick 后与单个 double 的累积差到 `1.09466570815` vs `1.09466564921`，
   帧边界上偶尔差一帧。
2. **运算顺序必须与 `_current_speed()` 一致**：`delta × (base × ms × ws)`，不能写成
   `(delta × base) × ms × ws`（浮点差 1 ulp）。
3. **写 custom 时必须同步 `UnitRef.frame/tint`**。SoA 不调 `push()`，而 `push()` 是唯一更新
   这两个字段的地方；`GpuUnitAnim._rewrite_instance()` 在尾交换/扩容时读它把被搬动的
   单位重画一遍，失步会跳一帧。

### 4.3 修掉的真缺陷

`BattleContext.reset()` 原来只 `set_enabled(DEFAULT_ENABLED)`，如果批次本来就是开的，
`set_enabled` 早退 → SoA 数组里残留刚被销毁的组件引用。下一场每 tick 都要逐个判失效
再丢弃，实测 1000 单位**每 tick 多 6 ms**。现在先 `release_all()` 再恢复默认值。

### 4.4 实测（`tools/_perf_m2_ab.tscn`，同进程、5 次重建、交替模式顺序）

30 Hz：

| 档 | CALL | SOA | Δ |
|---|---:|---:|---:|
| 1000 僵尸 + 45 植物 | 31.548 ms | **27.474 ms** | **−12.92%** |
| 100 僵尸 + 45 植物 | 3.426 ms | **3.072 ms** | **−10.33%** |

60 Hz（同一探针，切步长前）：−13.57% / −11.92%。

分段（1000 档，SOA）：准入 1.7 ms、推进 4.2 ms、稳态 drop 167 次/120 tick。
推进已接近下限；准入靠 `_verify` 的廉价读压下来（全量重填实测 4.1 ms）。

### 4.5 等价性

`tools/_perf_m2_equiv.tscn`（新增）：
同一负载、固定随机种子、固定逻辑步长，`MODE_CALL` 与 `MODE_SOA` 各跑 120 tick 后，
**16 个字段 × 60 单位逐位相同**（`17/17 PASS`）：

```
position.x / position.y / _sa_time / _sa_frame / _last_tint(rgb) /
u.frame / u.tint.r / MultiMesh transform(origin.x, origin.y, x.x) /
MultiMesh custom(frame, rgb)
```

三个让这个探针能测出真差异的前提（缺一个就全是噪声）：
固定 `seed(777)`（`EntityFactory._jitter()` 用全局 `randf_range` 抽 0.95~1.05 速率）、
立刻停掉引擎物理回调（否则 `await process_frame` 会让两轮初值差好几 tick）、
按 `meta["probe_idx"]` 配对（不能按位置排序——位置本身就是被测对象）。

---

## 5. 试过但没有收益 / 不可行的（不要再做）

| 项 | 结果 | 证据 |
|---|---|---|
| `batch_ready()` 结果缓存（脏标记） | **已回退** | `_sa_events` / `_gpu_attached` / `_flash_time` / `_gpu_variant_dirty` 会被测试夹具与调试指令**直接改字段**，缓存与它们失步后把"不可批量"判成可批量 → `_perf_r4_batch_test` 7 条断言红。判定本身只有 7 次字段读（≈0.15 µs），不值得。 |
| SoA 全量重建准入（每 tick 重填 13 个数组元素） | **已换掉** | 1000 单位 4.1 ms/tick，把推进省下的全吃掉 |
| 深度排序改用局部坐标 | 只 −1% | `ctx 僵尸深度排序` 4.212 → 4.165 ms；瓶颈是 O(n) 校验本身，不是坐标读取。改动保留（无害） |
| 工作位掩码调度 | 不迁 | 压力负载是 1000 只全部 walk，没有"这一阶段不工作"的单位 |
| 整槽 `MultiMesh.buffer` 写入 | 不重试 | R1 实测慢 5.1–25.7 倍 |
| 阴影合批 | 不重做 | R6 实测 draw call 137→137 不变 |

---

## 6. 还没做、但证据最强的下一步

当前 1000 单位 27.08 ms/tick（30 Hz，`bare`，std 0.22）。要到 60 fps 需 **≤ 7.3 ms**。

分段（`tools/_perf_dispatch_profile.tscn`，含式，禁止重复相加）：

| 段 | 占比 | 折算 |
|---|---:|---:|
| `zombie`（`EntityBase.tick` 循环） | 70.7% | 19.2 ms |
| └ `ent 组件` | 40.2% | 11.0 ms（move 为主，SOA 不在这段内） |
| └ `ent _on_tick`（状态机） | 29.9% | 8.1 ms |
| 　└ `chart 宿主回调` | 15.4% | 4.1 ms（含每 50 ms 一次的物理索敌） |
| 　└ `chart 时间倍率` | 3.5% | 0.95 ms |
| 　└ `chart 转移检查` | 2.7% | 0.74 ms（缓存 StateNode 后从 1.38 → 1.11 profiled） |
| `ctx 僵尸深度排序` | 10.1% | 2.7 ms |
| `plant` | 4.1% | 1.2 ms |
| **`ZombieVisualBatch`（SOA）** | 不在上面任何一段 | ≈ 5.9 ms（准入 1.7 + 推进 4.2） |

按收益/风险：

1. **把僵尸行走并进视觉批循环**（预计 −8 ms）。现在 `_advance` 已经算出 `frame` 并写好
   `_gnode.position`；`MoveComponent` 下一段又把这个 `Node2D.position` 读回来算 `d.x`。
   合并后位移直接读 `_gpts[i][gi]` 减上一帧索引，省掉 Node2D 读写、`_vis()`、
   `art_scale()`、`_cal_accumulate` 里重复的 `motion_scale()` 链。
   这是 WOC「不碰 Transform，位置留在自己的数组里」的等价物。
   **代价**：Move 的玩法语义（失败线、格位同步、击退、速度驱动分支）要逐条保留并重新验证。
2. **状态机 enum switch 化**（预计 −4 ms）。参考实现是 3 态纯 switch；本项目
   `StateChart.update` 每 tick 走 `state_update` 虚调用 + `motion_rate` 链。
3. **深度排序 O(n) 校验廉价化**（预计 −1.5 ms）。把 x 一次填进 `PackedFloat32Array`，
   校验与排名都读数组，去掉两次 `Objective is_instance_valid` 与一次强制转换。
4. **`_advance` 里的 `motion_scale()` 三级调用链**（预计 −1 ms）。
   注意：**不能简单按 tick 缓存**——`BuffComponent.tick` 在 SOA 之后、chart 之前，
   buff 到期时两次读必须看到不同值，缓存会让减速晚一 tick 生效。

---

## 7. 复现命令

```powershell
# 逻辑步长与等价性
"D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --headless --path . res://tools/_perf_m1_check.tscn
"D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --headless --path . res://tools/_perf_m2_equiv.tscn

# 同进程 A/B（CALL vs SOA）
$env:PERF_M2AB_REPS="5"; $env:PERF_M2AB_PROF="1"
"D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --headless --path . res://tools/_perf_m2_ab.tscn

# 组件分级成本
$env:PERF_DP_TIERS="1000"; $env:PERF_DP_REPS="3"; $env:PERF_DP_TYPES="1"
"D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --headless --path . res://tools/_perf_dispatch_profile.tscn

# Move 分段
"D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --headless --path . res://tools/_perf_r4_move.tscn

# 真实帧时间与零逻辑地板（必须开窗口）
$env:PERF_FA_N="1000"; $env:PERF_FA_S="3.0"
"D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --path . res://tools/_perf_r3_frame_attr.tscn

# 正确性闸门
"D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --headless --path . res://tools/_perf_r4_batch_test.tscn
```

---

## 8. 回归（30 Hz 下逐套比对基线）

`Godot_v4.7-stable_win64_console.exe --headless --path . res://tests/<x>.tscn`

| 套件 | 结果 | 与基线 |
|---|---|---|
| `armor_flag` | 26/26 PASS | 一致 |
| `newspaper` | 27/27 PASS | 一致 |
| `flag_zombie` | 13/13 PASS | 一致 |
| `level_event` | 20/20 PASS | 一致 |
| `drop_collect` | 16/16 PASS | 一致 |
| `plant_food_fx` | 10/10 PASS | 一致 |
| `shovel_fx` | 21/21 PASS | 一致 |
| `world_level` | 38/38 PASS | 一致 |
| `music_director` | 13/13 PASS | 一致 |
| `pam_anim` | 32/32 PASS | 一致 |
| `smoke` | 11/13 FAIL | 一致（历史红） |
| `sun_flow` | 35/40 FAIL | 一致（历史红） |
| `flow` | 95/98 FAIL | 一致（历史红） |
| `zombie_stage` | 4/5 FAIL | 一致（历史红） |
| `gargantuar_state` | 49/59 FAIL | 一致（历史红） |
| `data_catalog` | 64/65 FAIL | 一致（历史红） |
| `cabbagepult` | 9/10 FAIL | 一致（历史红） |

**新增失败 0。** 工具探针：`_perf_m1_check 5/5`、`_perf_m2_equiv 17/17`、
`_perf_r4_batch_test 45 PASS / 0 FAIL`、`_perf_r3_roster_check PASS`。

`tools/_perf_gpu_invariant` 25 条 FAIL —— **既有红项**：用 `git stash` 暂存本轮全部改动后
在改前代码上重跑，同样 25 条、同样的断言（"45 植物 + 100 僵尸首帧：索引 0 Transform 不同步"），
与本轮无关。

---

## 9. 环境修正（与本轮无关但影响判定）

`.godot/extension_list.cfg` 里残留一条 `res://native/r9_probe/r9_probe.gdextension`
（该目录已不存在），导致每次启动报 3 条 ERROR 且**所有 Godot 进程退出码为 1**，
污染全部测试判定。已清空该缓存（备份 `.godot/extension_list.cfg.bak`），
恢复后正常测试退出码 0。

---

## 10. 第二轮：索敌路径 + 三条否定记录（同日晚）

### 10.1 落地：walk 索敌不再查物理盒

`AttackComponent.scan()` 原来是"先查 Area2D 重叠，找不到再退回格子数学"。
新增 `tools/_perf_scan_attr.tscn` 量出真实归属（30 Hz，1000 僵尸 + 45 植物）：

| 负载 | scan 次数/tick | 物理盒命中 | 格子数学命中 | 空扫 |
|---|---:|---:|---:|---:|
| 1000 僵尸排队走（草坪外） | **499** | **0（0.0%）** | 20（0.02%） | 100.0% |
| 200 僵尸贴上植物（真在啃） | 88 | 240（1.5%） | 0 | 98.5% |

walk 稳态下每 tick 近 500 次物理查询**全部落空**。而 eat 状态根本不调 `scan()`
（`ZombieBase.state_update` 的 eat 分支只问 `has_target()`）。

改动：`scan(use_hitbox: bool = false)` 默认走格子索引（`find_blocking_target`，
当前格 + 左邻格 + reach，O(1) 字典查，就是 PvZ 的原始格子语义）；
`smash_cell()` 显式传 `true`（砸击是离散一击，大体型会越过格界，必须靠 HitBox）。

- `chart 宿主回调`（profiled）**6.334 → 5.206 ms**
- 1000 档 bare tick **27.08 → 26.66 ms**
- 回归：9 套逐项与基线一致，**新增失败 0**（含 `gargantuar_state 49/59` 不变）

收益只有 1.1 ms（profiled 口径），低于"500 次物理查询"的直觉预期 —— Area2D overlap
查询走空间哈希，单次比想象中便宜。**方向对，量不如预期**。

### 10.2 否定记录：把僵尸行走并进视觉批循环（原估 −8 ms）

`docs/PROJECT_STATE.md` §7 曾把这条列为"证据最强、预计 −8 ms"。**实测否定。**

`tools/_perf_r4_move.tscn` 在 30 Hz 下的 Move 分段（1000 僵尸，walk 负载）：

| 段 | µs/单位 | 能否并入视觉批 |
|---|---:|---|
| off-lawn boost | 1.583 | 否（写 `v.speed_boost`，靠 `_boost_sent` 幂等短路） |
| 步幅标定 | 1.860 | 否（跨 tick 累计窗口，含"无位移帧也累时间"） |
| 位置写入 | 2.033 | 否（`_local_pos` 在 `start()` 定，与批的 `_pos_is_local` 是两套判定） |
| 格位同步 | 1.219 | 否（`set_grid_pos` 带 `registry.update_index` 副作用） |
| **地面采样（取 `d.x`）** | **0.976** | **是，但只有这一句纯算术** |
| 动画名/重标定 | 0.646 | 否（边沿检测 + 立即重标定，搬走会把 1-tick 滞后改成立即生效） |
| 速度平滑 | 0.540 | 否 |
| 失败线 | 0.502 | 否（推车兜住时不置标记，可重报） |
| 入口/击退 | 0.213 | 否（**必须在 `moving` 早退之前**：啃食态 `moving=false` 也要能被打退） |
| **合计** | **12.685** | 可并部分 ≈ 0.28 ms |

R3 已对这条链路定过价：写 196.8 ns + 读 87.6 ns ≈ **0.284 µs/单位 = 0.28 ms/tick（0.65%）**，
低于探针噪声底，判 `NO-GO`（`docs/reports/PERF_TASKPACK_ROUND3_20261129.md`）。
本轮独立复核确认：**除 `d.x` 取值外，其余 12 段搬走都会改语义。**

结论：**不做**。这条从 §7 的下一步清单里划掉。

### 10.3 否定记录：深度排序改局部坐标（原估 −1.5 ms）

已实施（`_depth_local` 每 tick 判一次 `entity_root.global_transform` 是否恒等，
成立则用 `z.position.x` 代替 `z.global_position.x`）。实测：

- `ctx 僵尸深度排序`（profiled）**4.212 → 4.165 ms**，bare 27.149 → 27.082

**−1%，噪声内。** 瓶颈不是坐标读取，是 O(n) 校验本身（每单位两次
`is_instance_valid` + 一次强制转换 + `z.line`）。改动保留（无害），但不宣称收益。

### 10.4 修正一条过期文档

子代理核查发现：`docs/战斗判定与发射.md:158` 声称"投手落点预测读
`MoveComponent.actual_speed_px`"，**代码里没有任何 gameplay 读取点**
（唯一读取者是 `tools/_perf_move_equiv.gd` 的轨迹对拍）。投手的落点实际走逐帧活体追踪
（`projectile_base.gd` 的 `track_target.head_point()`）。该文档条目待修，本轮未动。

### 10.5 补一个真实测试空档：`tests/zombie_walk_test`

`tests/` 里原来**没有任何用例断言"僵尸确实在前进"**——`tests/smoke_test.gd:80` 明确写了
"不是量位移（headless 时序不稳）"。而本项目真实发生过一次"只播动画、人不动"的故障
（`ground_jump_threshold` 没跟着逻辑步长放）。

新增 `tests/zombie_walk_test.tscn`，10 条断言，**10/10 PASS**：

```
PASS  位置确实前进了：139.74 px（x 153.9 → 14.2）
PASS  前进速度在合理上界内：46.6 px/s < 400
PASS  格位前移：第 7 列 → 第 6 列
PASS  grid_pos.x 与世界坐标反推一致（6 == 6）
PASS  动画时钟在推进：0.139 → 0.275 s
PASS  动画帧号确实在变（观察到 86 个不同帧）
PASS  位置单调：没有出现中途回弹到起点右侧
```

写这个用例时踩到一次真实坑：第一次跑 **3 条 FAIL，位置 0.00 px**。
原因是 `level_1.json` 的 `pre_plants` 现在铺满 45 格（`docs/PROJECT_STATE.md` §4 的既有红项），
僵尸一出生就撞上向日葵切 eat、`moving=false`、位置不动。测试必须先清掉预置植物。

### 10.6 第一轮的最终账

| 项 | 1000 单位 tick | 说明 |
|---|---:|---|
| 开工基线（60 Hz，改前） | 41.7 ms | 跨运行 2 次 |
| M1 Move 热路径 | −2.7 ms | 分段实测 |
| M2 视觉 SoA | −4.1 ms | 同进程 A/B −12.92% |
| 逻辑步长 30 Hz | — | 每 tick 成本几乎不变，**每秒需求减半** |
| 索敌去物理盒 | −0.4 ms | |
| StateNode 缓存 + 深度排序 | −0.4 ms | |
| **当前（30 Hz）** | **26.66 ms** | std 0.31 |

真实帧时间：**241.22 → 76.26 ms（4 → 13 fps）**，主要来自 30 Hz（每秒 tick 数减半）。

### 10.7 诚实的边界

按实测推导（`1000 ms = 30×tick + fps×13 ms 非步进帧开销`）：

- 60 fps @1000 单位 → 需 tick ≤ **7.3 ms**
- 当前 26.66 ms，**还差 3.6 倍**；且 move（12.7）、状态机（~7）、视觉批（5.9）、
  深度排序（2.7）四块没有单块能砍一半，单点优化已枯竭。

**下一步只有一条路**：把视觉 / 移动 / 状态机 / 深度排序的每单位热状态**全部放进数组**，
用**一个循环**跑完，共享已读字段（参考实现 `SimulateFixedTickCore` 的形状）。
这是数小时的重写，且必须先补等价性手段（现有探针覆盖不到"跨系统字段顺序"）。

**而在真实玩法密度下这个目标已经达成**：100 单位 + 45 植物 tick **3.07 ms**，
60 fps 预算 16.7 ms，余量 5 倍以上。1000 单位是压力数字，不是玩法数字。

---

## 11. 第三轮：系统内字段共享（M3）+ phase-major 的参考对照

### 11.1 先回答"参考实现里有没有一个循环跑完"

**没有。** 参考实现是 `TowerDefenseManager.SimulateFixedTickCore` 的**按阶段遍历**
（目标 → 攻击 → 动画 → 移动 → 弹幕生成 → 弹幕推进 → 角色碰撞 → 弹幕碰撞 → 伤害 →
死亡 → 拾取 → 角色逻辑 → 清理），每个阶段遍历所有实体一次、只碰该阶段的结构体
（实体状态拆成 13 个结构体）。不是"一个循环",是"多次遍历、每次只读需要的字段"。

**这种改法本项目已实测否决**——`docs/reports/PERF_DISPATCH_T40_T42_20261128.md` §3.6
找到 6 个具体反例，全部 `UNRESOLVED`：

| # | 候选相位 | 反例 |
|---|---|---|
| 1 | Move 提前/推后 | Move 读 Visual 本帧刚推进的 `ground_swatch.position`，拆开即 1 帧滞后（滑步/停不下） |
| 2 | Buff 集中到阶段开头 | 现行 Visual 在 Buff 之前读递减前的倍率；集中后会提前一帧恢复冰冻 |
| 3 | 先批 scan 再统一 strike | 第一只 `strike` 打死植物后 `alive=false` 立即生效；预扫会让后面的僵尸锁定"本帧已死"的植物 |
| 4 | 僵尸阶段挪到植物之前 | 植物当前读的是僵尸**上一帧末**的位置 |
| 5 | 帧初快照全部批次 | 植物本帧生成的投射物当前会被本帧投射物阶段 tick；预快照会推到下一帧，首弹道位移消失 |
| 6 | 批次中途刷新 z | z 排名必须读**全部**僵尸的本帧最终 x |

**根本差别**：参考实现的模拟层不碰 GameObject，表现层读模拟产出的 draft；
本项目相反——`Move` 读视觉层写进 Node2D 的位置。要 phase-major，等于重写玩法层的数据流方向。

**但 6 个反例全是"跨系统"的。系统内部共享已读字段没有反例，此前也没试过。**

### 11.2 M3：Move 的字段共享

`MoveComponent.tick()` 原来在四处各读一次 `host.position.x`
（`_off_lawn_boost` 的草坪线比较、`x += step` 里的读、`_sync_grid_pos` 里的读、
失败线判断），`_vis()` 也在 `_apply_boost` / `_cal_accumulate` / `_motion_scale`
里各取一遍。非恒等父链时每次都要重算一遍变换。

改动：tick 开头取一次 `visual` 与 `x_now`，沿调用链往下传
（`_apply_boost(v, x_now)` / `_cal_accumulate(v, ...)` / `_sync_grid_pos(x_now)` /
`_off_lawn_boost(x_now)`），位置写入改成 `x_now += step; host.position.x = x_now`
（省掉 `+=` 里的一次读）。**顺序一动不动**：取 x 在击退之后、位置写入之前。

实测（30 Hz，1000 僵尸，walk 负载）：

| 项 | 改前 | 改后 | Δ |
|---|---:|---:|---:|
| Move 合计 µs/单位 | 12.685 | **10.950** | **−13.7%** |
| bare tick（1000 档） | 26.66 ms | **24.605 ms** | **−7.7%** |

回归 21 套，**新增失败 0**。`potatomine 43/46` 是既有红项——用 `git stash` 暂存本轮全部
`script/` 与 `project.godot` 改动后在改前代码上重跑，同样 43/46、同样 3 条失败
（"工厂能生成土豆地雷" / "大招样本已生成" / "爆炸特效实例被池化复用"）。

**这是本轮单点收益最大的一项，且是纯系统内重构：零架构改动、零语义变更、零新开关。**

### 11.3 剩余的账与下一步的真实选项

M3 之后 1000 档 **24.6 ms**。按现有结构继续做系统内字段共享，天花板约 **23 ms**
（`EntityBase.tick` 的 PerfProbe 条件化、`_on_tick` 内联、`motion_scale` 链缓存
各值 0.1–0.3 ms）。距 60 fps 需要的 7.3 ms 仍差 3 倍。

**三条路的实测状态**：

| 路 | 状态 | 依据 |
|---|---|---|
| 继续 GDScript 单点优化 | **见底** | 四块（move 11 / 状态机 7.4 / 视觉批 5.9 / 排序 2.8 ms）没有单块能砍一半 |
| phase-major 重排 | **否决** | 6 个语义反例，等于重写玩法层数据流 |
| 换执行层（C# / GDExtension） | **唯一可能到 7 ms 的路**，需改环境 | 见下 |

**换执行层的环境核查（本轮实测，不是推测）**：

```
D:\godot\本体\            → 只有 Godot_v4.7-stable_win64.exe / _console.exe（标准版）
Test-Path D:\godot\本体\GodotSharp  → False
Get-Command dotnet                  → C:\Program Files\dotnet\dotnet.exe  （已装）
```

即：**dotnet 运行时在，缺的是 Godot .NET 版引擎**（`Godot_v4.7-stable_mono_win64`）。
`godot-cpp + SCons` 那条路（R6 T52 判 `BLOCKED`）可以绕开——不需要 GDExtension，
用 Godot .NET 版把热循环写成 C#，GDScript 侧每 tick 只跨一次边界。

- 代价：换引擎版本（违反 `AGENTS.md` §0 规则 8「不擅自升级环境」，需要明确批准）；
  项目可继续 GDScript，只把"每单位循环"搬进 C#。
- 收益预期：C# 的每单位成本约为 GDScript 的 1/10（同机微基准未做，此数为推断，标注
  **未验证**），24.6 ms → 个位数可达。
- 前置：先把"每单位热状态"抽成跨语言可传的数组（这正是 phase-major 拒绝后剩下的
  合法部分——**不改顺序，只改数据形状**）。

**建议顺序**：先做"抽热状态成数组但仍在 GDScript 内跑"（可测、可回退、不换环境），
如果它能到 15 ms 以内就不必换引擎；到不了再谈 .NET 版。

### 11.4 真实帧时间：作废一个旧数字，给三个新数字

**作废**：§2.3 记的"Heading 30 Hz → 76.26 ms / 13 fps"是**单次测量**，与 tick 成本
不自洽（`fps = (1 − 30×tick)/帧地板`，tick 27.5 ms 时理论应有 ~48 fps，不是 13）。
按 `docs/GPU动画_性能与缓存_20261127.md` §6 的口径纪律，单点测量不得当结论。

**M3 之后连跑三次**（开窗口，1000 僵尸 + 45 植物，`tools/_perf_r3_frame_attr.tscn`）：

| run | avg | p50 | p95 | fps | 步数/帧 |
|---|---:|---:|---:|---:|---:|
| 1 | 18.22 ms | 27.61 | 35.65 | 55 | 0.6 |
| 2 | 23.08 ms | 28.77 | 38.34 | 43 | 0.7 |
| 3 | 23.30 ms | 29.88 | 41.14 | 43 | 0.7 |

零逻辑地板（`no_tick_only`）：**1.90 ms（527 fps）**。

**读法（关键）**：平均 43–55 fps 是假象。逻辑 30 Hz、渲染 43–55 fps，
所以逻辑步只落在**一半左右的帧**上：

- 不带逻辑步的帧 ≈ **3.6 ms（277 fps）**
- 带逻辑步的帧 ≈ 3.6 + 24.6 = **28 ms** ← 这就是 p50
- 玩家感受是"每两帧卡一下"，不是"稳定 43 fps"

**结论**：`p50` 才是体感指标。要流畅必须让 `带步帧` 也进 16.7 ms，即 **tick ≤ 13 ms**；
要到 120 fps 体感则 **tick ≤ 7 ms**。当前 24.6 ms，差 2–3.5 倍。

---

## 12. 第四轮：四块一起做系统内字段共享（M4/M5/M6）

用户要求"四块一起做了"。四处全部落地，每处都是**系统内共享已读字段**
（不是 phase-major，跨系统顺序一行没动）。

### 12.1 深度排序（M5）：一次扫描拍快照

`refresh_zombie_depth` 原来每 tick 每单位要读 3 次坐标、2 次 `is_instance_valid`、
2 次 `z.line`（计数一遍、有序性校验一遍、排名一遍、写 z 一遍）。

改成：一次扫描把「有效性 / 行 / x」拍进三个数组（`_zx` / `_zline` / `_zvalid`），
`_depth_rows[line]` 里存的是 **bucket 下标**而不是僵尸引用，后面几遍只读数组。
`_depth_cmp` 也换成下标版（只读 `_zx`；完全重叠时才回退实例 id）。

| 项 | 改前 | 改后 | Δ |
|---|---:|---:|---:|
| `ctx 僵尸深度排序`（profiled） | 4.275 ms | **2.103 ms** | **−51%** |

`zombie_stage_test 4/5`（既有红项，不变）。

### 12.2 状态机（M6）：探针条件化 + 时钟按需推进 + bleeds 缓存

三处：

1. **`PerfProbe.begin/end` 提到调用点**。它内部虽然第一时间就 `if not enabled: return`，
   但那仍是一次静态函数调用（1000 单位 × 2 段 × 2 调用 = 每 tick 4000 次）。
   现在先读一次 `static var enabled`，关闭时只剩一次字段读。
2. **`time_in_state` 只在"会到时自动转移"的状态才推进**。它的唯一消费者是
   `auto_after` 比较；walk / eat 这类靠事件转移的状态没有 `auto_to`，推进它没有作用
   —— 而 `state_time_scale()` 每次都要问一次 `motion_rate()`（→ `buffs.move_multiplier()`）。
   全仓库 grep 确认 `time_in_state` **只在 `StateChart` 内部读写**，没有外部消费者。
3. **`ZombieBase._bleeds`**：`_tick_critical_bleed` 每 tick 每单位读一次
   `zombie_data.bleeds`，而 `zombie_data` 是带 `as` 转换的属性 getter。出生时定成 bool。

| 项 | 改前 | 改后 | Δ |
|---|---:|---:|---:|
| `chart 时间倍率` | 1.455 ms | **0.718 ms** | **−51%** |
| `chart 转移检查` | 1.098 ms | **0.747 ms** | −32% |
| `ent _on_tick` | 10.660 ms | **9.999 ms** | −6% |

### 12.3 视觉批（M6）：`motion_scale()` 的前两项摊进数组

推进循环里每单位要算 `motion_scale() = time_scale × speed_boost × host.motion_rate()`。
前两项是半常量（`time_scale` 出生定死，`speed_boost` 只在跨草坪线变），
摊进 `_tsb` 数组后循环里只剩 `host.motion_rate()` 一次调用。
`speed_boost` 的变化由 `_verify` 用一次 float 比较检测（变了就 drop，下一 tick 重填）。

**踩到同一个坑两次**：`_tsb` 先是 `PackedFloat32Array`，`_perf_m2_equiv` 立刻报
`sa_time` 60/60 不一致 —— 32 位截断让时钟累积与单个 double 差 1e-7 量级，
帧边界偶尔差一帧。换 `PackedFloat64Array` 后 **17/17 逐位相同**。

另一个必须记的浮点约束：`motion_scale()` 是 `maxf(0.0, time_scale * speed_boost * unit)`
（左结合），所以循环里必须写 `maxf(0.0, _tsb[i] * host.motion_rate())`，
不能写成 `base * _tsb * unit * walk_scale` —— 结合律不同就差 1ulp。

### 12.4 四块合计

| 项 | 1000 档 bare tick |
|---|---:|
| 四块之前 | 24.605 ms |
| 深度排序快照 | 24.021 |
| 探针条件化 + bleeds 缓存 | 22.959 |
| 状态机时钟按需 + 视觉批 `_tsb` | **22.575 ms** |

**真实帧时间（3 次重复，开窗口，1000 僵尸 + 45 植物）**：

| run | avg | p50 | p95 | fps | 步数/帧 |
|---|---:|---:|---:|---:|---:|
| 1 | 6.58 ms | 1.55 | 29.40 | 152 | 0.2 |
| 2 | 6.59 ms | 1.32 | 29.94 | 152 | 0.2 |
| 3 | 7.78 ms | 1.91 | 29.83 | 129 | 0.2 |

**读法**：平均 129–152 fps 是"空帧很快"的结果。逻辑 30 Hz、渲染 152 fps →
每 5 帧才 1 次逻辑步，所以：

- 空帧 **1.5 ms（660 fps）**
- 带步帧 1.5 + 22.5 = **24 ms（41 fps）** ← p95 29.4 ms 就是它
- **玩家感受到的是每秒 30 次、每次约 24 ms 的卡顿**

平均帧率从 43–55 提到 129–152（3 倍），但**卡顿幅度由 tick 决定，没变**。
要消除体感卡顿必须 `tick ≤ 5 ms`（带步帧才能压进 7 ms 以内），当前差 4.5 倍。

### 12.5 修正一条我自己写错的测试断言

`tests/zombie_walk_test` 里"动画时钟在推进"原来断言 `_sa_time > t0`。5 次重复里
**3 次红灯**：90 tick @30 Hz 正好 3 秒 = walk 一个完整循环，`_sa_time` 被
`fmod(_sa_len)` 回绕到接近 0（实测 `0.129 → 0.029`），不是没推进。
改成看**峰值** `t_max`，并给测试固定 `seed(777)`（消除 `_jitter()` 造成的起点波动）。
之后连跑 5 次 **5/5 全绿**。

### 12.6 回归

19 套测试 + 3 个探针，**新增失败 0**（`potatomine 43/46` 已用 `git stash` 对照确认既有）。
`_perf_m2_equiv 17/17`、`_perf_r4_batch_test PASS`、`_perf_r1_check 5/5`、`_perf_r3_roster_check PASS`。

### 12.7 累计账

| 阶段 | 1000 档 tick | 真实帧（avg / p95） |
|---|---:|---|
| 开工（60 Hz，改前） | 41.7 ms | 241 ms / — （4 fps） |
| 30 Hz + M1 + M2 | 27.5 ms | 76 ms（单次，已作废） |
| 索敌 + StateNode + 坐标 | 26.66 ms | 18–23 ms / 35–41 ms |
| M3 Move 字段共享 | 24.60 ms | 18–23 ms / 35–41 ms |
| **四块（本轮）** | **22.575 ms** | **6.6–7.8 ms / 29.4–29.9 ms** |

**tick −46%，平均帧率 4 → 129–152 fps（38 倍），p95 从 241 ms 降到 29.4 ms（8 倍）。**
但 p95 仍高于 16.7 ms，卡顿可感知 —— 下一步按 §11.3 的三条路走。

---

## 13. 第五轮：C# 可行性实测（换语言到底值不值）

### 13.1 环境

```
D:\godot\本体\cs\Godot_v4.7-stable_mono_win64\   ← 用户下载
GodotSharp/Tools/nupkgs/Godot.NET.Sdk.4.7.0.nupkg  ← 本地就有，无需联网
GodotSharp.4.7.0.nupkg 的 nuspec: <group targetFramework="net8.0" />
dotnet --list-sdks → 8.0.428 [C:\Program Files\dotnet\sdk]
```

**主项目在 mono 引擎下零差异验证**：`smoke_test 11/13`，与标准版完全一致，
且没有生成任何 `csproj` / `sln`（纯 GDScript 项目加 .NET 引擎不需要改文件）。

探针项目在 `ai_workspace/cs_probe/`（独立，不碰主项目）：`Bench.cs` + `BenchGd.gd`
同场景同 N=1000 同 REPS=200 跑同一组操作。

### 13.2 六个基准（同机同引擎，第二次稳定值）

| 操作 | GDScript | C# | 倍数 |
|---|---:|---:|---:|
| 纯数组循环（8 次读写/单位） | 73.9 ns | **6.5 ns** | **11.4×** |
| 对象字段访问 | 118.1 ns | **1.8 ns** | **65×** |
| 方法调用 | 128.3 ns | **6.8 ns** | **19×** |
| `Node2D.Position` 读写 | 246.9 ns | 221.5 ns | 1.1×（**几乎不变**） |
| `MultiMesh.SetInstanceTransform2D` | **59.7 ns** | 71.2 ns | **C# 慢 1.19×** |
| **C# 调 GDScript `Call()`** | — | — | **1422 ns** |

后两行是关键，且都与直觉相反：

- **引擎 API 换语言不会变快**（`Position` 持平，`MultiMesh` 反而慢）——它们本来就是
  native 调用 + interop，语言层不在路径上。
- **跨语言一次 1422 ns，是 GDScript 对象访问（118 ns）的 12 倍。**

### 13.3 这个数字否掉了"整段搬 C#"

`MoveComponent.tick()` 的 10.95 µs 分 12 段（§10.2 已逐条核过），它读
`host.position`、`_ground_node.position`、`visual.art_scale()`、`visual.current_anim_name`、
`visual.walk_scale`、`buffs.move_multiplier()`。假设每单位 60 次对象访问：

| | 每单位 |
|---|---:|
| GDScript：60 × 118 ns | **7 µs** |
| 搬 C# 后：60 × 1422 ns | **85 µs** → 慢 8 倍 |

**任何碰游戏对象的代码搬进 C# 都会变慢。只有"纯数组 + 原生类型"的循环能吃那 11–65 倍。**

### 13.4 尝试与结果：`_advance` 的数组化

唯一形状接近纯数组的是视觉批的 `_advance`。做了两件事：

**（1）`motion_rate()` 零 buff 快路（保留，净收益）**

`BuffComponent` 空表时会把 `enabled` 置 false，所以 `enabled == false` ⟺ 无 buff ⟺
`motion_rate() == 1.0`。准入时把 `z.buffs` 存进 `_buffs[i]`，`_verify` 判它；
无 buff 单位的 `ms` 直接用 `_tsb[i]`（已含 `time_scale × speed_boost`），
推进循环里不再调 `host.motion_rate() → buffs.move_multiplier()`。

| 档 | 改前 | 改后 |
|---|---:|---:|
| **500 僵尸** | 12.554 ms | **11.616 ms（−7.5%，std 0.208，5 次重建）** |
| 1000 僵尸 | 22.575 ms | 23.260 ms（std 0.398，判为波动） |

**（2）"推进循环零对象访问"——做不到，已回退**

想让 `_advance` 完全不碰组件对象，就必须把 `_sa_time` / `_sa_frame` / `_last_tint`
的写回推迟到"单位退出批次时"。改了之后 `_perf_m2_equiv` 立刻报
`sa_time` 60/60 不一致、`sa_frame` 60/60、`uframe` 27 处。

根因不是实现 bug：**`_sa_time` 是 VisualComponent 的公开状态**，探针、调试指令栏、
`_tick_gpu` 的回退分支都会读它。只在退出时回写，就让批内单位读到上一 tick 的旧值。

**结论：本项目的热循环被"每单位一组组件对象"锁死。**
`_advance` 4.2 µs/单位里，对象访问约 0.94 µs、数组约 0.55、引擎 API 0.3，
剩下 **2.4 µs 是 GDScript 解释器开销**——这部分只有换语言能省，
但换语言后对象访问变成 1.42 µs × 8 次 = 11 µs。**两头堵死。**

### 13.5 诚实的结论

**C# 是正优化，但不是"换引擎就快"。** 它要求：

1. 先把每单位热状态**全部搬出组件对象**变成纯数组（数小时到数天的重构）
2. 再把这批纯数组循环搬 C#（吃到 11–65 倍）
3. **组件对象只保留在"进出批次"的边界上**

只做 2 不做 1，会因 1.42 µs 的跨语言成本变慢 8 倍。

按 1+2 都做完的乐观估算（纯外推，**未端到端验证**）：
1000 档 tick 22.5 → 约 2–3 ms，500 档约 1–1.5 ms，120 fps 体感可以达标。

**当前状态（本轮结束）**：500 档 tick **11.616 ms**。
120 fps 带步帧 = 0.98 + 11.62 = 12.6 ms > 8.33 ms 预算，仍每 4 帧掉一次；
**60 fps 完全达标**（预算 16.7 ms，余量 5 ms）。

---

## 14. 第六轮：release 构建（最大的单项，且有真 bug）

### 14.1 debug 与 release 的实测倍率

`tools/_perf_build_info.tscn` 确认：`OS.is_debug_build() = true`、`has_feature(debug) = true`。
**此前所有性能数字都是 debug 构建下的**（编辑器二进制跑项目必然是 debug）。

最小项目对照（`ai_workspace/gd_rel/`，同代码同 N 同轮数，debug 用编辑器二进制、
release 用导出 exe）：

| 操作 | debug | release | 倍数 |
|---|---:|---:|---:|
| 纯数组循环 | 65.9 ns | 49.6 ns | 1.33× |
| 对象字段访问 | 116.1 ns | 96.1 ns | 1.21× |
| **方法调用** | 147.1 ns | **66.2 ns** | **2.22×** |

**社区说的“debug 慢 5–10 倍”对本项目不成立**——我们的成本在对象/数组访问，
不在方法分派检查。真实倍率是 1.29×。

主项目同探针（`ai_workspace/rel/pvz2_perf.exe`，5 次重建）：

| 档 | debug | release | 倍数 |
|---|---:|---:|---:|
| 500 僵尸 | 11.616 ms | **8.954 ms** | **1.30×** |
| 1000 僵尸 | 23.260 ms | **18.254 ms** | **1.27×** |

### 14.2 release 暴露两个真实缺陷（debug 静默）

**这是本轮最重要的产出。** 两个都是 TypedArray 在 release 下拒绝写入失效引用：

```
ERROR: Attempted to set an object of type 'Object' into a TypedArray,
       which does not inherit from 'Node2D'
```

1. **`ZombieVisualBatch` 的对象引用数组**（`_vis` / `_mm` / `_gnode` / `_buffs`
   原来是 `Array[VisualComponent]` 这类 TypedArray）。实体 `queue_free` 后引用失效，
   数组里仍留着已释放节点；release 下赋值被拒 → `_drop()` 的尾交换被静默跳过 →
   **数组错位，1000 单位档直接在 `_setup()` 阶段中断**。
   修：全部改成无类型 `Array`，正确性由 `_verify()` 的 `is_instance_valid` +
   `release_all()` 的清空保证。
2. **`ObjectPool.register()` 的 `free_list` 是 `Array[Node]`**。池里的节点被外部
   `queue_free` 后 append 会被拒 → 池子静默丢项。
   修：局部变量改无类型 `Array`。

M5 那一轮我已经改过 `release_all()` 先清数组，但没意识到根因是 TypedArray 本身。

### 14.3 M7（art_scale 缓存 + move 里 motion_scale 直算）：debug 有效，release 零收益

| | debug 500 档 | release 500 档 |
|---|---:|---:|
| M7 之前 | 11.616 ms | 8.925 ms |
| M7 之后 | **10.386 ms（−10.6%）** | **8.954 ms（±0）** |

原因：M7 省的是**方法调用开销**，而它在 release 下只有 66 ns（debug 147 ns）。
debug 下那 10.6% 是假象。

**教训：所有性能优化必须用 release 构建验收。** 本报告 §10–§12 的 debug 数字
只能作相对排序，不能代表玩家实际体验。

### 14.4 当前真实状态（release）

| 档 | tick | 120 fps 带步帧（0.98 + tick） | 判定 |
|---|---:|---:|---|
| 500 僵尸（实战档） | **8.954 ms** | 9.93 ms | 超预算 1.6 ms |
| 1000 僵尸 | 18.254 ms | 19.2 ms | 超预算 10.9 ms |
| **60 fps** | — | 预算 16.7 ms | **完全达标，余量 7.7 ms** |

### 14.5 交付物

- **可玩 release 版**：`build/pvz2_release.exe`（314 MB，含全部改动）
- 对照探针：`ai_workspace/rel/pvz2_perf.exe`
- 最小 debug/release 基准项目：`ai_workspace/gd_rel/`（含可复现的 `export_presets.cfg`）
- 构建检查探针：`tools/_perf_build_info.tscn`

导出方式（release 才代表玩家体验）：

```powershell
"D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --headless --path . `
  --export-release "Windows Desktop" "build/pvz2_release.exe"
```

注意：`--export-release` 会用 `.godot/exported/` 缓存，**改脚本后要删缓存再导**，
否则打出来的是旧代码（本轮踩过：exe 时间戳不变、报错依旧）。

### 14.6 剩余差距与结论

120 fps 还差 1.6 ms（500 档）。release 下四块成本按 debug 比例折算：
move ≈4.2、状态机 ≈2.5、视觉批 ≈1.4、深度排序 ≈0.9 ms。

**方法调用这条路已证明在 release 下没有空间。** 剩下能动的只有 Godot 对象访问
（release 下仍 96 ns/次），即 ECS 式数组化——与 §13.5 的结论一致，
只是系数从 11 倍降到 1.2 倍，收益更小、代价不变。

**决策建议：锁 60 fps。** 当前 release 版在 500 档有 7.7 ms 余量，
帧时间稳定；120 fps 需要的数据化重构代价与收益已不成比例。

---

## 15. 第七轮：治"手感怪"（M8 位置插值 + M9 姿态插值）

### 15.1 诊断：两种"卡"要分开

用户反映"玩起来卡卡、动画手感怪"。这不是掉帧，是**离散化**：

| 现象 | 原因 | 治法 |
|---|---|---|
| 僵尸移动一格一格跳 | 逻辑 30 Hz，位置每 33 ms 更新一次；渲染 60–144 fps 只是重复同一位置 | **M8 位置插值** |
| 动画一顿一顿 | 烘焙数据 30 fps，帧号每 33 ms 跳一次，中间帧重复 | **M9 姿态插值** |
| 真的有帧超预算 | tick 8.95 ms 落在单帧（120 fps 预算 8.33 ms） | 锁 60 fps |

`physics/common/physics_interpolation` 是 **false**，代码里从没碰过。
而且 Godot 内置插值只作用于 `Node2D.transform` —— 我们的僵尸在 GPU 层直写
`MultiMesh` 实例变换，完全绕过 Node2D，内置插值管不到。**必须自己做。**

### 15.2 M8：位置插值

`ZombieVisualBatch` 加位置双缓冲（`_ppx/_ppy` = 上一 tick，`_pcx/_pcy` = 本次），
`BattleContext._process` 每渲染帧调：

```gdscript
visual_batch.write_interpolated(Engine.get_physics_interpolation_fraction())
```

`write_interpolated()` 里 `pos = lerp(prev, cur, alpha)` 写进 MultiMesh。
物理 tick 里仍然直接写一次（headless / 无渲染帧环境下是唯一位置来源）。

代价：每渲染帧每单位一次 `set_instance_transform_2d`（71 ns），500 单位 **0.036 ms**。

### 15.3 M9：GPU 姿态插值（对齐参考实现的 `CurrentPoseIndex / NextPoseIndex / Blend`）

**关键技巧：不动 custom data 的通道布局。** custom 只有 4 个 float，tint 占 3 个。
参考实现用 160 B 的每实例块放 `Blend`，我们放不下。方案是把 blend 编进**帧号的小数部分**：

```
INSTANCE_CUSTOM.x = fbase + local_frame + blend    （浮点帧位置）
```

shader 里 `floor()` 取当前帧、`fract()` 取权重，在相邻两帧之间 `mix` 矩阵：

```glsl
float fa = floor(ff);
float blend = ff - fa;
vec4 t0 = vec4(mix(fetch(part, 0, ya), fetch(part, 0, ya + dy), blend).xyz, /*visible 硬切*/);
```

**三条必须硬切、不能 mix 的量**（mixing 会让画面花）：

1. **UV**（t2）—— 相邻帧的部件可能指向不同图块，插值会采样到别的图。
2. **visible**（`t0.w`）—— 插出 0.5 会让 `if (t0.w < 0.5)` 变成半透明，应取当前帧。
3. **逐帧 modulate**（t3）—— 颜色插值无意义。

只有部件矩阵（平移 + 缩放为主）参与插值，线性近似够用。

动画时钟本身也做双缓冲（`_tp` / `_time`），在 `write_interpolated()` 里插值后
再算 `ff` —— 否则 blend 值每 33 ms 才跳一次，画面仍是离散的。
**循环回绕那一 tick 不能插值**（`fmod` 把时间拉回起点，插值会反向播一帧），
检测到 `_time < _tp` 就直接取当前值。

代价：部件采样从 3–4 次翻到 6–8 次（1000 单位约 40k → 80k 采样，GPU 无压力）；
每渲染帧多一次 `set_instance_custom_data`（71 ns）。

### 15.4 验证

- `_perf_m2_equiv`：**17/17 逐位相同**（探针的 `cu_frame` / `uframe` 改成比较整数部分，
  因为 SOA 侧现在传浮点帧、CALL 侧 `push()` 仍传整数）
- 回归 12 套：与基线一致，**新增失败 0**
- Shader 真实渲染验证：100 僵尸档 **840 fps / p95 3.38 ms**，无编译错误
- 可玩版：`build/pvz2_release.exe`

### 15.5 剩余未做的事

参考实现还有一条没借鉴：**每实例 160 B 的 GPU 块**（`RootBasis / RootOrigin / Color /
Clock / Clip / Blend / Effects / LayerMask / Environment`），那是配合自定义 culling
与 draw phase 的整套体系，Godot 4 的 2D 管线没有对等入口（§1 已判 `NOT_APPLICABLE`）。
当前"blend 编码进帧号小数"是在 4 float 限制下的等价手段。
