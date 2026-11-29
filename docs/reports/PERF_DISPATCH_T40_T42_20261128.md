# 集中调度 / 数据导向批处理 · 阶段一报告（T40–T42）

> 任务包：`pvz2_dispatch_data_batch_taskpack`（T40–T50）。**本轮只执行 T40–T42**，按用户授权范围。
> 工作区：`D:\godot\工程\pvz2同人gpu动画版`，HEAD `936467ae3316110504ffa948d58bce3caf24d18b`（`main`）。
> **本轮未做任何 Git 写操作**（无 add / commit / push / stash / checkout / reset / clean / 分支或 tag 变更）。
> 环境与命令都是现场实测；没有执行的项标 `NOT RUN`。

---

## 0. 一页总览

| ID | 任务 | 状态 | 关键结论 |
|---|---|---|---|
| T40 | 开工审计与可复现基线 | `DONE` | 四档 5 次重建：**1000 档 36.677 ms/tick（std 0.680）**，与历史 36.984 差 **−0.8%**（噪声内） |
| T41 | 执行顺序与跨单位依赖审计 | `DONE` | 找到 **6 个** phase-major 语义反例；`Visual → Move`、`Buff → 状态机` 等顺序是硬约束 |
| T42 | 组件级 / 状态机级成本细分 | `DONE` | `ent 组件` 的成本 **93% 只在两个组件**：`visual` 17.5 ms + `move` 10.3 ms（1000 档） |

**最重要的三个事实**

1. 第二轮报告里的"组件余项 ≈22.2 ms"**不是散落在很多组件上**。实测 `health / armor / attack / damage_stage / buff`
   合计只有 **1.16 ms（1000 档，占 3.2%）**；其中 armor / attack / damage_stage / health 的 `tick` 本来就是空函数，
   成本只是组件分发本身（≈0.24–0.32 µs/次）。
2. **状态机 ×3 个子项**（时间倍率 / 宿主回调 / 转移检查）合计约 **8.5 ms/tick（1000 档）**，
   与第二轮 `ent _on_tick 8.016 ms` 吻合；真正的大头是 `ZombieBase.state_update` 的 walk/eat 分支。
3. **读报僵尸的 `visual` 是普通僵尸的 2.3–2.4 倍**（36.9 vs 15.9 µs/次，300 档同型对比）。
   原因不是部件更多，而是它仍在走"GPU 画 + AnimationPlayer 继续采样整棵 Sprite 树"的混合路径；
   普通僵尸是 standalone（AP/美术已删）。**这直接量化了 PROJECT_STATE §3 任务 #2（把剩余单位切 GPU/standalone）的收益**。

---

## 1. 开工状态与 Skill

| 项 | 实测（2026-11-28 12:38–12:42） |
|---|---|
| `git rev-parse HEAD` | `936467ae3316110504ffa948d58bce3caf24d18b` |
| `git branch --show-current` | `main` |
| `b443042` 是否在 HEAD 历史中 | 是（`git merge-base --is-ancestor` 退出码 0） |
| `origin/main` | `936467ae…`（只读查询，未 fetch） |
| 已有未提交改动（**原样保留**） | `.agents/skills/test/SKILL.md`、`AGENTS.md`、`docs/reports/DESIGN_PATH_SKILL_CLASSIFICATION_OWNERSHIP_20261128.md`、`docs/接手文档.md` |
| 自检查点以来的代码差异 | 只有 `docs/PROJECT_STATE.md` + 审计报告（文档），**无游戏代码差异** → 与本轮基线可比 |

**Skill 加载**（`SKILL_LOAD=MANUAL_FILE_READ`，客户端未提供自动发现）：

- `.agents/skills/audit/SKILL.md`
- `.agents/skills/performance-profiling/SKILL.md`
- `.agents/skills/implement/SKILL.md`
- `.agents/skills/test/SKILL.md`
- `.agents/skills/gpu-animation/SKILL.md`（判断 Visual 的 GPU/AP 双路径）

`AUTO_DISCOVERY=NOT TESTABLE`、`MANUAL_FILE_READ=PASS`（仅上述 5 个）、`SKILL_EXECUTION=PASS`（见 §2–§4 的测量与回归）。

---

## 2. T40 — 开工审计与可复现基线

### 2.1 环境

| 项 | 值 |
|---|---|
| 引擎 | `4.7.stable.official.5b4e0cb0f` |
| 渲染 | `D3D12 12_0 - Forward+`；GPU `AMD Radeon RX 6750 GRE 10GB` |
| CPU / OS | `AMD Ryzen 5 5600 6-Core` / Windows 10 专业版（16 GB） |
| 窗口 / vsync / max_fps | `1280×720` / off / `0`（脚本内设置） |
| 运行方式 | 开窗口（**不是 headless**），脚本自己手动同步 tick |

### 2.2 负载

`data/levels/modern/level_1.json` 当前是**满格向日葵压力场**：
`pre_plants` 9 列 × 5 行 = **45 株向日葵**；`waves` 五波合计 **101 只 `zombie_basic`**（`wave_1..5` = 16/21/22/21/21）。

`_perf_bench` 的测法：复用这 45 株预置植物，**不跑关卡波次**（`battle.gd` 的 `_process` 被关掉），
改为在草坪右外侧按 `44px` 间距手放 100/300/500/1000 只 `zombie_basic`。因此四档负载都是
"45 植物 + N 只全程走路的僵尸、0 只啃食"，与第二轮报告负载一致。

### 2.3 命令与结果

```powershell
$env:PERF_SCALE="1"; $env:PERF_TIERS_ONLY="1"; $env:PERF_T01="1"
& "D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --path . res://tools/_perf_bench.tscn
# 退出码 0
```

单 tick（bare，每档 5 次重建；`T01` 套件自报 avg/p50/std/min/max）：

| 档 | 本次 avg | p50 | std | min | max | 第二轮（11-28 早） | Δ |
|---:|---:|---:|---:|---:|---:|---:|---:|
| +100 | 3.742 | 3.761 | 0.137 | 3.560 | 3.950 | 3.799 | −1.5% |
| +300 | 10.529 | 10.552 | 0.306 | 9.990 | 10.932 | 10.853 | −3.0% |
| +500 | 18.022 | 18.249 | 0.662 | 17.072 | 18.913 | 18.604 | −3.1% |
| +1000 | **36.677** | 36.418 | 0.680 | 35.702 | 37.548 | 36.984 | **−0.8%** |

负载健康度（脚本自报）：四档 `plants=45→45`、`zombies=N`、`moving=100%`、`eating=0`，无啃食/死亡的构成漂移。

窗口帧时间（`PERF_TIERS_ONLY` 只跑 300/500/1000 三档）：

| 档 | avg | p50 | p95 | fps |
|---:|---:|---:|---:|---:|
| +300 | 27.60 ms | 29.92 | 38.47 | 36 |
| +500 | 187.94 ms | 184.73 | 206.86 | 5 |
| +1000 | 349.79 ms | 350.40 | 358.61 | 3 |

> **与历史基线的关系**：1000 档 tick 36.677 vs 36.984 = **−0.8%，落在同代码跨运行 3.1% 噪声内**，
> 因此近期没有性能漂移，代码漂移 ≈ 0（检查点之后只有文档提交）。
> **但 300 档帧时间 27.60 ms（36 fps）与第二轮记录的 65.67 ms（15 fps）差 2.4 倍**，
> 原因未查清（两轮都只采样 1.5 s；1000/500 档两轮接近）。**帧时间只作方向证据，本报告一律以 tick 为结论口径。**

---

## 3. T41 — 实体 / 组件 / StateChart 执行顺序与依赖

### 3.1 两层执行顺序（代码实测）

**第一层：`BattleContext._physics_process`（`script/battle/battle_context.gd:140`）**

```
_process_delayed_removals()            # 用上一帧的 clock.time 比较
clock.tick(delta) -> dt                # 暂停时 dt=0，直接 return，下面全部不执行
_tick_entities(dt):
    _tick_sun_drops(dt)                # SunField.tick + PlantFoodField.tick
    _tick_kind(PLANT)                  # 桶内按索引遍历，先取 size（本帧新加的不会被带到）
    _tick_kind(ZOMBIE)
    _tick_kind(PROJECTILE)
    _tick_kind(ITEM)                   # 小推车
level_modules.tick(dt)
level_events.tick(dt)
refresh_zombie_depth()                 # 全部位置写完之后才排名写 z（屏障）
flush_removals()                       # _destroy：registry.remove / 投射物回池 / queue_free
```

**第二层：`EntityBase.tick`（`entity_base.gd:129`）**

```
if not alive or is_removed: return
for c in _tick_order:      # = 预制体里组件子节点的顺序（_collect_scene_components）
    if c.enabled: c.tick(delta)
_on_tick(delta)            # CharacterBase: age += delta; chart.update(delta)
                           #   chart.update -> time_in_state += delta * state_time_scale()
                           #                 -> host.state_update(current, delta)
                           #                 -> auto_to / auto_after 转移检查
                           #      ZombieBase.state_update -> _tick_critical_bleed
                           #                             -> walk: attack.scan()（每 3 帧）/ move.start()
                           #                             -> eat:  attack.strike(delta)
```

### 3.2 预制体真实组件顺序（现场读 `.tscn`）

| 单位 | 组件顺序（= tick 顺序） | 备注 |
|---|---|---|
| 普通僵尸 `zombie_tutorial.tscn` | `Health → Visual → Buff → Armor → Move → Attack → DamageStage → StateChart(Walk/Eat/Die)` | 唯一 standalone（AP/美术已删） |
| 读报僵尸 `zombie_modern_newspaper.tscn` | 同上 + `StateChart(PaperBreak)` | **仍保留 `Point/anim` 整棵 Sprite 树 + AnimationPlayer** |
| 路障 / 铁桶 | 复用 `zombie_tutorial` 预制体，靠数据 `armors: ["cone"/"bucket"]` 区分 | 组件顺序与普通僵尸完全相同 |
| 向日葵 `sunflower.tscn` | `Health → Visual → Buff → Produce → StateChart(Idle/Produce)` | 使用 `gpu_xml` 数据 |

`Buff` 组件在 `_on_bind` 里 `enabled = false`（无 buff 时不参与 tick，`buff_component.gd:38`）；
`Health` / `Armor` / `DamageStage` / `Attack` **没有覆写 `tick`**，只承担一次虚调用（T42 已量化）。

### 3.3 依赖关系（谁读谁）

**同一实体内（顺序敏感）**

| 依赖 | 位置 | 说明 |
|---|---|---|
| `Move` 读 `Visual` 的地面节点位置 | `move_component.gd:136-160` | 位移来自 `Ground/ground_swatch` 的逐帧位置差；该节点由 `Visual` 里的 AP / GPU 独立模式在本帧先推进 |
| `Move` 读 `Visual` 的 `current_anim_name` / `art_scale()` / `motion_scale()` | `move_component.gd:129-167` | 动画切换时立刻重标定步幅 |
| `Move` 写 `host.global_position` + `set_grid_pos` | `move_component.gd:159,170` | `set_grid_pos` 会 `registry.update_index`（只动 `_by_line`）并重算植物 z |
| `StateChart` 读 `host.motion_rate()` | `state_chart.gd:136` → `character_base.gd:117` → `buffs.move_multiplier()` | 减速时状态停留时长与动画同源 |
| `Buff.tick` 递减 `remaining` | `buff_component.gd:95-107` | 组件顺序里 Buff 在 Visual **之后** → 本帧 Visual 读到的是**递减前**的值，状态机读到**递减后** |
| `DamageStage` 由 `DamageSystem` 在受击瞬间调 `on_damaged` | `zombie_base.gd:105` | 不在 tick 里 |

**跨实体 / 跨阶段**

| 依赖 | 位置 | 说明 |
|---|---|---|
| 僵尸索敌读植物位置与 `is_targetable()` | `attack_component.gd:67` → `ctx.find_plant_in_hitbox` / `find_blocking_target` | 植物阶段在本帧**更早**执行；植物位置固定，但存活状态会随僵尸啃食改变 |
| 僵尸移动读 `ctx.grid` 的草坪边界 / 失败线 | `move_component.gd:172,353` | 只读，世界参数不变 |
| 植物索敌读僵尸位置 | `plant_base.gd:477` → `ctx.has_target_in_row` | **植物阶段早于僵尸阶段**，所以植物看到的是僵尸**上一帧末**的位置 |
| 僵尸 tick 中杀植物 → `begin_death` → `disable_all_components` + `request_remove` | `battle_context.gd:679`、`character_base.gd:274` | `alive=false` **立即**生效，同帧后续僵尸会看到"已死" |
| 植物阶段生成的投射物在本帧投射物阶段被 tick | `battle_context.gd:186-194` | 桶在投射物阶段开始时才取 `size()`，之前加的会进本帧循环 |
| 关卡事件在实体 tick 之后生成僵尸 | `battle_context.gd:158` | 新僵尸本帧不 tick |
| 投射物命中僵尸读其当前位置 | `battle_context.gd:630` | 投射物阶段在僵尸之后 → 用本帧移动后的位置 |

### 3.4 立即副作用表

| 副作用 | 发生点 | 时机 |
|---|---|---|
| 伤害 / 护甲吸收 / 死亡 | `ctx.deal_damage` → `DamageSystem` → `health.take` / `armor.absorb` | **立即**（攻击 strike、投射物命中） |
| 死亡表现与移除 | `begin_death` → `chart.change(die)` + `disable_all_components` + `play_death(cb)` | **立即**切入 die；真正回收由 tween 播完 → `request_remove` → **帧末** `flush_removals` |
| 状态切换 | `chart.change()` in `state_update` / `_on_stage_anim_finished` / `PlantBase.state_update` | **立即**，会触发 `state_exit/enter` 与 `on_state_anim` |
| 生成投射物 / 阳光 | 动画 method 轨（`Fire.launch` / `Produce.emit`）→ `ctx.spawn_projectile(sun)` | **立即**；method 轨由 AP 在 `Visual.tick` 内推进时触发 |
| 索敌结果 | `attack.scan()` / `ctx.has_target_in_row()` | **立即**写入组件字段 |
| 位置与格位索引 | `Move.tick` → `host.set_grid_pos` → `registry.update_index` | **立即** |
| 绘制层次 | `ctx.refresh_zombie_depth()` | 所有实体 tick 之后的**屏障** |
| 音频 | `AudioManager.play(id)` | 立即入队，由 AudioManager 自己帧末派发 |
| 销毁 | `_destroy`：植物清格位；投射物回池；其它摘树 + `queue_free` | **帧末** |

### 3.5 生命周期表

| 阶段 | 入口 | 关键动作 |
|---|---|---|
| 实例化 | `EntityFactory` | `prefab.instantiate()` → `add_child` → `_ready` → `_collect_scene_components`（`_bind` 每个组件） |
| 注入 | `spawn(ctx, cell)` | `ctx` / `grid_pos` / `spawn_time` → `_on_spawn`（取 health/buff/visual/armor → `chart.start()`）→ `refresh_z` |
| 登记 | `registry.add(e)` | `_all` / `_by_kind` / `_by_line` 三个索引同时写 |
| 开关 | `component.enabled` | `Buff.apply/remove`、`PlantBase` 死亡关 Fire/Produce、`mark_removed` 全关 |
| 移除请求 | `ctx.request_remove(e)` | `alive=false` 立即生效；入 `_remove_queue` |
| 标记 | `e.mark_removed()` | `is_removed=true`、`alive=false`、逐组件 `enabled=false` |
| 回收 | `_destroy` | `registry.remove` → 植物清 board → 投射物 `pool.despawn_auto` → 其它 `remove_child` + `queue_free` |
| 退出树 | `_exit_tree` → `Visual._gpu_release` | GPU 槽位 detach（`_units` 与 `slot["units"]` 同时摘） |
| 对象池 | `ObjectPool.spawn/despawn` | 投射物专用；`on_pool_get()` 必须重置全部运行时状态 |

### 3.6 phase-major 可行性：找到 6 个具体反例

> 结论：**找不到可以整段重排的"安全相位"**。同 tick ≠ 顺序等价。

| # | 候选相位 | 反例 | 结论 |
|---|---|---|---|
| 1 | 把所有 `Move.tick` 提前 / 推后 | `Move` 读 `Visual` 本帧推进后的 `ground_swatch.position`；把 Move 批放到 Visual 之前 → 每个单位都用上一帧位移，产生 1 帧滞后（滑步/停不下）；动画切换（`walk_newspaper→walk`）的重标定也会晚一帧 | `UNRESOLVED` → 不可拆 |
| 2 | 把所有 `Buff.tick` 集中到阶段开头 | 现行顺序 Visual 在 Buff **之前**，Visual 读到递减前的倍率；集中后会读到递减后的倍率 → 冰冻到期那一帧视觉/位移提前一帧恢复 | `UNRESOLVED` |
| 3 | 把所有 `attack.scan()` 提前成一批，再统一 `strike()` | 第一个僵尸 `strike` 打死植物后 `alive=false` 立即生效；扫描批若先跑完，后面的僵尸仍会锁定这株"本帧已死"的植物并进入 eat（实际现行代码会回 walk） | `UNRESOLVED` |
| 4 | 把僵尸阶段挪到植物阶段之前（"先移动后索敌"） | 植物 `state_update` 的 `fire.has_target()` 当前读的是**僵尸上一帧末**的位置；交换后变成同帧位置，开火时机/命中窗口改变 | `UNRESOLVED` |
| 5 | 帧开始时快照全部实体批次再统一执行 | 植物在植物阶段生成的投射物**当前会在本帧投射物阶段被 tick**（`_tick_kind` 进入时才取 `size`）；预快照会把它推迟到下一帧，弹道首帧位移消失 | `UNRESOLVED` |
| 6 | 在僵尸批次中间插入 `refresh_zombie_depth` 或分批刷新 | z 排名必须读**全部**僵尸的本帧最终 x；分批时会用"一半新一半旧"的位置排名，同档交错 | `UNRESOLVED` |

**唯一不改变观察顺序的候选**：**entity-major**（每个实体仍按自己的 `_tick_order` 执行，再 `_on_tick`），
只是把"组件虚调用 → 类型化直调"和"每实体容器遍历"换成更便宜的执行记录。这正是 T44 的授权范围。

---

## 4. T42 — 组件级与状态机级成本细分

### 4.1 方法与探针开销

新增开发期探针 `tools/_perf_dispatch_profile.tscn`（见 §5）：

- `EntityBase.tick` 内按 `component_id` 的**整数槽位**计时，槽位在组件首次计时时解析一次，
  热路径只做 `PackedInt64Array[slot] += usec`，**不拼字符串、不查字典**（任务明确禁止的做法）。
- `StateChart.update` 拆成三段：`chart 时间倍率` / `chart 宿主回调` / `chart 转移检查`。
- 每档：先跑 120 个 bare tick（关闭全部探针）→ 再跑 60 个 profiled tick；每档 5 次重建。
- **空组件下限**：`HealthComponent` 没有覆盖 `tick`，它的读数 = `Time.get_ticks_usec` 两次 + 分发，
  实测 **0.25–0.33 µs/次**；其它组件的"校正后"= 原值 − 该下限。
- 探针自身把整 tick 抬高：1000 档 `bare 36.2 → profiled 51.2 ms`（+41%）。
  所以**绝对值和占比只按组件自己的 `usec/调用次数` 与 `ms/tick` 看**，不用 `profiled` 当分母（脚本已改）。

### 4.2 1000 档组件成本（45 向日葵 + 1000 普通僵尸，3 次重建）

| 组件 | µs/次 | 校正后 µs/次 | ms/tick | 占 bare(36.165) | 调用/帧 | 跳过/帧 |
|---|---:|---:|---:|---:|---:|---:|
| `visual` | 16.785 | 16.476 | **17.456** | **48.3%** | 1040 | 0 |
| `move` | 10.344 | 10.035 | **10.344** | **28.6%** | 1000 | 0 |
| `health` | 0.309 | 0（下限） | 0.321 | 0.9% | 1040 | 0 |
| `armor` | 0.317 | 0.008 | 0.317 | 0.9% | 1000 | 0 |
| `attack` | 0.276 | −0.033 | 0.276 | 0.8% | 1000 | 0 |
| `damage_stage` | 0.243 | −0.066 | 0.243 | 0.7% | 1000 | 0 |
| `produce` | 1.397 | 1.088 | 0.056 | 0.2% | 40 | 0 |
| `buff` | — | — | 0 | 0% | 0 | **1040（全部 disabled）** |

→ **`visual` + `move` = 27.8 ms，占 bare tick 的 76.9%**；其它五个组件合计 1.16 ms（3.2%）。
armor / attack / damage_stage / health 的"校正后"≈0 证明它们**没有 tick 逻辑**，成本纯粹是分发。

### 4.3 四档一致性（组件 µs/次）

| 档 | `visual` | `move` | 组件 ms 合计 | bare ms | 组件占比 |
|---:|---:|---:|---:|---:|---:|
| +100 | 16.6 | 10.2 | 3.51 | 4.05 | 87% |
| +300 | 17.0 | 10.4 | 8.97 | 10.63 | 84% |
| +500 | 17.0 | 10.6 | 15.13 | 17.92 | 84% |
| +1000 | 16.8 | 10.3 | 29.95 | 36.17 | 83% |

（组件合计 = `visual + move + health + armor + attack + damage_stage + produce` 的 ms/tick。）
**单次成本不随档位变化**（16.6–17.0 / 10.2–10.6 µs），说明没有缓存/竞争效应，成本就是"每单位每 tick"线性叠加。

### 4.4 按僵尸类型（45 向日葵 + 300 只同类，3 次重建）

| 类型 | bare ms/tick | `visual` µs/次 | `visual` ms/tick | `move` µs/次 | 说明 |
|---|---:|---:|---:|---:|---|
| `zombie_basic` | 9.964 | 15.91 | 5.41（54.3%） | 10.00 | standalone：AP 与美术树已删 |
| `zombie_cone`（带防具） | 10.218 | 15.96 | 5.43（53.1%） | 9.81 | 防具不增加 tick 成本（Armor 无 tick） |
| `zombie_newspaper` | **18.955** | **36.87** | 12.60（66.5%） | 10.60 | 仍保留 `Point/anim` + AP 采样整棵树 |

→ **同数量单位，读报僵尸的整 tick 是普通僵尸的 1.9 倍**。这部分不是"GPU 渲染"，而是
`VisualComponent.tick` 里 `AnimationPlayer` 继续逐帧采样几十个 Sprite。把剩余单位切到
standalone / GPU 独立时钟（PROJECT_STATE §3 任务 #2）是**可直接量化的收益**，且与本轮的
"集中调度"正交（可以叠加）。

### 4.5 `visual` 内部拆分（1000 档，分段含式）

| 子项 | ms/tick | 占 `visual` 17.46 ms 的比例 |
|---|---:|---:|
| `vis GPU`（含 push） | 8.67 | 50% |
| ⤷ `gpu push 合计` | 5.19 | 30% |
| `vis 动画时钟`（`_sa_tick` / ground 采样 / AP 推进） | 4.66 | 27% |
| `vis tint`（`is_chilled` + modulate 比较） | 1.75 | 10% |
| 其余（`_current_speed` / `speed_scale` 比较等） | ≈2.4 | 13% |

> 分段是含式计时且在 profiled 跑里采样，比例只用于排序；绝对值以 §4.2 的直接计时为准。

### 4.6 状态机子项（1000 档）

| 子项 | ms/tick | 说明 |
|---|---:|---|
| `chart 时间倍率` | 1.51 | `delta * state_time_scale()` → `motion_rate` → `buffs.move_multiplier()` |
| `chart 宿主回调` | 5.63 | `ZombieBase.state_update`：临界掉血 + walk/eat 分支 |
| `chart 转移检查` | 1.38 | `_states[current]` 查表 + `auto_to/auto_after` 比较 |
| 合计 | **8.52** | 与第二轮 `ent _on_tick 8.016 ms` 吻合（差 6%，在探针口径内） |

`ZombieBase.state_update` 的 walk 分支里，`attack.scan()` 是**每 3 帧一次**（`ATTACK_SCAN_EVERY`），
但它同时包含物理盒查询与数学兜底；`_tick_critical_bleed` 每帧都执行（读 `GameData.get_tuning()`）。

### 4.7 结论：下一阶段该往哪打

1. **只有两个组件值得批处理**：`visual` 与 `move`。其余组件的 tick 是空函数，改它们没有收益
   （也解释了为什么"组件分发开销"最多 1.16 ms）。
2. **`visual` 的最大单项是 GPU 写入（5.2 ms）**，第二是动画时钟（4.7 ms）。二者都在 GDScript 侧，
   与第一轮"push 93% 成本在 GDScript"的结论一致。
3. **`move` 的 10.3 µs/次** 主要是逐帧属性/字典/脚本调用：`_off_lawn_boost`、`_sync_visual_boost`、
   `_vis`、`calibrate_current_animation`、`_cal_accumulate`（含 `art_speed_scale` / `clock.speed`）、
   `_sync_grid_pos`（`grid.cell_at` + `registry.update_index`）。它是最适合"紧凑执行记录"的候选。
4. **状态机 8.5 ms** 是第二层大头，但 §3.6 的反例说明它必须与组件保持同一实体内的顺序。
5. **读报僵尸的 2 倍差异**说明"GPU 覆盖"与"执行模型"是两条独立收益线，二者可以叠加。

### 4.8 T42 停止条件检查

本轮探针精度：同配置重复 3–5 次，1000 档 bare std ≈ 0.74 ms（2%）。
因此**小于 ~2% 的差异一律记 `INCONCLUSIVE`**，不做架构决策依据。本报告只使用 ≥10% 的差异做结论。

---

## 5. 本轮改动文件

| 文件 | 改动 | 性质 |
|---|---|---|
| `script/core/perf_probe.gd` | 新增 `comp_profiling` 开关 + 按 `component_id` 的整数槽位累计（`comp_slot` / `comp_add` / `comp_skip` / `comp_snapshot` / `comp_reset`） | 开发期探针 |
| `script/framework/component_base.gd` | 新增 `_perf_slot: int = -1`（槽位缓存） | 开发期探针 |
| `script/framework/entity_base.gd` | `tick()` 增加 `if PerfProbe.comp_profiling:` 分支；关闭时走原循环 | 开发期开关 |
| `script/framework/state_chart.gd` | `update()` 增加三段 `chart ...` 计时；关闭时零成本 | 开发期开关 |
| `tools/_perf_dispatch_profile.gd` `.tscn` | 新增探针（四档 + 三种僵尸类型 + 组件/分段报表） | 新探针 |

**行为语义**：`comp_profiling` 默认 `false`。关闭时 `EntityBase.tick` 只多一次 `static bool` 读，
组件循环、顺序、`enabled`、tick 频率全部不变。开启后每个组件多两次 `Time.get_ticks_usec()`，
**不改变任何状态**。

**对热路径的实测影响**：同一份负载、同一台机器，instrumented 构建的 bare tick 与 T40 基线对比
1000 档 **36.165 vs 36.677 = −1.4%**（噪声内），100 档 4.047 vs 3.742（+8%，单次采样、样本小）。
**结论：关闭状态下可视为无影响；但保留与否应在 T44 之后用 A/B 决定。**

---

## 6. 验证状态（全部现场执行）

| 检查 | 命令 | 退出码 | 结果 |
|---|---|---|---|
| A2 导入 / 全局类 | `Godot_v4.7-stable_win64_console.exe --headless --path . --editor --quit` | 0 | `PASS`（输出无 `SCRIPT ERROR` / `Parse Error`） |
| 冒烟 | `--headless --path . res://tests/smoke_test.tscn` | 1 | `11/13 FAIL`——与基线完全相同的两条（`植物开火 0 发`、`投射物走对象池`） |
| 防具 | `res://tests/armor_flag_test.tscn` | 0 | `26/26 PASS` |
| 读报 | `res://tests/newspaper_test.tscn` | 0 | `27/27 PASS` |
| 巨人状态机 | `res://tests/gargantuar_state_test.tscn` | 1 | `49/59 FAIL`——与基线同数同项（断臂/掉头/砸击，既有红项） |
| T40 基线 | `PERF_SCALE=1 PERF_TIERS_ONLY=1 PERF_T01=1 …/_perf_bench.tscn` | 0 | `PASS`，四档 5 次重建 |
| T42 探针 | `…/_perf_dispatch_profile.tscn` | 0 | `PASS`，四档 + 三类型 |

**未执行**

- `T43`–`T50`：`NOT RUN`（用户只授权 T40–T42）。
- 人工视觉验收：`NOT RUN`（本轮不改美术/表现）。
- 长窗口 FPS 采样：`NOT RUN`（T49 才要求；本轮只用 tick）。
- `dev.ps1 validate`：`NOT RUN`（未改数据）。

---

## 7. 风险与未决

1. **探针代码是否保留**：目前是 `EXPERIMENT_ONLY`，默认关闭。建议 T44 完成后用 A/B 决定
   保留为常用开关，或整体回退（回退只需删 5 处 + 3 个文件）。
2. **300 档帧时间与第二轮差 2.4 倍**（27.60 vs 65.67 ms），未查清；不影响 tick 结论，
   但 T49 正式验收前必须重新长采样。
3. **读报僵尸的 2 倍差距**指向"剩余单位未 standalone"这一条既有技术债；本轮只量化，未改。
4. **`ZombieBase.state_update` 里每帧 `_tick_critical_bleed` 读 `GameData.get_tuning()`**
   （`zombie_base.gd:265`）——T42 显示状态机 8.5 ms，这是一个可单独验证的小热点，留给 T46 选型。
5. 本轮所有数字都是**这台机器、这次工作区状态**的有效值；`.workbuddy/memory` 与用户在途文档改动未动。
