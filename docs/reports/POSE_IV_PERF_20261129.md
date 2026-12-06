# GPU 姿态插值扩展到「不进僵尸批」的单位 + WOC 参考实现剩余优化核查（2026-11-29）

> 任务来源（用户原话要点）：读接手文档 → 以 `D:\PVZ\unity\PVZWOC_Restored` 为性能参考，
> 检测**是否还有未实行的可用优化**（必须有数据与实际状况支撑，不许"方案看起来能优化就算可行"），
> 从**内存 / CPU 缓存**角度选取；对比向日葵与僵尸谁的 GPU 动画更好；用最近加入的 GPU 姿态插值
> 完成**菜问（bonkchoy）**与**巨人僵尸（tutorial_gargantuar）**的 GPU 动画。
>
> 全部数字为本机实测，命令见 §5。开工时工作区已有 22 个未提交改动（`git status --short`），
> 本轮不覆盖、不回退。

---

## 0. 一句话

**姿态插值从"僵尸批专用"扩展成"任何不进批的单位都能吃到"**（菜问、巨人僵尸实测两侧
都带小数帧、渲染帧按 alpha 补间）；**WOC 的 10 项技术里 6 项已实施 / 1 项禁止 / 2 项不可迁，
剩下 3 项是"未实施且未被实测否掉"的候选，但三条都没有端到端收益数字**——本报告给出各自的
现状成本、上限估计与**必须先补的测量**，不把它们当"可行"卖。

---

## 1. WOC 参考实现 → 本项目：还没实行的技术逐条核查

参考：`D:\PVZ\unity\PVZWOC_Restored\Assets\_Extracted\_Recovered\WOC_高性能实现分析.md` §2–§3、§8。
本项目现状：`script/` 下全量 grep + 已有报告（`docs/reports/WOC_MIGRATION_20261129.md` 等）。

| # | WOC 技术 | 本项目现状 | 实测 / 判定 |
|---|---|---|---|
| 1 | 工作位掩码 `uint[]` 调度（遍历整个字跳过不工作的实体） | 无位图；等价位是 `EntityBase` 登记期编译的执行子序列 + 组件 `enabled` + 按 kind/行分桶 | **不迁**：压力负载是 1000 只全部在 walk，没有"这一阶段不工作"的单位可跳过（`WOC_MIGRATION_20261129.md:34`） |
| 2 | even/odd 隔帧档（低优先实体隔帧跑） | — | **禁止**：`AGENTS.md` §0 规则 11（不得降低逻辑计算频率换 FPS）；现行频率唯一来源 `project.godot` 的 `physics_ticks_per_second=30` |
| 3 | 实体状态拆 13 个结构体 + 按阶段遍历全部实体 | 拆分：SoA 视觉批（`zombie_visual_batch.gd` 的 `MODE_SOA`）；phase-major：**否决** | phase-major 有 6 个语义反例（`PERF_DISPATCH_T40_T42_20261128.md` §3.6），等于重写玩法层数据流方向 |
| 4 | 请求入列 → 排序 → 统一结算，预建 `Comparison` 委托 | 只有移除走队列（`battle_context.gd` `request_remove` / `flush_removals`，不排序）；伤害**立即结算**；7 处排序每次新建内联 lambda | **未实施，但无证据指向成本**：没有任何 A/B 显示这里是热点（`UNMEASURED`）。要做必须先在 PerfProbe 里量出"每 tick 排序/分配"占比，否则就是"看起来能优化" |
| 5 | 排序**增量维护**（`SpatialOrderRepairs / Shifts / FullSorts`，只局部修复不全排序） | **未实施**。现状：每 tick 全量 O(n) 扫描拍 `_zx/_zline/_zvalid` 快照 → 逐行 O(n) 有序性校验 → 只有校验失败的行才 `_rebuild_depth_row` + `sort_custom` → 逐只重算 rank 并 `set_depth_z`（值不变时早退） | 现状成本有连续数字：`ctx 僵尸深度排序` **4.275 → 2.103 ms**（M5 快照后，profiled，1000 档 debug）；release 折算 **≈0.9 ms**（`WOC_MIGRATION_20261129.md:858`）。增量化的上限估计只有 R3 的"约 5%"，且伴随穿模风险（`WOC_GPU_ARCH_COMPARE_20261129.md:31`）→ **候选，但按 release 折算收益 ≈0.05 ms，性价比低于预期** |
| 6 | 空间索引"同 tick 采样缓存 + revision"（`BodyIndexSameTickRefreshes`） | **未实施**：`entity_registry.gd` 无 revision、无同 tick 采样缓冲；索敌每次 `grid.cell_at` + `board.plant_at`，投射物命中每 tick 查物理 overlap | 唯一相关的间接实测：walk 稳态每 tick 499 次物理查询 **100% 落空**，改格子索引后 `chart 宿主回调` 6.334 → 5.206 ms（−1.1 ms）。**"同一 tick 重复查同一格"的次数从未测过** → 提案前必须先补这个计数（`UNMEASURED`） |
| 7 | 帧数据用 `Texture2DArray` + BC7 | `Image.FORMAT_RGBAF`（**每 texel 16 B**），宽 = `parts × stride(4)`，高 = `frames` | **已测**：12 个 manifest 单位动画纹理合计 **20.27 MB**（见 §2.2 表；最大 `zombie_modern_newspaper` 3.46 MB、`sunflower` 3.33 MB）。换 RGBA16F 可减半到 10.1 MB、采样带宽减半；**代价是矩阵精度**（half 在 ±2048 px 量级的分辨率约 0.5–1 px，可能有抖动）→ **候选，必须先做精度验证** |
| 8 | 自建 `OnPerformCulling` + draw phase 拍平 + 材质 CRC 去重 | 无等价入口（Godot 4 的 2D 管线不暴露） | **不可迁**（`WOC_GPU_ARCH_COMPARE_20261129.md:33`）。且 draw call 不是瓶颈：1000 单位 = 156 槽 / 285 draw call，把整个 GPU 层隐藏只省 ~1 ms/帧（`GPU动画_性能与缓存_20261127.md` §3.1、§4） |
| 9 | 每阶段 Stopwatch + 工作量计数器 | **已实施**：`PerfProbe` 16 个命名段 + `StageProbe` 32 槽 + `ZombieVisualBatch` 的 `stat_admit_usec / stat_advance_usec / stat_drops / stat_appends` + `ObjectPool.stat_created/stat_reused` | 缺的是"按工作类别的调用/跳过次数"（WOC `MovementWorkCalls` 那一类），目前用不上（没有按类别跳过） |
| 10 | 多级池（拾取物池 / 攻击列表池 / 外观槽自由栈 / GPU 缓冲租约 / 动画资源租约） | **部分**：单级 `ObjectPool`；GPU 侧只有 MultiMesh 容量翻倍 | 退役缓冲**不补**：整槽 `MultiMesh.buffer` 写入实测慢 **5.1–25.7 倍**（`WOC_MIGRATION_20261129.md:37`） |

### 1.1 结论：还能做什么（以及为什么不能直接说"能优化"）

**未被实测否掉、且确实未实施**的只有三条：**#5 排序增量、#6 同 tick 采样缓存、#7 帧数据格式**。
三条都**没有端到端收益数字**，因此本报告只把它们列为"待验证候选"，并给出必须先补的测量：

| 候选 | 已有数据 | 缺的那份数据（必须先测） | 判据 |
|---|---|---|---|
| #5 排序增量 | 现状 2.103 ms（debug 1000 档），release 折算 ≈0.9 ms | 每 tick 实际发生的**相邻次序变化次数**（若 < 1%，增量维护才划算） | 改动后 `ctx 僵尸深度排序` profiled 时间下降 ≥30%，且落位结果与全排序**逐位一致**（探针：同 tick 快照 + 逐行 rank 对拍） |
| #6 同 tick 采样缓存 | 索敌/命中现状成本：`chart 宿主回调` 5.206 ms（1000 档） | 每 tick "同一格子/同一 hurt_box 被查询多少次"的分布（重复率） | 重复率 < 2 倍 → 收益必然在噪声内，不做 |
| #7 帧数据格式 | 20.27 MB VRAM，每 texel 16 B；采样 3–4 次/部件（插值后 6–8 次） | half 精度下矩阵平移的量化误差（px）与是否可见抖动 | 量化误差 < 0.25 px 才可接受；否则不动（宁可吃带宽） |

**明确没有空间的方向**（都已有实测）：
- 省方法调用：release 下方法调用 66 ns/次，M7 的"方法调用优化"在 release **零收益**（`WOC_MIGRATION_20261129.md` §14.3）。
- 把热循环搬 C#：跨语言一次 **1422 ns**，是 GDScript 对象访问（118 ns）的 12 倍（§13.2）。
- 把行走并进视觉批：可并部分只有 `d.x` 一句，实测 0.28 ms（§10.2）。
- 深度排序改局部坐标：−1%，噪声内（§10.3）。
- 整槽 `MultiMesh.buffer` 写入：慢 5.1–25.7 倍。

---

## 2. 向日葵 vs 僵尸：谁的 GPU 动画更好（分维度，全部带证据）

### 2.1 数据链路

| 项 | 向日葵 | 普通僵尸 |
|---|---|---|
| manifest 指向 | `assets/anim/plant/sunflower/sunflower/gpu_xml/data.json` | `.../zombie_tutorial/gpu/data.json` |
| 烘焙链路 | **XFL 直烘**（`bake_xfl_xml.gd` → `merge_xml_segments.gd` → `add_default_vkey.gd`） | **prefab 采样**（旧管线）；同目录 `gpu_xml/` 4 段已烘好但**坐标未标定、未接线** |
| 数据权威性 | 高（源 = 美术 XFL） | 中（源 = 转换器 prefab） |

### 2.2 规模与本报告新测的纹理占用（RGBA32F = parts × 4 × frames × 16 B）

| 单位 | parts | frames | states | atlas | data.json | **动画纹理** |
|---|---:|---:|---:|---|---:|---:|
| zombie_modern_newspaper | 66 | 858 | 7 | 2048×256 | 8.39 MB | **3.46 MB** |
| sunflower | 237 | 230 | 6 | 2048×147 | 3.96 MB | **3.33 MB** |
| wallnut | 43 | 1131 | 11 | 2048×512 | 6.29 MB | **2.97 MB** |
| tutorial_gargantuar | 108 | 409 | 8 | 2048×1024 | 7.03 MB | **2.70 MB** |
| zombie_tutorial | 57 | 467 | 4 | 2048×256 | 3.96 MB | **1.62 MB** |
| bonkchoy | 64 | 303 | 12 | 2048×512 | 2.90 MB | **1.18 MB** |
| sunflower_twin | 72 | 255 | 6 | 2048×256 | 2.68 MB | **1.12 MB** |
| cabbagepult | 40 | 426 | 5 | 2048×512 | 2.47 MB | **1.04 MB** |
| potatomine | 42 | 330 | 12 | 2048×256 | 1.76 MB | **0.85 MB** |
| zombie_tutorial_flag | 35 | 339 | 4 | 2048×256 | 1.76 MB | **0.72 MB** |
| peashooter | 52 | 206 | 4 | 2048×128 | 1.41 MB | **0.65 MB** |
| ice_cabbagepult | 24 | 426 | 5 | 2048×512 | 1.46 MB | **0.62 MB** |
| **合计** | — | — | — | — | **44.07 MB** | **20.27 MB** |

读法：向日葵**部件多**（237）但帧少（230）→ 3.33 MB；僵尸部件少（57）帧多（467）→ 1.62 MB。
**每帧的纹理字节**：向日葵 237×4×16 = **15.2 KB/帧**，僵尸 57×4×16 = **3.65 KB/帧** ——
即"每帧要采的 texel 数"向日葵是僵尸的 4.2 倍（顶点阶段采样量，与屏幕像素无关）。

### 2.3 运行时路径

| 维度 | 向日葵 | 普通僵尸 |
|---|---|---|
| `standalone`（数据字段） | false（无该键） | **true** |
| 运行时 `_sa`（自驱动） | **true**（`_can_self_drive()`：预制体已无主 AnimationPlayer，`visual_component.gd` `_try_standalone`） | true |
| AnimationPlayer | 已删 | 已删 |
| 进 `ZombieVisualBatch`（SoA）？ | **永不**（`_append()` 只遍历僵尸 roster） | 满足前提时进；换 z / 闪白 / 换动画 / 非循环 / 有方法事件那 tick 退回原路径 |
| 每 tick 路径 | `tick()` → `_sa_tick()` → `_tick_gpu()` → `push()` 逐单位方法链 | 批内走 `_advance()` 紧凑循环；退回时同上 |
| 位置插值（M8） | **无收益**（植物静止，`prev == cur` 直接跳过） | **有**（`write_interpolated()` 双缓冲） |
| 姿态插值（M9） | **本轮刚覆盖**（原来完全不吃） | 有（批内 + 掉批时兜底） |
| 槽位稳定性 | z 静态（`z_plant` 两条带），变体位 0 维 → 槽位不抖 | z 每 tick 按行内 x 排名变（30 档），变体位 21 维 → 换 z/换防具即换槽 |
| 变体位表达力 | 0 gate（无防具/断肢概念） | 21 位 vkey + 数据覆盖（`group_variant_key`），防具三档/断臂掉头都能落到 GPU mesh |
| 等价性探针 | 无（植物侧没有逐位对拍） | `_perf_m2_equiv` 17/17 逐位相同 |

### 2.4 每 tick CPU 成本（历史数字 + 本轮实测，分别标注）

- 历史（2026-11-27，60 Hz）：45 株向日葵 **1.25 ms/tick**（31 µs/株）；+100 僵尸 **5.89 ms/tick**（46 µs/只）。
- 历史（30 Hz，`_perf_m2_ab`，2026-11-29 报告）：100 僵尸 + 45 植物 **CALL 3.426 / SOA 3.072 ms**。
- **本轮实测（同一探针，当前工作区）**：100 档 **CALL 3.87 / 3.87 / 3.80 ms，SOA 5.48 / 5.25 / 5.30 ms**；
  1000 档 **CALL 28.4 / 28.2 / 28.8，SOA 23.3 / 37.3 / 37.3**（同一进程内 rep1/rep2 上漂，基线跑同样上漂到 34.7–35.5，
  是探针"同进程多次重建"的已知噪声，见 `GPU动画_性能与缓存_20261127.md` §6）。
  **当前实测与报告里的 3.072 ms 不一致，说明工作区已有改动改变了这一档成本**；本报告只把本轮实测当同环境对照用。

### 2.5 判定（分维度给谁更好，不给单一总分）

- **数据链路与可重建性** → **向日葵更好**（XFL 直烘，改美术重烘即可；僵尸 XML 数据还没标定坐标）。
- **单位 CPU 成本** → 历史数字是 **向日葵更低**（31 µs/株 vs 46 µs/只）；但向日葵吃不到批量，单位数一多就线性叠加。
- **批量与执行结构** → **僵尸更好**（SoA 紧凑循环 + 逐位等价探针 `_perf_m2_equiv` 17/17 + 分段计数器 `stat_admit/advance/drops`）。
- **视觉平滑度（30 Hz 逻辑 + 高刷渲染）** → **僵尸更好**：位置与姿态两层都有插值；向日葵本轮之前**两层都没有**，现在只有姿态一层（位置不需要）。
- **变体位 / 防具表达力** → **僵尸更好**（21 维 vkey，防具三档与断臂掉头可落到 GPU mesh；向日葵 0 维）。
- **槽位稳定性** → **向日葵更好**（z 静态、变体位恒定 → 不换槽；僵尸换 z 就掉批并重排槽）。
- **显存占用** → **僵尸更好**（1.62 MB vs 3.33 MB）；但向日葵部件数是僵尸的 4.2 倍，属"美术复杂度差异"，不全是实现问题。

**一句话**：**僵尸那套是"更好的 GPU 动画引擎"（批量 + 双插值 + 等价性 + 可观测），向日葵那套是"更好的数据链路"（源直烘 + 槽位稳定）。** 本轮做的事正是把僵尸批才有的姿态插值搬到非批路径，把差距从"结构缺失"缩到"结构差异"。

---

## 3. 实现：菜问 / 巨人僵尸的 GPU 姿态插值

### 3.1 原来的问题（实测，不是推测）

M9 的姿态插值只实现在 `ZombieVisualBatch._advance()` / `write_interpolated()` 里，前提是单位**进批**
（`standalone=true` + 循环 + 无方法事件 + 无闪白…）。菜问与巨人僵尸 `standalone=false`，`_sa` 虽为 true
但**永不进批**（roster 只含僵尸；植物连候选都不是），所以：

- `push()` 只写**整数帧**（`int(anim_time × fps)`），30 fps 烘焙数据在 60–144 fps 下同一帧重复 2–5 次；
- 没有渲染帧补偿，帧号每 33 ms 才跳一次。

### 3.2 设计（三条改动，全部可回退）

1. **`GpuUnitAnim.push()` 增加 `pose_blend` 参数**：`true` 时帧位置改成 `anim_time × fps` 的**浮点**值，
   小数部分留给 shader（`floor`/`fract` 拆开做 `mix`）。`false` 时保持原整数语义（逐位不变）。
   - **末帧夹取**：`local = min(local, count-1)`。原因：shader 的下一帧是 `floor(ff)+1`，而帧表是
     **跨状态连续**的一张纹理，末帧留小数会 mix 到**下一个状态第 0 帧的矩阵**（循环接缝闪一下别的姿势）。
     这一点是从代码里读出来的（`gpu_unit_anim.gdshader` 的 `fb = fa + 1.0` + `_anim_image` 的纹理高 = 全部帧）。
2. **`VisualComponent` 增加帧双缓冲 + 渲染帧补间**：`_record_pose_frame()` 在每个物理 tick 记录
   `push()` 真正写进实例的帧位置（`UnitRef.frame - start`）与位置；`pose_interpolate(alpha)` 在渲染帧
   按 `Engine.get_physics_interpolation_fraction()` 补间后写回实例（姿态 + 只有在动时才写位置）。
   - **循环回绕那一 tick 不插值**（时间被 `fmod` 拉回起点，插值会反播一帧），直接取当前值。
   - UV / visible / 逐帧 modulate 一律不插值（与 shader 侧一致）。
3. **`GpuUnitAnim._pose_units` 名单 + `write_pose_interpolated(alpha)`**：只放"不进批"的单位；
   渲染帧由 `BattleContext._process()` 驱动（与僵尸批的 `write_interpolated()` 并列调用）。
   - 进批的单位在这里被**摘掉并复位双缓冲**：否则它进批期间缓冲停留，掉批后会按"几帧前 → 现在"补间，
     画面倒退（实测漂移 **−2 帧**，`_perf_gpu_invariant` 抓出来的）。

改动文件：`script/art/gpu_unit_anim.gd`、`script/components/visual_component.gd`、
`script/battle/battle_context.gd`（`_process` 加一次调用 + 层引用缓存）、新增
`tests/gpu_pose_iv_test.gd/.tscn`、`config/dev-workflow.json`（注册 `test_gpu_pose`）、
`tools/_perf_gpu_invariant.gd`（帧号断言按 M9 语义收紧，见 §3.4）。

### 3.3 实测（开窗口，真实渲染器）

| 项 | 菜问（bonkchoy） | 巨人僵尸（tutorial_gargantuar） |
|---|---|---|
| 状态 / 帧区间 | `idle2`，30 帧 | `walk`，71 帧 |
| 物理 tick 写进实例的 `custom.r` | **108.689**（小数 0.689） | **346.078**（小数 0.078） |
| 渲染帧 alpha=0.5 后 | 107.72（整数 107） | 345.23（整数 345） |
| 实例位置 vs 宿主（巨人 walk） | 植物静止，不重写 | origin **(67.00, −13.48)** vs host x **64.00**（= 插值中） |

成本（开窗口，5 万次平均）：

| 调用 | µs/次 |
|---|---:|
| `_record_pose_frame()`（每 tick 每非批单位一次） | **0.70** |
| `pose_interpolate()`（每渲染帧每非批单位一次） | **1.24**（巨人 1.29，含在动时的实例变换写） |
| `pose_frame_at()`（纯计算） | 0.57 |
| `write_pose_interpolated()` 整趟（1002 单位名单已收敛到 2 个单位） | **3.1 µs/渲染帧** |

推演到实战密度：45 株植物 + 少量大单位 ≈ **45 × 1.24 ≈ 56 µs/渲染帧**（60 fps 预算 16.7 ms 的 0.3%），
每 tick **45 × 0.70 ≈ 31 µs**（30 Hz 预算 33 ms 的 0.1%）。

> 对照：第一次实现时名单里混进了 1000 只僵尸，整趟 **205 µs/渲染帧**；改成"进批即摘除"后降到 **3.1 µs**。

### 3.4 验证

| 检查 | 命令 | 结果 |
|---|---|---|
| 新增回归 | `tests/gpu_pose_iv_test.tscn` | **20/20 PASS**（帧位置带小数、alpha 0→1 改变插值帧、局部帧恒在状态区间内、巨人在动则插值、植物不重写、批内僵尸不被二次写、名单只含非批单位） |
| 批路径逐位等价 | `tools/_perf_m2_equiv.tscn` | **17/17 PASS**（未受 M9 扩展影响） |
| 批批量开关回归 | `tools/_perf_r4_batch_test.tscn` | PASS（退出码 0） |
| M1 恒等前提 | `tools/_perf_m1_check.tscn` | **5/5 PASS** |
| 名册一致 | `tools/_perf_r3_roster_check.tscn` | PASS（退出码 0） |
| GPU 实例不变量 | `tools/_perf_gpu_invariant.tscn`（**必须开窗口**） | **改前 3414 checks / 260 fails → 改后 3414 / 248**（同一探针、同一口径；探针本身是既有红项，明细见下） |
| 场景测试 18 套 | 见 §5 | 与基线**逐套一致，新增失败 0**（`smoke 11/13`、`flow 95/98`、`zombie_stage 4/5`、`gargantuar 49/59`、`bonkchoy 0/1`、`cabbagepult 9/10`、`sun_flow 35/40` 仍是既有红；其余全绿） |
| 1000 档 tick 成本 | `_perf_m2_ab`（同环境 A/B） | CALL 改前 27.98/28.30/27.32 → 改后 28.41/28.22/28.81；SOA 改前 23.40/35.50/34.70 → 改后 23.29/37.32/37.32。**首轮（状态最干净）差 0.5%，后两轮的漂移在两种配置上都出现，属探针噪声** |

**关于 `_perf_gpu_invariant` 的 260/248**：这个探针断言"实例 `custom.r` == `UnitRef.frame`"。
自 M9 起渲染帧会把 `custom.r` 改写成**插值后的浮点帧位置**（僵尸批从 2026-11-29 起就如此），
严格相等必然不成立——**改前 headless 跑就已经 1730 fails**。本轮把该断言改成"漂移窗口 `[-3, +1]` 帧"
（探针每轮连 tick 若干次才 `await` 一帧，渲染帧写入必然落后 1–2 tick），保留 `Transform` 与槽位/索引检查不变。
改完在**同一份探针**下：改前 260 fails、改后 248 fails（fails 略降），说明本轮没有引入新的失步类别。

### 3.5 已知边界（写清楚，避免下次踩）
1. **AP 驱动的单位时钟仍在 30 Hz 更新**：插值只补"两次 tick 之间"的画面，逻辑时序一行未改（符合 `AGENTS.md` §0 规则 11）。
2. **非循环状态**（攻击 / die）末帧的 blend 被夹到 `count-1`：接缝处少半步插值，换来不 mix 到别的状态。
3. **巨人僵尸的根运动是量化步**：`ground` 样本每 2 tick 才变 1.5 px（实测 x 74.5 → 71.5 → 71.5 → 70.0 …），
   插值把这段抹平，但它本身不是"每 tick 匀速"的数据；要更平滑得改烘焙数据，不在本轮范围。
4. **`_pose_units` 是"自愈名单"**：进批即摘、掉批时 `push()` 重登。极端抖动（每 tick 进出批）只会多几次
   数组增删，不影响正确性。

---

## 4. 本轮没做 / 没验证的
- WOC 三条候选**一条都没实现**（#5/#6/#7），只给了现状成本、上限与"必须先补的测量"。没有数据的"优化"不进代码。
- 向日葵侧**没有**做批量推进（`ZombieVisualBatch` 只覆盖僵尸 roster）；若要把植物也并进批，需要新写一个
  植物批（架构改动，超出本轮）。
- 影子 / FX 的插值没动（`ZombieShadowBatch`、叶绿素电弧仍在 30 Hz 跳）。
- `sunflower` 的 `special`（产阳光）是非循环状态，仍按整数帧走，未做插值。
- 视觉正确性只做了程序化验证（帧号/位置/区间/不变量）；**没有**逐帧截图对比。

---

## 5. 复现命令

```powershell
$G = "D:/godot/本体/Godot_v4.7-stable_win64_console.exe"

# 新增回归（姿态插值覆盖）
& $G --headless --path . res://tests/gpu_pose_iv_test.tscn

# 批路径逐位等价 / M1 / 批量闸门 / 名册
& $G --headless --path . res://tools/_perf_m2_equiv.tscn
& $G --headless --path . res://tools/_perf_m1_check.tscn
& $G --headless --path . res://tools/_perf_r4_batch_test.tscn
& $G --headless --path . res://tools/_perf_r3_roster_check.tscn

# GPU 实例不变量（**必须开窗口**，headless 读不回实例数据）
& $G --path . res://tools/_perf_gpu_invariant.tscn

# 同进程 A/B（tick 成本）
$env:PERF_M2AB_REPS="3"; & $G --headless --path . res://tools/_perf_m2_ab.tscn

# 烘焙数据加载成本（冷/热/缓存命中）
& $G --headless --path . res://tools/_perf_load.tscn

# 18 套场景测试（判定口径见 docs/ACCEPTANCE.md）
foreach ($t in @("smoke_test","flow_test","zombie_walk_test","zombie_stage_test","gargantuar_state_test",
                 "bonkchoy_test","cabbagepult_test","pam_anim_test","armor_flag_test","newspaper_test",
                 "flag_zombie_test","level_event_test","drop_collect_test","plant_food_fx_test",
                 "shovel_fx_test","world_level_test","sun_flow_test","gpu_pose_iv_test")) {
  & $G --headless --path . ("res://tests/" + $t + ".tscn") 2>&1 | Select-String "^=== |^  FAIL"
}
```

回滚：`ai_workspace/pose_backup/` 保留了改动后的三份脚本，`ai_workspace/base_*.gd` 是**改动前**
（HEAD）的 `gpu_unit_anim.gd` / `visual_component.gd`；`battle_context.gd` 的改动只有三处
（`_gpu_layer_cache` 字段、`_process` 里的调用、`reset()` 里的清空），按 `git diff` 逐处撤销即可。
