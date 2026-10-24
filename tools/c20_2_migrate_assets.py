"""C20.2 资产目录迁移：把四个美术样本的文件集中到 assets/art/<样本>/。

目标结构（每个样本）：
    assets/art/<sample>/<sample>.tscn          场景（pea/zombie 是带组件的 prefab）
    assets/art/<sample>/textures/*.png         纹理（含 .import）
    assets/art/<sample>/metadata/parts_identity.json
    assets/art/<sample>/animations/            （外置模式产物位置，预留）

同时改写所有引用方：场景内纹理路径与 manifest_path、game/data/*.tres、测试、工具、钩子、配置。
用 git mv 保留历史。幂等性：已迁移则跳过。
"""
import json
import subprocess
from pathlib import Path

PROJ = Path(r"D:/godot/工程/pvz2同人")

SAMPLES = {
    "peashooter": {
        "scene": "scenes/plant/peashooter.tscn",
        "tex": "assets/texture/plant/peashooter",
        "kind": "prefab",
    },
    "zombie_tutorial": {
        "scene": "scenes/zombie/zombie_tutorial.tscn",
        "tex": "assets/texture/zombie/zombie_tutorial",
        "kind": "prefab",
    },
    "tutorial_gargantuar": {
        "scene": "scenes/zombie/tutorial_gargantuar.tscn",
        "tex": "assets/texture/zombie/tutorial_gargantuar",
        "kind": "art",
    },
    "bloomerang": {
        "scene": "scenes/plant/bloomerang.tscn",
        "tex": "assets/texture/plant/bloomerang",
        "kind": "art",
    },
}


def git(*args):
    r = subprocess.run(["git", *args], cwd=PROJ, capture_output=True, text=True,
                       encoding="utf-8", errors="replace")
    if r.returncode != 0:
        print(r.stdout, r.stderr)
        raise SystemExit(f"git {' '.join(args)} 失败")
    return r.stdout


def migrate_one(name: str, info: dict) -> list[str]:
    log = []
    root = PROJ / "assets" / "art" / name
    scene_old = PROJ / info["scene"]
    scene_new = root / f"{name}.tscn"
    tex_old = PROJ / info["tex"]
    tex_new = root / "textures"
    man_old = PROJ / "scenes" / "art" / f"{name}.parts_identity.json"
    man_new = root / "metadata" / "parts_identity.json"

    if scene_new.is_file():
        log.append("已迁移，跳过")
        return log

    # 1) 纹理（git mv，连同 .import）
    tex_new.mkdir(parents=True, exist_ok=True)
    moved = 0
    for f in sorted(tex_old.iterdir()):
        rel_src = f.relative_to(PROJ).as_posix()
        rel_dst = (tex_new / f.name).relative_to(PROJ).as_posix()
        git("mv", rel_src, rel_dst)
        moved += 1
    log.append(f"textures: 移动 {moved} 个文件")

    # 2) 清单
    man_new.parent.mkdir(parents=True, exist_ok=True)
    git("mv", man_old.relative_to(PROJ).as_posix(), man_new.relative_to(PROJ).as_posix())
    log.append("metadata/parts_identity.json")

    # 3) 场景
    git("mv", scene_old.relative_to(PROJ).as_posix(), scene_new.relative_to(PROJ).as_posix())
    log.append(f"{scene_new.name}")

    # 4) 改写场景内部引用
    old_tex_res = f"res://{info['tex']}/"
    new_tex_res = f"res://assets/art/{name}/textures/"
    old_man_res = f"res://scenes/art/{name}.parts_identity.json"
    new_man_res = f"res://assets/art/{name}/metadata/parts_identity.json"
    t = scene_new.read_text(encoding="utf-8")
    n_tex = t.count(old_tex_res)
    t = t.replace(old_tex_res, new_tex_res)
    t = t.replace(old_man_res, new_man_res)
    scene_new.write_text(t, encoding="utf-8")
    log.append(f"场景内纹理引用改写 {n_tex} 处")

    # 5) 老场景所在目录若空则清掉（用 git 处理不了空目录，留给 git 自动忽略）
    return log


def main():
    # 前置检查：工作区必须干净
    st = subprocess.run(["git", "status", "--porcelain"], cwd=PROJ,
                        capture_output=True, text=True)
    dirt = [l for l in st.stdout.splitlines()
            if not l.endswith("c20_2_migrate_assets.py")
            and "assets/art/" not in l]   # 本迁移自己造成的 staged 改动不算脏
    if dirt:
        raise SystemExit("工作区不干净，先处理未提交改动：\n" + "\n".join(dirt))
    head = subprocess.run(["git", "log", "--oneline", "-1"], cwd=PROJ,
                          capture_output=True, text=True).stdout.strip()
    print("基线:", head)

    all_logs = {}
    for name, info in SAMPLES.items():
        all_logs[name] = migrate_one(name, info)
        print(f"[{name}]")
        for line in all_logs[name]:
            print("   ", line)
    (PROJ / "assets" / "art" / "migration_log.json").write_text(
        json.dumps(all_logs, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print("迁移完成（引用方改写由 update_references.py 负责）")


if __name__ == "__main__":
    main()
