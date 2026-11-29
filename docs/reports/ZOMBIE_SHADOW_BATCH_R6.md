# Zombie ShadowBatch 原型 · R6 T49（2026-11-29）

## 1. 起点（审计）

- 阴影**不是**组件生成的：僵尸美术树里自带一个 `Shadow` 节点（`Sprite2D`），
  `VisualComponent._setup_shadow()` 只做两件事：`z_as_relative = false`、`z_index = -4090`。
- 所以 1000 僵尸 = **1000 个独立的 Shadow CanvasItem**，全部交给引擎逐项提交。
- 阴影同属表现层：不参与碰撞、受击、索敌、移动、死亡。

## 2. 原型（`script/art/zombie_shadow_batch.gd`，默认关闭）

- 按**纹理**分组，每组一个 `MultiMeshInstance2D`（`z_as_relative=false`，`z_index=SHADOW_Z`，与原来一致）；
- 每单位 = 一个实例：注册时抓一次 `offset = shadow.global_position - host.global_position`、
  `scale = shadow.global_scale`、`modulate`；原 `Shadow` 精灵 `visible=false`（**节点保留**，美术树契约不变）；
- 每 tick `sync()` 只写 transform（`host.global_position + offset`），modulate 不变就不写 custom；
- 槽位 swap-remove + generation（`(gen<<24)|idx`），旧句柄不会写到新住户；
- 注册时机有个坑：`_on_bind` 发生在 `add_child`，那时 `host.ctx` 还没注入 →
  真正的注册在**第一次 `tick()`**（`_ensure_shadow_batch()`），失败就下个 tick 再试；
- 关闭时（`ZombieShadowBatch.enabled=false`）只多一次 bool 读。

## 3. A/B（`tools/_perf_r6_shadow.tscn`，真实渲染循环，3 轮）

| 负载 | M0 原路径 | M2 ShadowBatch | M6 阴影全关（上限） |
|---|---:|---:|---:|
| 100 僵尸屏内 + 45 植物（帧时间 avg） | 3.60 ms | 3.14 ms | 3.32 ms |
| 1000 僵尸屏外排队（帧时间 avg） | 391.78 ms | 387.55 ms | 392.76 ms |

**计数（同一场景，实测）**：CanvasItem **304 → 160**（−144，等于 145 个阴影精灵换成 1 个 MultiMesh），
draw call **137 → 137（不变）**，节点 +1。

## 4. 判定：`NO-GO`

- CanvasItem 减少 47% 是**真实的**，但 **draw call 一个没少** —— Godot 的 2D 渲染器本来就把这些小精灵
  合进了同一批；减少节点数不改变提交批次。
- 帧时间：M2 3.14 vs M0 3.60，但**对照组 M6（阴影全关）是 3.32，比 M2 还慢** ——
  说明这一档的差异全在测量噪声里（M0 自身 3.24–4.28，极差 32%）。
- 1000 档同样是噪声（391.78 vs 387.55 vs 392.76）。
- 早期一次运行里 M6 比 M0 快 1.5ms，本轮重复后**不成立**（同一份代码，M6 = 3.23 vs 3.32）。
  这条按"不可复现"处理，不作为阴影成本的证据。
- **保留代码、默认关闭**。若将来出现"阴影精灵数进一步上升、或改用不同纹理/shader"的场景，可重开。

## 5. 与 WOC 的差异说明

WOC 的 `TowerDefenseShadow+FrameBatch` 是"一帧一批算完几何"，本项目的意义不在同一处：
我们已经是 GPU 直接画精灵，真正的成本在**填充率**（大张半透明贴图）而不是节点数 —— 这点由
"阴影全关也不变快"直接证实。
