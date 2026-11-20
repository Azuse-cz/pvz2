# -*- coding: utf-8 -*-
"""音效响度审计 / 增益建议（只读，不改任何文件）。

用途：音源来自不同地方时，峰值和 RMS 差异会让"所有音效听起来不统一"。
本脚本测每个音频的峰值 / RMS，按统一目标算出应该写进数据表的 `volume_db`。

规则：
  - 目标 RMS = TARGET_RMS_DB（默认 -24 dBFS，短音效的常用值）；
  - 峰值上限 = PEAK_CEILING_DB（默认 -1 dBFS，留 1 dB 余量防削波）；
  - 建议增益 = min(目标 - 当前RMS, 峰值上限 - 当前峰值)；
  - OGG/MP3 需要 ffmpeg 解码，本机没有就跳过并提示（WAV 用标准库直接读）。

用法：
  python tools/audit_audio_loudness.py
把输出的 `volume_db` 抄进 `script/data/audio/sfx_all.gd` 的 SFX_ROWS 对应行即可。
"""
import array
import glob
import math
import os
import wave

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
AUDIO_DIR = os.path.join(ROOT, "assets", "audios")
TARGET_RMS_DB = -24.0
PEAK_CEILING_DB = -1.0


def db(v, full=32768.0):
    return 20.0 * math.log10(v / full) if v > 0 else -99.0


def wav_stats(path):
    with wave.open(path, "rb") as w:
        if w.getsampwidth() != 2:
            return None
        frames = w.readframes(w.getnframes())
        rate = w.getframerate()
    a = array.array("h")
    a.frombytes(frames)
    if not a:
        return None
    peak = max(abs(x) for x in a)
    rms = math.sqrt(sum(x * x for x in a) / len(a))
    return db(peak), db(rms), len(a) / float(rate), rate


def main():
    rows = []
    skipped = []
    for path in sorted(glob.glob(os.path.join(AUDIO_DIR, "**", "*"), recursive=True)):
        if not os.path.isfile(path):
            continue
        ext = os.path.splitext(path)[1].lower()
        if ext == ".wav":
            s = wav_stats(path)
            if s is None:
                skipped.append((path, "非 16-bit PCM"))
                continue
            rows.append((path, s[0], s[1], s[2]))
        elif ext in (".ogg", ".mp3"):
            skipped.append((path, "需要 ffmpeg 解码，本机没有"))
    print("%-46s %7s %7s %6s %8s %8s %6s" % (
        "file", "peak", "rms", "dur", "gain", "newRMS", "newPeak"))
    for path, peak, rms, dur in rows:
        gain = min(TARGET_RMS_DB - rms, PEAK_CEILING_DB - peak)
        print("%-46s %7.1f %7.1f %6.2f %+8.1f %8.1f %6.1f" % (
            os.path.relpath(path, ROOT).replace("\\", "/"),
            peak, rms, dur, gain, rms + gain, peak + gain))
    if skipped:
        print("\n跳过：")
        for path, why in skipped:
            print("  %-44s %s" % (os.path.relpath(path, ROOT).replace("\\", "/"), why))
    print("\n目标 RMS %.1f dBFS，峰值上限 %.1f dBFS；把 gain 填进 SFX_ROWS 的 volume_db。" % (
        TARGET_RMS_DB, PEAK_CEILING_DB))


if __name__ == "__main__":
    main()
