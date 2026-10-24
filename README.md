# PVZ2 同人

Godot 4.7 项目。架构参考 `D:\PVZ\同人\PvZ_HE_Android-0.5.1`（PvZ HE 0.5.1），
沿用了它"预制体继承 + 场景节点状态机 + 动画事件驱动发射"的做法，
把目标收在：少信号、少全局单例、行为逻辑能一屏读完。

## 快速开始

用 Godot 4.7 打开本目录，F5。

主菜单 → 开始游戏。战斗中：

- 空格：暂停　1 / 2 / 3：倍速　R：重开　ESC：回主菜单
- 左键点格子：种豌豆射手（100 阳光）　右键点格子：种向日葵（50 阳光）

## 结构都在预制体里

打开 `game/entities/plants/peashooter.tscn`，层级就是它的全部能力来源：

```
PeaShooter            plant_base.gd
├── Health            max_hp = 300
├── Visual            body_color / body_size
├── Buff
├── Fire              interval = 1.35 / damage = 20 / projectile_id = pea
└── StateChart        initial_state = idle
    ├── Idle          state_name = idle
    ├── Attack        state_name = attack, auto_to = idle, auto_after = 0.35
    └── Die           state_name = die
```

它继承自 `plant_shooter.tscn` ← `plant.tscn`，改基类影响所有植物，
改子类只影响这一株。数值只在组件上（不在配置表里），只有一处真相。

## 开火是动画事件触发的，不是定时器

```gdscript
# 状态机：idle 里能打就切 attack
chart.change(&"attack")

# 进入 attack 播动作
visual.play_action(&"attack")

# 动作播到"出膛"那一帧，视觉组件抛事件 —— 这里才真正生成豌豆
func on_animation_event(command: StringName, _arg = null) -> void:
	if command == &"fire":
		fire.launch()
```

和参考项目 `AnimeEvent("fire") → CreateProjectile()` 是同一条链路。
现在没接美术，`VisualComponent.play_action()` 用一段 0.07s 的 Tween 模拟事件帧；
接真动画后换成 `sprite.animeEvent` 转发，`PlantBase` 一行都不用改。

## 加内容 = 丢文件，不改代码

| 想加 | 做什么 |
| --- | --- |
| 一株植物 | 复制 `peashooter.tscn` 改参数 → 在 `game/data/plants/` 新建 `PlantData`（填 id / 价格 / 拖 prefab） |
| 一种僵尸 | 同上，换 `zombies/` 和 `ZombieData` |
| 一种投射物 | 只加 `game/data/projectiles/xxx.tres` |
| 一个关卡 | 在 `game/data/levels/` 新建 `LevelConfig`（初始阳光 / 预置植物 / 波次），把 `battle.tscn` 的 `level` 指过去 |
| 一个新状态 | 在预制体的 `StateChart` 下加 `StateNode`，到角色的 `state_update` 里加一个 `match` 分支 |
| 一种新能力 | 写一个 `ComponentBase` 子类，拖到需要的预制体上 |

工厂启动时扫目录自动索引，`ctx.spawn_plant(&"你的id", cell)` 即可用。

## 目录

| 目录 | 职责 |
| --- | --- |
| `framework/` | 与 PVZ 无关的通用框架（实体、组件、状态机、时钟、对象池、注册表） |
| `game/battle/` | 战斗域：上下文、网格、棋盘、伤害、统计、钱包 |
| `game/entities/` | 实体基类 + 植物/僵尸预制体（带继承链） |
| `game/components/` | 能力组件：血量、视觉、攻击、开火、移动、产出、增益 |
| `game/data/` | 条目 / 关卡数据（.tres） |
| `game/factory/` | 扫目录建索引 → 实例化预制体 → 注入 ctx |
| `scenes/` | 主菜单、战斗场景、HUD、草坪 |
| `tests/` | 无头冒烟测试（可选，不参与游戏运行） |

## 文档

- **[docs/接手文档.md](docs/接手文档.md)** —— 接手项目先看这个（30 分钟上手）
- **[docs/架构设计说明.md](docs/架构设计说明.md)** —— 为什么这么设计（与参考项目逐项对照 + 优化建议）
- **[docs/战斗格子方案对比.md](docs/战斗格子方案对比.md)** —— Button 格子 vs 坐标换算的专题分析
