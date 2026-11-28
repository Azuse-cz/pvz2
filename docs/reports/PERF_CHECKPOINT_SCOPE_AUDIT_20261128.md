# 性能检查点提交范围审计（2026-11-28）

> 对象：`b443042a3d3720895df9a0562b362a20a858d585`（`减少每帧重复计算`），parent
> `cf399fdc85249a96b81b716d60897c73b19fe90a`，29 files changed，+2453 / −62。
> 目的：给性能回退检查点列出"回退必需 / 附带资产 / 私有记忆"的边界，并记录本轮所有 Git 写操作。
> 本轮审计只读文件与 `git show --numstat`；没有修改任何生产代码。

---

## 1. 结论摘要

| 类别 | 文件数 | 回退 `b443042` 是否必需 | 处置 |
|---|---:|---|---|
| A 性能生产代码 | 5 | **必需** | 保留 |
| B 性能探针 / 工具 | 13 | 需要（复现与闸门） | 保留 |
| C 性能证据报告 | 3 | 需要（结论依据） | 保留 |
| D 项目级规则 / 记忆导航 | 4 | 不需要，但有效 | 保留 |
| E `design-path` Skill + 分类报告 | 2 | 不需要，额外能力 | 保留 |
| F 环境记忆收尾报告 | 1 | 不需要，历史收尾 | 保留 |
| G Agent 事件日志 | 1 | 不需要，仓库共享日志 | 保留（见 §3） |

**没有删除或取消跟踪任何文件。** 只有"性能回退必需"这一列区分必需性，与"是否该留在仓库"无关。

---

## 2. 逐文件分类

### A. 性能生产代码（5 个，回退必需）

| 文件 | 增删 | 内容 |
|---|---:|---|
| `script/art/gpu_unit_anim.gd` | +32 / −3 | 第一轮 T03 `UnitRef.mm` 缓存 + 第二轮 T10 `ground_packed` |
| `script/components/buff_component.gd` | +21 / −7 | 第二轮 T16-EXP：空表快路，去掉 lambda + `values()` 分配 |
| `script/components/move_component.gd` | +33 / −8 | 第一轮 T06 tuning 缓存 + 第二轮 T12 `_vis()` 生命周期缓存 |
| `script/components/visual_component.gd` | +45 / −8 | 第一轮 T05 fallback 缓存 + 第二轮 T10 `_sa_ground` 改 packed |
| `script/framework/entity_base.gd` | +6 / −1 | 第二轮 T15：组件分发去掉每帧 `is_instance_valid` |

这 5 个文件就是 1000 档 `42.414 → 36.984 ms/tick（−12.8%）` 的全部生产改动。
**检查点 `checkpoint/perf-pre-dispatch-b443042` 的价值即"回退到这批改动完成后的状态"**。

### B. 性能探针 / 工具（13 个）

| 文件 | 增删 | 用途 |
|---|---:|---|
| `tools/_perf_bench.gd` | +163 | 四档压测、`PERF_ONLY_N` 单档、`_push_cost` |
| `tools/_perf_buffer_probe.gd/.uid/.tscn` | +376 / +1 / +6 | `MultiMesh.buffer` 整槽写入对照（结论 `NOT_WORTH_DOING`） |
| `tools/_perf_gpu_invariant.gd/.uid/.tscn` | +318 / +1 / +6 | GPU 槽位/位置不变量 + `bypass` 释放场景 |
| `tools/_perf_ground_check.gd/.uid/.tscn` | +62 / +1 / +6 | T10 的 5425 样本逐项等价性 |
| `tools/_perf_t16_probe.gd/.uid/.tscn` | +86 / +1 / +6 | T11 / T14 / T16 调用成本计价 |

它们不是运行时代码，但**性能结论的可复现性依赖它们**，删除会让本轮数字失去复现路径。

### C. 性能证据报告（3 个）

- `docs/reports/PERF_TASKPACK_BASELINE_AUDIT_20261127.md`（+74）
- `docs/reports/PERF_TASKPACK_ROUND1_20261128.md`（+309）
- `docs/reports/PERF_TASKPACK_ROUND2_20261128.md`（+391）

### D. 项目级规则 / 记忆导航（4 个）

| 文件 | 增删 | 说明 |
|---|---:|---|
| `AGENTS.md` | +86 / −14 | 硬规则、任务协议、Skill 路由、记忆读写协议 |
| `docs/AI_MEMORY.md` | +23 / −4 | 事实权威矩阵 |
| `docs/AI_SKILL_INTEGRATION.md` | +23 / −11 | Skill 清单与五状态字段定义 |
| `docs/PROJECT_STATE.md` | +54 / −1 | 性能状态记录 |

### E. 同提交新增的额外能力（2 个）

- `.agents/skills/design-path/SKILL.md`（+133）：责任归属分类 Skill。
- `docs/reports/DESIGN_PATH_SKILL_CLASSIFICATION_OWNERSHIP_20261128.md`（+115）：其分类报告。

判定：**同提交额外内容 / 非性能基线必需**。文件本身完整（YAML front matter + 正文），
未发现损坏或与 `AGENTS.md` 冲突，按包规则保留，不修改。

### F. 环境记忆收尾报告（1 个）

- `docs/reports/ENVIRONMENT_MEMORY_DOCS_CLOSEOUT_20261127.md`（+15 / −5）：上一轮文档收尾的修订。

### G. Agent 事件日志（1 个）

- `.workbuddy/memory/2026-11-28.md`（+60）

---

## 3. `.workbuddy/memory` 跟踪判定

### 证据

| 项 | 实测 |
|---|---|
| `git ls-files .workbuddy` | `.workbuddy/memory/2026-11-27.md`、`2026-11-28.md`、`.workbuddy/memory/README.md` |
| `.gitignore` | **没有** `.workbuddy` 任何规则；只忽略 `.godot/`、`build/`、`*.exe`、`*.pck` 等 |
| `.workbuddy/memory/README.md` | 明确写"本目录存放按日期的事件日志"，并规定写入约定、命名、与权威文档的关系 |
| `AGENTS.md` §C 更新触发器 | 明确列"当天发生过的事件 → `.workbuddy/memory/YYYY-MM-DD.md`" |
| `docs/AI_MEMORY.md` §2 / §5 | 同样把该目录定义为事件日志，并说明它不是当前状态权威 |

### 判定

该目录是**仓库明文约定的共享事件日志**（README + 硬规则 + 记忆地图三处一致），
不是本地私有 Agent 状态。`2026-11-27.md` 与 `README.md` 在更早的提交中已跟踪，进一步证明这是既有约定。

### 处置

**不执行 `git rm --cached`，不新增 `.gitignore` 规则。** 保持 `b443042` 中的跟踪状态。
理由：取消跟踪会破坏 `AGENTS.md` 规定的"事件日志随仓库共享"约定，并使 `README.md` 失去同目录文件。

---

## 4. 未处理项

| 项 | 原因 |
|---|---|
| `tools/_perf_*` 探针文件常驻仓库 | 属包内明确定位（复现性能结论）；是否收敛成正式工具链不在本轮授权 |
| `design-path` Skill 是否纳入正式路由 | `AGENTS.md` 已列该 Skill；路由细节不在本轮范围 |
| 工作区中 4 个未提交修改 | 用户已有改动，见 §5，**原样保留** |

---

## 5. 本轮 Git 写操作记录

| 操作 | 目标 | 结果 |
|---|---|---|
| `git branch checkpoint/perf-pre-dispatch-b443042 b443042…` | 本地分支 | 创建成功，SHA `b443042…` |
| `git tag -a perf-pre-dispatch-b443042 b443042… -m "Performance baseline before dispatch refactor"` | 本地 annotated tag | 创建成功，tag 对象 `67732493f3729eac59a0162f8e613df54a2da6b5` |
| `git push -u origin checkpoint/perf-pre-dispatch-b443042` | 远程分支 | 退出码 0，远端 SHA `b443042…` |
| `git push origin refs/tags/perf-pre-dispatch-b443042` | 远程 tag | 退出码 0，peeled SHA `b443042…` |
| `git commit`（仅 `docs/PROJECT_STATE.md` + 本报告） | 本地 main | 见 §6 |
| `git push origin main` | 远程 main | 见 §6 |

**未执行**：`reset` / `clean` / `rebase` / `push --force` / `git add -A` / 删除任何分支或 tag /
切换 `main` / 改动工作区中的用户未提交文件。

启动时工作区已存在的 4 个未提交修改（`.agents/skills/test/SKILL.md`、`AGENTS.md`、
`docs/reports/DESIGN_PATH_SKILL_CLASSIFICATION_OWNERSHIP_20261128.md`、`docs/接手文档.md`）
未暂存、未修改，保持原样。

---

## 6. 后续文档提交

见 `docs/PROJECT_STATE.md` §5.2 与本次修复提交。提交只包含：

- `docs/PROJECT_STATE.md`（性能事实收敛）
- `docs/reports/PERF_CHECKPOINT_SCOPE_AUDIT_20261128.md`（本文件）

提交信息：`docs: reconcile performance checkpoint state`。
