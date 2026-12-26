#!/usr/bin/env python3
"""T-20 / §3.14.19, AC-399..AC-401: index.json step, receipt and screenshot verifier.

Validates uitap flow index.json against per-step receipt.json files, checks PNG
integrity with stdlib zlib, and enforces non-blank internal pixel variance plus
cross-frame screenshot variance. No third-party imaging libraries.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import struct
import sys
import tempfile
import zlib
from pathlib import Path

from fixtures import png_page

TOOL_VERSION = "verify-receipt/1"
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
CHANNELS = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}


def decode_png(data: bytes) -> tuple[int, int, int, bytes, bytes | None]:
    """Return (width, height, color_type, reconstructed_rows, palette)."""
    if not data.startswith(PNG_SIGNATURE):
        raise ValueError("invalid PNG signature")
    pos = 8
    ihdr: tuple[int, int, int, int, int, int, int] | None = None
    idat = bytearray()
    palette: bytes | None = None
    saw_iend = False
    while pos + 8 <= len(data):
        length = struct.unpack_from(">I", data, pos)[0]
        kind = data[pos + 4 : pos + 8]
        end = pos + 8 + length
        if end + 4 > len(data):
            raise ValueError(f"truncated PNG chunk {kind!r}")
        payload = data[pos + 8 : end]
        crc = struct.unpack_from(">I", data, end)[0]
        if zlib.crc32(kind + payload) & 0xFFFFFFFF != crc:
            raise ValueError(f"PNG CRC mismatch in {kind!r}")
        if kind == b"IHDR":
            if ihdr is not None or length != 13:
                raise ValueError("invalid IHDR")
            ihdr = struct.unpack(">IIBBBBB", payload)
        elif kind == b"PLTE":
            palette = payload
        elif kind == b"IDAT":
            idat.extend(payload)
        elif kind == b"IEND":
            saw_iend = True
            break
        pos = end + 4
    if ihdr is None or not saw_iend or not idat:
        raise ValueError("PNG missing IHDR, IDAT or IEND")
    width, height, depth, color_type, compression, filt, interlace = ihdr
    if depth != 8 or compression != 0 or filt != 0 or interlace != 0 or color_type not in CHANNELS:
        raise ValueError(f"unsupported PNG encoding: depth={depth} color={color_type} interlace={interlace}")
    if width <= 0 or height <= 0:
        raise ValueError("PNG has zero dimension")
    if color_type == 3 and palette is None:
        raise ValueError("paletted PNG missing PLTE")
    raw = zlib.decompress(bytes(idat))
    bpp = CHANNELS[color_type]
    stride = width * bpp
    expected = height * (stride + 1)
    if len(raw) != expected:
        raise ValueError(f"PNG scanline size {len(raw)} != {expected}")
    out = bytearray()
    prev = bytearray(stride)
    offset = 0
    for _ in range(height):
        filter_type = raw[offset]
        offset += 1
        row = bytearray(raw[offset : offset + stride])
        offset += stride
        if filter_type == 1:  # Sub
            for i in range(bpp, stride):
                row[i] = (row[i] + row[i - bpp]) & 0xFF
        elif filter_type == 2:  # Up
            for i in range(stride):
                row[i] = (row[i] + prev[i]) & 0xFF
        elif filter_type == 3:  # Average
            for i in range(stride):
                left = row[i - bpp] if i >= bpp else 0
                row[i] = (row[i] + ((left + prev[i]) >> 1)) & 0xFF
        elif filter_type == 4:  # Paeth
            for i in range(stride):
                a = row[i - bpp] if i >= bpp else 0
                b = prev[i]
                c = prev[i - bpp] if i >= bpp else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                predictor = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                row[i] = (row[i] + predictor) & 0xFF
        elif filter_type != 0:
            raise ValueError(f"invalid PNG filter {filter_type}")
        out.extend(row)
        prev = row
    return width, height, color_type, bytes(out), palette


def luminance_stats(width: int, height: int, color_type: int,
                    rows: bytes, palette: bytes | None) -> dict[str, object]:
    bpp = CHANNELS[color_type]
    stride = width * bpp
    values: list[int] = []
    distinct_pixels: set[bytes] = set()
    for y in range(height):
        row = rows[y * stride : (y + 1) * stride]
        for x in range(width):
            pixel = row[x * bpp : (x + 1) * bpp]
            distinct_pixels.add(pixel)
            if color_type == 3:
                idx = pixel[0] * 3
                rgb = palette[idx : idx + 3] if palette and idx + 3 <= len(palette) else b"\0\0\0"
                values.append((299 * rgb[0] + 587 * rgb[1] + 114 * rgb[2]) // 1000)
            elif color_type in (0, 4):
                values.append(pixel[0])
            else:
                values.append((299 * pixel[0] + 587 * pixel[1] + 114 * pixel[2]) // 1000)
    mean = sum(values) / len(values)
    variance = sum((v - mean) ** 2 for v in values) / len(values)
    return {
        "mean_luminance": round(mean, 3),
        "luminance_stddev": round(math.sqrt(variance), 3),
        "distinct_pixels": len(distinct_pixels),
    }


def check_screenshot(path: Path, min_stddev: float) -> dict[str, object]:
    try:
        data = path.read_bytes()
        width, height, color_type, rows, palette = decode_png(data)
        stats = luminance_stats(width, height, color_type, rows, palette)
        stddev = float(stats["luminance_stddev"])
        non_blank = stddev >= min_stddev and int(stats["distinct_pixels"]) >= 2
        return {
            "path": path.as_posix(),
            "width": width,
            "height": height,
            "sha256": hashlib.sha256(data).hexdigest(),
            "luminance_stddev": stddev,
            "distinct_pixels": stats["distinct_pixels"],
            "non_blank": non_blank,
            "error": None if non_blank else "blank or low-variance screenshot",
        }
    except (OSError, ValueError, zlib.error) as exc:
        return {
            "path": path.as_posix(),
            "non_blank": False,
            "luminance_stddev": 0.0,
            "distinct_pixels": 0,
            "error": str(exc),
        }


def verify_index(index_path: Path, min_stddev: float, min_distinct_frames: int) -> dict[str, object]:
    failures: list[str] = []
    run_dir = index_path.parent
    try:
        index = json.loads(index_path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        return {"tool": TOOL_VERSION, "pass": False, "failures": [f"index.json unreadable: {exc}"]}
    required = ("passed", "failed", "steps_total", "steps_run", "steps")
    for key in required:
        if key not in index:
            failures.append(f"index.json missing {key}")
    if failures:
        return {"tool": TOOL_VERSION, "pass": False, "failures": failures}
    steps = index["steps"]
    if not isinstance(steps, list) or not steps:
        return {"tool": TOOL_VERSION, "pass": False, "failures": ["index.json steps must be non-empty"]}
    if index["steps_total"] != len(steps) or index["steps_run"] != len(steps):
        failures.append("index.json steps_total/steps_run mismatch")
    if index["passed"] != sum(1 for s in steps if isinstance(s, dict) and s.get("exit") == 0):
        failures.append("index.json passed count mismatch")
    if index["failed"] != sum(1 for s in steps if isinstance(s, dict) and s.get("exit") != 0):
        failures.append("index.json failed count mismatch")
    if index["failed"] != 0 or index["passed"] != index["steps_total"]:
        failures.append("flow did not pass all steps")

    receipts_checked = 0
    screenshots: list[dict[str, object]] = []
    for number, entry in enumerate(steps, 1):
        if not isinstance(entry, dict):
            failures.append(f"step {number} is not an object")
            continue
        if entry.get("step") != number:
            failures.append(f"step {number} has mismatched index field")
        if entry.get("exit") != 0:
            failures.append(f"step {number} exited {entry.get('exit')}")
        step_dir_name = entry.get("dir")
        if not isinstance(step_dir_name, str) or not step_dir_name:
            failures.append(f"step {number} missing dir")
            continue
        step_dir = (run_dir / step_dir_name).resolve()
        if run_dir.resolve() not in step_dir.parents and step_dir != run_dir.resolve():
            failures.append(f"step {number} dir escapes run directory: {step_dir_name}")
            continue
        if not step_dir.is_dir():
            failures.append(f"step {number} dir missing: {step_dir_name}")
            continue
        receipt_path = step_dir / "receipt.json"
        if not receipt_path.is_file():
            failures.append(f"step {number} missing receipt.json")
            continue
        try:
            receipt = json.loads(receipt_path.read_text(encoding="utf-8"))
        except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
            failures.append(f"step {number} receipt.json invalid: {exc}")
            continue
        receipts_checked += 1
        for key in ("step", "exit"):
            if receipt.get(key) != entry.get(key):
                failures.append(f"step {number} receipt {key} != index")
        if "cmd" in entry and "cmd" in receipt and receipt["cmd"] != entry["cmd"]:
            failures.append(f"step {number} receipt cmd != index")
        if "argv" in entry and "argv" in receipt and receipt["argv"] != entry["argv"]:
            failures.append(f"step {number} receipt argv != index")
        for evidence in receipt.get("evidence") or []:
            if not (step_dir / str(evidence)).is_file():
                failures.append(f"step {number} evidence missing: {evidence}")
        if entry.get("cmd") == "shot" and receipt.get("screenshot") is not False:
            shot_path = receipt.get("path")
            if isinstance(shot_path, str):
                candidate = Path(shot_path)
                if not candidate.is_absolute():
                    candidate = step_dir / candidate
                candidate = candidate.resolve()
                if run_dir.resolve() not in candidate.parents and candidate != run_dir.resolve():
                    failures.append(f"step {number} shot path escapes run directory")
                elif candidate.is_file():
                    screenshots.append(check_screenshot(candidate, min_stddev))
                else:
                    failures.append(f"step {number} shot missing: {shot_path}")
            shot_pngs = sorted(step_dir.glob("*.png"))
            if not shot_pngs:
                failures.append(f"step {number} shot has no PNG")
        if receipt.get("screenshot") is True:
            screen_path = step_dir / "screenshot.png"
            if not screen_path.is_file():
                failures.append(f"step {number} declared screenshot but screenshot.png is missing")
            else:
                screenshots.append(check_screenshot(screen_path, min_stddev))
        for png in sorted(step_dir.glob("*.png")):
            if all(item["path"] != png.as_posix() for item in screenshots):
                screenshots.append(check_screenshot(png, min_stddev))

    screenshots = [
        dict(item, path=str(Path(item["path"]).resolve().relative_to(run_dir.resolve())))
        if Path(item["path"]).is_absolute() else item
        for item in screenshots
    ]
    for shot in screenshots:
        if not shot["non_blank"]:
            failures.append(f"screenshot {shot['path']}: {shot['error']}")
    signatures = {shot.get("sha256") for shot in screenshots if shot.get("sha256")}
    expected_distinct = min_distinct_frames if len(screenshots) >= 2 else 1
    if len(signatures) < expected_distinct:
        failures.append(
            f"screenshot variance: {len(signatures)} distinct frame(s), expected >= {expected_distinct}"
        )
    return {
        "tool": TOOL_VERSION,
        "index": str(index_path),
        "steps_total": len(steps),
        "receipts_checked": receipts_checked,
        "screenshots": screenshots,
        "distinct_frames": len(signatures),
        "pass": not failures,
        "failures": failures,
    }


def blank_png(width: int = 8, height: int = 8) -> bytes:
    def chunk(kind: bytes, data: bytes) -> bytes:
        return (
            struct.pack(">I", len(data)) + kind + data
            + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
        )
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    raw = b"".join(b"\0" + b"\x20\x20\x20" * width for _ in range(height))
    return PNG_SIGNATURE + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")


def _write_flow(base: Path, blank: bool = False, identical: bool = False,
                bad_receipt: bool = False, escape_dir: bool = False,
                fail_index: bool = False) -> Path:
    run = base / "run"
    run.mkdir(parents=True)
    frames = [png_page(1), png_page(2)]
    steps = []
    for number in (1, 2):
        step_dir = run / f"step-{number:02d}"
        step_dir.mkdir()
        frame = blank_png() if blank else (frames[0] if identical else frames[number - 1])
        shot = step_dir / "screenshot.png"
        shot.write_bytes(frame)
        (step_dir / "screenshot.receipt.json").write_text(
            json.dumps({"ts": "2026-12-26T00:00:00", "cmd": "shot", "path": str(shot)}),
            encoding="utf-8",
        )
        entry = {
            "step": number, "cmd": "shot", "argv": ["shot", f"screenshot-{number:02d}"],
            "exit": 0, "duration_s": 0.1,
            "dir": "../escape" if (escape_dir and number == 2) else f"step-{number:02d}",
        }
        receipt = {
            "step": number, "cmd": "shot", "argv": entry["argv"],
            "exit": 1 if (bad_receipt and number == 2) else 0,
            "duration_s": 0.1, "serial": "default", "screenshot": True,
            "ts": "2026-12-26T00:00:00", "evidence": ["screenshot.png"],
        }
        (step_dir / "receipt.json").write_text(json.dumps(receipt), encoding="utf-8")
        steps.append(entry)
    index = {
        "tool": "uitap selftest", "serial": "default",
        "steps_total": 2, "steps_run": 2,
        "passed": 1 if fail_index else 2, "failed": 1 if fail_index else 0,
        "duration_s": 0.2, "ts": "2026-12-26 00:00:00", "steps": steps,
    }
    (run / "index.json").write_text(json.dumps(index, indent=2), encoding="utf-8")
    return run / "index.json"


def selftest() -> int:
    checks: dict[str, bool] = {}
    with tempfile.TemporaryDirectory(prefix="locus_verify_receipt_") as tmp:
        base = Path(tmp)
        checks["valid_png_decode"] = decode_png(png_page(1))[:2] == (8, 8)
        blank_path = base / "blank.png"
        blank_path.write_bytes(blank_png())
        checks["blank_png_detected"] = not check_screenshot(blank_path, 2.0)["non_blank"]
        checks["pass_on_valid_flow"] = verify_index(_write_flow(base / "good"), 2.0, 2)["pass"]
        checks["fail_on_blank_screenshot"] = not verify_index(
            _write_flow(base / "blank", blank=True), 2.0, 2
        )["pass"]
        checks["fail_on_identical_screenshots"] = not verify_index(
            _write_flow(base / "same", identical=True), 2.0, 2
        )["pass"]
        checks["fail_on_receipt_mismatch"] = not verify_index(
            _write_flow(base / "mismatch", bad_receipt=True), 2.0, 2
        )["pass"]
        checks["fail_on_escaping_dir"] = not verify_index(
            _write_flow(base / "escape", escape_dir=True), 2.0, 2
        )["pass"]
        checks["fail_on_failed_index"] = not verify_index(
            _write_flow(base / "failed", fail_index=True), 2.0, 2
        )["pass"]
    ok = all(checks.values())
    print(json.dumps({"tool": TOOL_VERSION, "selftest": ok, "checks": checks}, indent=2, sort_keys=True))
    return 0 if ok else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--index", type=Path, default=None, help="uitap flow index.json")
    parser.add_argument("--shot", type=Path, action="append", default=[], help="standalone screenshot PNG")
    parser.add_argument("--min-stddev", type=float, default=2.0, help="minimum internal luminance stddev")
    parser.add_argument(
        "--min-distinct-frames", type=int, default=2,
        help="minimum distinct screenshot hashes across a flow",
    )
    parser.add_argument("--out", type=Path, default=None, help="optional JSON verdict output")
    parser.add_argument("command", nargs="?", choices=["selftest"], default=None)
    args = parser.parse_args()
    if args.command == "selftest" or (args.index is None and not args.shot):
        return selftest()
    if args.shot:
        shots = [check_screenshot(path, args.min_stddev) for path in args.shot]
        verdict: dict[str, object] = {
            "tool": TOOL_VERSION,
            "screenshots": shots,
            "distinct_frames": len({s.get("sha256") for s in shots if s.get("sha256")}),
            "pass": all(s["non_blank"] for s in shots)
                    and len({s.get("sha256") for s in shots if s.get("sha256")}) >= min(
                        args.min_distinct_frames, len(shots)
                    ),
            "failures": [f"{s['path']}: {s['error']}" for s in shots if not s["non_blank"]],
        }
    else:
        verdict = verify_index(args.index, args.min_stddev, args.min_distinct_frames)
    if args.out is not None:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(json.dumps(verdict, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(verdict, indent=2, sort_keys=True))
    return 0 if verdict["pass"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
