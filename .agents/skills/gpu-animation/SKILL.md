---
name: gpu-animation
description: Use when touching the project's GPU sprite animation layer — MultiMesh, the per-frame vertex-shader path, animation baking (XFL/prefab to data.json + atlas), frame data layout, variant/state draw order, or "units look wrong / invisible / standing still" in the GPU path. Do not use for general performance analysis (use performance-profiling) or plain Sprite2D/AnimationPlayer work without GPU involvement.
---

# GPU 逐帧动画（本项目）

## 触发

改 `script/art/gpu_unit_anim.gd`、`script/components/visual_component.gd` 的 GPU 分支、
`assets/gpu_anim/manifest.json`、`assets/anim/**/gpu*/`、烘焙脚本，或排查
"部件消失 / 整只隐形 / 站着不动 / 顺序不对 / 皮肤全冒出来"。

## 先读（顺序）

1. `docs/GPU动画_总览_20261122.md` — 架构、数据流、设计哲学、当前覆盖状态
2. `docs/GPU动画_排错链路_20261122.md` — 现象 → 错误假设 → 真因（**排查先看这个**）
3. `docs/GPU动画_性能与缓存_20261127.md` — 缓存生命周期与压测口径

## 边界

- 负责：GPU 表现层（MultiMesh / Shader / 逐帧数据 / 槽位与变体 / 烘焙产物契约）。
- 不负责：全局性能结论（→ `performance-profiling`）、通用资源/UID/加载（→ `godot-resources`）、
  玩法数值（→ `data-architecture`）。

## 必须先搞清楚的三件事

1. **这个单位是哪条路径**：GPU 画但保留 `AnimationPlayer`（method 轨 + 根运动要用），
   还是 `standalone`（删 AP/Sprite2D，由 `GpuRootMotion` 读烘焙 `ground`）。
   **不要假设"已经全量 GPU"**。
2. **它用的是哪份数据**：`gpu/`（prefab 采样）还是 `gpu_xml/`（XFL 直烘）。两者坐标基准不同，
   混用会"整体偏移"。
3. **部件身份契约**：部件索引 = 数据里的 `parts` 顺序；同一状态内的绘制顺序在 `state_orders`；
   变体由 `groups`（容器显隐）拼出的 vkey 决定；`z` 由 `BattleGrid` 的行/列预算决定。
   这几样任一改动都要重烘 + 逐帧对照，**不能手改 `data.json`**。

## 步骤

1. 读上面三份文档的"当前状态"与对应代码入口，确认问题落在哪一层：
   数据（烘焙）/ 槽位与变体（运行时）/ 着色器 / 调用方（VisualComponent 状态）。
2. 用最小复现定位：`scenes/dev/xfl_anim_demo.tscn`（F6 单跑，1-6 切状态）或
   `tests/zombie_stage_test.tscn`。单帧、单部件规模能最快区分"数据错"还是"顺序错"。
3. 打印真实数据再判断：槽位 key、`UnitRef` 的 `idx/frames/frame/vkey/state`、部件的
   `visible`/矩阵/UV。**headless 下 `MultiMesh.get_instance_*` 返回值不可靠**，读实例数据要开窗口。
4. 需要改烘焙时：先备份产物 → 改烘焙脚本或源 → 重烘 → 与旧版逐帧对照（同帧并排）→
   再切 `manifest.json` / prefab 的 `gpu_data`。回退路径写在改动说明里。
5. 改运行时逻辑时守住热路径：`push()` 每单位每 tick 只做"查记录 + 写实例"，
   不在里面拼字符串、查 manifest、解析 JSON、加载资源；类型数据一律走进程级缓存
   （`type_shared` / `warm_up`）。

## 输入与证据

- 现象（截图/帧号/单位/状态）+ 复现场景路径。
- 涉及的数据文件路径与 `manifest.json` 对应条目。
- 改前改后的槽位数 / draw call / 每 tick `push` 成本（用 `tools/_perf_bench.tscn` 的量法）。
- 对照证据：同帧截图或逐像素比较结果（只在"可见性/顺序"这类问题上必需）。

## 输出

- 改了什么层（数据/运行时/调用方）、为什么、回退方式。
- 契约是否变化（部件顺序 / vkey / state_orders / z / 缓存键），变化时同步了哪些文件。
- 验证：命令、退出码、`stage` 结果、开窗口的观察记录。

## 停止条件

- 需要改部件身份、绘制顺序、图集切分但**没有源 XFL / 无法重烘** → 停，报 `BLOCKED`，不要手改产物。
- 现象只在 headless 出现或只在 headless 消失 → 停，先确认是不是"读不到实例数据"的测量假象。
- 为了跑通而想删 `AnimationPlayer` / 改方法轨 → 停，先确认该单位是否依赖 method 轨或根运动。
