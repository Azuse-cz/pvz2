# assets/art · 美术资产包（每样本一个目录）

```
assets/art/<样本>/
├── textures/                  ← 纹理原件（场景外置引用）
├── metadata/parts_identity.json  ← 部件身份清单（part_id / target_path / 分组）
└── animations/                ← 外置动画（仅场景使用外置库时存在，如 peashooter）
```

- 场景在 `scenes/plant|zombie/<样本>.tscn`，通过 `res://assets/art/<样本>/...` 引用本目录。
- 三种转换模式（tscn_by_anim / anim_tres / auto）随时可用
  `纯净版脚本/tools/transform.py <样本> --out <目录> --mode <模式>` 重新生成，产物按需取用。
