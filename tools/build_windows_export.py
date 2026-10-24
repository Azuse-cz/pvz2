#!/usr/bin/env python3
"""Unified Windows x86_64 export for Peashooter + Zombie.

Reuses the two-pass / staging / verify helpers from build_peashooter_export.py.
Usage:
  python tools/build_windows_export.py --project ... --godot ... \
    --output build\pvz.exe --staging build\.staging \
    --sample name=peashooter --sample name=zombie_tutorial
"""
from __future__ import annotations

import argparse
import json
import os
import shutil
import time
from pathlib import Path

from build_peashooter_export import export, find_target, load_manifest, sha256, validate_source




def packaged_manifests_present(exe: Path, names: list[str]) -> tuple[bool, str]:
    data = exe.read_bytes()
    for name in names:
        if name.encode('utf-8') not in data:
            return False, f'manifest name not found in EXE: {name}'
    for field in (b'"scene_sha256"', b'"export_scene_sha256"'):
        if field not in data:
            return False, f'manifest field not found in EXE: {field!r}'
    return True, ''


def sample_arg(text: str) -> dict:
    # name:art:manifest:stem
    parts = text.split(':')
    if len(parts) != 4:
        raise argparse.ArgumentTypeError('sample must be name:art:manifest:stem')
    name, art, manifest, stem = parts
    return {'name': name, 'art': art, 'manifest': manifest, 'stem': stem}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--project', required=True)
    ap.add_argument('--godot', required=True)
    ap.add_argument('--preset', default='Windows Desktop')
    ap.add_argument('--output', required=True)
    ap.add_argument('--staging', required=True)
    ap.add_argument('--sample', action='append', type=sample_arg, required=True)
    ap.add_argument('--min-bytes', type=int, default=10000)
    ap.add_argument('--restamp', action='store_true',
                    help='allow overwriting a stale export_scene_sha256')
    args = ap.parse_args()

    project = Path(args.project).resolve()
    godot = Path(args.godot).resolve()
    output = Path(args.output).resolve()
    staging = Path(args.staging).resolve()
    if not godot.is_file():
        print('FAIL: godot not found')
        return 1
    if not (project / 'export_presets.cfg').is_file():
        print('FAIL: export_presets.cfg missing')
        return 1

    samples = []
    for raw in args.sample:
        art = (project / raw['art']).resolve()
        manifest = (project / raw['manifest']).resolve()
        try:
            data = load_manifest(manifest)
            validate_source(data, art)
        except Exception as exc:
            print(f'FAIL: {raw["name"]}: {exc}')
            return 1
        samples.append({'name': raw['name'], 'art': art, 'manifest': manifest,
                        'stem': raw['stem'], 'data': data,
                        'original': manifest.read_bytes()})
    names = [s['name'] for s in samples]
    if len(set(names)) != len(names):
        print('FAIL: duplicate sample names')
        return 1

    staging.mkdir(parents=True, exist_ok=True)
    try:
        export(godot, project, args.preset, staging / 'pass1.exe', staging / 'pass1.log')
        hashes = {}
        for s in samples:
            target = find_target(project, s['stem'], args.min_bytes)
            h = sha256(target)
            old = str(s['data'].get('export_scene_sha256', ''))
            if old and old != h and not args.restamp:
                raise RuntimeError(f'{s["name"]}: stale export_scene_sha256 {old} != {h}; use --restamp only for an intentional scene change')
            s['data']['export_scene_sha256'] = h
            s['manifest'].write_text(json.dumps(s['data'], ensure_ascii=False, indent=2) + '\n',
                                     encoding='utf-8')
            hashes[s['name']] = h

        export(godot, project, args.preset, staging / 'pass2.exe', staging / 'pass2.log')
        final = {}
        for s in samples:
            target = find_target(project, s['stem'], args.min_bytes)
            h = sha256(target)
            if h != s['data']['export_scene_sha256']:
                raise RuntimeError(f'{s["name"]}: final scene hash mismatch {h} != {s["data"]["export_scene_sha256"]}')
            final[s['name']] = {'target': str(target), 'export_scene_sha256': h,
                                'manifest_sha256': sha256(s['manifest']),
                                'scene_sha256': s['data'].get('scene_sha256')}

        ok, why = packaged_manifests_present(staging / 'pass2.exe',
                                             [s['manifest'].name for s in samples])
        if not ok:
            raise RuntimeError(why)
        output.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(staging / 'pass2.exe', output)
        record = {
            'project': str(project), 'godot': str(godot), 'preset': args.preset,
            'output': str(output), 'exe_sha256': sha256(output), 'samples': final,
            'time': time.strftime('%Y-%m-%dT%H:%M:%S%z'),
        }
        (output.with_suffix(output.suffix + '.build.json')).write_text(
            json.dumps(record, ensure_ascii=False, indent=2), encoding='utf-8')
        print('BUILD_OK')
        print(json.dumps(record, ensure_ascii=False, indent=2))
        return 0
    except Exception as exc:
        for s in samples:
            s['manifest'].write_bytes(s['original'])
        print(f'BUILD_FAILED: {exc}')
        return 1
    finally:
        for name in ('pass1.exe', 'pass2.exe'):
            p = staging / name
            if p.exists():
                p.unlink()


if __name__ == '__main__':
    raise SystemExit(main())
