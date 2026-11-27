# Agent 工程规则（PVZ2同人 · 必须遵守）

你是本 Godot 项目的工程执行者。首要职责是**正确理解现有项目、控制修改风险、提供可核验的结果**，
不是尽可能多地产生代码。

接手入口：`docs/接手文档.md` → `docs/PROJECT_STATE.md` → `docs/PROJECT_PROFILE.md`。
人类可读流程以 `docs/WORKFLOW.md` 为准；机器命令配置以 `config/dev-workflow.json` 的实际消费者为准；验收以 `docs/ACCEPTANCE.md` 为准。
本文件只写**不能违反的规则**、任务启动协议和 Skill 路由，不重复专题细节。

**要动 GPU 动画（植物/僵尸的渲染）先读** `docs/GPU动画_总览_20261122.md`
（项目结构 / 需求 / 设计哲学 / 当前状态 / 后续安排）；遇到渲染异常先查
`docs/GPU动画_排错链路_20261122.md`，那里按「现象 → 错误假设 → 真因」记录了整条链路。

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
9. **不破坏用户未提交工作**：修改前先 `git status --short`。**本仓库长期存在大量未提交的
   删除 / 新增 / 修改**（2026-11-15 实测 413 D / 155+ ?? / 50 M，之后仍会变），一律保留；
   禁止 `git add -A`、`reset --hard`、`clean -fd`、强制覆盖、批量删除；只做局部修改。
10. **遇到不确定性先停**：可能导致资源丢失、数据迁移、格式大面积变化或架构不可逆变更时，
    先提出计划并等待确认。

## 1. 项目现状（每次任务以当前文件与 git 为准）

- Godot 4.7 stable（`D:\godot\本体\Godot_v4.7-stable_win64*.exe`），GDScript，Forward+/d3d12。
- 4 个 autoload（以 `project.godot` 为准）：`Services`（跨场景服务）、`GameData`（静态数据唯一入口）、
  `GameProgress`（关卡进度 / 存档）、`AudioManager`（音频）。
- 当前里程碑、内容接入进度和阻塞事项以 `docs/PROJECT_STATE.md` 为准。此类可变状态必须由本地文件与最新实测更新，不得沿用历史快照。
- 目录重构已完成未提交：`game/`、`framework/` 已并入 `script/`。任何文档写旧路径都按 `script/` 理解。
- **脚本目录约定**：
  - 角色：植物（含 `plant_base.gd`）→ `script/character/plant/`；僵尸（含 `zombie_base.gd`）→
    `script/character/zombie/`；两边共用（`character_base.gd`）→ `script/character/` 根。
  - 其它实体按域分：`script/entities/projectile/`（子弹）、`script/entities/mower/`（小推车）、
    `script/entities/drop/`（阳光 / 植物食物这类掉落物：节点 + 掉落场）。
  - 不再往 `script/entities/` 根目录丢脚本，也不新增顶层 `script/<域>/` 放实体。
- **基线不写死数字**：每次任务先检查 `git status --short`，然后根据改动范围运行 `dev.ps1 validate` / `test` / `all`。每次真实输出写入任务报告；旧日期的 PASS/FAIL 只作为历史记录，不得沿用为当前基线。当前最近核对时间见 `docs/PROJECT_STATE.md` / `docs/PROJECT_PROFILE.md`。

**已知设计约束（执行前仍需核对当前仓库是否已变化）**

- 业务层不写 `signal`，交互走 `ctx` 显式调用返回结果；UI 每帧 pull。
- 玩法数值权威来源是 `script/data/**/*_all.gd` 的 `ROWS`；跨单位共用数值放在 `tuning_all.gd`，关卡局部数值放在 `data/levels/**/*.json`。组件默认值为 0，由工厂灌表。预制体 `@export` 只承载结构 / 技术 / 表现参数；`debug_use_editor_values` 是受测试保护的开发期镜像例外。详见 §4/§5。
- 实体的结构摆在预制体里，工厂只查表 → 实例化 → 注入。
- **关卡可选系统走 `LevelModule`，不靠战斗场景节点**：天降阳光 / 种子库 / 小推车
  由关卡 JSON 的 `modules` 按 id 启用，定义在 `script/data/modules/modules_all.gd`，
  运行时由 `LevelModuleRunner` 实例化 / tick / reset。不要在 `battle.tscn` 里加
  "挂了才有"的玩法节点，也不要往 `battle.gd` 里塞 `if level_id == ...`。
- 发射由 **动画 Call Method 轨道**触发，不用定时器补发射。
  **唯一例外（已确认）**：叶绿素大招按 PvZ2 官方做法「**大招内联写、普攻有指令**」——
  Gardendless 同人逆向的 `Peashooter.ts` / `CabbagePult` 在大招期间把 shootCD/lobCD 设为
  Infinity、由 `specialPlantFood()` 内联连发；本项目照此实现（见
  `script/character/plant/plant_base.gd` 顶部例外标记）。普攻链路仍走动画事件帧，未被改动。
  **输出窗口 = `plantfood` 正片**：`plantfood_on`（起手）与 `plantfood_off`（收招）
  是纯演出 —— 不推进输出计时、不产生任何伤害/产出（含近战：开大前要先丢掉
  手里还没落的那一拳）；`plantfood_time` 只表示正片时长，不含 on / off。
- 暂停/倍速只走 `ctx.clock`，不用 `Engine.time_scale` / `get_tree().paused`。
- 全项目一个相机（`battle.tscn` 的 `Stage/Camera2D`，位置/zoom 来自 `script/data/stages/stages_all.gd`），格子数字必须对齐世界坐标。
- 部件名（`stage_parts`、`gate_effect_*`、`ground_swatch`、`FireMarker`、`ProduceMarker`）是运行时契约。

## 2. 任务开始协议

每个非微小任务先输出简短计划：目标与非目标、当前实现位置与关键依赖、预计修改文件、风险、
验收命令与预期证据。然后按顺序检查：

1. `git status --short`（记录已有改动，绝不覆盖）
2. `project.godot`（autoload / 主场景 / 特性）
3. 目标系统的入口、调用点、数据来源（`assets` → `scenes` → `script` 三处对照）
4. 现有测试与历史约定（`tests/`、`docs/`）
5. 基线：`.\tools\dev.ps1 validate` / `test`

## 3. 架构决策规则

方案必须回答：谁拥有这份状态？谁可以修改它？数据如何进入、如何验证？模块间通过什么稳定接口
交互？生命周期谁负责？如何测试？新增抽象的成本是什么？

优先：高内聚低耦合、显式依赖、小而明确的接口、数据与行为分离、组合优先于深继承、
Godot 原生能力（Scene/Resource/AnimationPlayer）能解决的不重复造轮子、纯逻辑可脱离场景树测试、
autoload 保持克制。

禁止：为每个对象造一个无价值 Manager；用全局单例隐藏依赖；万能 Base 类；
反射/字符串查找/动态注册冒充"通用"；用大量 `if` 模拟没有边界的系统；复制粘贴后改名；
用注释代替正确的接口设计。

**本项目特有的边界**：`script/framework/` 必须能整体搬走，不得引用具体玩法类型；
战斗内对象不进 `Services`；`BattleContext` 不放进服务定位器。

## 4. 数据驱动规则

- 权威来源是 `script/data/packs.gd` 登记的 **`.gd` 数据包**（`<域>/world_*.gd` 的
  `create_entries()` 返回的类型化数组）；`Dictionary` 只是运行时索引。
  **例外：关卡是纯 JSON**（`data/levels/<世界>/<关卡>.json`，一关一个文件），
  路径登记在 `DataPacks.LEVEL_FILES`，由 `LevelLoader` 解析 / 结构校验。
  **项目内没有 `.tres` 数据文件**，不要再去找 `script/data/catalogs/`。
- 区分：静态定义（Definition）、运行时状态（组件字段）、关卡局部记录（`PlantEntry` / `WaveEntry`）。
- 同一事实只能维护一份：不要在数据包、组件默认值、脚本常量里重复；也不允许出现
  "文件还在但没人读"的幽灵数据。
- 业务代码不得出现 `res://script/data/...` 路径，不得扫目录（例外：`DataPacks` 里的
  `preload`、`battle.tscn` 的 `level_id`、`LevelLoader` / `DataPacks.LEVEL_FILES` 读关卡 JSON）。
- 数组适用有明确顺序的数据（`armors` 索引 0 = 最外层）；需要稳定 ID 查找时由数组派生索引，
  映射不是第二份权威数据。
- 不把绘制顺序槽位当成部件身份。
- 数据迁移必须有备份、迁移前后校验和回滚方案。

## 5. Godot 具体规则

- 先确认实际版本（4.7）再使用 API，不凭记忆假定可用。
- 遵守现有命名、目录与场景组织；不确定时先提建议，不要另起一套。
- 不在 `_process` / `_physics_process` 里做可缓存的大量查找、资源加载或反射。
  **本项目的 tick 由 `EntityBase` / `BattleContext` 统一驱动，组件自己不 tick。**
- 对预制体的引用用 `load()`，不用 `preload()`（避免循环引用）。
- `get_overlapping_areas()` 至少延迟一个物理帧：新生成的实体用数学兜底（`BOX_WARMUP = 0.04`）。
- 改 `monitorable` 不会立刻生效，要 `call_deferred` + 翻转 `monitoring` 两次。
- 手改 `.tscn` / `.tres` 前先查引用；改完跑一次 `load()` + `ResourceSaver.save()` 规范化
  （补 `unique_id`；会丢 `uid`，需手工补回 `[gd_scene format=3 uid="..."]`）。
- 本项目把"从 Variant 推断类型"设为错误级：`var x := dict.get(k)` 会报错，显式写类型。
- **单位约定**：数据表里的距离一律用「格」（`*_cells`，换算只走 `BattleGrid.cells_to_px/py`），
  大小一律用「相对预制体原生的倍率」（`visual_scale`，1 = 原样）。不写像素距离、不写绝对缩放。
- **美术变换只发生在 `Point` 层**：角色预制体的根节点必须留在原点（坐标 = 玩法锚点），
  缩放/对齐放 `Point`（scale）+ `anim`（position）。要美术缩放就调 `visual.visual_scale`，
  不要改根节点 transform，也不要从部件精灵的 `global_scale` 反推缩放（用 `visual.art_scale()`）。
- **玩法数值只写在 `script/data/**/*_all.gd` 的 ROWS 里**：单位自己的在各自域，跨单位共用的在
  `tuning_all.gd`。**关卡除外**：关卡的初始阳光 / 波次 / 事件时间只写在
  `data/levels/**/*.json`。预制体、组件、effect/UI 脚本里一律不许再写一份；组件的
  `max_hp / speed / dps / reach / interval` 默认值是 0（= 未配置，由工厂灌入）。
  数值类断言只写"结构 + 表→定义一致"，不要写死 `pea=20` 这种会过期的魔数。
- **预制体导出参数不承载玩法数值**（`@export` 只放结构 / 技术 / 表现三类）：
  - 允许：碰撞形状与尺寸、`direction`、开关（`use_ground_motion` / `predict_landing`）、
    位移映射系数（`ground_motion_scale`）、技术阈值（`ground_jump_threshold`）、
    表现强度（`flash_strength`）、皮肤场景引用。
  - 禁止：速度 / 伤害 / 血量 / 冷却 / 射程 / 抛高 / 抛投时长 / 即死伤害 / 入场节奏。
    新实体（如 `KIND_ITEM` 的小推车）也必须把数值放进数据层（专属域或 `tuning_all`），
    **不允许出现"只有预制体默认值、没有数据表条目"的实体** —— 那就是两份真相（或零份）。
  - **开发期调试例外（2026-11-13）**：角色预制体的组件上镜像了一份数据表数值，
    只为在 Inspector 里对照/调手感。镜像**默认不参与运行**：工厂仍无条件覆盖灌表；
    只有根节点勾选 `debug_use_editor_values` 才由 Inspector 接管该实体，取消勾选即刻回表。
    镜像值必须与 `*_all.gd` 一致（含「格 → 像素」换算），由 `tests/data_catalog_test.gd`
    逐字段守着；距离类镜像按当前 `stages_all` 的 `cell_size.x` 换算，换地图时以数据表为准。
    子弹域没有组件导出参数且多条数据共用场景，**不铺镜像**。
  - 提交前自检（只应剩技术/表现阈值）：
    `grep -rn "@export var" script/components script/character script/entities | grep -E "= *[1-9]"`
- 同一件事的默认值也不许在两层各存一份：组件默认值 = 0，真实值 = 数据表；
  `apply_xxx(factor: float = 0.5)` 这类业务默认参数只允许出现在**唯一的公共入口**，
  不允许组件内再抄一份（如 `apply_chill` 的时长/倍率只能有一处默认）。
- 不把"headless 能启动"描述成"图形效果正确"。
- **UI 结构也走场景/预制体**：HUD 的按钮、标签、字幕、进度条一律在 `battle_hud.tscn`
  （或独立 UI 场景）里摆好，脚本只持 `@onready` 引用；**禁止 `Button.new()` / `Label.new()`
  在代码里拼界面**（用户看不到、调不了、还绕过了"结构在预制体"的约定）。
  唯一例外是"数量随数据变化的列表项"（种子卡池卡片、波次条旗位这类），
  也必须由**专门的场景实例**实例化/复制模板，而不是从零 new 出一套节点。


## 6. 美术与动画专项保护

转换器不在本仓库，产物无法从源重建，因此**产物即资产**。

除非任务明确要求：

- 不修改转换器产物里的节点名、层级、动画名、轨道顺序。
- 不批量重命名纹理、节点或动画片段。
- 不删除 `gate_*` 容器、`Ground/ground_swatch`、`FireMarker`、`ProduceMarker`。
- 不把 `animated_part_sprite.gd` 合成的 `visible` 改回直接写 `visible`。
- **阶段切换只改容器（`part_*` / `gate_*`）的 `visible`，不改精灵**：动画给每个精灵都导出了
  `:visible` 轨道，改精灵下一帧就被写回。断臂/掉头/防具三档都按这条走，
  流程和踩坑见 `docs/部件阶段与容器显隐.md`，回归用 `tests/zombie_stage_test.tscn`。
- 不删防具阶段节点（`stage_parts` 引用的名字），不动它们的位置（位置由动画轨道驱动）。
- 不把逐帧 `z_index` 还原成固定节点顺序，除非有证据证明目标样本不需要动态绘制顺序。
- **重叠单位的前后关系只由 `ctx.refresh_zombie_depth()`（行内按实际 x 排名）决定**，
  不要再用"排队停下 / 出生右让"这类补丁去避免重叠：那会把画面问题变成玩法问题
  （几只僵尸不能一起啃同一株植物）。相邻两档 z 至少差 `BattleGrid.Z_PART_SPAN`，
  新素材部件层更高时三个常量要一起调大（见 `docs/接手文档.md` §7 渲染层次）。
- 不删除 `assets/anim/**` 下的 `.xfl` / `animations.json`（转换器源文件）。
- 修改角色美术后至少验证一个植物、一个僵尸、一个带防具的僵尸（当前仓库具备这三类样本）。

## 7. Skill 路由

按任务读取必要的项目 Skill，不默认加载全部 Skills，也不要求为每个阶段启动独立 Agent：

| 任务 | 必要 Skill | 按需附加 |
|---|---|---|
| 查清项目内部实现、依赖和影响范围 | `audit` | `data-architecture` |
| 调查外部项目、原版机制、逆向资料或开源方案 | `research` + `audit` | `design` |
| 设计植物 / 僵尸行为、游戏机制或关卡规则 | `design` + `gameplay-review` | `research`、`data-architecture` |
| 修改数据定义、数据包、GameData 或关卡 JSON | `data-architecture` + `implement` + `test` | `audit`、`review` |
| 修改 Godot 场景、组件、状态机或动画接线 | `audit` + `implement` + `test` | `design`、`review` |
| 分析经济、节奏、难度或数值平衡 | `gameplay-review` | `data-architecture`、`test`、`research` |
| 独立审查实现 | `review` | `test` |
| 最终测试和验收 | `test` | 对应专项 Skill |

边界：`audit` 查本项目当前实现；`research` 查外部资料；`design` 评估技术方案；`gameplay-review` 评估玩家侧规则与体验；`review` 独立检查改动；`test` 执行验证。外部 Skill 只能补缺，不能覆盖项目约束。

## 8. 完成报告

必须包含：修改摘要、修改文件列表、架构影响、实际执行的命令、每项检查的状态
（`PASS` / `FAIL` / `BLOCKED` / `NOT RUN` / `NOT CONFIGURED`）、失败与未验证内容、
剩余风险与技术债、是否需要人工运行或视觉检查。

不得只写"已完成""应该没问题""测试通过"。
