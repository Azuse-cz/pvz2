#!/usr/bin/env python3
"""Build + stamp + verify a Godot export in two passes.

Pass 1 export -> hash the actual packed .scn target -> write export_scene_sha256
-> pass 2 export -> re-hash and verify -> publish only after all checks pass.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def find_target(project: Path, stem: str, min_bytes: int) -> Path:
    exported = project / '.godot' / 'exported'
    # 必须精确匹配 `<something>-<stem>.scn`：模糊匹配会把 peashooter_bad.scn /
    # peashooter_original.scn 这类测试夹具算进来，再按体积取最大就会盖错哈希。
    candidates = [p for p in exported.rglob('*.scn')
                  if p.is_file()
                  and p.name.endswith(f'-{stem}.scn')
                  and p.stat().st_size >= min_bytes]
    if not candidates:
        raise RuntimeError(f'no exported .scn >= {min_bytes} bytes for {stem}')
    return max(candidates, key=lambda p: p.stat().st_mtime)


def export(godot: Path, project: Path, preset: str, out: Path, log: Path) -> None:
    out.parent.mkdir(parents=True, exist_ok=True)
    cmd = [str(godot), '--headless', '--path', str(project),
           '--export-release', preset, str(out)]
    proc = subprocess.run(cmd, capture_output=True, text=True, encoding='utf-8', errors='replace')
    log.write_text((proc.stdout or '') + '\n----- stderr -----\n' + (proc.stderr or ''),
                   encoding='utf-8')
    if proc.returncode != 0 or not out.is_file():
        raise RuntimeError(f'export failed (rc={proc.returncode}): {log}')


def load_manifest(path: Path) -> dict:
    data = json.loads(path.read_text(encoding='utf-8-sig'))
    if not isinstance(data, dict):
        raise RuntimeError('manifest is not an object')
    return data


def validate_source(manifest: dict, art: Path) -> None:
    expected = str(manifest.get('scene_sha256', ''))
    if len(expected) != 64 or any(c not in '0123456789abcdefABCDEF' for c in expected):
        raise RuntimeError('manifest scene_sha256 missing/invalid')
    if not art.is_file():
        raise RuntimeError(f'Art scene missing: {art}')
    actual = sha256(art)
    if actual != expected:
        raise RuntimeError(f'source scene hash mismatch: {actual} != {expected}')


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--project', required=True)
    ap.add_argument('--godot', required=True)
    ap.add_argument('--preset', default='Windows Desktop')
    ap.add_argument('--output', required=True, help='final EXE path')
    ap.add_argument('--staging', required=True, help='staging directory')
    ap.add_argument('--manifest', required=True)
    ap.add_argument('--art', required=True)
    ap.add_argument('--scene-stem', default='peashooter')
    ap.add_argument('--min-bytes', type=int, default=10000)
    args = ap.parse_args()

    project = Path(args.project).resolve()
    godot = Path(args.godot).resolve()
    manifest_path = Path(args.manifest).resolve()
    art = Path(args.art).resolve()
    output = Path(args.output).resolve()
    staging = Path(args.staging).resolve()
    if not godot.is_file():
        print(f'FAIL: godot not found: {godot}', file=sys.stderr)
        return 1
    if not (project / 'export_presets.cfg').is_file():
        print('FAIL: export_presets.cfg missing', file=sys.stderr)
        return 1
    manifest = load_manifest(manifest_path)
    validate_source(manifest, art)

    staging.mkdir(parents=True, exist_ok=True)
    original = manifest_path.read_bytes()
    built = staging / 'build2.exe'
    try:
        export(godot, project, args.preset, staging / 'build1.exe', staging / 'pass1.log')
        target1 = find_target(project, args.scene_stem, args.min_bytes)
        hash1 = sha256(target1)
        manifest['export_scene_sha256'] = hash1
        tmp = manifest_path.with_suffix(manifest_path.suffix + '.tmp')
        tmp.write_bytes((json.dumps(manifest, ensure_ascii=False, indent=2) + '\n').encode('utf-8'))
        os.replace(tmp, manifest_path)

        export(godot, project, args.preset, built, staging / 'pass2.log')
        target2 = find_target(project, args.scene_stem, args.min_bytes)
        hash2 = sha256(target2)
        if hash2 != manifest['export_scene_sha256']:
            raise RuntimeError(f'final scene hash mismatch: {hash2} != {manifest["export_scene_sha256"]}')

        output.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(built, output)
        record = {
            'project': str(project), 'godot': str(godot), 'preset': args.preset,
            'output': str(output), 'exe_sha256': sha256(output),
            'scene_file_sha256': manifest.get('scene_sha256'),
            'export_scene_sha256': manifest.get('export_scene_sha256'),
            'manifest_sha256': sha256(manifest_path),
            'target': str(target2),
            'time': time.strftime('%Y-%m-%dT%H:%M:%S%z'),
        }
        (output.with_suffix(output.suffix + '.build.json')).write_text(
            json.dumps(record, ensure_ascii=False, indent=2), encoding='utf-8')
        print('BUILD_OK')
        print(json.dumps(record, ensure_ascii=False, indent=2))
        return 0
    except Exception as exc:
        manifest_path.write_bytes(original)
        print(f'BUILD_FAILED: {exc}', file=sys.stderr)
        return 1
    finally:
        # Keep logs; remove intermediate EXEs so they cannot be mistaken for releases.
        for name in ('build1.exe', 'build2.exe'):
            p = staging / name
            if p.exists():
                p.unlink()


if __name__ == '__main__':
    raise SystemExit(main())

