# PVZ2 同人

Godot 4.7 塔防同人。架构参考 `D:\PVZ\同人\PvZ_HE_Android-0.5.1`（预制体 + 场景节点状态机 +
动画事件驱动发射），刻意少信号、少全局单例。

> **目录重构过一次**：旧的 `game/`、`framework/` 已并入 `script/`。看到旧路径按 `script/xxx` 理解。
> 角色预制体在 `scenes/character/{plant,zombie}/`。

## 快速开始

用 Godot 4.7 打开本目录，F5。主菜单 → 开始游戏 → 选卡（至少 1 张，上限由关卡数据给出）→ 开始。

战斗按键：空格暂停、1/2/3 倍速、R 重开、ESC 回菜单、F4 调试层、
**Ctrl+T 调试指令栏**（`give sun 500` / `summon zombie 3 2` / `kill all`，见 `docs/调试指令栏.md`）。

命令行检查（按改动范围挑着跑，不必每次 `all`）：

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\tools\dev.ps1 help        # 命令表
.\tools\dev.ps1 validate    # 数据目录回归
.\tools\dev.ps1 test        # 战斗冒烟
```

判定规则见 `docs/ACCEPTANCE.md`（**不要**记某次的 `N/M` 数字，测试自己打印动态总数）。

## 目录

划分规则：**`assets` 和 `scenes` 用同一套分类**（plant / zombie / bullet / effect），
**`script` 只跟 scenes 走**。僵尸按世界分（`modern` / `egypt`）。

| 目录 | 职责 |
| --- | --- |
| `assets/anim/` | 动画：`.tres` + `.xfl` 源 + `animations.json` + `gpu/`、`gpu_xml/` 烘焙产物 |
| `assets/art/`、`assets/stage/` | 美术贴图、关卡背景 |
| `assets/gpu_anim/manifest.json` | ★ prefab → GPU 动画烘焙数据的映射 |
| `scenes/character/{plant,zombie}/` | ★ 角色预制体（组件挂在美术根下） |
| `scenes/bullet/`、`drop/`、`mower/`、`effects/`、`events/`、`core/`、`ui/`、`dev/` | 投射物 / 掉落物 / 小推车 / 特效 / 关卡事件 / 碰撞盒 / UI / 演示场景 |
| `scenes/battle.tscn`、`battle_hud.tscn`、`boot.tscn`、`main_menu.tscn`、`world_map.tscn` | 顶层场景（舞台是 `battle.tscn` 的 `Stage` 节点，**没有** `scenes/stage/`） |
| `script/framework/` | 地基（实体、组件、状态机、时钟、对象池、注册表）—— 本项目专用，不是通用库 |
| `script/battle/` | 战斗域：上下文（"做"）、只读查询（"问"，`battle_queries.gd`）、网格、棋盘、伤害、统计、钱包、关卡事件、发射规格 |
| `script/character/` | `character_base.gd` + `plant/`（含 `plant_base.gd`）+ `zombie/`（含 `zombie_base.gd`） |
| `script/entities/` | 非角色实体，按域分：`projectile/`、`mower/`、`drop/` |
| `script/components/` | 能力组件：血量、视觉、开火、移动、攻击、产出、增益、防具、伤害阶段 |
| `script/art/` | GPU 动画运行时（`gpu_unit_anim.gd`）、动画轨修剪、PAM 图集动画 |
| `script/data/` | 12 域数据包 `*_all.gd` + `packs.gd` + schema + 关卡加载/校验。**玩法数值只写这里** |
| `data/levels/` | 关卡 JSON（一关一个文件，唯一在 `script/` 外的数据） |
| `script/factory/`、`ui/`、`modules/`、`effects/`、`audio/` | 工厂、场景控制器/HUD/草坪/菜单、关卡模块、特效、音乐分层 |
| `tools/`、`config/`、`tests/`、`docs/` | 开发工具与压测、机器配置、场景测试、文档 |

## 加内容 = 丢文件，不改代码

| 想加 | 做什么 |
| --- | --- |
| 一株植物 | 复制 `scenes/character/plant/peashooter.tscn` → `script/data/plants/plants_all.gd` 的 ROWS 加一行 |
| 一种僵尸 | `script/data/zombies/zombies_all.gd` 加一行；`armors` 填防具 id（可叠加） |
| 一种防具 | `script/data/armors/armors_all.gd` 加一行（`max_hp` + `damage_stages` + `stage_parts`） |
| 一种投射物 | `script/data/projectiles/projectiles_all.gd` 加一行 + `scenes/bullet/` 建同名场景 |
| 一个关卡 | `data/levels/<世界>/` 新建 `.json` → `packs.gd` 的 `LEVEL_FILES` 登记 → `worlds_all.gd` 排进世界 |
| 调数值 | 单位自己的域表；跨单位共用 → `script/data/tuning/tuning_all.gd`；关卡 → 关卡 JSON |
| 一种新状态 | 预制体 `StateChart` 下加 `StateNode`，角色 `state_update` 加 match 分支 |
| 一种新能力 | 写一个 `ComponentBase` 子类，拖到需要的预制体上 |

## 文档

**先读这两份**：`docs/AI_MEMORY.md`（事实该信哪份文件）+ `docs/PROJECT_STATE.md`（当前任务与阻塞）。

| 文档 | 什么时候看 |
| --- | --- |
| `AGENTS.md` | 动手前的硬规则与 Skill 路由 |
| `docs/接手文档.md` | 第一次接手：环境、命令、任务索引 |
| `docs/PROJECT_PROFILE.md` | 稳定架构：目录、模块、数据流、动画路径 |
| `docs/GPU动画_总览_20261122.md` | **改 GPU 动画前必读**（双路径现状、数据管线、设计取舍） |
| `docs/GPU动画_排错链路_20261122.md` | 渲染/数据异常时按「现象→错误假设→真因」查 |
| `docs/GPU动画_性能与缓存_20261127.md` | 压测、帧时间分段、缓存生命周期 |
| `docs/战斗舞台与网格.md` | 舞台装配、网格数字、三条线、z 层次 |
| `docs/部件阶段与容器显隐.md` | 断肢 / 掉头 / 防具掉落的做法与坑 |
| `docs/调试指令栏.md` | 指令表 / 补全 / 冻结语义 |
| `docs/踩坑记录.md` | 历史教训（不再踩） |
| `docs/架构设计说明.md` | 设计取舍（**写于重构前，目录部分已过时**） |
