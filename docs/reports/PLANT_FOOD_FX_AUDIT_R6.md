# PlantFoodUniversal（叶绿素电弧 FX）结构与时间轴审计 · R6 T46（2026-11-29）

> 以**实物资产**为准（`tools/_perf_r6_fx_audit.gd`，headless 运行）。
> 逐轨清单：`docs/reports/PLANT_FOOD_FX_TRACKS_R6.json`（160 条，含 path / type / keys / interp / anim）。

## 1. 场景结构（`res://scenes/effects/plant_food_universal.tscn`）

| 指标 | 实测 |
|---|---|
| 节点总数 | **20**（`Node2D`×3 + `Sprite2D`×16 + `AnimationPlayer`×1） |
| CanvasItem | 19 |
| Sprite2D（绘制部件） | **16** |
| AnimationPlayer | 1（挂在根节点下） |
| 纹理 | **6 张**（`plantfood_pickup_*`：1x1_2 / 74x53 / 124x56 / 166x71 / 171x85 / 121x64） |
| 材质 | **0**（全部默认材质，无 shader） |
| z_index 分布 | -4095…-4080 共 12 档（部件层次）+ 0…3（4 个） |
| 脚本 | `script/effects/plant_food_arc.gd`（挂根节点） |

## 2. 动画

| 动画 | 时长 | 循环 | step | 轨道 |
|---|---|---|---|---|
| `animation` | 0.700 s | **否**（LOOP_NONE） | 0.033（≈30fps） | 80 |
| `animation2` | 0.700 s | 否 | 0.033 | 80 |

**160 轨 = 2 动画 × 16 部件 × 5 属性**。逐轨分类（本 JSON 实测）：

| 属性 | 轨道数 | 每部件关键帧 |
|---|---:|---|
| `:transform`（2D 变换，Godot 4 里是 `TYPE_VALUE`） | 32 | 21 |
| `:modulate` | 32 | 21 |
| `:visible` | 32 | 8 |
| `:texture` | 32 | 4 |
| `:z_index` | 32 | 4 |
| **`TYPE_METHOD`（方法/回调）** | **0** | — |

**关键结论：没有方法轨、没有材质/shader 参数轨、没有音频轨。**
也就是说这个 FX **完全是纯视觉数据**（变换 / 颜色 / 显隐 / 贴图 / 层次），
没有任何必须保留 CPU 事件调度的语义副作用。

## 3. 生命周期（代码审计）

- 创建：`ZombieBase._spawn_carrier_aura()` → `PlantFoodCarrierAura.new()` + `add_child`，
  内嵌一整套 `PlantFoodUniversal` 实例（16 个 Sprite2D + 1 个 AnimationPlayer）；
- 触发：`ZombieFactory` 出生时按 `tuning.plantfood_carrier_chance` 概率
  → `z.set_plantfood_carrier(true)`；
- 播放：FX 子场景里的 AP **autoplay**，持续循环播 `animation` / `animation2`（R5 实测 262 个实例全部在推进）；
- 结束：`set_plantfood_carrier(false)` 或僵尸死亡 → `queue_free()` 整个 aura；
- 跟随之：aura 是僵尸子节点，位置随僵尸；朝向/缩放在僵尸 `Point` 层之外（不随美术镜像）。

## 4. 生产概率现状（**用户本轮已改为 0**）

```
script/data/tuning/tuning_all.gd:102 → "plantfood_carrier_chance": 0
```

- schema 默认值仍是 `0.25`（`tuning_definition.gd:145`），**运行时以 `tuning_all.gd` 的 0 为准**；
- 因此：**正常游戏中不会再出现载体，也就不会再出现这 262 个电弧 AP**；
- R5 的 `262/1000` 是当时 p≈0.25 的一次实际抽样（262 ≈ 1000×0.25 的合理偏差），
  **不是固定生产数量**，R6 起不得再把它当期望值。

## 5. R5 那 11ms 在 R6 还成立吗

**在 K0 核心基准里不成立**（载体数 = 0）。R5 测的是"p=0.25 时的 FX 成本"，
它证明的是**机制**：每个载体一个 16 精灵 + 160 轨 AP 的子场景，≈42µs/帧/实例。
若将来把概率调回非 0，成本会按实例数线性回来。

## 6. T47 / T48 的处置（本轮**未实现**，理由与后续方案）

- **未实现**：离线烘焙（T47）与 `GpuEffectBatch`（T48）。
- **理由（有证据）**：
  1. 生产密度为 **0**（用户改动），烘焙资产的运行时收益为 **0**；
  2. 本轮把可用于实现的预算投给了**对所有单位都生效**的两项（VisualBatch 正式化、ShadowBatch 原型）；
  3. 一旦实现，正确性成本很高（6 张不同尺寸纹理 → 需要 atlas 或多批；`:texture` 轨是离散切换），
     而收益在 p=0 时为 0 —— 属于"用正确性风险换 0 收益"。
- **若将来恢复载体概率**，实现路径已由本次审计固定下来（数据形状与单位动画烘焙同构）：
  1. 16 部件 × 21 帧 × (transform, modulate, visible, texture, z) → 与
     `GpuUnitAnim._anim_image()` 的"每部件每帧写 3–4 个 texel"完全同形，可直接复用该烘焙器；
  2. 6 张纹理按尺寸各建一个 MultiMesh（每批 1 个 draw call），或先离线拼一张 atlas；
  3. 每实例只需要 `anim_time`（无方法轨、无状态机、非循环 → shader 里 `min(f, count-1)` 即可）；
  4. 生命周期沿用 `ZombieRoster` 的 handle+generation 模式。
- 状态：`NOT RUN`（不是 FAIL，也不是"已验证可行"）。
