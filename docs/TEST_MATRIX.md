# 测试场景 — 命令 — `all` 覆盖矩阵

> 最后核实：**2026-11-27**。核对时的**历史基线快照**：本地 HEAD `564a52e7f633323c048f4cc56ca5e3a8c059aac2`
> （**仅代表核对当时，不是当前 HEAD**）。来源：逐项读 `tests/*_test.tscn`、`tests/*_test.gd` 头部、
> `config/dev-workflow.json` 与 `tools/dev.ps1`。
> 本表是**入口与分类**的权威；测试入口结构可能随仓库变化，**每次改 `dev.ps1` / config / tests 时必须重新核对**
> 场景文件、配置命令与 `all` 集合（现场跑 `ls tests/*_test.tscn` 与读分发逻辑，不靠本表旧值）。
> 某次 PASS/FAIL 看 `docs/PROJECT_STATE.md` §5 与当次报告；本表"最近结果"列是**历史结果**，
> **不是本次 PASS**。未测写 `NOT RUN`，不从旧报告推导当前 PASS，不为修文档而重跑测试。

## 1. 汇总

| 项 | 数量 | 来源 |
|---|---|---|
| 本地 `tests/*_test.tscn` | **21** | `ls tests/*_test.tscn` |
| `config.commands` 中 `test_*` 命令 | **16** | `config/dev-workflow.json` |
| 进入 `dev.ps1 all` 的场景测试 | **14**（+ `import` 检查 = 15 步） | `tools/dev.ps1` 的 `all` 分支 |
| `REGISTERED`（有配置命令） | 16（14 进 all + `test_music`/`test_world` 不进） | 本表 §2 |
| `DIRECT_ONLY`（只能手动直接跑） | 5 | 本表 §3 |
| `MANUAL/PROBE` / `OBSOLETE` / `UNKNOWN` | 0 / 0 / 0 | 21 个脚本头部均声明为有效 headless 回归 |

**`all` 集合（不得改动）**：`import` → `test_data`、`test_smoke`、`test_sun`、`test_stage`、
`test_console`、`test_flow`、`test_events`、`test_cabbage`、`test_armor`、`test_gargantuar`、
`test_newspaper`、`test_wallnut`、`test_bonkchoy`、`test_flag`。
**不含** `test_music`、`test_world`，也不含 5 个 `DIRECT_ONLY` 场景。

## 2. REGISTERED（16，`config.commands` 登记）

| 场景文件 | 配置命令 | dev.ps1 alias / 入口 | 进 all | 分类 | 最近实测日期 | 最近结果（历史） | 证据 |
|---|---|---|---|---|---|---|---|
| `data_catalog_test.tscn` | `test_data` | `validate`（alias） | 是 | REGISTERED | 2026-11-27 | 64/65 FAIL | `PROJECT_STATE.md` §5 |
| `smoke_test.tscn` | `test_smoke` | `test`（alias） | 是 | REGISTERED | 2026-11-27 | 11/13 FAIL | 同上 |
| `sun_flow_test.tscn` | `test_sun` | `sun` | 是 | REGISTERED | 2026-11-27 | 35/40 FAIL | 同上 |
| `zombie_stage_test.tscn` | `test_stage` | `stage` | 是 | REGISTERED | 2026-11-27 | 4/5 FAIL（中断） | 同上 |
| `debug_console_test.tscn` | `test_console` | `con` | 是 | REGISTERED | 2026-11-27 | 76/77 FAIL | 同上 |
| `flow_test.tscn` | `test_flow` | `flow` | 是 | REGISTERED | 2026-11-27 | 95/98 FAIL | 同上 |
| `level_event_test.tscn` | `test_events` | `events` | 是 | REGISTERED | 2026-11-27 | 20/20 PASS | 同上 |
| `cabbagepult_test.tscn` | `test_cabbage` | `cabbage` | 是 | REGISTERED | 2026-11-27 | 9/10 FAIL（中断） | 同上 |
| `armor_flag_test.tscn` | `test_armor` | `armor` | 是 | REGISTERED | 2026-11-27 | 26/26 PASS | 同上 |
| `gargantuar_state_test.tscn` | `test_gargantuar` | `giant` | 是 | REGISTERED | 2026-11-27 | 49/59 FAIL | 同上 |
| `newspaper_test.tscn` | `test_newspaper` | `newspaper` | 是 | REGISTERED | 2026-11-27 | 27/27 PASS | 同上 |
| `wallnut_test.tscn` | `test_wallnut` | `nut` | 是 | REGISTERED | 2026-11-27 | 0/1 FAIL（中断） | 同上 |
| `bonkchoy_test.tscn` | `test_bonkchoy` | `choy` | 是 | REGISTERED | 2026-11-27 | 0/1 FAIL（中断） | 同上 |
| `flag_zombie_test.tscn` | `test_flag` | `flag` | 是 | REGISTERED | 2026-11-27 | 13/13 PASS | 同上 |
| `music_director_test.tscn` | `test_music` | 无 alias，直接传命令名 `test_music`（help 说明文字中已列出；无独立 alias 分支） | **否** | REGISTERED | 2026-11-27 | 13/13 PASS | 同上 |
| `world_level_test.tscn` | `test_world` | `world`（alias）/ 直接传 `test_world` | **否** | REGISTERED | 2026-11-27 | 38/38 PASS | 同上 |

另：`import`（A2 检查，非场景测试）在 `all` 中，2026-11-27 结果 exit 0 / 0 SCRIPT ERROR。

## 3. DIRECT_ONLY（5，未登记，只能手动直跑）

这 5 个场景的脚本头部都声明了 `--headless --path <项目> res://tests/<x>.tscn` 的直接跑法，
但**没有** `config.commands` 登记项，也**不在** `all`。分类依据：逐个读取场景配套脚本头部与断言用途。

| 场景文件 | 配置命令 | dev.ps1 alias / 入口 | 进 all | 分类 | 最近实测日期 | 最近结果 | 证据 / 用途 |
|---|---|---|---|---|---|---|---|
| `drop_collect_test.tscn` | 无 | 直接传 `.tscn`（无 alias） | 否 | DIRECT_ONLY | — | `NOT RUN` | `tests/drop_collect_test.gd` 头部：掉落物基类 / 收集链回归 |
| `pam_anim_test.tscn` | 无 | 直接传 `.tscn`（无 alias） | 否 | DIRECT_ONLY | — | `NOT RUN` | `tests/pam_anim_test.gd` 头部：GD 版 vs gdx `Animator.java` 逐帧对拍 |
| `plant_food_fx_test.tscn` | 无 | 直接传 `.tscn`（无 alias） | 否 | DIRECT_ONLY | — | `NOT RUN` | `tests/plant_food_fx_test.gd` 头部：叶绿素特效 / 本体游走回归 |
| `potatomine_test.tscn` | 无 | 直接传 `.tscn`（无 alias） | 否 | DIRECT_ONLY | — | `NOT RUN` | `tests/potatomine_test.gd` 头部：土豆地雷状态机 / 数值回归 |
| `shovel_fx_test.tscn` | 无 | 直接传 `.tscn`（无 alias） | 否 | DIRECT_ONLY | — | `NOT RUN` | `tests/shovel_fx_test.gd` 头部：铲子动效 / 弧线挥铲回归 |

## 4. 单独运行方式（`all` 之外）

```powershell
# 有 alias：world
tools/dev.ps1 world

# 无 alias，但有配置命令：直接传配置命令名（dev.ps1 default 分支按 config.commands 分发）
tools/dev.ps1 test_music
tools/dev.ps1 test_world

# 未登记场景：直接用 Godot 跑 .tscn
"D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --headless --path . res://tests/pam_anim_test.tscn
```

`dev.ps1 help` 已列全 alias 并说明可直接传 `config.commands` 命令名；**不新增 `music` alias，
不修改 dispatcher，不改变 `all` 集合与顺序**。

## 5. 判定口径（与 `docs/ACCEPTANCE.md` 一致）

PASS = 真实执行 + 退出码 0 + 输出无 `FAIL` 行 + 末尾 `=== N/N ===` 两侧自洽；
只对该次命令 / 日期 / 范围有效。本表"最近结果（历史）"列是 2026-11-27 的快照，
**不是本次验证**；需要当前结论时重新跑并按上述口径判定。
