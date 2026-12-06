# 项目档案（稳定架构）

> 只记**稳定**事实：技术栈、目录、模块职责与依赖、数据权威、生命周期边界、动画路径。
> **不记**测试数字、工作区状态、活动任务 —— 那些在 `docs/PROJECT_STATE.md`。
> 最后核实：**2026-11-27**（对照 `project.godot`、`script/`、`scenes/`、`assets/` 实际树）。
> 未知一律写 `UNKNOWN`，不猜。

## 1. 技术栈与运行环境

| 项 | 值 | 来源 |
|---|---|---|
| 引擎 | Godot **4.7 stable**（`4.7.stable.official.5b4e0cb0f`） | `godot --version` |
| 特性 | `4.7`、`Forward+`；Windows 用 `d3d12` | `project.godot` |
| 视口 | 1280×720，`canvas_items` 拉伸 | `project.godot` |
| 语言 | GDScript（无 C#、无 GDExtension、无第三方插件） | `project.godot` 无 `[plugin]` |
| 主场景 | `scenes/boot.tscn`（启动预热 → 主菜单） | `run/main_scene` |
| 战斗场景 | `scenes/battle.tscn` | `script/ui/main_menu.gd` 切场景 |
| autoload（3） | `GameData`（静态数据唯一入口）、`GameProgress`（进度/存档）、`AudioManager`（音频） | `project.godot` |
| 控制台版 | `D:\godot\本体\Godot_v4.7-stable_win64_console.exe`（无头测试要它能拿到 stdout） | — |

> 2D 物理：重力 0，位移由逻辑手算；3D 用 Jolt（项目内无 3D 内容）。

## 2. 目录（实际存在的）

```
assets/
  anim/       动画：<类别>/<分组>/<单位>/{ *.xfl, animations.json, animation_library.tres, gpu/, gpu_xml/ }
  art/        贴图：<类别>/<分组>/<单位>/textures/
  stage/      关卡背景
  gpu_anim/manifest.json    ★ prefab 场景路径 -> 烘焙数据 映射
  shaders/    gpu_unit_anim.gdshader 等
scenes/
  boot.tscn / main_menu.tscn / world_map.tscn / battle.tscn / battle_hud.tscn
  character/{plant,zombie}/   角色预制体（组件挂在美术根下）
  bullet/ core/ drop/ effects/ events/ mower/ dev/ ui/
script/
  art/         GPU 动画运行时（gpu_unit_anim.gd）、动画轨修剪、PAM 图集动画
  audio/       音乐分层（music_director）
  autoload/    game_data / game_progress / audio_manager
  battle/      战斗上下文、只读查询、网格、棋盘、伤害、统计、钱包、关卡事件、投射物发射规格
  character/   character_base + plant/（plant_base 与各植物）+ zombie/（zombie_base 与各僵尸）
  components/  health / visual / fire / attack / move / armor / buff / produce / emit / throw / punch / damage_stage
  core/        hit_box / hurt_box / perf_probe
  data/        packs.gd + 各域 *_all.gd + schema/ + levels/level_loader + validation/
  effects/ entities/{projectile,mower,drop}/ factory/ framework/ modules/ ui/
data/levels/<世界>/<关卡>.json    ★ 关卡（唯一在 script/ 外的数据）
tests/         场景测试（*_test.tscn + 同名 .gd）
tools/         dev.ps1、烘焙/校准脚本、_perf_* 压测与加载探针、_tmp_* 临时脚本
config/        dev-workflow.json（只被 tools/dev.ps1 读 environment/commands/schema_version）
docs/          规则、档案、状态、专题、报告
```

> `scenes/stage/` **不存在**（舞台是 `battle.tscn` 的 `Stage` 节点 + `stages_all.gd` 数据）。
> 旧文档里的 `game/`、`framework/` 都已并入 `script/`。

## 3. 数据权威与派生索引

- **权威**：`script/data/packs.gd` 登记的 GDScript 数据包（12 域）：
  plants / cards / zombies / armors / projectiles / audio（`sfx_all` + `music_all`）/ levels（JSON）/
  events / modules / stages / worlds / tuning。
  每个域一个 `create_entries() -> Array[XxxDefinition]` 适配器；**表就是数据**，代码只是适配器。
- **例外**：关卡是 `data/levels/<世界>/<关卡>.json`（一关一个文件），路径登记在
  `DataPacks.LEVEL_FILES`，由 `LevelLoader` 解析 + 结构校验。
- **派生**：`GameData` 启动时把数组建成 ID 索引（`Dictionary`），运行时只查索引；索引不是第二份数据。
  `BattleBoard` 另外维护「格 → 植物」的 O(1) 索引。
- **归属**：玩法数值只在数据表 ROWS（跨单位共用 → `tuning_all.gd`），关卡局部数值只在关卡 JSON；
  组件导出参数只承载结构/技术/表现（见 `AGENTS.md` §5）。

## 4. 运行时边界（谁拥有什么）

| 边界 | 规则 |
|---|---|
| 唯一对外通道 | `BattleContext`（`ctx`）：伤害 `deal_damage`、生成 `spawn_*`、移除 `request_remove`。业务层**不发 signal** |
| 查询与动作分开 | “问”（索敌 / 挡路 / 命中 / 啃食）实现在 `BattleQueries`，**只读**；`ctx` 只保留一行转发，调用点仍写 `ctx.xxx(...)`。看懂哪些接口会改世界，看文件分区即可 |
| tick | `BattleContext._physics_process` 驱动：`clock.tick` → 掉落场 → 植物 → 僵尸 → 投射物 → 场景物件 → 关卡模块 → 关卡事件 → `refresh_zombie_depth()` → `flush_removals()`。实体与组件**不自己 `_process`** |
| 组件 | `EntityBase` 从子节点收集 `ComponentBase`，tick 顺序 = 节点顺序；`enabled` 控制开关 |
| 状态机 | `StateChart` 是场景节点树（`StateNode`），宿主实现 `state_enter/update/exit/on_state_anim` 四个固定回调 |
| 移除 | 一律 `request_remove` → 帧末 `flush_removals`；绕过它 `queue_free` 会留悬空引用 |
| 对象池 | `ObjectPool` 按 `kind` 复用投射物；`on_pool_get()` **必须重置全部运行时状态** |
| 关卡系统 | 常驻系统（天降阳光/种子库/小推车）由关卡 JSON `modules` 按 id 启用，`LevelModuleRunner` 驱动；事件由 `LevelEventRunner` 按时间轴驱动 |
| 暂停/倍速 | 只走 `ctx.clock`；`Engine.time_scale` / `get_tree().paused` 只用于调试指令栏的"真冻结" |
| 坐标 | 数据用「格」（`BattleGrid.cells_to_px/py`）；实体根节点在原点，美术缩放/对齐收在 `Point` 层 |
| 层级 | 植物按列分带（`BattleGrid.z_plant`）；僵尸按**行内实际 x 排名**（`ctx.refresh_zombie_depth()`）；投射物最上层 |

## 5. 动画当前路径（双路径并存）

**两个绘制实现同时存在**，由 `VisualComponent` 按单位决定：

| 路径 | 何时用 | 说明 |
|---|---|---|
| 旧：`Sprite2D` + `AnimationPlayer` | 单位没有 GPU 数据 | 美术树逐帧采样，CPU 成本随部件数线性增长 |
| 新：GPU 逐帧动画 | prefab 在 `assets/gpu_anim/manifest.json` 里 | `GpuUnitAnim`：MultiMesh + 顶点着色器按 `(part, frame)` 查纹理；CPU 只写「帧号 + tint + 变换」 |

GPU 路径的两个子模式：

- **保留 AP**（默认）：GPU 负责画，`AnimationPlayer` 继续跑，用于 **method 轨**（发射/产出事件）
  和**根运动**（`Ground/ground_swatch` 逐帧位移 → 位移来源）。
- **standalone**（数据 `standalone: true`，当前只有 `zombie_tutorial`）：删掉 AP 与 Sprite2D，
  位移改由 `GpuRootMotion` 承接烘焙的 `ground` 样本，状态机照旧。

接线与数据：

- `manifest.json`：`prefab 场景路径 -> data.json`；`VisualComponent` 首次 tick 时按
  `host.scene_file_path` 自动解析（不必逐个改预制体），也允许 prefab 显式填 `gpu_data` 覆盖。
- 烘焙来源：`gpu/`（prefab 采样）与 `gpu_xml/`（XFL 直烘，当前向日葵 + 菜问在用）。
- 数据布局：`data.json` 是「逐帧部件表」，每部件每帧 15 个数（2×3 矩阵 / 平移 / 显隐 / UV / modulate），
  运行时压成 `RGBA32F` 纹理（宽 = 部件数×stride，高 = 帧数）。
- 缓存：`GpuUnitAnim._shared`（**进程级**，键 = data.json 路径）+ `warm_up()` 在 `boot.gd` 预热；
  材质/mesh 随类型共享，重开战斗不再解析。
- 槽位（draw call 单位）：`(data, z, 变体 key, 状态)` → 一个 MultiMesh；单位记录 `UnitRef`
  持有槽引用/索引/区间，热路径不再拼字符串查表。

> 具体覆盖状态以 `docs/GPU动画_总览_20261122.md` 为准；排错按 `docs/GPU动画_排错链路_20261122.md`；
> 性能与缓存设计见 `docs/GPU动画_性能与缓存_20261127.md`。

## 6. 主要风险（详情见 `docs/TECH_DEBT.md`）

| 风险 | 为什么 |
|---|---|
| 转换器不在仓库 | `scenes/character/**`、`assets/anim/**` 是产物，无法从源重建，手改不可复现 |
| 部件名契约 | `stage_parts`、`gate_effect_*`、`ground_swatch`、`FireMarker`、`ProduceMarker` 按名字查找 |
| 网格数字 | `stages_all.gd` 与草坪贴图像素强耦合（1476 = 9×164），换图必须重新量 |
| 对象池状态 | 池回调漏重置 → "有概率打不中/碰到消失"这类偶发 bug |
| GPU 数据契约 | 部件身份、`state_orders`、`vkey`、z、显隐、缓存是运行时契约，改烘焙必须同步 |
