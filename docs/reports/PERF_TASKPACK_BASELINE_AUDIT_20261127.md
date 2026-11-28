# T00 — 基线审计与工作区保护报告（2026-11-27）

> 类型：只读审计（未修改任何生产代码）
> 核对时间：2026-11-27 23:45–23:47（GMT+8）

## 1. 现场 Git 状态与环境

| 项 | 实测值 | 命令 |
|---|---|---|
| 本地 HEAD | `cf399fdc85249a96b81b716d60897c73b19fe90a` | `git rev-parse HEAD` |
| 本地分支 | `main` | `git branch --show-current` |
| 远程 `origin/main` | `cf399fdc85249a96b81b716d60897c73b19fe90a`（同步） | `git ls-remote origin refs/heads/main` |
| `git diff --check` | 退出码 0（无空白符错误） | `git diff --check` |
| Godot 引擎 | `4.7-stable (official)`，`D3D12 12_0 - Forward+` | `tools/_perf_bench.tscn` |
| GPU / 分辨率 | `AMD Radeon RX 6750 GRE 10GB`，`1280×720` | `tools/_perf_bench.tscn` |

工作区已有未提交改动（`git status --short`，后续任务必须完整保留）：

- `M AGENTS.md`
- `M docs/AI_MEMORY.md`
- `M docs/AI_SKILL_INTEGRATION.md`
- `M docs/reports/ENVIRONMENT_MEMORY_DOCS_CLOSEOUT_20261127.md`

## 2. 已有实验文件与报告清点

- `tools/` 已有性能文件：`_perf_bench.gd` / `.tscn` / `.gd.uid`，`_perf_load.gd` / `.tscn` / `.gd.uid`。
- `tools/` **不存在** `_perf_buffer_probe.*`、`_perf_visual_check.*` 或其它 1000 单位扩展 profiler，T02 可新建独立 `tools/_perf_buffer_probe.gd` / `.tscn` 无冲突。
- `tools/` 中已有的 `_tmp_*` 文件保留不动。
- `docs/reports/` 已有 3 份环境记忆整改报告，本报告使用新文件名避免覆盖。

## 3. 核心调用链与生命周期摘要

1. **`GpuUnitAnim.push()` 调用点**：
   - `script/components/visual_component.gd:407`（`_tick_gpu` 正常每 tick 推进，含 `bind_for_preview` 首帧及 `prime_visual`）
   - `script/components/visual_component.gd:1289`（`_sa_death_step` 独立模式死亡 tween 逐帧写入）
   - `tools/_perf_bench.gd:212,217`（压测脚本直接测 `push`）
2. **Attach / Detach 生命周期**：
   - 挂载：`VisualComponent._tick_gpu()` → `GpuUnitAnim.attach(self, anim)` → `_attach_slot()`（建槽/扩容/零尺寸初始化，写 `u.slot` / `u.idx` / `u.slot_key` / `u.z` / `u.vkey` / `u.state`）。
   - 换槽：`GpuUnitAnim.push()` 检测 `state != u.state or z != u.z or vkey != u.vkey` → `_detach_slot()`（尾交换并当场 `_rewrite_instance`）→ `_attach_slot()`。
   - 卸载：`VisualComponent._on_unbind()` / `_exit_tree()` / `preview_set_active(false)` / 回退分支 → `_gpu_release()` → `GpuUnitAnim.detach()` → `_detach_slot()` + `_units.erase()` + 每 64 次 `_sweep_dead()`。
3. **`VisualComponent` 与 `MoveComponent` tick 生命周期**：
   - `BattleContext._physics_process` → `_tick_entities` → `_tick_kind(PLANT / ZOMBIE / PROJECTILE / ITEM)` → `EntityBase.tick()` 遍历 `_tick_order`。
   - `VisualComponent.tick()`：`_sa_tick()`（或 `_ensure_manual_advance()`）→ `tint` 计算 → `_tick_gpu()`（每 tick 查 `usable` / fallback `idle` & `walk` → `push`）。
   - `MoveComponent.tick()`：击退检查 → `if not moving: return` → `_off_lawn_boost()`（草坪外每 tick 调 `GameData.get_tuning()`）→ `_vis().current_anim_name` → `_ground_node` 位置差或 `speed` 驱动 → `_sync_grid_pos()` → `defeat_x()`。

## 4. 改前基线实测（`cf399fd` + 工作区现有文档改动）

### 4.1 性能基线（`PERF_SCALE=1`，窗口 1280×720，vsync=0，max_fps=0）

命令：`$env:PERF_SCALE="1"; & "D:\godot\本体\Godot_v4.7-stable_win64_console.exe" --path . res://tools/_perf_bench.tscn`（exit 0）

| 场景 | 帧时间 avg / p50 / p95 | FPS | 单 tick 成本（纯 CPU） | 备注 |
|---|---|---|---|---|
| 45 向日葵 | 0.81 / 0.37 / 3.46 ms | 1232 | 0.86 ms | slots=10, draw=37 |
| +100 僵尸（草坪外排队） | 5.79 / 4.41 / 12.22 ms | 173 | 4.44 ms（bare=4.71, probe=5.99） | 窗期末 植物=41（前排被吃） |
| +100 僵尸（已在啃） | 3.97 / 2.56 / 9.34 ms | 252 | — | 窗期末 植物=15 |
| +300 僵尸（草坪外排队） | 47.33 / 44.94 / 82.90 ms | 21 | 13.10 ms | 窗期末 植物=40 |
| +500 僵尸（草坪外排队） | 200.11 / 200.36 / 210.98 ms | 5 | 21.63 ms | 单 tick > 16.67ms 触发物理追步 |
| +1000 僵尸（草坪外排队） | 395.92 / 396.90 / 403.59 ms | 3 | 42.32 ms | 单 tick 254% 单核 |

- `GpuUnitAnim.push` 固定位置直测（145 单位，110 槽）：**2.858 µs/单位**。
- `B#` 100 僵尸分段占比（含计时器 1.27ms 开销，总量 5.984ms）：`zombie` 75.0%、`ent 组件` 70.4%、`vis GPU` 20.6%、`plant` 18.1%、`ent _on_tick` 17.7%、`gpu push 合计` 12.4%、`vis 动画时钟` 11.9%、`vis tint` 4.1%、`ctx 僵尸深度排序` 3.9%。

### 4.2 既有测试基线

- `dev.ps1 check`：exit 0，`PASS`
- `dev.ps1 validate`：exit 1，既有 `FAIL`（`64/65`：`level_1 波次/最大波/旗帜间隔/预置植物`）
- `dev.ps1 test`：exit 1，既有 `FAIL`（`11/13`：`植物开火（0 发）`、`投射物走对象池（proj:pea）`）
- `dev.ps1 stage`：exit 1，既有 `FAIL`（`4/5`：`容器节点齐全（外臂 / 断臂骨头 / 头）`）

## 5. `level_1.json` 与任务冲突确认

- `data/levels/modern/level_1.json` 当前作为 45 向日葵压力测试阵型（`pre_plants` 占满 9×5 格），本轮保持不改。
- 文件所有权无冲突：`T03`、`T04` 串行修改 `script/art/gpu_unit_anim.gd`；`T05` 独占 `script/components/visual_component.gd`；`T06` 独占 `script/components/move_component.gd`；`T01` 扩展 `tools/_perf_bench.gd`；`T02` 新建 `tools/_perf_buffer_probe.gd` / `.tscn`。
