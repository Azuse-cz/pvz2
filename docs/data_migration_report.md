# 数据迁移报告（data_migration_report）

> ⚠️ **已过时存档**：本文记录的是 **2026-10-31 那次「.tres 嵌套子资源」迁移**。
> 该方案随后被「`.gd` 数据包」方案取代，`script/data/catalogs/*.tres` 已全部删除。
> 现行规范见 **`docs/data_catalog_spec.md`**。保留本文只为记录过程，不要按它操作。
> 补记（2026-12-04）：autoload 现为 3 个，`Services` 服务定位器已删除。

> 迁移执行：2026-10-31 ｜ 前置审计：`data_catalog_audit.md` ｜ 最终规范：`data_catalog_spec.md`

---

## 1. 迁移前状态

| 项 | 迁移前 |
| --- | --- |
| 游戏静态数据文件 | 12 个独立 `.tres`（plants 3 / zombies 3 / projectiles 2 / armors 3 / levels 1） |
| 数据读取入口 | `EntityFactory.load_all()` **扫描 4 个目录**建索引 |
| 关卡引用 | `battle.tscn` 直接 `ext_resource` 指向 `level_1.tres` |
| Autoload | 只有 `Services` |
| 数据类 | 8 个脚本，类名 `PlantData / ZombieData / ...` |

---

## 2. 迁移内容

### 2.1 新建（阶段 A/B）

| 文件 | 说明 |
| --- | --- |
| `script/data/schema/game_definition.gd` | 基类：id + display_name |
| `script/data/schema/character_definition.gd` | 角色公共字段（faction / prefab） |
| `script/data/schema/{plant,zombie,armor,projectile,level}_definition.gd` | 5 个领域 Definition（字段从旧数据类原样平移，无删减） |
| `script/data/schema/{plant,...}_catalog.gd` + `game_catalog.gd` | 6 个 Catalog 类 |
| `script/data/catalogs/{plants,zombies,armors,projectiles,levels}.tres` + `game_catalog.tres` | 数据文件（条目 = 嵌套子资源） |
| `script/data/validation/data_validator.gd` | 完整性检查 |
| `script/autoload/game_data.gd` | GameData Autoload（`project.godot` 已注册） |

### 2.2 字段映射（旧 → 新）

| 旧类 | 新类 | 字段变化 |
| --- | --- | --- |
| PlantData | PlantDefinition | 字段原样（id / display_name / faction / prefab / sun_cost / recharge） |
| ZombieData | ZombieDefinition | 字段原样（+ armors 数组保持"索引 0 = 最外层"语义） |
| ProjectileData | ProjectileDefinition | 字段原样（+ motion / arc_* / same_lane_only 新增） |
| ArmorData | ArmorDefinition | 字段原样（防具映射机制不变） |
| LevelConfig | LevelDefinition | 字段原样（level_name 保留旧名 + display_name 同值） |

**没有任何字段被删除或改变语义。**

### 2.3 读取入口替换

| 旧入口 | 新入口 |
| --- | --- |
| `EntityFactory.load_all()` 扫描 4 个目录 | 已删除，`GameData._ready()` 加载 |
| `factory.get_plant_data(id)` | `GameData.get_plant(id)` |
| `factory.get_zombie_data(id)` | `GameData.get_zombie(id)` |
| `factory.get_armor_data(id)` | `GameData.get_armor(id)` |
| `factory.get_projectile_data(id)` | `GameData.get_projectile(id)` |
| `battle.tscn` ext_resource 引 level_1.tres | `battle.tscn` 的 `level_id = &"level_1"` + `GameData.get_level()` |

---

## 3. 旧文件处理

| 旧文件 | 处理 | 原因 |
| --- | --- | --- |
| 12 个游戏数据 `.tres` | 内容迁入 catalogs 后**删除** | 用户要求；条目已全部进 catalogs |
| 旧目录 `script/data/{plants,zombies,projectiles,armors,levels}/` | 删除（空目录） | — |
| `plant_data.gd` 等 6 个旧定义脚本 | **删除** | 只被 _legacy 引用，代码已全切 Definition |
| `plant_entry.gd` / `wave_entry.gd` | **保留**，移到 `schema/` | LevelDefinition 的关卡局部记录，仍被 levels.tres 引用 |
| 动画 / 贴图 / 转换器 JSON | **未动** | 任务书 §6.1/6.3：不属于游戏数据定义 |
| `scenes/effects/T_splat_pea.tscn` 等场景 | **未动** | 场景资源 |

不可逆批量删除：仅上述 12 个 tres 与 6 个旧脚本，且删除前已确认
catalogs 里的条目 + 运行验证通过。

---

## 4. 验证结果（实际执行）

| 验证 | 方式 | 结果 |
| --- | --- | --- |
| 项目导入 | `godot --headless --import` | 无 SCRIPT ERROR / 无资源解析错误 |
| 数据完整性 | `GameData.validate()` | **0 错误**、3 条预期警告（sunflower/snow_pea 缺 prefab、frost_pea 缺贴图——等待美术） |
| ID 唯一性 | validator | 通过（plants 3 / zombies 3 / armors 3 / projectiles 2 / levels 1） |
| GameData 查询 | `get_plant/get_zombie/ids()` | 全部返回正确类型与条目 |
| 冒烟测试 | `godot --headless --path . res://tests/smoke_test.tscn` | **6/6**（预置植物 / 波次 / 开火 / 对象池 / 护甲链路 / 命中伤害） |
| 场景行为 | 运行 8 秒截图 | 豌豆开火、僵尸入场、防具显示（路障/铁桶）均正常 |

---

## 5. 未迁移 / 有意保留

| 项 | 原因 |
| --- | --- |
| `assets/anim/**`、`assets/art/**`、`assets/stage/**` | 美术与动画资源，不是数据定义（任务书 §一） |
| 转换器 JSON（9 个） | 转换器工具数据（任务书 §6.3） |
| `PlantEntry` / `WaveEntry` | 关卡局部记录，无跨关卡 ID，按设计保持嵌套子资源 |
| `PlantDefinition.prefab = null` 的条目 | sunflower / snow_pea 等待美术接入，条目保留（消费方跳过 + 警告） |

## 6. 已知问题

1. `GameDefinition.display_name` 与 `LevelDefinition.level_name` 短期并存
   （旧数据兼容），新数据两者填同值；
2. 物理层 / 站位参数（`stand_ratio` 等）仍在场景与 Lawn 里，未纳入 Catalog——
   它们是**表现参数**而非静态数据，是否纳入待定。
