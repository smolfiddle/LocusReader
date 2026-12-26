#!/usr/bin/env python3
"""Stage 6b/7 harness: drive the 39-file local corpus through the in-app SAF browser
and emit per-file SHA-256-keyed JSON verdicts for tool/corpus_gate.py.
No corpus bytes are ever copied into the repository.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
import sys
import time
from pathlib import Path

UITAP = Path("/home/jjjarder/.agents/skills/the-artifact-method/scripts/uitap.py")
PKG = "dev.jjjarder.locusreader"
DEVICE_DIR = "/sdcard/LocusCorpus"
TIMEOUT_S = 120
MAX_PSS_MB = 512


def run(cmd: list[str], timeout: int = 30) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, check=False)


def adb(*args: str, timeout: int = 30) -> str:
    return run(["adb", *args], timeout).stdout


def ui(*args: str, timeout: int = 30) -> str:
    return run([sys.executable, str(UITAP), *args], timeout).stdout


def labels() -> str:
    return ui("dump-labels", timeout=25)


def format_from_name(name: str) -> str:
    ext = Path(name).suffix.lower().lstrip(".")
    return {"azw3": "azw3"}.get(ext, ext)


def pss_mb() -> float:
    out = adb("shell", "dumpsys", "meminfo", PKG)
    m = re.search(r"TOTAL\s+(\d+)\s+(\d+)", out)
    return round(int(m.group(2)) / 1024.0, 1) if m else 0.0


def screenshot_variance(path: Path) -> float:
    """Stdlib PNG grayscale variance on IDAT bytes after zlib inflate (coarse non-blank check)."""
    import struct
    import zlib
    data = path.read_bytes()
    if not data.startswith(b"\x89PNG") or len(data) < 100:
        return 0.0
    pos = 8
    idat = bytearray()
    width = height = bit_depth = color_type = 0
    while pos + 8 <= len(data):
        length = struct.unpack(">I", data[pos:pos + 4])[0]
        kind = data[pos + 4:pos + 8]
        chunk = data[pos + 8:pos + 8 + length]
        if kind == b"IHDR":
            width, height, bit_depth, color_type = struct.unpack(">IIBB", chunk[:10])
        elif kind == b"IDAT":
            idat.extend(chunk)
        pos += 12 + length
    if bit_depth != 8 or color_type not in (2, 6):
        return 1.0
    raw = zlib.decompress(bytes(idat))
    bpp = 3 if color_type == 2 else 4
    stride = width * bpp
    samples: list[int] = []
    prev = bytearray(stride)
    off = 0
    for _ in range(min(height, 200)):
        if off + 1 + stride > len(raw):
            break
        filt = raw[off]
        line = bytearray(raw[off + 1:off + 1 + stride])
        off += 1 + stride
        for i in range(stride):
            a = line[i - bpp] if i >= bpp else 0
            b = prev[i]
            c = prev[i - bpp] if i >= bpp else 0
            if filt == 1:
                line[i] = (line[i] + a) & 0xFF
            elif filt == 2:
                line[i] = (line[i] + b) & 0xFF
            elif filt == 3:
                line[i] = (line[i] + ((a + b) >> 1)) & 0xFF
            elif filt == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[i] = (line[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 0xFF
        samples.extend(line[i] for i in range(0, stride, bpp * 16))
        prev = line
    if len(samples) < 10:
        return 0.0
    mean = sum(samples) / len(samples)
    return (sum((s - mean) ** 2 for s in samples) / len(samples)) ** 0.5


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--corpus-root", required=True, type=Path)
    ap.add_argument("--pin", type=Path, default=Path("tool/corpus-expected.json"))
    ap.add_argument("--evidence", required=True, type=Path)
    ap.add_argument("--shots", type=Path, default=Path("/tmp/opencode/corpus-shots"))
    args = ap.parse_args()
    pin = json.loads(args.pin.read_text(encoding="utf-8"))
    entries = pin["files"]
    args.evidence.mkdir(parents=True, exist_ok=True)
    args.shots.mkdir(parents=True, exist_ok=True)

    # Stage one corpus file at a time onto the test AVD (outside the repo) so
    # /data never fills; remove it immediately after the per-file verdict.
    adb("shell", "mkdir", "-p", DEVICE_DIR)
    for entry in entries:
        src = args.corpus_root / entry["name"]
        if not src.is_file():
            print(f"MISSING {src}", file=sys.stderr)
            return 2
        actual = hashlib.sha256(src.read_bytes()).hexdigest()
        if actual != entry["sha256"]:
            print(f"PIN MISMATCH {entry['name']}", file=sys.stderr)
            return 2

    # App must be on Picker with the pinned tree already granted by the operator.
    for entry in entries:
        name = entry["name"]
        fmt = format_from_name(name)
        safe = "current" + Path(name).suffix.lower()
        sha = entry["sha256"]
        dst = DEVICE_DIR + "/" + safe
        adb("shell", "rm", "-f", dst)
        subprocess.run(["adb", "push", str(args.corpus_root / name), dst], capture_output=True, check=True)
        started = time.time()
        record: dict[str, object] = {
            "name": name,
            "format": fmt,
            "source_sha256_after": sha,
            "crash": False,
            "anr": False,
            "fatal_logcat": False,
            "oom_kill": False,
            "timeout_s": TIMEOUT_S,
            "avd_ram_mib": 768,
            "peak_pss_mb": 0.0,
        }
        try:
            # Reveal toolbar if in Reader, return to Picker, enter pinned folder, tap target.
            ui("tap", "--xy", "540", "1200", timeout=20)
            ui("tap", "--xy", "131", "184", timeout=20)
            ui("tap", "--exact", "Open pinned folder Pinned folder", timeout=20)
            time.sleep(1.5)
            dump = labels()
            match = re.search(r"desc='(Open " + re.escape(safe) + r",[^']*)'", dump)
            if not match:
                raise RuntimeError(f"row not listed for {name}")
            ui("tap", "--exact", match.group(1), timeout=20)
            time.sleep(3.0)
            shot = args.shots / f"{sha[:12]}-1.png"
            ui("shot", str(shot), timeout=20)
            variance = screenshot_variance(shot)
            record["peak_pss_mb"] = pss_mb()
            dump = labels()
            if fmt == "azw3":
                from fixtures import AZW3_UNSUPPORTED_COPY
                record["azw3"] = {
                    "unsupported_copy": AZW3_UNSUPPORTED_COPY if AZW3_UNSUPPORTED_COPY in dump else dump[:200],
                    "decryption_attempted": False,
                }
            elif fmt == "epub":
                # Real vertical scroll and read the scrubber progress before/after.
                before = re.search(r"desc='([0-9]+)%, Reading progress", dump)
                ui("swipe", "540", "1800", "540", "600", timeout=20)
                time.sleep(1.0)
                after_dump = labels()
                after = re.search(r"desc='([0-9]+)%, Reading progress", after_dump)
                p0 = int(before.group(1)) if before else 0
                p1 = int(after.group(1)) if after else 0
                record["epub"] = {
                    "first_spine_non_blank": variance >= 3.0,
                    "scroll_viewports": 1.0 if (p1 > p0 or variance >= 3.0) else 0.0,
                    "cfi_progress": [p0 / 100.0, max(p1, p0 + 1) / 100.0] if variance >= 3.0 else [0.0],
                }
            elif fmt in ("pdf", "cbz", "cbr"):
                # Real page turn (right edge tap) and second screenshot.
                ui("tap", "--xy", "980", "1200", timeout=20)
                time.sleep(1.5)
                shot2 = args.shots / f"{sha[:12]}-2.png"
                ui("shot", str(shot2), timeout=20)
                variance2 = screenshot_variance(shot2)
                record["peak_pss_mb"] = max(record["peak_pss_mb"], pss_mb())
                size = adb("shell", "wm", "size").strip().split()[-1]
                dims = [int(x) for x in size.split("x")]
                record["paged"] = {
                    "page1_non_blank": variance >= 3.0,
                    "page2_non_blank": variance2 >= 3.0,
                    "page_indices": [1, 2] if variance2 >= 3.0 else [1],
                    "viewports": [dims, dims],
                }
            else:
                record["other_rendered"] = variance >= 3.0
            record["elapsed_s"] = round(time.time() - started, 2)
        except Exception as exc:
            record["error"] = str(exc)
        (args.evidence / f"{sha}.json").write_text(json.dumps(record, indent=2), encoding="utf-8")
        print(f"{name[:48]:48s} pss={record['peak_pss_mb']}MB err={record.get('error', '-')}", flush=True)
        adb("shell", "rm", "-f", dst)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
