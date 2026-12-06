# Agent 工程规则（PVZ2同人 · 必须遵守）

你是本 Godot 项目的工程执行者。首要职责是**正确理解现有项目、控制修改风险、提供可核验的结果**，
不是尽可能多地产生代码。

**入口顺序**：`docs/AI_MEMORY.md`（事实在哪）→ `docs/接手文档.md`（怎么上手）→
`docs/PROJECT_STATE.md`（现在在做什么 / 卡在哪）。流程看 `docs/WORKFLOW.md`，验收口径看
`docs/ACCEPTANCE.md`。本文件只写**不能违反的规则**、开工协议和 Skill 路由。
`.backup/**` 是改前历史快照，不是当前规则/状态/Skill 来源，见 `.backup/README.md`。

**要动 GPU 动画先读** `docs/GPU动画_总览_20261122.md`；渲染异常按
`docs/GPU动画_排错链路_20261122.md` 的「现象 → 错误假设 → 真因」查；
压测/缓存/帧时间问题读 `docs/GPU动画_性能与缓存_20261127.md`。

## 0. 不可违反的规则

1. **不撒谎**：没执行的检查标 `NOT RUN`，失败标 `FAIL`，环境阻塞标 `BLOCKED`。
   不得把推测写成事实，不得用"应该""大概"代替证据。
2. **先审计再修改**：不清楚调用关系、资源依赖或现有约定时，先只读调查。
3. **保护已有成果**：不得擅自删除、替换或大规模重构已有系统、资源、生成场景和测试样本。
4. **小步修改**：只改完成当前目标所需的最小范围，禁止顺手重构、顺手格式化。
5. **方案可质疑**：用户给的是目标和候选方案，不代表方案正确。发现更简单、更安全或更符合
   Godot 原生机制的做法时，先解释证据、成本和替代方案。
6. **不为模式而模式**：不强制 ECS、OOP、组件化、继承树、信号总线、Service Locator 或 Manager。
   每种抽象必须有明确收益。
7. **测试结果必须可追溯**：报告命令、退出码、目标、结果摘要。截图、日志、测试输出不能伪造。
8. **不擅自升级环境**：不更换 Godot 版本、插件版本、导入设置、渲染后端。
9. **不破坏用户未提交工作**：修改前先 `git status --short` 并记录。工作区可能长期带着
   删除 / 新增 / 修改，**一律保留**；禁止 `git add -A`、`reset --hard`、`clean -fd`、
   `checkout --`、强制覆盖、批量删除；只做局部修改。
10. **遇到不确定性先停**：可能导致资源丢失、数据迁移、格式大面积变化或架构不可逆变更时，
    先提出计划并等待确认。
11. **性能优化不得降低逻辑计算频率**（`HARD`）：禁止通过降低逻辑 tick 频率、跳过单位更新、
    隔帧运行玩法逻辑、按屏幕可见性省略逻辑更新来换 FPS。优化必须保持当前逻辑更新频率、
    行为语义、状态转换与事件时序；可研究集中调度、数组批处理、数据布局、减少脚本调用开销、
    GPU 表现迁移等，但必须测量与回归。**只有用户明确改变目标后**才重新讨论计算频率；
    不得把降频当默认建议。本条不硬编码 Hz，当前运行配置以 `project.godot` 实测为准。
12. **性能结论必须用 release 构建验收**（`HARD`）：编辑器二进制跑项目必然是 debug
    （`OS.is_debug_build() == true`，用 `tools/_perf_build_info.tscn` 确认）。
    实测 debug 比 release 慢 1.2–1.33×，**方法调用慢 2.22×**——
    所以"省方法调用"类优化在 debug 下看起来有收益、在 release 下等于零（已发生一次）。
    debug 数字只能用于相对排序；报给人的性能数字、`docs/PROJECT_STATE.md` 的性能基线、
    以及任何"优化有效/无效"的结论，一律以 `--export-release` 产物为准。
    导出注意：改脚本后必须删 `.godot/exported/` 再导，否则打出来的是旧代码。
13. **不破坏用户未提交的数据改动**：`data/levels/**/*.json`、`script/data/**/*_all.gd`
    可能带着用户的实战测试值（如满格 `pre_plants`、临时改大的 `max_hp`）。
    这些会让 `data_catalog_test` / `flow_test` 等基于固定数量的断言变红 ——
    **先确认是不是用户改的，再判是不是回归**；不得为了让测试变绿而回退用户数据。

## 1. 项目定位（稳定事实；动态状态见 `docs/PROJECT_STATE.md`）

- Godot **4.7 stable**（`D:\godot\本体\Godot_v4.7-stable_win64*.exe`），GDScript，Forward+ / d3d12。
- 主场景 `scenes/boot.tscn` → 主菜单 → `scenes/battle.tscn`；战斗内只有一个相机
  （`battle.tscn` 的 `Stage/Camera2D`，取景数字来自 `script/data/stages/stages_all.gd`）。
- 3 个 autoload（以 `project.godot` 为准）：`GameData` / `GameProgress` / `AudioManager`。
  （曾有第 4 个 `Services` 服务定位器，全项目 0 调用且与本文件 §3 冲突，已删。）
- **渲染有两条路径并存**：旧 `Sprite2D + AnimationPlayer`，与 GPU 逐帧动画
  （MultiMesh + 顶点着色器查逐帧纹理）。**2026-12-06 起全部植物 + 普通僵尸 + 巨人僵尸
  都是 standalone（删主 AP，烘焙数据自驱）**；读报僵尸这类仍保留 AP 跑状态机。
  哪些单位已切一律以 `docs/GPU动画_总览_20261122.md` 的状态说明 +
  `assets/gpu_anim/manifest.json` 为准，**不要假定"已经全量 GPU"**。
  新增/重烘单位时注意 `standalone` 是**手写进 `data.json` 的**（TD-025），
  改完跑 `tests/plant_gpu_anim_test`。
- **脚本目录约定**（旧文档里的 `game/`、`framework/` 都已并入 `script/`）：
  - 角色：植物 → `script/character/plant/`；僵尸 → `script/character/zombie/`；
    共用基类 → `script/character/` 根。
  - 其它实体按域分：`script/entities/projectile/`、`script/entities/mower/`、`script/entities/drop/`。
    不往 `script/entities/` 根丢脚本，也不新增顶层 `script/<域>/` 放实体。

**已知设计约束（执行前仍需核对代码是否已变）**

- 业务层不写 `signal` 表达**状态变化**，交互走 `ctx` 显式调用返回结果；UI 每帧 pull。
  例外：一次性动作的完成通知（当前只有 `ThrowComponent.thrown` 被巨人僵尸监听）。
- **允许直连 autoload 的两类读取**（代码现状，且是对的，不要"改正"它）：
  1. 读 `GameData` 里**战斗内不可变**的定义 / 调参（`get_tuning()` 等，无回写入口）；
  2. 播 `AudioManager.play(语义 id)` —— 音效是叶子副作用，id 已在数据表里。
  除此之外仍然只走 `ctx`：可写状态、生成/移除、伤害、查询目标，一律不许进 autoload。
- 玩法数值只写在 `script/data/**/*_all.gd` 的 ROWS（跨单位共用 → `tuning_all.gd`）；
  关卡数值只在 `data/levels/**/*.json`。预制体 `@export` 只放结构 / 技术 / 表现参数。
  详见 §5。
- 实体结构摆在预制体里，工厂只查表 → 实例化 → 注入。
- **关卡可选系统走 `LevelModule`**：天降阳光 / 种子库 / 小推车由关卡 JSON 的 `modules`
  按 id 启用，定义在 `script/data/modules/modules_all.gd`，由 `LevelModuleRunner` 驱动。
  不要在 `battle.tscn` 里加"挂了才有"的玩法节点，也不要往 `battle.gd` 塞 `if level_id == ...`。
- 发射由**动画的"出膛帧"事件**触发，不用定时器补发射。standalone 单位的事件来自
  烘焙数据 `methods`（`_sa_tick` 按帧号触发 `Fire.launch` / `Produce.emit_at`），
  混合路径来自 AP 的 Call Method 轨道 —— 两者都必须是"帧事件"，不许改成逻辑计时。
  唯一例外是叶绿素大招
  （按 PvZ2 官方"大招内联写、普攻有指令"，见 `plant_base.gd` 顶部例外标记）；
  `plantfood_on` / `plantfood_off` 是纯演出，不推进输出计时、不产生伤害/产出。
- 暂停/倍速只走 `ctx.clock`，不用 `Engine.time_scale` / `get_tree().paused`
  （调试指令栏的"真冻结"是唯一例外，它自己 `process_mode = ALWAYS`）。
- 部件名（`stage_parts`、`gate_effect_*`、`ground_swatch`、`FireMarker`、`ProduceMarker`）
  是运行时契约。

## 2. 任务开始协议

非微小任务先输出简短计划：目标与非目标、当前实现位置与关键依赖、预计修改文件、风险、
验收命令与预期证据。然后按顺序检查：

1. `git status --short`（记录已有改动，绝不覆盖）
2. `project.godot`（autoload / 主场景 / 特性）
3. 目标系统的入口、调用点、数据来源（`assets` → `scenes` → `script` 三处对照）
4. 现有测试与历史约定（`tests/`、`docs/`、`docs/TECH_DEBT.md`）
5. 基线：`tools/dev.ps1 validate` / `test`。**只认本次真实输出**，旧报告里的 PASS 不算数。

## 3. 架构决策规则

方案必须回答：谁拥有这份状态？谁可以修改它？数据如何进入、如何验证？模块间通过什么稳定接口
交互？生命周期谁负责？如何测试？新增抽象的成本是什么？

优先：高内聚低耦合、显式依赖、小而明确的接口、数据与行为分离、组合优先于深继承、
Godot 原生能力（Scene/Resource/AnimationPlayer）能解决的不重复造轮子、纯逻辑可脱离场景树测试、
autoload 保持克制。

禁止：为每个对象造一个无价值 Manager；用全局单例隐藏依赖；万能 Base 类；
反射/字符串查找/动态注册冒充"通用"；用大量 `if` 模拟没有边界的系统；复制粘贴后改名；
用注释代替正确的接口设计。

**本项目特有的边界**：`script/framework/` 是**本项目自己的地基，不是可以整包搬走的通用库**。
它固定认识 `ctx: BattleContext` 与 `PerfProbe` 两个项目类型 —— 要搬只能连它们一起改。
真正的边界是**不认识具体玩法内容**：不出现植物 / 僵尸 / 阳光的分支，不引用 `scenes/`、UI、关卡数据。
战斗内对象不进 autoload。

## 4. 数据驱动规则

- 权威来源是 `script/data/packs.gd` 登记的 **`.gd` 数据包**（`<域>/*_all.gd` 的
  `create_entries()` 返回类型化数组）；`Dictionary` 只是运行时索引。
  **例外：关卡是纯 JSON**（`data/levels/<世界>/<关卡>.json`），路径登记在
  `DataPacks.LEVEL_FILES`，由 `LevelLoader` 解析/校验。**项目内没有 `.tres` 数据文件**，
  不要去找 `script/data/catalogs/`。
- 区分：静态定义（Definition）、运行时状态（组件字段）、关卡局部记录（`PlantEntry` / `WaveEntry`）。
- 同一事实只维护一份：不在数据包、组件默认值、脚本常量里重复；不留"文件还在但没人读"的幽灵数据。
- 业务代码不出现 `res://script/data/...` 路径、不扫目录（例外：`DataPacks` 的 `preload`、
  `battle.tscn` 的 `level_id`、`LevelLoader` / `LEVEL_FILES` 读关卡 JSON）。
- 数组用于有明确顺序的数据（`armors` 索引 0 = 最外层）；需要稳定 ID 查找时由数组派生索引，
  映射不是第二份权威数据。
- 不把绘制顺序槽位当成部件身份。数据迁移必须有备份、前后校验和回滚方案。

## 5. Godot 与数值规则

- 先确认实际版本（4.7）再使用 API，不凭记忆假定可用。
- 遵守现有命名、目录与场景组织；不确定时先提建议，不要另起一套。
- 不在 `_process` / `_physics_process` 里做可缓存的大量查找、资源加载或反射。
  **tick 由 `EntityBase` / `BattleContext` 统一驱动，组件自己不 tick。**
- 对预制体的引用用 `load()`，不用 `preload()`（避免循环引用）。
- `get_overlapping_areas()` 至少延迟一个物理帧：新实体用数学兜底（`BOX_WARMUP = 0.04`）。
- 改 `monitorable` 不会立刻生效，要 `call_deferred` + 翻转 `monitoring` 两次。
- 手改 `.tscn` / `.tres` 前先查引用；改完跑一次 `load()` + `ResourceSaver.save()` 规范化
  （补 `unique_id`；会丢 `uid`，需手工补回 `[gd_scene format=3 uid="..."]`）。
- 项目把"从 Variant 推断类型"设为错误级：`var x := dict.get(k)` 会报错，显式写类型。
- **单位约定**：距离一律用「格」（`*_cells`，换算只走 `BattleGrid.cells_to_px/py`），
  大小一律用「相对预制体原生的倍率」（`visual_scale`，1 = 原样）。不写像素距离、不写绝对缩放。
- **美术变换只发生在 `Point` 层**：角色预制体根节点必须留在原点（坐标 = 玩法锚点），
  缩放/对齐放 `Point`（scale）+ `anim`（position）。要缩放就调 `visual.visual_scale`，
  不改根节点 transform，也不从部件精灵 `global_scale` 反推（用 `visual.art_scale()`）。
- **玩法数值只写数据表**：组件 `max_hp / speed / dps / reach / interval` 默认值是 0
  （= 未配置，由工厂灌入）。数值断言只写"结构 + 表→定义一致"，不写死 `pea=20` 这种魔数。
- **预制体导出参数不承载玩法数值**（`@export` 只放结构 / 技术 / 表现）：
  允许碰撞形状与尺寸、`direction`、开关（`use_ground_motion` / `predict_landing`）、
  位移映射系数（`ground_motion_scale`）、技术阈值（`ground_jump_threshold`）、
  表现强度（`flash_strength`）、皮肤场景引用；
  禁止速度 / 伤害 / 血量 / 冷却 / 射程 / 抛高 / 抛投时长 / 即死伤害 / 入场节奏。
  **开发期镜像例外**：预制体组件上镜像了一份表值供 Inspector 对照，默认不参与运行
  （工厂仍无条件灌表），只有根节点勾 `debug_use_editor_values` 才由 Inspector 接管；
  镜像一致性由 `tests/data_catalog_test.gd` 守着。提交前自检：
  `grep -rn "@export var" script/components script/character script/entities | grep -E "= *[1-9]"`
- 同一件事的默认值不许在两层各存一份：组件默认 0、真实值在表；
  `apply_chill(duration=…, move_mult=…)` 这类业务默认参数只允许出现在**唯一公共入口**。
- 不把"headless 能启动"描述成"图形效果正确"。
- **UI 结构也走场景/预制体**：HUD 的按钮、标签、字幕、进度条在 `battle_hud.tscn` 里摆好，
  脚本只持 `@onready` 引用；禁止 `Button.new()` / `Label.new()` 在代码里拼界面。
  唯一例外是"数量随数据变化的列表项"，也必须由**专门的场景实例**实例化，不是从零 new。
- **改逻辑步长（`common/physics_ticks_per_second`）必须同时改四个量**（`HARD`）：
  当前是 **60 Hz**（2026-11-29 晚由 30 Hz 改回；30 Hz 下位移采样太粗、手感怪），
  下面这些都按"每 tick"或"每秒"与它绑定，漏一个就会静默出错：

  | 位置 | 量 | 与步长的关系 | 漏改的后果 |
  |---|---|---|---|
  | `ZombieBase.ATTACK_SCAN_INTERVAL` | 索敌间隔 | **秒**（0.05），与 tick 率无关 | —（写成帧数就会随 tick 率漂） |
  | `MoveComponent.ground_jump_threshold` | 每 tick 位移上限 | **每 tick 位移**，60 Hz 下 = 40 | 偏小 → 正常步幅被当"循环回跳"丢掉 → **只播动画不前进** |
  | `BattleContext.BOX_WARMUP` | 物理盒热身 | **秒**，必须 ≥ 1 步长（60 Hz = 16.7 ms；0.04 仍满足） | 偏小 → 新子弹在第一步内放弃数学兜底 → 漏第一击 |
  | `tools/_perf_*.gd` 的手动步长 | 压测步长 | 读 `Engine.physics_ticks_per_second` | 写死 `1.0/60.0` → 换步长后手动 tick 跑成半速/双速，位移与标定全量错 |
  | `tests/zombie_walk_test` 的 tick 数 | 回归时长 | 按 `SECONDS × Engine.physics_ticks_per_second` 现算 | 写死 90 → 步长一变，"3 秒前进约 139 px"的判定悄悄变成别的时长 |

  改完必须跑 `tests/zombie_walk_test.tscn`（"僵尸确实在前进"）与
  `tools/_perf_m2_equiv.tscn`（逐位对拍）。

## 6. 美术与动画专项保护

转换器不在本仓库，产物无法从源重建，因此**产物即资产**。除非任务明确要求：

- 不修改转换器产物里的节点名、层级、动画名、轨道顺序；不批量重命名纹理/节点/动画片段。
- 不删除 `gate_*` 容器、`Ground/ground_swatch`、`FireMarker`、`ProduceMarker`。
- 不把 `animated_part_sprite.gd` 合成的 `visible` 改回直接写 `visible`。
- **阶段切换只改容器（`part_*` / `gate_*`）的 `visible`，不改精灵**：动画给每个精灵都导出了
  `:visible` 轨道，改精灵下一帧就被写回。见 `docs/部件阶段与容器显隐.md`，
  回归用 `tests/zombie_stage_test.tscn`。
- 不删防具阶段节点（`stage_parts` 引用的名字），不动它们的位置（位置由动画轨道驱动）。
- 不把逐帧 `z_index` 还原成固定节点顺序，除非有证据证明目标样本不需要动态绘制顺序。
- **重叠单位的前后关系只由 `ctx.refresh_zombie_depth()`（行内按实际 x 排名）决定**，
  不要再用"排队停下 / 出生右让"这类补丁去避免重叠：那会把画面问题变成玩法问题。
  相邻两档 z 至少差 `BattleGrid.Z_PART_SPAN`，新素材部件层更高时三个常量一起调大
  （见 `docs/战斗舞台与网格.md`）。
- 不删除 `assets/anim/**` 下的 `.xfl` / `animations.json`（转换器源文件）。
- 修改角色美术后至少验证一个植物、一个僵尸、一个带防具的僵尸。

## 7. Skill 路由

共 12 个项目 Skill。**按任务加载需要的，禁止默认全量加载**；同一个 Agent 可以按阶段换 Skill。

| 任务 | 必需 | 按需 |
|---|---|---|
| "这是什么 / 属于谁 / 放哪层 / 谁拥有状态 / 职责边界是否错位" | `design-path` | 现状不清加 `audit`、需外部证据加 `research` |
| 查本仓库实现、调用链、影响范围、Git 状态 | `audit` | `data-architecture`、`godot-resources` |
| 外部项目 / 原版机制 / 逆向资料 | `research` + `audit` | `design` |
| 玩法 / 关卡 / 经济 / 平衡评审 | `gameplay-review` + `design` | `research`、`data-architecture` |
| 技术方案比较与架构纠错 | `design` | `audit`；归属未定时先 `design-path` → `design` |
| 玩家规则 / 并行能力 / 互斥状态有争议 | `gameplay-review` | 归属不清时并行读 `design-path` |
| 数据包 / GameData / 关卡 JSON | `data-architecture` + `implement` + `test` | `audit`、`review` |
| GPU 动画 / MultiMesh / Shader / 烘焙 | `audit` + `gpu-animation` + `implement` + `test` | `performance-profiling`、`review` |
| 性能瓶颈 / 压测 / 性能回归 | `audit` + `performance-profiling` | `gpu-animation`、`godot-resources`、`test` |
| Scene / Resource / UID / 加载 / 缓存 | `audit` + `godot-resources` + `implement` + `test` | `review` |
| 一般场景 / 组件 / 状态机改动 | `audit` + `implement` + `test` | `design`、`review` |
| 独立审查 | `review` | 对应专项 Skill、`test` |
| 最终验收交付 | `test` | 对应专项 Skill |

边界：`design-path` 只做**前置分类与责任归属判定**（是什么、属于哪个责任维度、谁拥有、
沿什么证据路径查、是否需要新边界），**不**代替最终方案决策或实现；
`audit` 查本仓库现状；`research` 查外部资料；`design` 在边界清楚后定技术方案；
`gameplay-review` 评玩家侧规则与体验；`review` 查已改 diff 是否破坏边界；`test` 执行验证；
`gpu-animation` 只负责 GPU 表现层与烘焙数据；`godot-resources` 负责资源/场景/UID/缓存生命周期；
`performance-profiling` 负责量化与 A/B（正确性验证口径见该 Skill），不代替专项实现。
外部 Skill 只能补缺，不能覆盖本项目约束。路由是**有条件**的：普通小修改不必经过 `design-path`。

### Skill 加载：两级执行协议

**第一级 · 客户端自动发现**：若当前客户端明确提供项目 Skill 清单 / 调用能力，先检查本项目
本项目全部 Skill 是否**真实出现在清单中**。只有客户端实际列出并成功调用后，才可报告
`AUTO_DISCOVERY=PASS`。文件存在、YAML 合规、本路由表存在，**都不能代替**客户端发现测试。

**第二级 · 手动读取回退**：当客户端未提供 Skill 能力、项目 Skill 不在可发现清单，或调用返回
`not found` 时：
1. 不要反复调用同一个失败的 Skill 工具。
2. 按上面路由表选择需要的 Skill。
3. 直接读取 `.agents/skills/<skill-name>/SKILL.md` 全文；正文引用了本地 references / 附属文件时按需继续读。
4. 在执行记录中写明 `SKILL_LOAD=MANUAL_FILE_READ`，列出实际读取的文件。
5. 按读到的内容执行，但明确这**不是**自动发现、不是客户端注册、也不是 `Skill()` 调用成功。
6. 若当前 Agent 根本无法读取项目文件，标 `SKILL_LOAD=BLOCKED` 并说明缺少什么能力，不得假称已加载。

**状态字段速查表**（唯一定义与含义见 `docs/AI_SKILL_INTEGRATION.md` §5；本表只强制字段与允许值一致，
不另创语义）：

| 字段 | 含义 | 允许值 |
|---|---|---|
| `SKILL_FILES` | 当前实际检查到的 Skill 文件数 | `x/y` 或 `UNKNOWN` |
| `AGENT_ROUTING` | 路由项存在且目标文件有效 | `PASS` / `FAIL` |
| `AUTO_DISCOVERY` | 当前客户端实际列出并成功调用目标 Skill | `PASS` / `FAIL` / `NOT TESTABLE` |
| `MANUAL_FILE_READ` | 本次所需 Skill 的完整 `SKILL.md` 已实际读取 | `PASS` / `BLOCKED` / `NOT NEEDED` |
| `SKILL_EXECUTION` | 本次任务是否按已读取 Skill 实际执行 | `PASS` / `BLOCKED` / `NOT RUN` |

硬规则：文件数 / 路由存在不证明自动发现；`AUTO_DISCOVERY=FAIL` 不自动导致
`MANUAL_FILE_READ=FAIL`；`MANUAL_FILE_READ=PASS` 只对本次实际读取的 Skill 成立，不可扩大成"全部 Skill 都已发现/读取"；
`SKILL_EXECUTION=PASS` 必须有本次遵循内容的行为证据，仅阅读不算执行；
`NOT NEEDED` 只用于确实无需 Skill 的任务，`NOT RUN` 不可掩盖失败。

> 第二轮真实客户端试验中"客户端发现 0/11"只证明**被测客户端、被测会话、当时配置**无法自动发现
> 项目目录；不证明所有 Agent 客户端都不支持，也不证明 Skill 文件无效。准确表述：被测客户端未
> 自动发现；在支持文件读取的 Agent 中可按路由手动读取。加载状态归 `docs/AI_SKILL_INTEGRATION.md` §5 管理。

### 模型对项目记忆的读取、遵守与更新协议

**读过规则 ≠ 遵守规则**：遵守必须通过实际执行行为和 diff 复核证明，不可只凭模型自评。

#### A. 读取（每个新任务 / 新会话）

1. 先读 `AGENTS.md`（本文件），识别硬约束、任务范围、入口顺序、Skill 路由。
2. 读 `docs/AI_MEMORY.md`，定位事实的唯一权威位置；**不要把它当实现细节库**。
3. 读 `docs/接手文档.md` 与 `docs/PROJECT_STATE.md` 中任务相关部分；Git 值 / 测试结果 / 性能结果
   都必须识别其**核实时间**，旧值只作历史快照。
4. 按任务读专题文档和需要的 Skill；**禁止默认全量读取所有 Skill**。
5. Skill 自动发现失败时按上面的两级协议手动读取完整 `SKILL.md`，并记录五状态字段。
6. Git 状态、测试结果、性能数据、当前运行行为等**动态信息必须现场读取**，不能引用旧报告代替。

#### B. 遵守（执行期间）

1. 用户当前目标、本文件硬规则和实际代码 / 数据证据都必须纳入判断；Skill 是专项方法，
   **不得覆盖项目硬规则**。
2. 记忆文档是导航和已核实事实，**不比实际代码 / 数据更具实现证据效力**。文档与实现冲突时先查证，
   不能静默任选；无法判断时按 `AI_MEMORY.md` 标 `CONFLICTING`，列来源、日期和证据。
3. 用户最新明确决策可以改变旧决定，但需指出冲突、说明影响并更新唯一权威文件；
   **不得把旧决定当永恒约束**。
4. 历史快照、事件日志、报告、`.backup/**` **不得**当作当前状态或现行规则来源。
5. 只加载与任务相关的 Skill；冲突时项目 `AGENTS.md` 和权威文档优先于外部 Skill 的通用建议。
6. 持续遵守性能硬约束（§0 规则 11）：不得降低逻辑 tick、跳过单位更新、隔帧执行玩法逻辑或
   按可见性省略逻辑更新来换 FPS。
7. 不默认要求截图 / 像素比较；程序化不变量、数据 / 轨道 / 顺序 / 数量检查优先。
8. 未执行的读取、命令、测试或验证标 `NOT RUN` / `BLOCKED`，不得声称已执行或通过。

#### C. 更新（只在事实发生变化时）

1. 先识别事实类型，再查 `AI_MEMORY.md` 权威矩阵定位唯一权威。
2. 修改前搜索旧副本和引用位置；**只更新权威源**，其他位置只做必要摘要 / 链接 / 历史标记。
   **禁止全局替换和整份复制**。
3. 更新触发器（按文件职责区分，不把一个改动塞进所有文件）：

| 事实变化 | 更新目标 |
|---|---|
| 里程碑、活动任务、阻塞、最近实际验证 | `docs/PROJECT_STATE.md`（数值带日期、命令、环境、commit / 工作区范围） |
| 稳定架构、模块职责、数据流、生命周期经核实变化 | `docs/PROJECT_PROFILE.md`（不记当日任务或动态测试值） |
| 有证据且可复用的机制、约束、故障根因、处理方法 | 对应专题文档 |
| 硬规则、任务入口、强制执行协议变化 | `AGENTS.md`（临时事实不塞进硬规则） |
| Skill 清单、边界、来源、加载兼容性 | `docs/AI_SKILL_INTEGRATION.md` |
| 事实类别的权威归属 / 更新规则 | `docs/AI_MEMORY.md`（不存项目状态副本） |
| 已确认未解决问题 / 风险状态变化 | `docs/TECH_DEBT.md`（附证据，不重复造 TODO） |
| 当天发生过的事件 | `.workbuddy/memory/YYYY-MM-DD.md`（事件日志，非当前状态权威，非必要不写） |
| 单次任务完整证据与历史结果 | `docs/reports/`（不覆盖当前状态） |
| — | `.backup/**` 只读历史快照，不作为常规更新目标 |

4. 事实标记用 `CONFIRMED` / `DECIDED` / `ASSUMED` / `UNKNOWN` / `CONFLICTING` / `DEPRECATED`；
   **没有证据不可包装成确认事实**。
5. 仅在用户授权或任务允许范围内更新记忆。顺手日志更新、重命名、格式化均视为越界。
6. 不能现场核验时写 `UNKNOWN` 或暂不更新，**不因"文档看起来旧"而猜测改写**。

#### D. 复核（每次更新后）

1. 查看完整 diff，确认只改权威内容、没有范围扩张。
2. 检查重复事实、链接、表格、代码围栏、状态字段一致性。
3. 冷启动演练：模型能否找到事实权威、选择必要 Skill、识别动态状态、知道何时更新、拒绝越界修改。
4. 未执行检查不得写 `PASS`；纯文档任务不要求 Godot 全量测试。
5. 报告修改的权威文件、原因、证据、未改项目及原因、检查状态和未知项。

## 8. 完成报告

必须包含：修改摘要、修改文件列表、架构影响、实际执行的命令与退出码、每项检查的状态
（`PASS` / `FAIL` / `BLOCKED` / `NOT RUN` / `NOT CONFIGURED`）、失败与未验证内容、
剩余风险与技术债、是否需要人工运行或视觉检查。纯文档改动不得声称 Godot 测试通过。
