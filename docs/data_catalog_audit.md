# 数据目录审计（迁移前）

> ⚠️ **已过时存档**：本文记录的是 2026-10-31 的"迁移前"状态，其中描述的两代方案
> （单条目 `.tres`、`catalogs/*.tres` 嵌套子资源）**都已废弃并删除**。
> 现行规范见 **`docs/data_catalog_spec.md`**（数据在 `script/data/<域>/world_*.gd` 数据包里）。
> 保留本文只为记录当时的判断依据，不要按它操作。
> 补记（2026-12-04）：autoload 现为 3 个，`Services` 服务定位器已删除。

> 审计日期：2026-10-31
> 项目：`D:\godot\工程\pvz2同人`（Godot 4.7 stable / Forward+ / d3d12）
> 审计范围：项目内全部 `.tres` / `.res`、自定义 `Resource` 脚本、Autoload、`load/preload` 入口、场景直接引用、测试与转换器引用。
> 本文件先记录迁移前的真实状态；迁移结果见 `docs/data_migration_report.md`。

---

## 1. 现状总览

| 项 | 数量 | 说明 |
| --- | ---: | --- |
| 项目内 `.tres` | 41 | 其中 **12 个是游戏静态数据**，29 个是动画/粒子 |
| 项目内 `.res` | 0 | — |
| 自定义 Resource 脚本 | 8 | 全部在 `script/data/` |
| Autoload | 1 | `Services`（`script/framework/service_locator.gd`） |
| 场景直接引用的数据资源 | 1 | `scenes/battle.tscn` → `script/data/levels/level_1.tres` |
| 扫描式数据入口 | 4 个目录 | `EntityFactory.load_all()` 扫 plants/zombies/projectiles/armors |
| 工具 JSON | 9 | 转换器样本 / 动画清单，不是游戏运行时数据 |

当前数据读取链路：

```
battle.tscn --level--> level_1.tres (LevelConfig)
battle.gd -> BattleContext.setup()
BattleContext -> EntityFactory.load_all()
EntityFactory -> 扫描 script/data/{plants,zombies,projectiles,armors}
                建立 Dictionary<StringName, *Data>
BattleContext -> factory.get_*_data(id)
ArmorComponent -> ctx.factory.get_armor_data(id)
```

**问题**：数据的权威来源是"目录扫描 + 文件名"，没有总入口；ID 只在运行时字典里存在；
新增/改名文件不会被集中校验；关卡数据从场景直连 `.tres`；业务代码同时依赖工厂和目录约定。

---

## 2. 逐文件分类

### A. 游戏静态数据定义（12 个 `.tres`）

| 文件 | 类型 | 现有字段 | 引用关系 |
| --- | --- | --- | --- |
| `script/data/plants/peashooter.tres` | `PlantData` | id / display_name / faction / prefab / sun_cost / recharge | prefab → `scenes/character/plant/peashooter.tscn` |
| `script/data/plants/snow_pea.tres` | `PlantData` | 同上，prefab 空 | 无 |
| `script/data/plants/sunflower.tres` | `PlantData` | 同上，prefab 空 | 无 |
| `script/data/zombies/zombie_basic.tres` | `ZombieData` | id / display_name / faction / prefab / armors / spawn_delay | prefab → `scenes/character/zombie/zombie_tutorial.tscn` |
| `script/data/zombies/zombie_cone.tres` | `ZombieData` | 同上，armors=[cone] | 同上 |
| `script/data/zombies/zombie_bucket.tres` | `ZombieData` | 同上，armors=[bucket] | 同上 |
| `script/data/armors/cone.tres` | `ArmorData` | id / armor_type / material / max_hp / damage_stages / stage_parts / hit_sfx | 被 zombie_cone 按 id 引用 |
| `script/data/armors/bucket.tres` | `ArmorData` | 同上 | 被 zombie_bucket 按 id 引用 |
| `script/data/armors/brick.tres` | `ArmorData` | 同上 | 暂未被僵尸引用 |
| `script/data/projectiles/pea.tres` | `ProjectileData` | id / damage / speed / kind / motion / arc_* / same_lane_only / texture / visual_size / radius / pierce | texture → `assets/art/bullet/pea.png`；被 Fire 组件按 `projectile_id` 引用 |
| `script/data/projectiles/frost_pea.tres` | `ProjectileData` | 同上，无 texture | 暂未被引用 |
| `script/data/levels/level_1.tres` | `LevelConfig` | level_name / map_id / initial_sun / time_limit / pre_plants / waves | 场景直连；pre_plants 引用植物 id；waves 引用僵尸 id |

**适合合并**：以上 11 条定义 + 1 个关卡配置，全部是纯数据，适合并入 5 个领域 Catalog。
**必须保持独立**：`.tscn` 预制体、贴图、动画（它们是 Definition 的引用目标，不是定义本身）。

### B. 美术与动画资源（29 个 `.tres` + 场景/贴图）

| 位置 | 内容 | 处理 |
| --- | --- | --- |
| `assets/anim/plant/peashooter/peashooter/animations/` | `idle/attack/plantfood/water.tres` + `animation_library.tres` | **不动**，保持独立 |
| `assets/anim/zombie/modern/zombie_tutorial/...` | `idle/walk/eat/die.tres` + `particles.tres` + library | **不动** |
| `assets/anim/zombie/modern/zombie_modern_newspaper/animations/` | 同上（含 newspaper 变体） | **不动** |
| `assets/anim/effect/T_splat_pea/animations/` | 6 个 Animation + library | **不动** |
| `assets/anim/bullet/breakage_effect/pea/T_splat_pea/animations/` | 同一套副本 | **不动**（转换器产物，未确认是否可删） |
| `assets/art/**/textures/` | Texture2D | **不动**；`pea.tres` 只引用其中一张 |
| `scenes/character/**/*.tscn` | 角色预制体（动画 + 组件） | **不动**；仅作为 `prefab` 引用目标 |
| `scenes/effects/T_splat_pea.tscn`、`scenes/entities/projectile.tscn` | 特效/投射物场景 | **不动** |

结论：动画文件不参与本次合并。GameCatalog 只保存 `PackedScene` / `Texture2D` 引用，不接管动画轨道。

### C. 工具与转换数据

| 文件 | 用途 | 处理 |
| --- | --- | --- |
| `assets/anim/**/animations.json`（5 份） | 转换器动画清单/样本索引 | 保持工具数据，不转 Resource |
| `assets/anim/plant/peashooter/peashooter.xfl/**` | Adobe Animate 源工程 | 保持独立；处于测试期，**不动** |
| `assets/anim/zombie/modern/zombie_tutorial/zombie_tutorial.xfl/**` | 同上 | **不动** |
| `assets/anim/**/particles.tres` | 粒子动画（转换产物） | 视为美术资源，**不动** |
| `scenes/character/**/.pre_c16`、`*.preinject`、`.c11_staging` | 转换器中间产物 | **不动**，不做资产引用 |

### D. 暂时无法确定用途

| 文件 | 判断 |
| --- | --- |
| `assets/anim/bullet/breakage_effect/pea/T_splat_pea/` 与 `assets/anim/effect/T_splat_pea/` 内容重复 | 可能是转换器两种输出路径，无法确认哪份被引用；**不删** |
| `assets/art/tutorial_gargantuar/textures/` | 历史遗留素材，未被数据引用；**不删** |
| `script/data/armors/brick.tres` | 数据完整但当前没有僵尸使用；保留并纳入 Catalog |
| `script/data/projectiles/frost_pea.tres` | 当前没有 Fire 引用；保留并纳入 Catalog |

---

## 3. 引用关系图

```
                    ┌──────────────────────────────┐
                    │ scenes/battle.tscn           │
                    │   level = level_1.tres       │
                    └──────────────┬───────────────┘
                                   │
                    ┌──────────────▼───────────────┐
                    │ LevelConfig                  │
                    │  pre_plants[].plant_id ──────┼──► PlantData.id
                    │  waves[].zombie_id ──────────┼──► ZombieData.id
                    └──────────────────────────────┘
                                   │
             ┌─────────────────────┴─────────────────────┐
             ▼                                           ▼
      PlantData.prefab                            ZombieData.prefab
             │                                           │
             ▼                                           ▼
  scenes/character/plant/peashooter.tscn      scenes/character/zombie/zombie_tutorial.tscn
             │                                           │
             │ Fire.projectile_id                        │ ZombieData.armors[]
             ▼                                           ▼
      ProjectileData.id                            ArmorData.id
             │                                           │
             ▼                                           ▼
      Texture2D(pea.png)                        stage_parts[] → 美术节点名
```

运行时读取：

- `EntityFactory._scan_dir()` → 4 个目录，按资源类型分派到 4 个字典；
- `BattleContext.spawn_plant()` → `factory.get_plant_data()`，再读 `sun_cost`；
- `BattleContext.spawn_projectile()` → `factory.get_projectile_data()`；
- `ArmorComponent.setup()` → `ctx.factory.get_armor_data()`；
- `battle.gd` → `level.pre_plants` / `level.waves`；
- `battle_hud.gd` → `level.level_name` / `level.waves.size()`。

---

## 4. 合并 / 保持独立决策

### 合并进 Catalog（每条记录变成 Catalog 内的子资源）

- 植物：3 条 → `PlantCatalog`
- 僵尸：3 条 → `ZombieCatalog`
- 防具：3 条 → `ArmorCatalog`
- 投射物：2 条 → `ProjectileCatalog`
- 关卡：1 条 → `LevelCatalog`
- 总入口：`GameCatalog` 引用以上 5 个 Catalog

### 必须保持独立

- 所有 `PackedScene`（角色/特效/投射物场景）
- 所有 `Texture2D` 与 `.import`
- 所有 Animation / AnimationLibrary / particles `.tres`
- `.xfl` 源工程、`animations.json`、转换器中间文件
- `PlantEntry` / `WaveEntry`：**不作为独立记录**，继续作为关卡内的嵌套子资源（它们没有稳定 ID，只描述一次布阵）

### 不合并的理由

1. 动画 `.tres` 已被验证可播放，合并会改变轨道序列化，违反任务书 §6.1；
2. `.tscn` 是 Godot 的实例化单位，不能被 Resource 替代；
3. JSON 是转换器输入，不是运行时数据；
4. `PlantEntry/WaveEntry` 是关卡局部数据，没有跨关卡复用的 ID 语义。

---

## 5. 需要修改的脚本

| 文件 | 改动 |
| --- | --- |
| `script/data/character_data.gd` 等 8 个旧类 | 保留为兼容层，继承新 Definition，旧 `.tres` 仍可加载 |
| `script/factory/entity_factory.gd` | 删除目录扫描和 4 个运行时字典，改为 `GameData.get_*()` |
| `script/battle/battle_context.gd` | 数据读取改 `GameData`；`level` 类型改 `LevelDefinition` |
| `script/components/armor_component.gd` | 改 `GameData.get_armor()` / `ArmorDefinition` |
| `script/character/character_base.gd` | `CharacterData` → `CharacterDefinition` |
| `script/character/plant/plant_base.gd` | `PlantData` → `PlantDefinition` |
| `script/character/zombie/zombie_base.gd` | `ZombieData` → `ZombieDefinition` |
| `script/entities/projectile/projectile_base.gd` | `ProjectileData` → `ProjectileDefinition` |
| `script/ui/battle.gd` | `@export level` → `level_id` + `GameData.get_level()` |
| `script/ui/battle_hud.gd` | `LevelConfig` → `LevelDefinition` |
| `scenes/battle.tscn` | 删除 `level = ExtResource(level_1.tres)`，改为 `level_id = &"level_1"` |
| `project.godot` | 新增 `GameData` Autoload |
| `tests/smoke_test.gd` | 保持现有 6 项；新增数据目录测试单独文件 |

---

## 6. 兼容性风险与对策

| 风险 | 影响 | 对策 |
| --- | --- | --- |
| 改 `class_name` | 旧 `.tres` 找不到脚本 | 新 Definition 提供字段；旧 `*Data` 作为空子类保留，旧资源仍能解析 |
| 场景仍引用 `level_1.tres` | 迁移后出现两套关卡数据 | 修改 `battle.tscn`，改为 `level_id`；旧文件移入 `_legacy/` 并停止引用 |
| `--script` 下 Autoload 是否可用 | 冒烟测试可能拿不到 GameData | 已实测 `root.has_node("Services") == true`，Autoload 在 `--script` 下正常加载 |
| 类型化数组序列化 | Catalog 内嵌定义可能解析失败 | 采用 Godot 现有 `Array[ExtResource("script")]` 语法，并用 headless 导入验证 |
| UID 失效 | `peashooter.tres` 当前已有无效 UID 警告 | 新 Catalog 只写 `path`，不写不可信 UID |
| 删除旧文件不可逆 | 丢失参考数据 | 第一轮只移动为 `_legacy/`，不删除；git 可回滚 |
| 动画/贴图引用被改 | 破坏已验证美术 | Catalog 只引用现有 `PackedScene` / `Texture2D`，不改路径 |

---

## 7. 推荐的新目录结构

```
res://
├── script/
│   ├── autoload/
│   │   └── game_data.gd              # GameData Autoload（唯一查询入口）
│   ├── data/
│   │   ├── schema/                   # 定义与 Catalog 类型
│   │   │   ├── game_definition.gd
│   │   │   ├── character_definition.gd
│   │   │   ├── plant_definition.gd
│   │   │   ├── zombie_definition.gd
│   │   │   ├── armor_definition.gd
│   │   │   ├── projectile_definition.gd
│   │   │   ├── level_definition.gd
│   │   │   ├── plant_catalog.gd
│   │   │   ├── zombie_catalog.gd
│   │   │   ├── armor_catalog.gd
│   │   │   ├── projectile_catalog.gd
│   │   │   ├── level_catalog.gd
│   │   │   └── game_catalog.gd
│   │   ├── catalogs/                 # 唯一数据入口
│   │   │   ├── game_catalog.tres
│   │   │   ├── plants.tres
│   │   │   ├── zombies.tres
│   │   │   ├── armors.tres
│   │   │   ├── projectiles.tres
│   │   │   └── levels.tres
│   │   ├── validation/
│   │   │   └── data_validator.gd
│   │   ├── _legacy/                  # 第一轮归档的旧 .tres（不删除）
│   │   ├── plant_entry.gd            # 关卡嵌套记录（保留）
│   │   ├── wave_entry.gd             # 关卡嵌套记录（保留）
│   │   └── *_data.gd                 # 旧类兼容层
│   └── ...
├── docs/
│   ├── data_catalog_audit.md
│   ├── data_catalog_spec.md
│   └── data_migration_report.md
```

不采用任务书示例中的顶层 `res://data/` 和 `res://autoload/`，因为本项目所有代码已经在 `script/` 下；新增顶层目录会造成第二套代码根。按任务书 §3.2 "结合现有项目结构调整"处理。

---

## 8. 迁移边界（本次不做）

- 不删除任何动画/贴图/转换器文件；
- 不修改 `AnimationPlayer` / `AnimationLibrary` / 动画轨道；
- 不重构转换器脚本；
- 不把 `animations.json` 转成 Resource；
- 不把运行时状态（血量、冷却、动画进度、护甲当前阶段）写进 Definition；
- 不在第一轮删除旧 `.tres`，只归档到 `_legacy/`；
- 不新增空数据域（当前只建立 plants / zombies / armors / projectiles / levels 五个）。
