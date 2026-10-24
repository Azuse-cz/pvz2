#!/usr/bin/env python3
"""把清单里的 scene_sha256 重新对齐到场景实际字节。

用途：场景确实需要改动（例如转换器重新生成、或编辑器保存后）时，
用这条命令一次性把清单哈希同步掉，而不是手工改数字。

    python tools/restamp_scene_hash.py            # 只报告差异
    python tools/restamp_scene_hash.py --apply    # 写入

注意：如果场景是被 Godot 编辑器"播放动画后保存"污染的（z_index/transform 被烘焙成
当前帧、part_enabled 行消失），**不要**用本工具掩盖，应该 `git checkout --` 恢复。
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path

PAIRS = [
    ("assets/art/peashooter/peashooter.tscn", "assets/art/peashooter/metadata/parts_identity.json"),
    ("assets/art/zombie_tutorial/zombie_tutorial.tscn", "assets/art/zombie_tutorial/metadata/parts_identity.json"),
    ("assets/art/tutorial_gargantuar/tutorial_gargantuar.tscn", "assets/art/tutorial_gargantuar/metadata/parts_identity.json"),
    ("assets/art/bloomerang/bloomerang.tscn", "assets/art/bloomerang/metadata/parts_identity.json"),
]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--apply", action="store_true")
    args = ap.parse_args()
    root = Path(__file__).resolve().parent.parent
    dirty = 0
    for scene_rel, man_rel in PAIRS:
        scene = root / scene_rel
        man = root / man_rel
        if not scene.is_file() or not man.is_file():
            print(f"SKIP  {scene_rel}（文件缺失）")
            continue
        h = hashlib.sha256(scene.read_bytes()).hexdigest()
        data = json.loads(man.read_text(encoding="utf-8-sig"))
        old = data.get("scene_sha256")
        if old == h:
            print(f"OK    {scene_rel}")
            continue
        dirty += 1
        print(f"DIFF  {scene_rel}\n      清单 {str(old)[:16]}  != 实际 {h[:16]}")
        if args.apply:
            data["scene_sha256"] = h
            man.write_bytes(
                (json.dumps(data, ensure_ascii=False, indent=2) + "\n").encode("utf-8"))
            print("      已写入")
    if dirty and not args.apply:
        print(f"\n{dirty} 个清单待更新；加 --apply 写入。")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
