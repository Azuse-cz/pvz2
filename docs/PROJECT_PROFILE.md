# 项目档案（PROJECT_PROFILE）

> 以**当前仓库的真实文件与实测输出**为准。未知写 `UNKNOWN`，禁止猜测。
> 最近一次核对：2026-11-15 09:58（GMT+8），HEAD `0fcfa5a`，分支 `main`。
> 本轮只更新已实测的事实与基线；历史设计说明仍以原文为准。

## 基本信息

| 项 | 值 | 来源 |
|---|---|---|
| 项目名称 | PVZ2同人 | `project.godot` → `config/name` |
| Godot 版本 | 4.7.stable.official.5b4e0cb0f | `godot --version` 实测 |
| 项目特性 | `4.7`、`Forward+` | `project.godot` → `config/features` |
| Windows 渲染驱动 | `d3d12` | `project.godot` |
| 视口 | 1280×720，`canvas_items` 拉伸，`expand` 比例 | `project.godot` |
| 主入口场景 | `res://scenes/main_menu.tscn` | `run/main_scene` |
| 战斗场景 | `res://scenes/battle.tscn` | `script/ui/main_menu.gd` |
| 项目根目录 | `D:\godot\工程\pvz2同人` | — |
| 主要语言 | GDScript（全项目 `.gd` 数量随开发变化，动手前实测） | 文件统计 |
| 场景数量 | `.tscn` 数量随开发变化（含 `tests/` 下的场景测试） | 文件统计 |
| 依赖管理 | 无外部插件、无 GDExtension；纯引擎原生 | `project.godot` 无 `[plugin]`、无扩展 |
| 物理 | 3D 用 Jolt；2D 重力 0（俯视/侧视手工位移） | `project.godot` |

## 运行环境

| 项 | 值 |
|---|---|
| 操作系统 | Windows（win32） |
| Godot 控制台版 | `D:\godot\本体\Godot_v4.7-stable_win64_console.exe` |
| Godot 编辑器版 | `D:\godot\本体\Godot_v4.7-stable_win64.exe` |
| 编辑器启动 | 用编辑器版打开项目目录，F5 |
| 无头启动 | `--headless --path "<项目>" <场景路径>` |
| 可运行图形测试 | 是（需要桌面会话；headless 无法替代） |
| 允许安装外部工具 | 否（默认不安装；确需时先申请） |

> 路径含中文，命令行必须整体加引号。无头测试用 console 版才能拿到 stdout。

## 关键系统

| 系统 | 入口文件 / 目录 | 职责 | 依赖 | 测试状态 |
|---|---|---|---|---|
| 静态数据 | `script/autoload/game_data.gd`、`script/data/packs.gd` | 数据加载（12 域：植物/卡片/僵尸/防具/投射物/**音频注册表**/**关卡 JSON**/事件/**关卡模块**/舞台/世界/调参）、索引、校验、查询 | `script/data/schema/*`、`LevelLoader`、`data_validator.gd` | PASS（2026-11-15 实测 64/64） |
| 全局调参 | `script/data/tuning/tuning_all.gd` + `TuningDefinition` | 跨单位共用的玩法数值：阳光经济 / 天降节奏 / 掉落碎片物理 / 场外规则；组件启动时从 `GameData.get_tuning()` 取，不写第二份 | `GameData`、`SunField`、`SunRainModule`、`ProduceComponent`、`DropPiece`、`MoveComponent` | PASS（40/40，含"组件取到的初值 == 表里的值"） |
| 关卡模块 | `script/modules/level_module.gd` + `level_module_runner.gd` + `script/data/modules/modules_all.gd` | 关卡 JSON `modules` 按 id 启用整局常驻系统（天降阳光 / 种子库 / 小推车开关）；模块跟随战斗时钟 tick、重开 reset；**不再由战斗场景节点决定系统有无** | `GameData`、`BattleContext`、`LevelDefinition.modules` | 模块相关断言 PASS（整套 `flow` 86/87 有既有红项，见 TD-015） |
| 实体工厂 | `script/factory/entity_factory.gd` | 查表 → 实例化 → 注入 ctx → 登记 | `GameData`、`BattleContext` | PASS（间接覆盖） |
| 战斗主循环 | `script/battle/battle_context.gd` | 唯一对外通道、固定 tick 顺序、伤害/生成/移除 | `framework/*`、`battle/*` | PASS（13/13 冒烟） |
| 投射物与发射方式 | `script/entities/projectile/projectile_base.gd` + `script/battle/projectile_launch.gd` + `script/components/fire_component.gd` | **轨迹归攻击方**：植物数据配 `motion/arc_*/predict_landing`，出手帧 → `launch_spec()` → `spawn_projectile`；落点预测用 `MoveComponent.actual_speed_px`；ICE 命中挂 `chill` buff（减速+变蓝）；`max_flight_time` 时间制回收（出草坪继续飞）；**池复用必须重置 age** | `GameData`、`MoveComponent`、`BuffComponent` | PASS（cabbage 40/40） |
| 网格与坐标 | `script/battle/battle_grid.gd` + `script/ui/lawn.gd` | 格位换算、站立/地面/失败线、**z 层次（行基址 / 植物层 / 僵尸行内 x 排名 / 本行顶层）** | 舞台数据（`stages_all.gd`）→ Lawn | PASS（stage 56/56 含 z 断言） |
| 舞台 / 世界 | `script/ui/stage_view.gd` + `script/data/stages/stages_all.gd` | 背景 / 草坪贴图 / 唯一相机 / 网格参数的**数据化装配**；玩法事件走独立 `LevelEvent`（关卡 `events` 调用） | `GameData`、`StageDefinition` | 人工验收（`docs/_stage_preview.png`） |
| 伤害 | `script/battle/damage_system.gd` | 唯一伤害流程（模板方法） | Health / Armor / Buff | PASS（护甲链路） |
| 实体与组件 | `script/framework/entity_base.gd`、`component_base.gd` | 组件容器、tick 编排、生命周期 | 组件子节点 | PASS（间接覆盖） |
| 状态机 | `script/framework/state_chart.gd`、`state_node.gd` | 场景节点式状态机 + 状态动画 | 宿主三个回调方法 | PASS（间接覆盖） |
| 时钟 | `script/framework/game_clock.gd` | 暂停/倍速唯一开关 | — | PASS（间接覆盖） |
| 对象池 | `script/framework/object_pool.gd` | 投射物复用 | 投射物场景 | PASS（`proj:pea` 已注册） |
| 角色 | `script/character/character_base.gd`、`script/character/plant/plant_base.gd`、`script/character/zombie/zombie_base.gd`（子弹 `script/entities/projectile/`、车 `mower/`、掉落物 `drop/`） | 角色生命周期与状态逻辑；**根节点恒在原点，美术缩放/对齐收在 `Point` 层**；距离数据用格（`cells_to_px`），大小用 `visual_scale` 倍率 | 组件 + 碰撞盒 | PASS（间接覆盖 + data 64/64 的"绕原点放大"断言） |
| 能力组件 | `script/components/*.gd` | 血量/演出/开火/啃食/位移/防具/增益/产出/天降 | `BattleContext` | PARTIAL（音效/音乐系统已接入，音频资源待补） |
| 阳光 | `script/entities/drop/*.gd` + `sun_field.gd` | 规则全在 SunField；阳光节点只做表现与点击面 | `BattleContext`、`SunSpawn`、`SunMotion` | PASS（40/40） |
| 关卡流程 | `script/ui/battle.gd` | 选卡 → 开始 → 战斗 → 结算的阶段门；**僵尸进场点读场景 `ZombieSpawnPoint/Marker*`（battle.tscn 里按行摆 5 个）**，缺则退回草坪右侧外 40px | `SeedPicker`、`SeedBank`、`BattleHud` | 流程断言 PASS（整套 `flow` 86/87，1 条既有红项见 TD-015） |
| 选卡与卡槽 | `script/ui/{seed_picker,seed_panel,seed_bank}.gd` + `card_base.gd` | 选卡面板（预览+名字+介绍）/ 唯一卡片（图标裁剪+世界底图）/ 左侧竖排种子栏；**`BattleHud.ui_scale = 0.94`** 随相机 zoom（0.47→0.5）等比缩卡片，文字/按钮不缩 | `GameData`、`BattleContext` | PASS（flow 相关断言） |
| 美术与动画 | `scenes/character/**`、`assets/anim/**`、`assets/art/**` | 部件 + AnimationPlayer 原生动画 | 外部转换器产物 | 人工验收（A5） |
| UI | `script/ui/{battle,battle_hud,lawn,main_menu,debug_overlay,debug_console}.gd` | 输入、HUD、草坪绘制、菜单、**调试指令栏（T）** | `BattleContext`、`LevelDefinition` | PASS（console 69/69，含叶绿素大招） |
| 存档 | `script/autoload/game_progress.gd` | 关卡进度：已通关集合 / 解锁规则 / `user://progress.cfg` / 选关传参 | `GameData` | NOT RUN（本次 `all` 未含 `dev.ps1 world`） |

## 僵尸重叠 / 遮挡（踩过的坑）

| 现象 | 原因 | 处理 |
|---|---|---|
| 两只僵尸重叠时互相穿模（后面那只盖住前面那只、手臂插进对方身体） | **按格位给 z**：一格只有 164px，而一只僵尸的部件本身就占 64 个 z 单位，一格里塞不下第二只 → 同格两只必然同 z → 谁盖谁退化成子节点顺序（= 出怪顺序） | `ctx.refresh_zombie_depth()` 每物理帧按**行内实际 x** 排名给 z（`BattleGrid.z_zombie(line, rank)`），rank 经**贪心复用**（间距 ≥ `Z_SORT_GAP=220` 的僵尸共用最低档，档位需求=最大重叠链长度，与累计生成数无关；C29 起单行 30 档） |
| ~~两只僵尸叠成"四条腿"~~ | 旧实现用"别重叠"绕开上一条：`QUEUE_GAP` 排队 + 出生右让 70px | **已删除**。这两个补丁改的是玩法（几只僵尸不能一起啃同一株植物），只把画面问题藏起来。现在重叠交给 z 排名，出生位置按关卡摆 |

> 硬指标：`BattleGrid.Z_PART_SPAN = 64` = "相邻两只至少差多少 z 才不会部件交错"。
> 新素材的部件层超过 64 时，`Z_PART_SPAN` / `Z_RANK_STEP` / `Z_ROW_WINDOW` 要一起调大。

## 草坪外（场外）规则

僵尸从场景 `ZombieSpawnPoint` 的 Marker 进场，那几个点在草坪右缘**之外**，所以有三条配套规则：

| 规则 | 实现 | 位置 |
|---|---|---|
| 僵尸在草坪外**移动倍率 ×2** | `MoveComponent._off_lawn_boost()` 读 `tuning.off_lawn_speed_boost`，只抬 `VisualComponent.speed_boost`（动画倍率），位移随动画走，不滑步 | `move_component.gd` / `visual_component.gd` / `tuning_all.gd` |
| 投射物**能飞出草坪** | 回收边界用 `ctx.field_right()` = max(草坪右缘, 最右出生点) + 一格 | `projectile_base.gd` / `battle_context.gd` |
| 出生点缺失时自动退回 | 没有 Marker → 工厂用 `lawn_right + 40` 的老算法 | `entity_factory.gd` |

> 改草坪尺寸/挪出生点时不用改代码：`field_right()` 和行带都从 `BattleGrid` 现算。

## 数据规模（2026-11-15 `dev.ps1 validate` 的 `[GameData]` 实测）

| 域 | 条目数 | 来源 |
|---|---|---|
| plants | 9 | `plants_all.gd`；含 `wallnut` / `bonkchoy` / `potatomine`；`snow_pea` 仍缺 prefab |
| cards | 9 | `cards_all.gd` |
| zombies | 6 | `zombies_all.gd` |
| armors | 5 | `armors_all.gd`；索引 0 = 最外层，flags 见 `docs/防具标志位.md` |
| projectiles | 6 | `projectiles_all.gd` |
| levels | 4 | `data/levels/**/*.json`（纯 JSON，路径登记在 `DataPacks.LEVEL_FILES`） |
| events | 1 | `events_all.gd` |
| modules | 4 | `modules_all.gd`（sun_rain / seed_bank / lawn_mowers / flag_zombie） |
| stages | 2 | `stages_all.gd` |
| tuning | 1 | `tuning_all.gd` |

> 测试运行时会临时注入条目，**以 `validate` 的输出为准**，不要抄死数字。

## 高风险区域

| 区域 | 位置 | 为什么高风险 |
|---|---|---|
| 目录重构未提交 | 工作区 | 2026-11-15 实测 413 D / 155+ ?? / 50 M；误提交/误回滚代价大 |
| 美术场景产物 | `scenes/character/**` | 转换器在仓库外，无法从源重建；手改即不可复现 |
| 部件名契约 | `stage_parts`、`BodyStage.hide_parts/show_parts`、`gate_effect_*`、`ground_swatch`、`FireMarker` | 运行时按名字查找；`DamageStage` / `ArmorComponent` 已改为找不到就 `push_warning` |
| 显隐三态 | `animated_part_sprite.gd` + gate 容器 | `visible` 只能由适配器写，双写会互相覆盖；当前转换产物没有适配器，**阶段切换一律改容器**（见 `docs/部件阶段与容器显隐.md`） |
| 网格数字 | `script/data/stages/stages_all.gd` | 与草坪贴图像素强耦合（1476 = 9×164），换图必须重新量；场景里的 Lawn 只是渲染器 |
| 对象池状态重置 | `script/framework/object_pool.gd` + 各实体 `on_pool_get()` | 池回调**必须重置一切运行时状态**——漏一个（如 ProjectileBase.age）就是"有概率打不中/碰到就消失"这类时有时无的鬼 bug |
| 碰撞形状 | `scenes/character/**` 的 `CollisionShape2D` | 与组件 `reach` / `range_cells` 必须同源，否则行为抖动 |
| 帧末移除 | `battle_context.gd` | 绕过 `request_remove` 直接 `queue_free` 会留下悬空引用 |
| 转换器源文件 | `assets/anim/**/*.xfl`、`animations.json` | 测试期资源，清理前必须确认流程是否还在用 |
| 提交守卫 | `.githooks/pre-commit` | 依赖已删除的 `tools/restamp_scene_hash.py`，当前空转 |

## 当前质量基线（2026-11-15 `dev.ps1 all` 实测，总退出码 1）

| 项 | 结果 | 证据 |
|---|---|---|
| 项目能否打开 | 能 | `--headless --editor --quit` 退出码 0，无 SCRIPT ERROR |
| 已知解析错误 | 0 | 同上 |
| 已知运行时错误 | 0 | 冒烟测试无 ERROR（stderr 只有 `snow_pea` 的预期 warning） |
| 数据校验 | errors=0，warnings=1 | `snow_pea 没有 prefab（等待美术接入）`；`validate 64/64` |
| 测试数量 | `dev.ps1 all` 的命令数随新增回归增长 | 清单以 `dev.ps1 help` 与 `tools/dev.ps1` 的 `all` 分支为准 |
| 测试结果 | PASS：`validate 64/64`、`test 13/13`、`stage 64/64`、`con 77/77`、`events 20/20`、`cabbage 42/42`、`armor 26/26`、`newspaper 27/27`、`nut 36/36`、`flag 13/13` | 逐套 `=== n/n ===` + `exit 0` |
| 既有 FAIL（非本次引入） | `sun 35/40`（F4 档位 5 条）、`flow 86/87`（可选植物数）、`giant 52/59`（7 条待查） | 见 `docs/TECH_DEBT.md` TD-015；修复前不得写成 PASS |
| lint 状态 | NOT CONFIGURED | 无独立 lint 工具，靠导入期的 SCRIPT ERROR |
| 工作区状态 | 未提交改动：413 D / 155+ ?? / 50 M | `git status --short`（HEAD `0fcfa5a`） |
| 最近一次图形验收 | NOT RUN | 本次未做，需人工跑 `battle.tscn` |

## 目录约定

```
assets/
  anim/     动画：<类别>/<分组>/<名称>/{ <名称>.xfl, animations/ }
  art/      贴图：<类别>/<分组>/<名称>/textures/
  stage/    关卡背景
scenes/
  battle.tscn / battle_hud.tscn / main_menu.tscn
  character/{plant,zombie}/   角色预制体（美术 + 组件同一个场景）
  bullet/ effect/ drop/ core/
script/
  framework/   通用框架（实体、组件、状态机、时钟、对象池、注册表、服务定位）
  battle/      战斗域（上下文、网格、棋盘、伤害、统计、钱包、枚举、命中信息）
  entities/    实体基类
  components/  能力组件 + 动画适配器
  modules/     关卡模块（常驻系统：天降阳光 / 种子库 / 小推车开关）
  core/        碰撞盒包装
  data/        schema / <域>/*.gd 数据包（含 modules/modules_all.gd）/ levels/level_loader.gd / validation / packs.gd
  factory/     实体工厂
  ui/          场景控制器、HUD、草坪、菜单、调试层
  autoload/    GameData
data/levels/   关卡 JSON（一关一个文件，纯数据）
tests/         场景测试（data_catalog_test、smoke_test）
docs/          文档
config/        工作流配置（dev-workflow.json）
tools/         工作流脚本（dev.ps1）
```

三条来历：

1. `assets` 与 `scenes` 用同一套分类，加内容时两边一起建；
2. `script` 只跟 `scenes` 走，角色专属脚本进 `script/character/`，通用能力永远在 `script/components/`；
3. 转换器中间产物不是资产，不得引用。

## 与本档案冲突的旧文档

`docs/接手文档.md`、`docs/架构设计说明.md` 写于重构前，以下已过时：
`game/`、`framework/` 路径；植物 3 条；warning 3 条；`stand_ratio` 0.58；`tests/` 为空。
`.agents/skills/*` 与 `config/dev-workflow.json` 曾残留 `catalogs/*.tres`、"数值写组件导出参数"、
2 个 autoload、旧基线与旧条目数，已于 2026-11-15 按 `AGENTS.md` §4/§5 修正（TD-002）。

旧文档保留的价值是设计取舍与"已踩过的坑"，**事实以本档案、`AGENTS.md` 与实测为准**。
