# assets/art · 美术资产与三种转换模式产物

每个样本目录下按转换模式分子目录（同一份源数据的三种组织形式，动画语义完全一致）：

```
assets/art/<样本>/
├── textures/                 ← 纹理原件（所有模式共用，场景外置引用）
├── metadata/parts_identity.json  ← 部件身份清单（part_id / target_path / 分组）
├── tscn_by_anim/             ← 模式1：单场景，动画内嵌（<样本>.tscn 双击即播）
├── anim_tres/                ← 模式2：只有外置动画（.tres + animation_library.tres + animations.json）
└── auto/                     ← 模式3：场景 + 外置动画自动关联（<样本>.tscn 引用本目录动画）
```

- 想直接看动画：开 `tscn_by_anim/<样本>.tscn` 或 `auto/<样本>.tscn`，选中 AnimationPlayer 播放。
- `metadata/parts_identity.json` 是 Parts 按身份控制部件的依据。
- 重新生成：`python 纯净版脚本/tools/transform.py <样本> --out <目标目录> --mode <模式>`。

注意：`scenes/plant|zombie/` 下的游戏 prefab 场景当前处于删除状态（用户操作），
`game/data/*.tres` 引用它们，游戏在恢复前无法运行。
