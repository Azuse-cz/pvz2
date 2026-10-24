"""C20.2 引用方改写：把旧路径统一替换为新资产目录路径。"""
from pathlib import Path

PROJ = Path(r"D:/godot/工程/pvz2同人")

REPL = [
    # 场景
    ("res://assets/art/peashooter/peashooter.tscn", "res://assets/art/peashooter/peashooter.tscn"),
    ("res://assets/art/zombie_tutorial/zombie_tutorial.tscn", "res://assets/art/zombie_tutorial/zombie_tutorial.tscn"),
    ("res://assets/art/tutorial_gargantuar/tutorial_gargantuar.tscn", "res://assets/art/tutorial_gargantuar/tutorial_gargantuar.tscn"),
    ("res://assets/art/bloomerang/bloomerang.tscn", "res://assets/art/bloomerang/bloomerang.tscn"),
    # 清单
    ("res://assets/art/peashooter/metadata/parts_identity.json",
     "res://assets/art/peashooter/metadata/parts_identity.json"),
    ("res://assets/art/zombie_tutorial/metadata/parts_identity.json",
     "res://assets/art/zombie_tutorial/metadata/parts_identity.json"),
    ("res://assets/art/tutorial_gargantuar/metadata/parts_identity.json",
     "res://assets/art/tutorial_gargantuar/metadata/parts_identity.json"),
    ("res://assets/art/bloomerang/metadata/parts_identity.json",
     "res://assets/art/bloomerang/metadata/parts_identity.json"),
    # 纹理目录
    ("res://assets/art/peashooter/textures/", "res://assets/art/peashooter/textures/"),
    ("res://assets/art/zombie_tutorial/textures/", "res://assets/art/zombie_tutorial/textures/"),
    ("res://assets/art/tutorial_gargantuar/textures/", "res://assets/art/tutorial_gargantuar/textures/"),
    ("res://assets/art/bloomerang/textures/", "res://assets/art/bloomerang/textures/"),
]

# 文件系统路径（python 工具用相对路径）
FS_REPL = [
    ("scenes/plant/peashooter.tscn", "assets/art/peashooter/peashooter.tscn"),
    ("scenes/zombie/zombie_tutorial.tscn", "assets/art/zombie_tutorial/zombie_tutorial.tscn"),
    ("scenes/zombie/tutorial_gargantuar.tscn", "assets/art/tutorial_gargantuar/tutorial_gargantuar.tscn"),
    ("scenes/plant/bloomerang.tscn", "assets/art/bloomerang/bloomerang.tscn"),
    ("scenes/art/peashooter.parts_identity.json", "assets/art/peashooter/metadata/parts_identity.json"),
    ("scenes/art/zombie_tutorial.parts_identity.json", "assets/art/zombie_tutorial/metadata/parts_identity.json"),
    ("scenes/art/tutorial_gargantuar.parts_identity.json", "assets/art/tutorial_gargantuar/metadata/parts_identity.json"),
    ("scenes/art/bloomerang.parts_identity.json", "assets/art/bloomerang/metadata/parts_identity.json"),
]

TARGETS = [
    "game/data/plants/peashooter.tres",
    "game/data/zombies/zombie_basic.tres",
    "game/data/zombies/zombie_cone.tres",
    "game/components/parts_component.gd",
    "tests/direct_architecture_test.gd",
    "tests/identity_contract_test.gd",
    "tests/visibility_channel_test.gd",
    "tests/visibility_state_test.gd",
    "tests/track_audit_test.gd",
    "tests/single_scene_audit.gd",
    "tests/c15_third_sample_test.gd",
    "tests/c19_fourth_sample_test.gd",
    "tools/restamp_scene_hash.py",
    "tools/check_sample.py",
    "tools/transform.py",
    ".githooks/pre-commit",
    "纯净版脚本/v0_8/formal_samples.json",
]


def main():
    changed = []
    for rel in TARGETS:
        p = PROJ / rel
        if not p.is_file():
            print("跳过（不存在）:", rel)
            continue
        t = p.read_text(encoding="utf-8", errors="replace")
        orig = t
        for old, new in REPL:
            t = t.replace(old, new)
        for old, new in FS_REPL:
            t = t.replace(old, new)
        if t != orig:
            p.write_text(t, encoding="utf-8")
            changed.append(rel)
    print("已改写:")
    for c in changed:
        print("  ", c)


if __name__ == "__main__":
    main()
