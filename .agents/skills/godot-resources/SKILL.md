---
name: godot-resources
description: Use when working with Godot Scene/Resource assets in this project — .tscn/.tres edits, PackedScene instantiate/load vs preload, UID and import-cache issues, shared resources vs per-instance state, ResourceSaver normalization, or "resource fails to parse / duplicates shared state / UID lost". Do not use for GPU animation algorithms (use gpu-animation) or full performance analysis (use performance-profiling).
---

# Godot 资源与场景（本项目）

## 触发

改 `.tscn` / `.tres`、`load`/`preload`、`PackedScene` 实例化、共享资源被改坏、UID 丢失、
`unique_id` 规范化、导入缓存异常、"资源解析失败"。

## 边界

- 负责：场景/资源的结构、引用图、加载时机、共享 vs 实例、UID、保存与验证。
- 不负责：GPU 逐帧数据与烘焙契约（→ `gpu-animation`）、玩法数值（→ `data-architecture`）。

## 本项目的硬约定（先确认，再动手）

1. **转换器产物即资产**：`scenes/character/**`、`assets/anim/**` 由仓库外转换器生成，
   无法从源重建。不批量重命名、不改节点层级/动画名/轨道顺序。
2. **对预制体的引用用 `load()`**，不用 `preload()`（避免循环引用）。
3. **场景继承覆写子节点属性时不要写 `index`**，按 `name` 匹配；写了错的 `index` 会多出同名节点。
4. **手改 `.tscn` / `.tres` 后必须规范化**：跑一次 `load()` + `ResourceSaver.save()`
   （补 `unique_id`；会丢 `uid`，需要手工把 `[gd_scene format=3 uid="..."]` 补回）。
5. **共享资源 = 共享可变状态**：`PackedScene` 里的 `sub_resource`（如 `CollisionShape2D.shape`）
   被所有实例共用；改它必须 `new` 一份（见 `AttackComponent.apply_reach_shape`）。
6. **子资源/贴图引用**：`AtlasTexture` / `Texture2D` 的 region 尺寸是美术量出来的，
   不从文件名推；`gpu/` 与 `gpu_xml/` 的图集不可互换。
7. **缓存不是资源**：`GpuUnitAnim._shared`、`ObjectPool` 里的实例都是运行时对象，
   生命周期与场景不同，不能当"资源"保存或复用。

## 步骤

1. 先 `git status --short`，确认改动是否撞到别人的在途修改；`.tscn` 冲突极难合并。
2. 查引用图再动手：`grep` 资源路径 / `uid://` 在 `scenes/`、`script/`、`tests/` 里的使用处。
3. 改完做最小验证：
   - `load()` 成功（返回非 null）；
   - 打开对应 `tests/*_test.tscn` 跑一次，看是否有 `Parse Error` / `Failed loading resource`；
   - 涉及角色美术时跑 `stage`。
4. 保存后确认 `uid` / `unique_id` / 缩进 / 属性顺序没有被编辑器顺手改乱；
   diff 只应包含本次意图内的行。
5. 若资源解析失败：先看**第一个**报错文件（后续错误通常是连带），再判断是"半成品产物"
   还是"真实内容损坏"，不要用重新保存来掩盖。

## 输入与证据

- 改动文件路径 + 引用它的地方（谁 `load` 它）。
- 改动前后 `load()` 结果、测试输出的首条 `Parse Error` 行。
- 涉及的 UID 变化（若发生）。

## 输出

- 改了什么、为什么、影响哪些引用方。
- 是否触碰转换器产物（触碰则说明理由与回退方式）。
- 验证命令、退出码、关键输出行。

## 停止条件

- 需要改动转换器产物结构但没有源工程 → 停，报 `BLOCKED`，不要手改。
- 解析错误原因未定位到具体文件/行 → 停，不要用"重新导入/重新保存"试运气。
- 会丢 `uid` 且无法确认谁在引用 → 停，先列引用清单。
