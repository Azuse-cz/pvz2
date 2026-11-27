---
name: data-architecture
description: Use when changing gameplay data definitions, script/data/packs.gd data packs, *_all.gd ROWS, GameData derived indexes, validation, or level JSON. Do not use for generic scene/resource lifecycle or GPU animation data.
---

# Skill: 集中式数据驱动架构

目标：数据定义集中、可追踪、可校验，同时避免巨型数据文件与碎片化资源。

## 先盘点（改数据前必做）

- 数据实体与稳定 ID；
- 分层：静态定义 / 运行时状态 / 关卡局部记录 / 表现配置；
- 当前数据来源，是否存在同一事实的多份副本；
- 加载时机（`GameData` 在 `_init` 加载）、缓存策略、生命周期；
- 编辑器可编辑性与版本迁移需求。

## 本项目已确定的形态（不要另起一套）

```
script/data/schema/*_definition.gd        字段契约（GameDefinition → CharacterDefinition → Plant/Zombie）
script/data/<域>/*_all.gd                 权威数据：create_entries() 返回类型化数组，由 packs.gd 登记
data/levels/<世界>/<关卡>.json            关卡（纯 JSON，路径登记在 DataPacks.LEVEL_FILES）
script/data/validation/data_validator.gd  引用与约束校验
script/autoload/game_data.gd             加载 → 建索引 → 校验 → 强类型查询
script/factory/entity_factory.gd         消费方：查表 → 实例化 → 注入
```

**项目内没有 `.tres` 数据文件**；旧 `script/data/catalogs/` 已删除。任何文档再提它都是过时的，
以 `AGENTS.md` §4/§5 与实际文件为准。

必须明确七件事：权威源在哪、怎么分区、外部怎么查、怎么校验、错误怎么定位、
新增一条要改哪些地方、如何测试完整性。

## 数组与映射

- 顺序本身有意义时用数组：`ZombieDefinition.armors` 的**索引 0 = 最外层**。
- 需要 O(1) 稳定 ID 查找时，由数组派生索引映射（`GameData` 的 `Dictionary`）；
  **映射不是第二份权威数据**，不能反过来当源。
- 不得把绘制顺序槽位当作部件身份；部件身份是名字（`stage_parts` / `gate_*`）。
- 不得为了"集中"把所有领域揉进一个巨型表；按域拆 `*_all.gd`，由 `packs.gd` 统一登记。

## 字段放置判断

| 数据 | 放哪 | 理由 |
|---|---|---|
| id / 显示名 / 阵营 / prefab / 价格 / 冷却 | `Definition` | 条目信息，跨系统共享 |
| 血量 / 伤害 / 射速 / 移速 / 产出量 | `script/data/**/*_all.gd` 的 `ROWS`；跨单位共用进 `tuning_all.gd`；关卡初始阳光 / 波次 / 事件时间进 `data/levels/**/*.json` | 单一事实来源；组件默认值 0，工厂无条件灌表 |
| 当前血量 / 冷却计时 / 动画进度 | 组件字段 | 运行时状态，绝不进 Definition |
| 关卡波次 / 预置 | 关卡 JSON 内的 `PlantEntry` / `WaveEntry` | 关卡局部，无跨关卡复用 |

预制体 `@export` 只放结构 / 技术 / 表现三类，不承载玩法数值。
开发期 Inspector 镜像是已登记的调试例外（`debug_use_editor_values`），默认不参与运行，
必须与数据表逐字段一致，由 `tests/data_catalog_test.gd` 守着。

## 新增一条数据的完整路径

1. 确认领域与 id（`StringName`，稳定、不含路径）。
2. 字段定义在 `schema/`（只加静态字段）。
3. 在对应域 `*_all.gd` 的 `ROWS` 加一条；新域要在 `script/data/packs.gd` 登记。
4. 跑 `.\tools\dev.ps1 validate`，确认 `errors=0`；warning 必须能解释。
5. 更新 `tests/data_catalog_test.gd` 的数量断言（数量以当前 `validate` 输出为准，不要抄旧数字）。
6. 需要新消费方时，走 `GameData.get_*`，不新增目录扫描。

## 禁止

动画 / 贴图 / 转换器 JSON 进数据表；玩法数值写进组件默认值或预制体 `@export`（调试镜像除外）；
业务代码出现 `res://script/data/...` 路径；
删除条目前不检查波次 / 僵尸 / 关卡引用；为了"通用"引入反射或字符串查表。

## 测试完整性

`validate` 覆盖：ID 非空且域内唯一、`prefab` / `scene` 有效、防具 `stage_parts` 与
`damage_stages` 数量一致、波次时间轴单调、`armors` 引用存在、数据表与预制体镜像一致。
新增校验规则时同步补一条会失败的样例（否则等于没测）。
