# 标准开发工作流（PVZ2同人）

> 本文件是项目人类可读工作流程的权威来源。
> `config/dev-workflow.json` 保存脚本或其他工具实际读取的机器配置。`tools/dev.ps1` 当前读取其中的 `environment` 与 `commands`；修改 JSON 其他字段前，必须先搜索并确认其消费者。两处只需在真实命令、参数和验收语义上保持一致，不要求重复维护整套流程。
>
> 配套：`AGENTS.md`（规则入口）、`docs/PROJECT_PROFILE.md`（项目档案与基线）、
> `docs/ACCEPTANCE.md`（验收与报告模板）、`docs/TECH_DEBT.md`（技术债）。

---

## 0. 这个项目有四条流

改东西之前先判断你动的是哪条流，四条流的验证方式完全不同。

| 流 | 从哪到哪 | 权威来源 | 验证方式 |
|---|---|---|---|
| **开发流** | 需求 → 审计 → 方案 → 实施 → 测试 → 审查 → 交付 | 本文 §1 | A0–A6 层级（§5） |
| **美术流** | 贴图/动画源 → 转换器 → 美术场景 → 逻辑注入 → 实体 | `assets/` + `scenes/character/` | 场景能加载 + 人工看动作 |
| **数据流** | Definition → 数据（`.gd` 包 / 关卡 JSON）→ GameData → 消费方 | `script/data/packs.gd` + `data/levels/*.json` | `tests/data_catalog_test.tscn` |
| **运行时流** | 主菜单 → 战斗装配 → 帧循环 → 战斗结算 | `scenes/battle.tscn` + `script/` | `tests/smoke_test.tscn` + 人工 |

**唯一的静态数据入口**是 `GameData`（autoload），**唯一的战斗对外通道**是 `BattleContext`。
任何绕过这两者的新路径都属于架构破坏。

---

## 1. 开发流：九个阶段

阶段可以压缩（比如一行文案改动不必写方案评审），但**顺序不可颠倒**：
先审计后方案，先方案后实施，先测试后审查，先修复后交付。

### S0 需求澄清

输出四件事：目标、非目标、用户给出的实现方案（单独标注）、验收条件。

- 用户给的是**目标和候选方案**，不代表方案已正确；发现更简单或更符合 Godot 原生机制的做法时先说明证据与成本。
- 验收条件必须能被命令或明确的人工步骤验证，否则不算写清。
- 只有关键事实缺失且无法安全假设时才提问。

### S1 只读审计

不修改任何文件。

1. `git status --short` 记录现状。**本项目工作区长期有大量未提交改动（删除 / 新增 / 修改混合），必须先记录再动手。**
2. 读 `project.godot`：4 个 autoload（`Services`、`GameData`、`GameProgress`、`AudioManager`，
   以当时文件为准）、主场景 `res://scenes/main_menu.tscn`。
3. 定位目标系统的入口与调用点，按 `assets → scenes → script` 三处对照。
4. 查 `script/data/**/*_all.gd` 的 `ROWS` 是否已有可复用条目，避免造第二份事实来源
   （关卡查 `data/levels/**/*.json`；项目内没有 `.tres` 数据文件）。
5. 跑基线：`dev.ps1 validate`、`dev.ps1 test`（或 `all`），记录当前 PASS/FAIL 与既有红项。

关键模块（先看这三个，能覆盖 80% 的调用关系）：
`script/autoload/game_data.gd` → `script/factory/entity_factory.gd` → `script/battle/battle_context.gd`。

禁止：修改文件、自动格式化、自动导入或重建资源、装依赖、把"没检索到"说成"不存在"。

### S2 方案评审

1. 一句话定义真正的问题。
2. 检查现有机制能否直接解决：组件？状态机？Catalog 字段？动画事件帧？Lawn 导出参数？
3. 比较**最小改动**与**结构性改动**，只在确有实质差异时给备选。
4. 回答：谁拥有这份状态、谁可以修改它、生命周期谁负责、数据怎么进来、怎么测。
5. 涉及不可逆迁移、批量资源重写、存档或数据格式变化时，先给计划和回滚方案，等批准。

### S3 实施

按最小切片落地，每片只解决一个可描述的问题。

- 结构摆在预制体里：组件节点放在 `anim` 之前，状态用 `StateChart` / `StateNode` 表达。
- 玩法数值只写 `script/data/**/*_all.gd` 的 `ROWS`（共用进 `tuning_all.gd`，关卡写 `data/levels/**/*.json`）；
  条目信息才进 `Definition`；组件默认值 0，由工厂灌表，预制体 `@export` 不承载玩法数值。
- 发射由**动画 Call Method 轨道**触发，不加定时器发射（叶绿素大招是已确认的唯一例外，见 §7 第 4 条）。
- 手改 `.tscn` 后跑一次 `load()` + `ResourceSaver.save()` 规范化（补 `unique_id`；会丢 `uid`，需手工补回 `[gd_scene format=3 uid="..."]`）。
- 看完整 diff，排除调试残留与意外资源重写。

禁止：大范围自动格式化、未经确认的批量重命名/移动、为过测试删断言、空 catch 掩盖异常、未查引用就改 `.tscn`/`.tres`。

### S4 数据与资源一致性

- 新增/修改条目后跑 `validate`：id 唯一、`prefab`/`scene` 引用有效。
- 动画、贴图、转换器 JSON **不进** Catalog。
- 确认没有业务代码重新扫数据目录（唯一入口是 `GameData`）。
- 确认 HUD、关卡、波次引用的 id 都还存在。

### S5 测试与验收

按 A0 → A6 顺序执行可用层级（§5）。逐条记录命令、退出码、结果摘要；没跑的写 `NOT RUN`。

- 动到 `framework/`、实体基类、组件、`damage_system.gd` → **必须**跑 `test`（冒烟）。
- 动到 Catalog、Definition、`GameData` → **必须**跑 `validate`。
- headless 通过不等于视觉正确；人工检查没做就写 `NOT RUN`。

### S6 独立审查

只读视角，实施者的自检不算审查。按 §4 的不变量逐条对，重点看：

- diff 是否超出任务范围；
- 状态是否唯一所有者；
- 碰撞形状与组件参数是否同源；
- 物理盒与数学兜底两条分支是否都成立；
- 测试是否覆盖正常、异常、边界。

输出按 Critical / High / Medium / Low 分级，含文件与位置、证据、影响、修复建议。

### S7 修复与回归

修 Critical/High 后重跑受影响测试；回归范围 = 本次改动路径 + 相邻职责（改了伤害就回归护甲与死亡）。
Medium/Low 修复或登记到 `docs/TECH_DEBT.md`，不允许悄悄忽略。

### S8 交付

报告用 `docs/ACCEPTANCE.md` 的模板：修改摘要、文件列表、架构影响、每项检查状态、未验证项、剩余风险。

不擅自提交或推送；提交前先确认工作区里他人改动的范围（当前仓库有 595 个待提交删除）。

---

## 2. 美术流：七个阶段

转换器在仓库外，本仓库只承接产物。**产物一旦入库就是资产，改动要可追溯。**

| 阶段 | 做什么 | 落点 | 闸门 |
|---|---|---|---|
| A0 素材入库 | 贴图 + 动画源 + 清单 | `assets/art/<类别>/<名称>/textures/`、`assets/anim/<类别>/<分组>/<名称>/` | 类别与 `scenes/` 一致 |
| A1 部件身份 | 定稳定部件名（不依赖绘制槽位） | 清单 / 场景节点名 | 每个阶段/效果部件名字唯一且可预测 |
| A2 生成场景 | 转换器产出 `.tscn` + `AnimationPlayer` + `.tres` | `assets/` 同级产物 | `import` 通过；中间产物不被引用 |
| A3 场景入库 | 搬到角色目录，一个单位一个场景 | `scenes/character/{plant,zombie}/<名称>.tscn` | 不额外包 Art 包装层 |
| A4 逻辑注入 | 挂组件 + 状态机 + 碰撞盒 + 发射口 | 同一场景 | spawn 后进 `idle` 且只显示该动作的部件 |
| A5 注册 | 在对应域的数据包里填 `prefab` | `script/data/<域>/world_*.gd` | `validate` 通过 |
| A6 战斗验证 | 冒烟 + 投手 + 人工跑一场 | `scenes/battle.tscn` | 13/13 + 40/40（投手）+ 观察记录 |

**A2 的显隐机制（易错）**

```
visible = animation_visible AND part_enabled
           ↑ 只由动画轨道写      ↑ 只由游戏逻辑写
最终 visible 只由 animated_part_sprite.gd 写
```

皮肤 / 防具 / 效果用 `gate_*` 容器包裹，容器本身用普通 `visible` 控制，不参与上面的合成。
转换器导出的场景里所有皮肤变体初始都是可见的，所以 **`Visual.art_path` 必须填**，
否则动画不播、部件会"一排全站出来"。

**A4 的摆放顺序（不可违反）**

```
根节点（PlantBase / ZombieBase）
├── Health / Visual / Buff / Armor / Move / Attack / Fire / Produce / StateChart
├── HurtBox (+CollisionShape2D) / HitBox (+CollisionShape2D)
├── FireMarker / ProduceMarker
├── anim                ← 美术子树，换美术只换这里
└── AnimationPlayer
```

---

## 3. 数据流：五个阶段

| 阶段 | 做什么 | 关键文件 |
|---|---|---|
| D0 定域与 id | 判断属于 plant/zombie/armor/projectile/level；id 用 `StringName`，稳定 | — |
| D1 字段定义 | 只放静态定义，运行时状态不进 Definition | `script/data/schema/*_definition.gd` |
| D2 写数据包 | 在 `<域>/world_*.gd` 的 `create_entries()` 里追加一条；同域 id 唯一 | `script/data/<域>/world_*.gd` + `packs.gd` 登记 |
| D3 接消费方 | 只走 `GameData.get_*`；生成走 `EntityFactory`；关卡走 `level_id` | `game_data.gd`、`entity_factory.gd`、`battle.gd` |
| D4 校验回归 | `validate` + 数量断言 | `tests/data_catalog_test.tscn` |

要点：

- 权威数据是 `DataPacks` 登记的各域**类型化数组**，`Dictionary` 只是运行时索引。
  **项目内没有 `.tres` 数据文件**（旧 `catalogs/` 已删除）。
- 关卡内部的 `pre_plants` / `waves` 是局部记录（`PlantEntry` / `WaveEntry`），直接写在关卡 JSON 里，不单独建表。
- 业务代码里**不应出现** `res://script/data/...` 路径（例外：`DataPacks` 的 `preload`、`level_id`）。
- 删条目前先确认没有波次 / 僵尸 / 关卡引用它。

---

## 4. 运行时流：执行顺序

### 4.1 一场战斗的装配顺序

```
GameData._init                     → 加载 catalog、建 5 个域索引、校验、打印报告
Services                           → 空注册表，按需 register
main_menu.tscn                     → StartButton（原生 pressed）→ change_scene(battle.tscn)
battle.tscn                        → Stage → Lawn → Entities → BattleContext → Hud → SunRain
battle.gd._ready
  ├─ level = GameData.get_level(level_id)          （缺失即 assert 停）
  ├─ ctx.setup(entity_root, level, Lawn 参数)       （建 clock/grid/board/registry/wallet/stats/pool/factory）
  ├─ grid.defeat_offset_cells / stand_ratio ← Lawn  （表现参数单向同步）
  ├─ 预置植物 spawn_plant(pay_sun=false)
  ├─ hud.setup(ctx, level) + 铲子按钮接线 + 阳光收集目标点
  └─ SunRain.setup / DebugOverlay.setup / 显示关卡名
```

实体生成（植物 / 僵尸同构）：
`GameData 取 Definition → prefab.instantiate → add_child（_ready 收组件）→ spawn(ctx, cell)
→ 子类绑定可选组件 → chart.start() → 落位 → 登记注册表`

### 4.2 帧循环

**`BattleContext._physics_process`（逻辑侧）**

1. 处理到期延迟移除（按 `clock.time`）
2. `clock.tick(delta)`：暂停返回 0 直接退出；否则 `dt = delta × speed`
3. 阳光系统：`sun_field.tick`（轨迹/过期/收集）+ `sun_rain.tick`
4. **植物** tick（先开火方）
5. **僵尸** tick（后移动/啃食方）
6. **投射物** tick（最后飞行/命中）
7. `flush_removals()` 统一销毁（投射物回池，其它摘树 `queue_free`）

顺序固定是刻意的：不依赖节点树顺序，暂停/倍速只有一个开关。

**`battle.gd._process`（表现与关卡侧）**

1. 铲子高亮
2. 阳光收集目标世界坐标（HUD 图标屏幕位 → 世界位）
3. 波次时间轴：`while t >= waves[i].at → spawn_zombie`
4. 结果显示（只一次）
5. 胜利判定：波次出完 且 `t > 3s` 且场上僵尸数 = 0

### 4.3 一次开火的完整链路

```
idle: fire.can_fire() && fire.has_target()
  → chart.change(attack) → StateNode.anim=attack → visual.play_action
  → AnimationPlayer 播 attack
  → Call Method 轨道（出膛帧）→ on_animation_event("fire", 口位)
  → fire.launch(口位) → ctx.spawn_projectile
  → 按 proj:<id> 取池 → 定位（Marker 或默认前方）→ 按出生位置反推行 → 登记
  → 投射物 tick（直线 / 二次贝塞尔）
  → ctx.projectile_hit_test（物理盒 or 数学兜底）
  → ctx.deal_damage → DamageSystem.resolve
       check_hit → modify_damage → armor.absorb → health.take
  → killed → begin_death（切 die / 关组件 / 淡出 / schedule_remove）
  → 帧末 flush_removals → 投射物回池 / 植物清格位 / 其它 queue_free
```

### 4.4 僵尸与防具

```
生成 → walk（move.start 探测 Ground/ground_swatch）
     → 位移（地面驱动优先，speed 兜底）→ 同步列格位 → 重排 z
     → 越 defeat_x → ctx.on_zombie_reached_home → 判负
     → walk 里 attack.scan() 命中 → eat（停移 / 播 eat / 每帧 dps×dt）

防具：ZombieDefinition.armors（索引 0 = 最外层）
     → armor.setup() 按 stage_parts 找节点
     → 受击只打最外层（默认不溢出）
     → ratio 对 damage_stages 门槛 → 只让当前阶段 visible
     → 外层碎裂 → 弹出 → 刷新内层
```

### 4.5 阳光链路（规则在系统，阳光只是被驱动）

```
生成方（策略）                         阳光系统（规则）                      阳光节点（表现）
天降  SunRain.tick ──┐
向日葵 Produce.emit ─┴→ ctx.spawn_sun(SunSpawn)
                              │
                        SunField.spawn：建 Entry{node, motion, phase, timer}
                              │
              FALLING / POPPING ──到位──> LANDED ──超时──> FADING ──> 回收
                                            │
                                      点击 ──> FLYING ──到 HUD──> 加值回收
                              │
                       每帧只写三条指令 → place_at / set_alpha / set_interactive
```

| 关注点 | 文件 | 只做 |
|---|---|---|
| 从哪、到哪、多大 | `sun_spawn.gd` | 纯数据描述 |
| **什么时候掉、掉多久、什么时候过期、收集后去哪** | `sun_field.gd` | 全部规则 + 每帧驱动（phase / timer / 轨迹实例） |
| 怎么飞 | `sun_motion.gd` | 下落 / 贝塞尔 / 飞向 HUD，纯数学 |
| 多大、多亮 | `sun_visual.gd` | 价值→尺寸、悬停、淡出 |
| 被点到 | `sun_hotspot.gd` | 回调注入，不写 signal |
| 长什么样 | `sun_drop.gd` | 价值 + 外观 + 点击面，**没有状态机/计时/轨迹** |

- 生成方只给描述：天降 `SunSpawn.falling(..., 25)`；向日葵 `SunSpawn.popping(..., Produce.amount)`。
- 产出时机绑在**植物**的状态上：`Produce.tick` → `chart.change(produce)` → `anim=special` → `state_enter` 调 `produce.emit()`。
- 阳光不需要知道"我该不该掉"：它连 `ctx` 都没有，只接收系统算好的位置与透明度。
- 调试开关（F4 五档）：关闭 → 格子/地面/失败区 → 碰撞盒 → 阳光区域（收集半径 / 过期环 / 天降带 / 产出口）→ 全部。

### 4.6 关卡流程（选卡 → 开始 → 战斗 → 结算）

版式照参考工程《植物大战僵尸-超级对决 4.4》：**种子栏左侧竖排**、**选卡面板内单份预览/名字/介绍**、
**开始按钮在 HUD 右下**（选满才亮，本项目放宽为至少 1 张）。

```
battle.tscn 就绪
  └─ _ready：取关卡 → ctx.setup → 预置植物 → hud.setup → _enter_pick()
        phase = PICK，ctx.set_paused(true)，藏铲子
        SeedPanel.open(ids, max, bank, on_count)：整块界面弹出，卡行排在 SeedBank 网格
              │  点卡 = 选中 → 实时 add 进左侧 SeedBank + 面板刷新预览/名字/介绍
              │  再点一次 = 取消 → bank.remove
              ▼  右下「开始游戏」（≥1 张可用）
        start_battle(bank.ids())：phase = BATTLE，面板关闭，卡槽接管点击，ctx.set_paused(false)
              │
              ├─ 点卡槽 → select_seed（查冷却 / 阳光）→ 手持
              ├─ 点草坪 → spawn_plant（扣阳光 + 卡槽冷却）
              └─ 波次按 clock.time 推进 → ctx.is_over()
                        ▼  phase = OVER
                 结算面板（胜利 / 失败 + 再来一次 / 返回菜单）
```

- 时钟是阶段门：PICK 阶段 `clock.paused = true`，波次、阳光、卡槽冷却一起停。
- 选卡面板 = `seed_panel.tscn`：棕色底 + 上方信息卡（名字/介绍）+ 绿色草皮上的 `PlantDisplayPos`（植物预览）+ 下方卡行 + 已选提示。
- 卡片 = `seed_card.tscn`：卡面 + 缩略植物 + 价格 + 选中框 + 压暗；只上报点击。
- 出战卡槽 = `Select/SeedSelect`（Node2D + `seed_bank.gd`，不再有独立场景）：左上角 (78,107)、纵向 `slot_step=(0,82)`、卡片按原尺寸不缩放；飞入/飞回线性插值位置与缩放，飞行中 `z_index=100` 压在选卡面板之上。
- HUD 分组：`Select/SunBar`（阳光）与 `Select/SeedSelect`（出战卡槽）各自独立，参考工程同样是按单元拆分。
- 测试入口：`battle.start_battle(ids)` 可直接跳过面板；`tests/flow_test.tscn` 用它驱动全流程。

---

## 5. 验收层级

| 层级 | 检查 | 命令 | 通过证据 | 不代表 |
|---|---|---|---|---|
| A0 | 文件与结构 | `git status`、路径检查 | 状态与引用结果 | 代码可运行 |
| A1 | 静态检查 | `import` 的 SCRIPT ERROR | 无解析错误 | 运行时正确 |
| A2 | 无头编辑器 | `dev.ps1 check` | 退出码 0 | 所有脚本都执行过 |
| A3 | 场景冒烟 | `dev.ps1 test` / `sun` / `stage` / `con` / `flow` / `events` / `cabbage` / `armor` / `giant` / `newspaper` / `nut` / `flag` / `world` | 逐套看 `=== n/n ===` 与退出码；2026-11-15 实测见 §9 | 视觉正确 |
| A4 | 数据/集成 | `dev.ps1 validate` | 64/64 + 退出码 0（2026-11-15 实测） | 未覆盖功能正确 |
| A5 | 图形与人工 | 手动跑 `battle.tscn` | 场景 + 步骤 + 截图 | 其它平台正确 |
| A6 | 构建与回归 | 导出 | 构建日志 | 未测平台正确 |

状态只有五种：`PASS` / `FAIL` / `BLOCKED` / `NOT RUN` / `NOT CONFIGURED`。
`PASS` 只对报告中写明的范围有效。

---

## 6. 模块地图（改之前先定位）

| 关注点 | 去哪 |
|---|---|
| 数据从哪来 | `script/autoload/game_data.gd` |
| 实体怎么造出来 | `script/factory/entity_factory.gd` |
| 战斗规则 / 伤害 / 生成 / 移除 | `script/battle/battle_context.gd` |
| 坐标与格子数学、站立线、z 层次 | `script/battle/battle_grid.gd` |
| 伤害流程 | `script/battle/damage_system.gd` |
| 组件与 tick 编排 | `script/framework/entity_base.gd`、`component_base.gd` |
| 状态机 | `script/framework/state_chart.gd`、`state_node.gd` |
| 暂停 / 倍速 | `script/framework/game_clock.gd` |
| 角色生命周期与死亡 | `script/character/character_base.gd` |
| 开火 / 啃食 / 位移 / 防具 / 演出 | `script/components/*.gd` |
| 命中盒与受击盒 | `script/core/hit_box.gd`、`hurt_box.gd` |
| 输入与关卡时间轴 | `script/ui/battle.gd` |
| 网格数字的唯一来源 | `script/ui/lawn.gd`（导出参数） |
| 阳光生成描述 | `script/entities/drop/sun_spawn.gd` |
| 阳光轨迹 | `script/entities/drop/sun_motion.gd` |
| 阳光表现（尺寸/悬停/淡出） | `script/entities/drop/sun_visual.gd` |
| 阳光收集热区 | `script/entities/drop/sun_hotspot.gd` |
| 阳光系统（规则） | `script/entities/drop/sun_field.gd` |
| 阳光表现节点 | `script/entities/drop/sun_drop.gd` |
| 关卡模块（常驻系统） | `script/modules/level_module.gd`、`level_module_runner.gd` |
| 天降阳光模块 | `script/modules/sun_rain_module.gd` |
| 种子库模块（选卡规则） | `script/modules/seed_bank_module.gd` |
| 向日葵产出 | `script/components/produce_component.gd` |
| 关卡流程（选卡/开始/结算） | `script/ui/battle.gd` |

| 选卡界面（信息卡+预览+卡片网格+选中） | `script/ui/seed_panel.gd` |
| 卡片（唯一） | `script/ui/card_base.gd` |
| 底部卡槽 | `script/ui/seed_bank.gd` |

| 调试渲染总开关 | `script/ui/debug_overlay.gd` |
| 格子/地面/失败区绘制 | `script/ui/lawn.gd`（`show_debug`） |

---

## 7. 不变量（违反即返工）

> 补充：子弹渲染层固定 `Z_PROJECTILE_FIXED = 3900`（高于所有角色、低于阳光 4000），不参与行列排序。

1. 业务层不写 `signal`；交互走 `ctx` 显式调用。唯一允许的是 Godot 原生 UI 信号。
2. 玩法数值只在 `script/data/**/*_all.gd` 的 ROWS 里（关卡在 `data/levels/**/*.json`）；Definition 只放条目信息；组件默认值 0，由工厂灌表。
3. 结构在预制体里；工厂不 `new` 组件、不组装。
4. 发射由动画事件触发，不发散成定时器。
   **例外（PvZ2 官方同款，已确认）**：叶绿素大招「大招内联写、普攻有指令」——
   大招期间禁普攻、`PlantBase` 按 `plantfood_count/time` 内联连发（见 AGENTS.md §1 与
   `script/character/plant/plant_base.gd` 顶部注释）；普攻仍由动画 Call Method 轨道驱动。
   **输出窗口只有 `plantfood` 正片**：`plantfood_on` / `plantfood_off` 是纯演出，
   不出伤害也不出阳光（`plantfood_time` 只算正片时长）。
5. `script/framework/` 不引用具体玩法代码。
6. 组件节点永远排在 `anim` 之前。
7. 全项目只有一个相机；格子数字必须对齐世界坐标。
8. 暂停/倍速只走 `ctx.clock`，禁止 `Engine.time_scale` / `get_tree().paused`。
9. 伤害只有 `ctx.deal_damage` 一个入口。
10. 移除统一延迟到帧末，不在遍历中改容器。
11. 命中判定：物理盒粗筛 + 数学兜底（`BOX_WARMUP = 0.04s`）。
12. `HitBox` 形状长度必须与组件参数同源（`reach` / `range_cells`）。
13. 部件名是运行时契约（`stage_parts`、`gate_effect_*`、`ground_swatch`、`FireMarker`、`ProduceMarker`）。
14. 转换器中间产物（`.pre_c16` / `.preinject` / `.c11_staging`）不是资产。
15. `assets/anim/**` 的 `.xfl` / `animations.json` 是转换器源，清理前先问。
16. 手改 `.tscn` 后必须规范化保存（`unique_id`）。
17. 不擅自升级 Godot 版本、插件、渲染后端或导入设置。
18. 阳光只由 `ctx.spawn_sun(SunSpawn)` 生成；生成方只给描述，不直接 new 场景、不改阳光位置/状态。
19. 阳光的规则只在 `SunField`；`SunDrop` 只能被 `place_at` / `set_alpha` / `set_interactive` 驱动，不得出现阶段判断、计时或轨迹推进。
20. 调试渲染统一由 `DebugOverlay` 分档开关；格子/地面/失败区只经 `Lawn.show_debug` 显示，其它模块不得常驻画坐标参考线。

---

## 8. 常用命令

```powershell
# 环境自检（不算验收）
.\tools\dev.ps1 doctor

# 工作区状态 / 改动摘要
.\tools\dev.ps1 status
.\tools\dev.ps1 diff

# A2：无头编辑器加载（导入 / 全局类 / 脚本解析）
.\tools\dev.ps1 check

# A4：数据目录回归（项数随断言增长，2026-11-15 实测 64/64）
.\tools\dev.ps1 validate

# A3：战斗链路冒烟（2026-11-15 实测 13/13）
.\tools\dev.ps1 test

# A3：阳光流程回归（40 项；2026-11-15 实测 35/40 FAIL，F4 档位为既有红项）
.\tools\dev.ps1 sun

# A3：关卡流程回归（2026-11-15 实测 86/87 FAIL，"可选植物 6 种（实际 7）"为既有红项）
.\tools\dev.ps1 flow

# 其余 A3 套件：stage / con / events / cabbage / armor / giant / newspaper / nut / flag / world
# （命令清单以 .\tools\dev.ps1 help 为准）

# 一次跑完 A2 + A4 + 各套 A3（当前共 14 个命令）
.\tools\dev.ps1 all

# 生成交付报告骨架（.agent-reports/）
.\tools\dev.ps1 report
```

等价的原生命令（不经过脚本时）：

```bat
"D:\godot\本体\Godot_v4.7-stable_win64_console.exe" --headless --path "D:\godot\工程\pvz2同人" res://tests/smoke_test.tscn
"D:\godot\本体\Godot_v4.7-stable_win64_console.exe" --headless --path "D:\godot\工程\pvz2同人" res://tests/data_catalog_test.tscn
```

---

## 9. 当前基线与风险

基线（2026-11-15 实测，`dev.ps1 all`，总退出码 1）：

| 检查 | 状态 | 证据 |
|---|---|---|
| 引擎版本 | PASS | `4.7.stable.official.5b4e0cb0f` |
| A2 无头编辑器 / 导入 | PASS | `import` exit 0，无 SCRIPT ERROR |
| A4 数据回归 | PASS | `64/64`，errors=0，warnings=1（`snow_pea` 缺 prefab） |
| A3 冒烟 | PASS | `13/13` |
| A3 僵尸部件阶段 / 指令栏 | PASS | `64/64` / `77/77` |
| A3 关卡事件 / 投手 / 防具 | PASS | `20/20` / `42/42` / `26/26` |
| A3 读报 / 坚果 / 旗帜 | PASS | `27/27` / `36/36` / `13/13` |
| A3 阳光流程 | **FAIL（既有）** | `35/40`，5 条 F4 档位断言（调试层已从 5 档扩到 6 档） |
| A3 关卡流程 | **FAIL（既有）** | `86/87`，"可选植物 6 种（实际 7）" |
| A3 巨人僵尸 | **FAIL（既有）** | `52/59`，7 条待查 |
| A5 人工视觉 | NOT RUN | 需人工跑 `battle.tscn` 看动作、z 层次、UI 与 F4 叠加 |
| 提交守卫 | NOT CONFIGURED | `tools/restamp_scene_hash.py` 缺失 |

> 三条 FAIL 在本次"只改文档"之前就已存在，与文档修改无关；修复前先登记（TD-015），
> 不得在报告里写成 PASS，也不得把 `all` 的失败当成全盘失败。

必读风险（详见 `docs/TECH_DEBT.md`）：

- **TD-001** pre-commit 守卫空转：脚本已被删，场景/清单哈希漂移不会被拦。
- **TD-003** 长期存在大量未提交改动（数量持续变化，动手前重新跑 `git status --short`）：任何提交都必须限定范围。
- **TD-004** 转换器不在仓库：美术场景无法从源重建。

---

## 10. 文档漂移提示

`docs/接手文档.md`、`docs/架构设计说明.md` 写于目录重构之前，以下内容已过时：

| 旧文档写的 | 实际情况 |
|---|---|
| `game/`、`framework/` 目录 | 统一在 `script/` |
| 植物 3 条 / warning 3 条 | 植物 4 条 / warning 1 条 |
| `stand_ratio` 默认 0.58 | `battle.tscn` 里是 0.8 |
| 测试脚本待重建 | `tests/` 下已有 2 个可跑的场景测试 |

以 `docs/PROJECT_PROFILE.md` 与实测为准。旧文档仍有价值的部分是"为什么这么设计"和"已踩过的坑"。

补充（2026-11-15）：`.agents/skills/*` 与 `config/dev-workflow.json` 里也残留 `script/data/catalogs/*.tres`、"数值写在组件导出参数里"、validate 15 项 / test 6 项、`GameData._init` 加载 `game_catalog.tres` 等旧描述。两处均已按 `AGENTS.md` §4/§5 修正；仍以实际 `*_all.gd` 数据包 + 关卡 JSON、`project.godot` 的 4 个 autoload、`dev.ps1` 的真实命令为准（见 TD-002）。
