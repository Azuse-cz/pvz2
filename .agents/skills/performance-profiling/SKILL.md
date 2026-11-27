---
name: performance-profiling
description: Use when investigating FPS, frame time, tick cost, CPU/GPU bottlenecks, node counts, 1000+ units, memory, loading stalls, or cache warm-up in this project. Do not use for the GPU animation data/baking contract itself (use gpu-animation) or for general resource/UID issues (use godot-resources). Never optimize before reproducing and measuring.
---

# 性能测量与瓶颈定位（本项目）

## 触发

用户说"卡 / 掉帧 / 帧率到不了 X / 1000+ 单位 / 加载慢 / 首帧卡 / 内存涨"，
或要验证某段优化是否有效、要给性能回归做基线。

## 边界

- 负责：定义工作负载、可复现测量、分段定位瓶颈、A/B 验证、报告口径。
- 不负责：GPU 逐帧数据与烘焙契约（→ `gpu-animation`）、Scene/Resource/UID（→ `godot-resources`）、
  玩法数值（→ `data-architecture`）。**优化由对应专项 Skill 实施，本 Skill 只负责"测准"**。

## 先读

1. `docs/GPU动画_性能与缓存_20261127.md` — 本机已有实测口径、测量坑、消融档
2. `docs/性能优化_1000单位_20261121.md`（**历史记录**）— 旧探针与已实施优化，数字不可直接沿用
3. `docs/PROJECT_STATE.md` — 当前实测值与"目标/历史/已达成"的区分

## 硬口径（先定义，再测）

1. **工作负载**：多少植物 / 僵尸、哪个关卡、什么阶段（排队 / 啃食）、每档是否重建场景。
2. **环境**：机器、GPU、引擎版本、渲染后端、窗口分辨率、vsync、`Engine.max_fps`。
3. **目标与指标**：要回答的是渲染帧时间、逻辑 tick、物理步、CPU、GPU 还是加载耗时。
4. 这四项写不清楚就先问，不要拿着模糊的"卡"直接改代码。

## 三类时间必须分开

| 量 | 怎么量 | 不能当成 |
|---|---|---|
| 渲染帧时间 | 开窗口、vsync 关、`Engine.max_fps=0`，`Time.get_ticks_usec()` 的帧间隔；看 avg + p50 + p95 | 逻辑 tick 成本 |
| 单逻辑 tick | 手动同步 `ctx._physics_process(1/60)` 计时，纯 CPU、不受渲染抖动影响 | 真实 FPS |
| 加载 / 缓存 | 冷启动、预热、`warm_up()`、缓存命中的耗时分开记 | 稳态帧率 |

- headless **不能**代表真实渲染 FPS；它无渲染、`Area2D` 行为也不同。
- 分段计时器自身有开销（`PerfProbe` 约 1ms/tick）：占比看分段，绝对值看关掉分段的对照行。
- `Performance.TIME_PROCESS` 在本项目读数不可信，**不要**拿它当依据。

## 步骤

1. **先复现量化**：用 `tools/_perf_bench.tscn`（帧时间 / 单 tick / 消融档）和
   `tools/_perf_load.tscn`（冷 / 热 / 缓存命中）建立当前基线，记录退出码与原始输出。
2. **再提假设**：按"瓶颈在哪一层"排序——GDScript 每单位 tick / GPU 实例写入 /
   动画时钟 / 状态机 / 组件遍历 / 深度排序 / 渲染提交。用已有分段结果，不臆测。
3. **单变量探针**：一次只改一个量，每档**重建场景**（僵尸进场啃食会让同一配置掉到 145fps）。
   每档重复多次，记均值、p50/p95、预热耗时、噪声、设备与引擎版本。
4. **A/B 对照**：改前 / 改后同口径各测一遍；产物类优化（如建图方式）必须做逐像素或逐项一致性校验。
5. **下结论时区分**：已实现 / 已实测 / 目标已达成 / 仅支持压测档 / 已决定未实施 / 未验证。
   "工具支持 1000 档"不等于"测过 1000"，更不等于"1000@90–120fps 已达成"。

## 输入与证据

- 工作负载与环境声明；复现命令；改前 / 改后的原始输出（含单位、日期、样本数、退出码）。
- 至少一条"被排除的假设"及排除方法，避免重复排查。

## 输出

- 结论：瓶颈在哪、量化证据、被排除项。
- 优化建议：改什么、预估收益、由哪个专项 Skill 实施、验证方式；建议必须保持逻辑更新频率
  与行为时序（见 `AGENTS.md` §0 规则 11），降频类方案不在授权空间内。
- 明确写：`NOT RUN` / `UNKNOWN` 的项，以及哪些数字只对本次机器 / 条件有效。

## 停止条件

- 没有可复现测量就要求优化 → 停，先建基线。
- **降低 / 跳过逻辑更新不在当前授权优化空间内**：不得降低 tick 频率、跳过单位更新、隔帧运行
  玩法逻辑或按可见性省略逻辑更新来换 FPS（见 `AGENTS.md` §0 规则 11）。这不是"需评审后可做"，
  而是当前目标下不允许；只有用户明确改变目标才重新讨论。改玩法数值 / 渲染后端同样越界。
- headless 数字与开窗口结论冲突 → 停，先确认测量口径，不拿 headless 覆盖真实渲染结论。
- 优化涉及 GPU 产物契约或场景资源 → 转 `gpu-animation` / `godot-resources`，本 Skill 不越界实施。
