# PVZ2 同人

Godot 4.7 项目。架构参考 `D:\PVZ\同人\PvZ_HE_Android-0.5.1`（PvZ HE 0.5.1），
沿用「预制体 + 场景节点状态机 + 动画事件驱动发射」的做法，目标是少信号、少全局单例。

> **目录已重构过一次**：旧的 `game/`、`framework/` 已经合并进 `script/`。
> 看到任何文档写 `game/xxx` 或 `framework/xxx`，一律按 `script/xxx` 理解。
> 角色的正式位置是 `scenes/character/{plant,zombie}/`。

## 快速开始

用 Godot 4.7 打开本目录，F5。主菜单 → 开始游戏 → 选卡（至少 1 张，上限由关卡数据给出）→ 开始。

战斗按键：空格暂停、1/2/3 倍速、R 重开、ESC 回菜单、F4 调试层、
**Ctrl+T 调试指令栏**（`give sun 500` / `summon zombie 3 2` / `kill all`，见 `docs/调试指令栏.md`）。

命令行全量检查（推荐每次改动后跑）：`tools/dev.ps1 all`
—— 导入 + 数据 + 冒烟 + 阳光 + 僵尸阶段 + 指令栏 + 关卡流程，逐项见 `docs/接手文档.md` §8。

## 目录

划分规则：**`assets` 和 `scenes` 用同一套分类**（plant / zombie / bullet / effect），
**`script` 只跟 scenes 走**。植物按背景卡槽（卡槽未做，先按植物名平铺），
僵尸按世界（现在只有 `modern` = 摩登世界）。

| 目录 | 职责 |
| --- | --- |
| `assets/anim/` | 动画：`.tres` 动画 + `.xfl` 源 + `animations.json`（plant / zombie/世界 / bullet / effect / drop） |
| `assets/art/` | 美术贴图：`<类别>/.../textures/` |
| `assets/stage/` | 关卡背景图 |
| `scenes/character/{plant,zombie}/` | ★ 角色预制体（美术 + 组件在同一个场景） |
| `scenes/effects/` | 特效（`T_splat_pea`，未接入） |
| `scenes/stage/` | 舞台（背景 / 草坪 / 相机） |
| `scenes/bullet/` | 投射物（对象池用；pea / frost_pea，有贴图） |
| `script/framework/` | 通用框架（实体、组件、状态机、时钟、对象池、注册表） |
| `script/battle/` | 战斗域：上下文、网格、棋盘、伤害、统计、钱包 |
| `script/entities/` | 非角色实体，按域分子目录：`projectile/`（子弹基类）、`mower/`（小推车）、`drop/`（阳光 / 植物食物：掉落节点 + 掉落场） |
| `script/components/` | 能力组件：血量、视觉、开火、移动、攻击、产出、增益、**防具** |
| `script/character/` | 角色脚本：`plant/`（植物基类+各植物）、`zombie/`（僵尸基类+各僵尸）、共用基类放本层根（通用能力不放这里） |
| `script/data/` | 数据表：plant / zombie / projectile / armor / card / level / **stage（世界舞台）** / **tuning（全局调参）**，一律 `*_all.gd` 单表。**玩法数值只写这里** |
| `script/factory/` | 扫目录建索引 → 实例化预制体 → 注入 ctx |
| `script/ui/` | 场景控制器、HUD、草坪绘制 |

> `scenes/character/**` 下的 `.pre_c16` / `.preinject` / `.c11_staging` 是转换器中间产物，不是资产。

## 加内容 = 丢文件，不改代码

| 想加 | 做什么 |
| --- | --- |
| 一株植物 | 复制 `scenes/character/plant/peashooter.tscn` → 在 `script/data/plants/plants_all.gd` 的 ROWS 加一行（数值只写这里） |
| 一种僵尸 | `script/data/zombies/zombies_all.gd` 加一行；`armors` 填防具 id（可叠加） |
| 一种防具 | `script/data/armors/armors_all.gd` 加一行（`max_hp` + `damage_stages` + `stage_parts`） |
| 一种投射物 | `script/data/projectiles/projectiles_all.gd` 加一行 + `scenes/bullet/` 建同名场景 |
| 一个关卡 | 在 `data/levels/<世界>/` 新建一个 `.json`（复制同目录关卡改 id / 波次），再到 `packs.gd` 的 `LEVEL_FILES` 登记，把 `battle.tscn` 的 `level_id` 指过去 |
| 调数值 | 单位自己的在对应域的表；所有单位共用的（阳光经济 / 掉落碎片 / 场外规则）在 `script/data/tuning/tuning_all.gd` |
| 一种新状态 | 预制体的 `StateChart` 下加 `StateNode`，角色的 `state_update` 加 match 分支 |
| 一种新能力 | 写一个 `ComponentBase` 子类，拖到需要的预制体上 |

## 文档

- **[docs/接手文档.md](docs/接手文档.md)** —— 接手先看这个（现状 / 怎么跑 / 纪律 / 坑 / 待办）
- **[docs/PROJECT_PROFILE.md](docs/PROJECT_PROFILE.md)** —— 系统清单、测试状态、风险点
- **[docs/部件阶段与容器显隐.md](docs/部件阶段与容器显隐.md)** —— 断肢 / 掉头 / 防具掉落的做法与坑
- **[docs/调试指令栏.md](docs/调试指令栏.md)** —— 指令表 / 补全 / 冻结语义
- **[docs/架构设计说明.md](docs/架构设计说明.md)** —— 设计取舍（**写于重构前，目录部分已过时**）
- **[docs/战斗格子方案对比.md](docs/战斗格子方案对比.md)** —— Button 格子 vs 坐标换算的专题分析
