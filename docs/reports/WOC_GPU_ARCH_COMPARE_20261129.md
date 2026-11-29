# WOC（PVZWOC）GPU 动画架构 与 本项目当前实现 的定向对照（2026-11-29）

> 来源：`D:\PVZ\unity\PVZWOC_Restored\Assets\_Extracted\_Recovered\WOC_高性能实现分析.md`
> （对 Unity IL2CPP 元数据 + 反汇编调用序列的分析。**结构/字段/方法名可靠；方法内部的算法属于推断**。）
> 对照对象：本项目 `script/art/gpu_unit_anim.gd`、`assets/shaders/gpu_unit_anim.gdshader`、
> `script/components/visual_component.gd`、`script/battle/battle_context.gd`（深度排序）、
> `tools/_perf_r4_*` 与 `docs/reports/PERF_TASKPACK_ROUND4_20261129.md` 的实测数据。
>
> **本文件只做对照，不改写 GPU 动画系统。** 结论分级：
> `MATCH`（已有相当实现）/ `GAP`（有调用链证据的差距）/ `NOT_APPLICABLE`（本项目不需要或语义不匹配）/ `UNKNOWN`（资料不足）。

---

## 0. 一句话

两套系统在**"每单位 = 一张四边形的集合 + 实例级少量参数"**上是同构的；
差距集中在三处：**帧号在 CPU 算**、**没有 GPU 侧插值/时钟**、**每单位一节点（阴影/特效）而不是一帧一批**。
本项目**不需要**照搬 WOC 的 `GraphicsBuffer` / `OnPerformCulling` 体系 —— Godot 没有对等 API，
而且 R1 已实测"整槽 `MultiMesh.buffer` 写入比逐实例 setter 更慢"。

---

## 1. 逐项映射

| # | WOC 概念 | 本项目现状（文件 / 函数 / 字段） | 判定 |
|---|---|---|---|
| 1 | `XwAnimationAsset._atlas` + `_frameCount/_slotCount` | `data.json` 的 `parts/frames/stride` + 同目录 `atlas.png`；`GpuUnitAnim.type_shared()` **进程级**解析缓存 | `MATCH` |
| 2 | `XwAnimationPose`（Basis/OriginAndSize/UvRect/Metadata 全 Vector4） + `_uniquePoses` + `_poseIndexData` | 逐帧逐部件矩阵烘进 `RGBA32F` 纹理（`_anim_image`：每部件每帧 3–4 texel：`(m11,m21,tx,vis) (m12,m22,ty,0) (u0,v0,u1,v1) (rgba)`）；**没有姿态去重** | `MATCH`（形态不同）/ `GAP`（去重可省显存，不省 CPU） |
| 3 | `XwAnimationFrameDrawRange` + `XwAnimationDrawSegment`（Slot/PoseIndex/Layer/MediaId/SortKey） | 绘制顺序烘成 **mesh 顶点顺序**（`_mesh_for(t, vkey, state)`，按 `state_orders` 排）；部件显隐 = 变体 key 选 mesh | `NOT_APPLICABLE`（用 mesh 变体替代 per-frame draw segment） |
| 4 | GPU 侧插值：`CurrentPoseIndex / NextPoseIndex / Blend` | shader 只按**整数帧号**采样（`frame` 来自实例 custom data 的 `.r`），**无插值** | `GAP`（表现质量向；本项目数据源是 30fps 烘焙，插值是视觉升级而非性能项） |
| 5 | `XwAnimationInstanceBatch` + `OrderKey` + `_previousKeys` / `_sortedIndices`（稳定排序，复用上帧顺序） | `BattleContext.refresh_zombie_depth()`：按行、每 tick 做 O(n) 有序性校验，变了才重排；z 写 `z_index`，且 z 参与槽位 key | `GAP`（我们是"校验 + 重建"，不是"带上一帧键的稳定排序"）；R3 已把增量排名判为推迟项（上限约 5%，穿模风险） |
| 6 | `XwAnimationGpuTable`（`RequiresUpload` / `RetireCurrent` / `CollectCompleted`） | 每槽一个 `MultiMesh`，容量翻倍（`SLOT_CAP_START=128`）；扩容时**立刻整槽重写**；**没有退役缓冲** | `MATCH`（脏标记思路）/ `GAP`（无 retire，但**不打算补**：R1 已证整槽写入更慢） |
| 7 | `OnPerformCulling` + `AppendCullingCommands` + `BuildFlattenedDrawPhases` | 无自定义裁剪：靠 Godot 对每个 `MultiMeshInstance2D` 的 2D 裁剪 | `NOT_APPLICABLE`（Godot 无对等 API）；实测 1000 单位 = **156 槽 / 285 draw call** |
| 8 | `XwAnimationCanvasClock`（全局时钟统一推进） | 每单位 `_sa_time += delta × _current_speed()`，**CPU 逐单位推进并换算帧号** | `GAP` → 候选 C1 |
| 9 | 每实例 GPU 块 160B：`RootBasis, RootOrigin, Color, Clock, Clip, Blend, Effects, LayerMask, Environment*` | 每实例 custom data 只有 4 float：`(frame, tint.r, tint.g, tint.b)` + `TRANSFORM_2D`（scale + position） | `MATCH`（更瘦）/ `GAP`（`Clock`/`Clip` 不在 GPU，详见 C1） |
| 10 | 固定步长 + `MaximumCatchUpTicks` | 60Hz 物理 + 引擎 `max_physics_steps_per_frame = 8`（R4 实测饱和时 8.00 步/帧） | `MATCH` |
| 11 | 工作位掩码调度（`AnimationScheduleWords` / `MovementWorkCalls`…） | `EntityBase._run_order`（登记期编译的执行子序列）+ 每组件 `enabled` | `GAP`（按"组件"而不是按"工作类别"分派）/ `UNKNOWN`（WOC 的位掩码细节未确认） |
| 12 | 阴影一批算完（`TowerDefenseShadow+FrameBatch`） | `VisualComponent._setup_shadow()` 每单位一个 `Sprite2D`（`SHADOW_Z=-4090`） | `GAP`：1000 单位 = 1000 个阴影 CanvasItem；R4 实测可见 canvas items 551、draw 285 |
| 13 | 每阶段 `ProfilerMarker` + `Stopwatch` + 工作量计数器 | `PerfProbe`（分段）+ `StageProbe`（固定槽位分段，R4 新增）+ `GpuUnitAnim.stat_*` 计数 | `MATCH` |

---

## 2. 三个候选优化（都不改写架构）

### C1 — 帧号下放到顶点着色器（`anim_time` 进 custom data，区间进槽位 uniform）

- **当前成本证据（实测）**：`push()` 的"帧号换算"段 **0.961µs/单位**（含计时下限 0.33，
  净 ≈0.63µs），1000 单位 ≈ **0.96 ms/tick**；`set_instance_custom_data` 0.398µs 里也有一部分
  只是为了"帧号变了才写"。
- **可消除的工作**：GDScript 侧 `int(t × fps)`、`% count` / `mini(count-1)` 钳位、`u.loop` 分支；
  这些变成 shader 里一行 `int(time*fps)` + 一次 `clamp/min`。
- **正确性风险**：循环/非循环语义、状态区间偏移（`start`）必须从"每实例计算"改成
  "每槽 uniform + 每实例 time"；换动画 → 已在换槽（key 变），uniform 跟着更新；
  非循环结束时 shader 必须夹住（当前 CPU 用 `_sa_done` 保证只回调一次，shader 只负责画面）。
- **最小 A/B**：同一 1000 单位场景，`custom data = (frame, tint)` 与 `(anim_time, tint)` 两套
  shader 各跑 120 tick，比较 `push` 分段 + 整 tick + **逐实例画面帧号**（把 shader 用的 `frame`
  回读成 debug 通道或 CPU 复算比对）。

### C2 — 状态区间 per-slot uniform 化

- **成本证据**：T29 的"入口守卫"1.197µs/单位里，`state/anim/vkey` 比较与 `u.frames` 读取占主要部分；
  同槽单位共享 `(gpu_data, z, 变体, state_order)`，**天然共享** `(start, count, fps, loop)`。
- **可消除的工作**：每单位读 `start/count/fps/loop` 并换算 → 每槽一次。
- **风险**：z 变化会换槽（当前实现），uniform 需在换槽时刷新；`use_typed_frames` 已把这三个字段
  强类型化（R4 T30，隔离 −11.4%），C2 是在此之上把"每单位读"变成"每槽设"。
- **最小 A/B**：在 C1 之上，比较"每实例 custom 传 time"vs"每实例 time + 每槽 uniform 区间"的
  `push` 与整 tick。

### C3 — 每单位一节点的表现层（阴影 / 叶绿素电弧）批次化

- **成本证据（R5 T37 实测）**：1000 僵尸中有 **262 只**携带 `PlantFoodCarrierAura`，
  每只一个 `plant_food_universal.tscn` 实例、**160 条轨道的 AnimationPlayer 持续播放**；
  `no_tick` 下**禁用僵尸侧 AP → 帧时间 16.19 → 5.10 ms（−11.1ms）**，禁用植物侧 AP 无变化。
  另有 1000 个阴影 `Sprite2D`（canvas items 551）。
- **可消除的工作**：~11ms/帧的 AP 采样（电弧）+ 阴影的每单位绘制项。
- **风险**：涉及表现层（电弧是视觉契约的一部分）；不能按可见性裁剪逻辑（但这是纯表现，允许裁剪渲染）。
  最小可行第一步是"电弧用一个共享的 MultiMesh/GPU 时钟"，而不是改玩法。
- **最小 A/B**：只把 carrier aura 换成"共享 GPU 层 + per-instance time"（1 个 MultiMesh），
  比较帧时间与画面一致性；再单独测阴影合批（1000 Sprite2D → 1 MultiMesh）。

---

## 3. 明确不做的事

1. **不移植** `GraphicsBuffer` + `OnPerformCulling` + draw phase 拍平：Godot 4 的 2D 管线没有对等入口，
   强行模拟只会把提交负担搬到 GDScript。
2. **不重试整槽 `MultiMesh.buffer` 写入**（R1 实测慢 5.1–25.7 倍）。
3. **不做 GPU 姿态插值**：它是表现质量项，不是本轮性能目标；且会改变"帧号"契约
   （T29/C1 都依赖整数帧语义）。
4. **不引入 Unity 的 Job/NativeArray 结构**：本项目的等价物是"编译执行记录 + 固定槽位探针"，
   已在 R3/R4 分别量过收益与上限。
