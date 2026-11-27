# AI 文档与工作环境审计 · 2026-11-27（第二阶段·阶段 A，历史）

> **已被本轮整改取代（2026-11-27）。** 本文件是阶段 A 的只读审计快照，其中"阶段 B 尚未执行 /
> 等待授权"、HEAD `25253de`、工作区 5M+4?? 及列出的 P0/P1/P2 问题，均为**当时**状态，
> 问题已在本轮整改中逐项处置。本文件**不再作为现状依据**。
> 当前权威见 `docs/AI_MEMORY.md`；当前状态见 `docs/PROJECT_STATE.md`；
> 本轮整改的完整证据见 `docs/reports/ENVIRONMENT_MEMORY_REBUILD_20261127.md`。

> **本文件是只读审计结论，不是已完成修改的报告。** 阶段 B（文档改写）尚未执行，等待授权。
> 审计对象：本地工作区 `D:\godot\工程\pvz2同人gpu动画版`。
> 所有动态事实均为**本次实测**；未测项显式标 `NOT RUN`。

## 0. 核对快照

| 项 | 值 | 取证方式 |
|---|---|---|
| 分支 | `main`（跟踪 `origin/main`） | `git branch --show-current` |
| HEAD | `25253de`（`文档和动画缓存`，2026-11-27 19:31 +0800） | `git rev-parse HEAD` |
| 工作区 | **不干净：5 `M` + 4 `??`** | `git status --short` |
| Godot | `4.7.stable.official.5b4e0cb0f` | `dev.ps1 doctor` |
| 审计时刻 | 2026-11-27 20:0x（GMT+8） | 系统时间 |

当前未提交改动（**均非本审计产生，一律不碰**）：

```
 M data/levels/modern/level_1.json        # 预置阵型改成满格 45 株（tabs→spaces 重排），即"性能测试场"
 M script/components/visual_component.gd  # 在fly 的性能优化：_type_info() 缓存 / has_state 缓存 / fps 缓存（+29/−11）
 M script/art/gpu_unit_anim.gd            # 仅文件头 BOM
 M script/components/move_component.gd    # 仅文件头 BOM
 M tools/_perf_bench.gd                   # 压测脚本扩档
?? tools/_perf_buffer_probe.gd(.uid) / .tscn   # MultiMesh.buffer 布局探针 + 微基准
?? tools/_perf_visual_check.gd / .tscn        # 视觉对照脚本
?? docs/AI_DOCS_AUDIT_2026-11-27.md          # 本文件
```

> **这个工作区里有别人的在途性能工作**（对应 `docs/GPU动画_性能与缓存_20261127.md` §7 的 P0/P1）。
> 本审计只读、不碰；阶段 B 也只改文档。

> 会话期间 HEAD 被外部推进过两次（`fddd783` → `25253de`），`PROJECT_STATE.md` 里记的
> `fddd783` / 365 条是**那一次**核对的证据，已不是当前状态。这正是本包要求"快照不能当现状"的示例。

---

## 1. 文档清单与职责

| 文件 | 行数 | 现在的实际职责 | 是否与代码一致 |
|---|---|---|---|
| `AGENTS.md` | 206 | 硬规则、任务启动协议、Skill 路由 | 基本一致（见 P1-4） |
| `README.md` | 66 | 目录规则、"加内容 = 丢文件" | 局部失真（P1-5） |
| `docs/接手文档.md` | 1142 | 接手百科（现状/纪律/食谱/坑/待办） | **多处失真**（P1-3） |
| `docs/PROJECT_STATE.md` | 78 | 当前状态与最近验证 | 快照过期（P0-2） |
| `docs/PROJECT_PROFILE.md` | 175 | 稳定系统地图 | **动画管线失真**（P1-1） |
| `docs/WORKFLOW.md` | 488 | 人类可读流程 | §9 基线过期（P0-2） |
| `docs/ACCEPTANCE.md` | 86 | 验收等级与报告模板 | A3/A4 门槛写死旧数字（P0-2） |
| `docs/TECH_DEBT.md` | 39 | 未关闭问题 | TD-003 已过期，缺新条目（P1-6） |
| `docs/AI_DOCS_AUDIT.md` | 147 | 第一阶段审计 | 与本文重叠，应合并或标注历史 |
| `docs/AI_SKILL_INTEGRATION.md` | 35 | 五仓库整合策略 | 缺上游 commit/路径（P2-2） |
| `docs/GPU动画_总览_20261122.md` | 244 | GPU 动画架构总览 | 与代码一致 |
| `docs/GPU动画_排错链路_20261122.md` | 223 | 现象→真因链路 | 与代码一致 |
| `docs/GPU动画_性能与缓存_20261127.md` | 207 | 性能实测与缓存设计 | 与代码一致（本轮新增） |
| `config/dev-workflow.json` | 1903 | 机器命令配置 | 元数据与 `expect` 过期（P0-1/P0-2） |
| `tools/dev.ps1` | 395 | 命令入口 | 与 JSON 映射一致（只读 `schema`/`environment`/`commands`） |

---

## 2. 问题清单

### P0-1 `config/dev-workflow.json` 仍宣称"两处必须同步"

- 证据：`config/dev-workflow.json:4`
  `"description": "...本文件是流程的唯一机器可读来源...人类可读版本见 docs/WORKFLOW.md，两处内容必须同步。"`
- 冲突：`docs/WORKFLOW.md:3-4`（第一阶段已改）写的是「本文件是人类可读流程的权威来源；JSON 只保存
  脚本实际读取的机器配置…两处只需在真实命令、参数和验收语义上保持一致」。
- 影响：Agent 读到两套权威定义，会为"同步"去复制整套流程或篡改 JSON 其他字段。
- 消费者事实（本次全仓搜索，见 §3）：**只有 `tools/dev.ps1` 读这个文件**，
  且只读 `schema`（第 217 行）、`environment`（第 57 行）、`commands`（第 76 行）。
  其余 9 个顶层键（`profile` / `workflows` / `runtime` / `modules` / `invariants` /
  `verification` / `baseline` / `risks` / `description`）**没有任何读取者**。

### P0-2 测试配置与真实输出大面积不一致，文档却写 PASS

**实测（2026-11-27，逐套 `godot --headless --path . res://tests/<x>.tscn`）**：

| 套件 | JSON `expect` | 文档声称 | 今日实测 | 判定 |
|---|---|---|---|---|
| `test_data` | `=== 64/64 ===` | PASS 64/64 | **64/65** | FAIL |
| `test_smoke` | `=== 13/13 ===` | PASS 13/13 | **11/13** | FAIL |
| `test_sun` | `=== 40/40 ===` | FAIL 35/40（既有） | **35/40** | FAIL |
| `test_stage` | `=== 64/64 ===` | PASS 64/64 | **4/5**（第 5 条前中断） | FAIL |
| `test_console` | `=== 77/77 ===` | PASS 77/77 | **76/77** | FAIL |
| `test_flow` | `=== N/N ===` 两侧一致 | FAIL 86/87 | **95/98** | FAIL |
| `test_cabbage` | `=== 42/42 ===` | PASS 42/42 | **9/10**（中断） | FAIL |
| `test_armor` | `=== 26/26 ===` | PASS 26/26 | **26/26** | PASS |
| `test_gargantuar` | `=== 64/64 ===`（说明写 59 项） | FAIL 52/59 | **49/59** | FAIL |
| `test_newspaper` | `=== 27/27 ===` | PASS 27/27 | **27/27** | PASS |
| `test_wallnut` | `=== 38/38 ===` | PASS 36/36 | **0/1**（中断） | FAIL |
| `test_bonkchoy` | `=== 24/24 ===` | PASS 24/24 | **0/1**（中断） | FAIL |
| `test_flag` | `=== 13/13 ===` | PASS 13/13 | **13/13** | PASS |
| `test_events` | `=== 20/20 ===` | PASS 20/20 | **20/20** | PASS |
| `test_world` | `=== N/N ===` | NOT RUN | **38/38** | PASS |
| `test_music` | `=== 13/13 ===` | — | **13/13** | PASS |
| `import`（A2） | 退出码 0 + 无 SCRIPT ERROR | PASS | **exit 0，0 条错误** | PASS |

**10 套当前是红的、6 套是绿的**（红：data / smoke / sun / stage / console / flow / cabbage /
gargantuar / wallnut / bonkchoy；绿：armor / newspaper / flag / events / world / music），
而 `PROJECT_PROFILE.md:118-131`、`WORKFLOW.md:445-466`、`ACCEPTANCE.md:29-32`、
`接手文档.md:1016-1020` 仍把它们写成 PASS 或「3 条既有失败」。

**红项的根因（本次已定位到 3 类，都不是 GPU 动画改动造成的）**：

1. **`level_1.json` 被改成"满格向日葵"测试场**（`pre_plants` 覆盖 9×5 全部 45 格）。
   - `tests/data_catalog_test.gd:236-238` 断言 `pre_plants.size() == 4` → `64/65` 的那 1 条 FAIL。
   - `debug_console_test` FAIL「2 列 2 行 本来是空的」；`cabbagepult_test` FAIL「卷心菜投手能生成（1 列 1 行）」；
     `gargantuar_state_test` FAIL「初始状态是 walk（实际 eat）」—— 都是"出生格已被向日葵占满"的连锁反应。
2. **3 个植物预制体加载失败**（`.tres` 解析错误）：
   `bonkchoy.tscn` / `potatomine.tscn` / `wallnut.tscn` 首行即 `Parse Error: Failed`，
   对应 `assets/anim/plant/{bonkchoy,potatomine,wallnut}/.../animation_library.tres` 与
   `idle.tres` / `plantfood.tres` / `water.tres` 解析失败（启动日志共 18 条）。
   → `wallnut_test` / `bonkchoy_test` 首个断言直接失败并中断。
3. **测试断言随内容增长而漂移**：`flow_test`「可选植物 7 种（实际 8）」是卡池加了寒冰卷心菜。
   这类断言本身写死了数量，属于测试设计问题，不是回归。

**结论**：`expect` 里写死 `=== n/n ===` 是不可维护的。测试自己打印的是
`=== %d/%d ===`（动态，`wallnut_test.gd:231` 等），因此正确的判定条件是
**「退出码 0 + 无 `FAIL` 行 + 两侧一致的 `N/N`」**，`flow`/`world` 已经这么写了，其余应统一。

### P0-3 三份文档把"既有失败"写成 PASS

- `docs/PROJECT_PROFILE.md:127` 列 10 套 PASS（含 `stage 64/64`、`con 77/77`、`nut 36/36`）。
- `docs/WORKFLOW.md:450-461` 列 8 行 PASS。
- `docs/ACCEPTANCE.md:22-23` 把 A3/A4 的通过条件写死为 `=== 13/13 ===`、`=== 64/64 ===`。
- 现状与上表冲突：除 `armor`/`newspaper`/`flag`/`events`/`world`/`music` 外全部非绿。

### P1-1 `PROJECT_PROFILE.md` 完全没写 GPU 动画管线

- 证据：`docs/PROJECT_PROFILE.md:60`
  `| 美术与动画 | scenes/character/**、assets/anim/**、assets/art/** | 部件 + AnimationPlayer 原生动画 | 外部转换器产物 | 人工验收（A5） |`
- 实际（本次由代码 + 资源核对，`CONFIRMED`）：
  - `assets/gpu_anim/manifest.json` 登记 **12 个单位**，运行时由
    `script/components/visual_component.gd:354-360` 按 `scene_file_path` 自动解析 `gpu_data`；
  - 绘制走 `script/art/gpu_unit_anim.gd`（MultiMesh + 顶点着色器查逐帧纹理）；
  - **只有 `sunflower.tscn` 用 XML 直烘数据**（`gpu_xml/data.json`），其余 11 个仍是
    prefab 采样烘焙（`gpu/data.json`）；
  - **只有 `zombie_tutorial` 是 `standalone: true`**（删掉 AnimationPlayer + Sprite2D，
    位移由 `GpuRootMotion` 承接）；其余 11 个保留 AnimationPlayer（方法轨 / 根运动要用）。
- 因此正确表述是「**两条路径并存、按单位逐个迁移**」，不是"已全量替换"，
  也不是档案现在写的"只有 AnimationPlayer"。
- 另外 `docs/PROJECT_PROFILE.md:4` 的核对时间 `2026-11-15`、HEAD `0fcfa5a` 已过期；
  `:107` 的"目录重构未提交 413 D"已不成立（用户已提交）；`:148-159` 目录树里
  `script/entities/ 实体基类`（实际是按域分目录）、`scenes/stage/`（**目录不存在**）都不对。

### P1-2 `docs/接手文档.md` 把已完成的功能列为待做，且 0 处提到 GPU

- `grep -c GPU docs/接手文档.md` → **0**。三份 GPU 专题文档在导航（§0 文档地图、§11）里都不存在。
- `§10 待办`（1010-1020 行）把 5 项已完成的工作列成待做：

| §10 写的未做 | 实际 | 证据 |
|---|---|---|
| #2 草坪小推车 | 已做 | `script/entities/mower/`、`script/modules/` 的 `lawn_mowers`、`stage` 测试覆盖 |
| #3 更多植物（坚果/寒冰射手）/更多僵尸 | 已做 | `plants_all.gd` 9 条（含 `wallnut`/`potatomine`/`bonkchoy`/`ice_cabbagepult`）、`zombies_all.gd` 6 条 |
| #5 关卡选择界面 | 已做 | `scenes/world_map.tscn`、`world_level_test` 38/38 |
| #6 存档 | 已做 | `script/autoload/game_progress.gd`、`user://progress.cfg`、`world` 测试覆盖 |
| #7 音频 | 已做 | `script/audio/*`、`docs/音频系统.md`、`sfx_all.gd` 21 条 |

- `§8 测试` 开头写"七套"，实际 `dev.ps1` 接了 **16 套**（含 `events`/`world`/`music`），
  且期望值与 §2 的实测表不符（`validate 64/64`、`stage 64/64`、`con 69/69`）。
- `§1` 结尾"其它待做：…关卡选择、存档、音频…"同样过期。

### P1-3 `README.md` 文档列表缺 GPU 三篇、目录表有不存在的路径

- `README.md:59-66` 的文档列表没有 `docs/GPU动画_*`，也没有 `docs/PROJECT_STATE.md`；
  接手者从 README 走不到当前 GPU 管线。
- `README.md:33` 列 `scenes/stage/`（舞台）—— **该目录不存在**（实际是 `battle.tscn` 的 `Stage` 节点 +
  `script/data/stages/stages_all.gd`）。`PROJECT_PROFILE.md:143` 同样写了 `scenes/stage`。
- `README.md:34` `scenes/bullet/` 存在（OK）；`:32` 说 `scenes/effects/` 只有 `T_splat_pea`（未接入），
  目前仍成立。

### P1-4 `AGENTS.md` 的 GPU 入口不够显眼，且"里程碑"已交给 PROJECT_STATE

- 现状：`AGENTS.md:9-12` 有「要动 GPU 动画先读总览/排错链路」，但**没有性能与缓存文档**。
- `AGENTS.md:39`「目录重构已完成未提交」——事实是**已提交**（`25253de`），
  但这句是"任何文档写旧路径都按 `script/` 理解"的上下文，属措辞问题而非错误信息。
- 这不是本轮必须改的项（AGENTS 要克制），只建议在 GPU 段追加一行指向性能文档。

### P1-5 `TECH_DEBT.md` 缺"测试漂移"条目，TD-003 过期

- `TD-003`（`:10`）写"413 D / 155+ ?? / 50 M，HEAD `0fcfa5a`" —— 已随提交失效（现 5 M / 4 ??）。
- 缺一条登记「13 套测试红 + `expect` 写死数字 + 3 个植物预制体 `.tres` 解析失败」的债务，
  当前只有 `TD-015` 提到 3 套旧失败。

### P2-1 `config/dev-workflow.json` 的计数与基线是旧快照

- `updated_at: 2026-11-15`；`profile.counts: gd_scripts 155 / tscn_scenes 59` ——
  实测 `git ls-files`：**`.gd` 179、`.tscn` 72**（含未跟踪 180/73）。
- `baseline.head: 0fcfa5a`、`worktree: {deleted 413, untracked 155, modified 50}` —— 全部过期。
- `risks` 只有 TD-001..008（`docs/TECH_DEBT.md` 已到 TD-015）。
- `commands.test_gargantuar.purpose` 写"59 项"，`expect` 写 `=== 64/64 ===`，**自身矛盾**。

### P2-2 `AI_SKILL_INTEGRATION.md` 与两个新 Skill 缺上游可追溯字段

- 只有仓库 URL，没有**上游文件路径 / commit SHA / tag**（`grep commit|SHA|tag` → 0 命中）。
- `docs/AI_SKILL_INTEGRATION.md:20-30` 定义了"采用新 Skill 的门槛"，但没有落实到
  `research` / `gameplay-review` 两个新 Skill 的来源记录上。
- 建议方案：加一张来源表，SHA 不明处统一写 `UNKNOWN`（不猜）。

### P2-3 `.agents/skills/test/SKILL.md` 仍写死旧基线

- `:27-28`「`validate`（2026-11-15 实测 64/64）」「`test`（2026-11-15 实测 13/13）」；
  `:42` 示例证据 `=== 64/64 ===`。与 §2 实测冲突。

---

## 3. `dev-workflow.json` 消费者清单（已确认）

| 顶层键 | 消费者 | 用途 | 可否安全修改 |
|---|---|---|---|
| `environment` | `tools/dev.ps1:57`（`Get-Godot`） | 取 `godot_executable` | 改值需同步实际路径 |
| `commands` | `tools/dev.ps1:76`、`:91`（argv）、`:118`（expect/fail/timeout）、`:182`（purpose） | 命令定义 | 可改 `expect`/`purpose`/`description`，**不要改 argv 结构** |
| `schema_version` | `tools/dev.ps1:217` | 只读打印 | 保持 2 |
| `profile` / `workflows` / `runtime` / `modules` / `invariants` / `verification` / `baseline` / `risks` / `description` | **无任何读取者**（全仓搜索 `.gd`/`.ps1`/`.py`/`.sh`/`.githooks`） | 纯文档性 | 可更新元数据，**不要删除未知用途字段** |

`dev.ps1` 的 `switch` 分支（24 个）：`doctor status diff report check import validate test sun flow
events stage con cabbage armor giant newspaper nut choy flag world guard all help`。
JSON 里 `version` / `guard` 两个命令键没有被 `switch` 直接使用（`guard` 分支打印
`NOT CONFIGURED`，`version` 由 `doctor` 内部执行 `godot --version`）。

---

## 4. 动画管线实际状态（`CONFIRMED`，供 P1-1 改写依据）

| 项 | 事实 | 证据 |
|---|---|---|
| 覆盖范围 | 12/12 个有 prefab 的单位都有 manifest 与烘焙数据 | `assets/gpu_anim/manifest.json`（12 条） |
| 接线方式 | 运行时按 `scene_file_path` 查 manifest 填 `gpu_data`，无需逐个改预制体 | `visual_component.gd:354-360` |
| 数据来源 | 只有 `sunflower` 是 XML 直烘（`gpu_xml/`）；其余 11 个是 prefab 采样（`gpu/`） | manifest 值 |
| 独立模式 | 只有 `zombie_tutorial` `standalone: true`（删 AP + Sprite2D） | 各单位 `data.json` |
| 其余单位 | 保留 AnimationPlayer（方法轨驱动发射 / 根运动读轨道） | `visual_component._gpu_can_skip_ap()` |
| 缓存 | 进程级共享（`GpuUnitAnim._shared` + `warm_up()`），启动画面预热 12 份 ≈ 780ms | `boot.gd`、`_perf_load` 实测 |
| 已知缺口 | 僵尸 XML 数据已烘好但坐标未标定，仍用旧 `gpu/` 数据 | `docs/GPU动画_总览_20261122.md` §5 |

---

## 5. 本轮**不应**修改的文件

- `script/**`、`scenes/**`、`assets/**`、`tests/**`、`data/**`（游戏实现与数据）
- `script/art/gpu_unit_anim.gd` 与所有 GPU 动画代码/资源
- `config/dev-workflow.json` 的 `commands.*.argv`、`environment.*`（改了会动真实执行）
- 用户当前 5 个 `M` + 4 个 `??`（含 `level_1.json` 的测试场改动、`_perf_buffer_probe.*`）
- `docs/接手文档.md` 的 §9 历史踩坑（有价值，只能迁移不能删）

---

## 6. 建议修改文件清单（阶段 B，按优先级）

| 优先级 | 文件 | 改什么 | 依据 |
|---|---|---|---|
| P0 | `config/dev-workflow.json` | `description` 去掉"两处必须同步"；`commands.*.expect` 改成"退出码 0 + 无 FAIL 行 + `N/N` 自洽"；修正 `test_gargantuar` 说明与 expect 矛盾；`updated_at` 刷新 | P0-1、P0-2、P2-1 |
| P0 | `docs/ACCEPTANCE.md` | A3/A4 通过条件改为退出码 + FAIL 行判定；基线表加"实测日期"并注明非当前 | P0-2 |
| P0 | `docs/PROJECT_STATE.md` | 新增"本次接手核对（2026-11-27 20:0x）"一节，保留旧快照作为历史；记录 13 套红项与 3 类根因 | P0-2 |
| P1 | `docs/PROJECT_PROFILE.md` | 动画管线改成"双路径 + 逐单位迁移"（用 §4 的表）；核对时间/HEAD 刷新；目录树修 `script/entities`、删 `scenes/stage`；质量基线改为引用 `PROJECT_STATE` | P1-1 |
| P1 | `docs/接手文档.md` | §0/§11 补 GPU 三篇 + `PROJECT_STATE`；§1 现状更新；§8 测试清单从 7 套改 16 套（期望值不写死）；§10 勾掉已完成的 5 项并注明证据路径 | P1-2 |
| P1 | `README.md` | 文档列表加 GPU 三篇 + `PROJECT_STATE`；目录表删 `scenes/stage/` | P1-3 |
| P1 | `docs/WORKFLOW.md` | §9 基线标注"2026-11-15 历史，当前见 PROJECT_STATE"；§10 漂移表更新 | P0-2 |
| P1 | `docs/TECH_DEBT.md` | TD-003 状态更新；新增 TD-016「level_1 测试场与测试断言冲突」、TD-017「3 个植物 `.tres` 解析失败」、TD-018「JSON expect 写死数字」 | P1-5 |
| P2 | `.agents/skills/test/SKILL.md` | 去掉写死基线，改为判定规则 | P2-3 |
| P2 | `docs/AI_SKILL_INTEGRATION.md` | 补来源表（URL/路径/SHA 或 `UNKNOWN`） | P2-2 |
| P2 | `AGENTS.md` | 仅在 GPU 段追加一行指向性能文档（克制，不新增章节） | P1-4 |

> `docs/AI_DOCS_AUDIT.md`（第一阶段）建议在阶段 B 里加一行"已被
> `AI_DOCS_AUDIT_2026-11-27.md` 取代"，不删除。

---

## 7. 未能确认的事项（`UNKNOWN`）

1. `level_1.json` 的"满格向日葵"是**长期测试场**还是临时调试残留 —— 需用户确认；
   这决定修测试还是修关卡（我倾向：保留测试场，改测试用专门的 fixture 关卡）。
2. 3 个植物 `.tres` 的解析错误是**编辑中断**还是转换器产物损坏 —— 需要看烘焙/转换流程，未查。
3. `gargantuar_state_test` 49/59 里除"初始是 eat"外的 9 条，是否全部由关卡满格导致 —— 未逐条核。
4. `flow_test` 3 条失败中除"可选植物 8 种"外的 2 条（手持虚影 / 铲子高亮）根因 —— 未查。
5. 五个外部仓库的 commit SHA / tag —— 无法从本仓库确认，标 `UNKNOWN`。
6. `config/dev-workflow.json` 的 `modules`(51) / `invariants`(23) / `runtime` 三张大表
   与代码是否仍逐条一致 —— 未逐条比对（工作量大，非本轮必需）。
7. `dev.ps1 guard` 的真实行为（`tools/restamp_scene_hash.py` 缺失）—— 未运行，推定
   `NOT CONFIGURED`（TD-001）。
8. 工作区里在途的性能优化（`visual_component.gd` 的 `_type_info` / `has_state` / `fps` 缓存、
   `_perf_buffer_probe` 的 `MultiMesh.buffer` 方案）是否已完成、是否测过 —— 不归本轮审计，
   阶段 B 写文档时不得把它记成"已生效"。

---

## 8. 本轮执行的命令与结果

| 命令 | 结果 |
|---|---|
| `git branch --show-current` / `rev-parse HEAD` / `status --short` | 见 §0 |
| `dev.ps1 doctor` | PASS（godot 4.7；guard `NOT CONFIGURED`） |
| `godot --headless --editor --quit` | exit 0，0 条 `SCRIPT ERROR` / `Parse Error`（A2） |
| 16 套 `tests/*.tscn` 逐套 headless 运行 | 见 §2 表 |
| `godot --headless --quit-after 240`（启动流程） | 18 条资源加载失败，全部指向 3 个植物 `.tres` |
| `grep` 全仓 `dev-workflow.json` 消费者 | 只有 `tools/dev.ps1` |
| `git ls-files '*.gd' '*.tscn'` 计数 | 179 / 72 |

**未执行**：`dev.ps1 all`（会重复跑 16 套，耗时且结论已在 §2）、`dev.ps1 guard`（脚本缺失）、
人工图形验收 A5、导出构建 A6。
