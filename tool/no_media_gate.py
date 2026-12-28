#!/usr/bin/env python3
"""D52/AC-82/AC-383/§3.13.2/§3.14.19: committed corpus pin and zero-media gate.

Verifies tool/corpus-expected.json pins relative names/sizes/SHA-256 with no
user bytes, then sniffs every commit candidate for book/image magic bytes at
offset zero regardless of extension. App resources and curated documentation
screenshots are the only exempt binary prefixes. Stdlib only.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

from corpus_gate import sha256_bytes, validate_pin
from fixtures import v11_fixtures

TOOL_VERSION = "no-media-gate/1"
SKIP_DIRS = frozenset({
    ".git", ".dart_tool", ".gradle", ".idea", ".uitap", ".webtap", "build",
})
EXEMPT_PREFIXES = (
    "assets/logo.png",
    "docs/images/",
    "android/app/src/main/res/",
    "android/gradle/wrapper/",
)
MAGIC: tuple[tuple[str, bytes], ...] = (
    ("zip/epub/cbz", b"PK\x03\x04"),
    ("zip-empty", b"PK\x05\x06"),
    ("zip-span", b"PK\x07\x08"),
    ("pdf", b"%PDF-"),
    ("png", b"\x89PNG\r\n\x1a\n"),
    ("jpeg", b"\xff\xd8\xff"),
    ("gif87", b"GIF87a"),
    ("gif89", b"GIF89a"),
    ("webp", b"RIFF"),
    ("rar/cbr", b"Rar!\x1a\x07"),
)
BASE64_MAGIC_MARKERS = (
    b"iVBORw0KGgo",  # PNG
    b"UEsDB",        # ZIP
    b"JVBERi0",      # PDF
    b"UklGR",        # RIFF/WebP
)
PRODUCTION_SOURCE_PREFIXES = (
    "lib/",
    "android/app/src/main/kotlin/",
    "android/app/src/main/cpp/",
)


def candidate_files(root: Path) -> tuple[list[str], str]:
    try:
        proc = subprocess.run(
            ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
            cwd=root,
            capture_output=True,
            check=True,
        )
    except (OSError, subprocess.CalledProcessError):
        files: list[str] = []
        for dirpath, dirnames, filenames in os.walk(root):
            dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
            for name in filenames:
                rel = (Path(dirpath) / name).relative_to(root).as_posix()
                files.append(rel)
        return sorted(files), "filesystem walk (git unavailable)"
    return sorted({
        os.fsdecode(raw)
        for raw in proc.stdout.split(b"\0")
        if raw
    }), "git ls-files"


def sniff_magic(data: bytes) -> str | None:
    for label, signature in MAGIC:
        if data.startswith(signature):
            if label == "webp":
                if len(data) >= 12 and data[8:12] == b"WEBP":
                    return "webp"
                continue
            return label
    if len(data) >= 68 and data[60:68] == b"BOOKMOBI":
        return "azw3/bookmobi"
    return None


def run_gate(root: Path, pin_path: Path, out_path: Path | None) -> dict[str, object]:
    pin_entries, pin_failures = validate_pin(pin_path)
    pin_bytes = pin_path.read_bytes() if pin_path.is_file() else b""
    pin_sha = sha256_bytes(pin_bytes) if pin_bytes else None
    paths, source = candidate_files(root)
    offenders: list[dict[str, object]] = []
    scanned = 0
    for rel in paths:
        if any(rel.startswith(prefix) for prefix in EXEMPT_PREFIXES):
            continue
        full = root / rel
        if not full.is_file():
            continue
        try:
            with full.open("rb") as handle:
                head = handle.read(128)
        except OSError:
            continue
        scanned += 1
        detected = sniff_magic(head)
        if detected:
            offenders.append({"path": rel, "magic": detected, "check": "offset_zero_magic"})
        if any(rel.startswith(prefix) for prefix in PRODUCTION_SOURCE_PREFIXES):
            try:
                body = full.read_bytes()
            except OSError:
                continue
            for marker in BASE64_MAGIC_MARKERS:
                if marker in body:
                    offenders.append({
                        "path": rel,
                        "magic": marker.decode("ascii"),
                        "check": "embedded_base64_magic",
                    })
    failures = [f"pin: {msg}" for msg in pin_failures] + [
        f"{item['path']}: {item['check']} ({item['magic']})" for item in offenders
    ]
    verdict: dict[str, object] = {
        "tool": TOOL_VERSION,
        "pin_sha256": pin_sha,
        "pin_file_count": len(pin_entries),
        "candidate_source": source,
        "scanned_files": scanned,
        "exempt_prefixes": list(EXEMPT_PREFIXES),
        "magic_signatures": [
            "".join(chr(c) if 32 <= c < 127 else f"\\x{c:02x}" for c in sig)
            for _, sig in MAGIC
        ] + ["BOOKMOBI@60"],
        "offenders": offenders,
        "pass": not failures,
        "failures": failures,
    }
    if out_path is not None:
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(json.dumps(verdict, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return verdict


def selftest() -> int:
    checks: dict[str, bool] = {}
    fixtures = v11_fixtures()
    with tempfile.TemporaryDirectory(prefix="locus_no_media_") as tmp:
        base = Path(tmp)
        root = base / "repo"
        (root / "lib").mkdir(parents=True)
        (root / "docs/images").mkdir(parents=True)
        pin = {
            "tool": "corpus-expected/1",
            "purpose": "selftest",
            "file_count": 1,
            "total_bytes": 4,
            "files": [{"name": "sample.epub", "bytes": 4, "sha256": "0" * 64}],
        }
        pin_path = root / "tool/corpus-expected.json"
        pin_path.parent.mkdir(parents=True)
        pin_path.write_text(json.dumps(pin), encoding="utf-8")
        (root / "lib" / "clean.dart").write_text("const String title = 'Locus Reader';\n", encoding="utf-8")
        (root / "docs/images" / "01-picker.png").write_bytes(fixtures["images/page-01.webp"])
        checks["pass_on_clean_repo"] = run_gate(root, pin_path, None)["pass"]

        disguised = root / "notes" / "plain.txt"
        disguised.parent.mkdir(parents=True)
        disguised.write_bytes(fixtures["images/page-01.webp"])
        checks["fail_on_webp_disguised_as_txt"] = not run_gate(root, pin_path, None)["pass"]
        disguised.unlink()

        disguised.write_bytes(fixtures["sample.azw3"])
        checks["fail_on_azw3_disguised_as_txt"] = not run_gate(root, pin_path, None)["pass"]
        disguised.unlink()

        (root / "lib" / "embedded.dart").write_text(
            "const base64 = 'iVBORw0KGgoAAAANSUhEUg';\n", encoding="utf-8"
        )
        checks["fail_on_embedded_base64"] = not run_gate(root, pin_path, None)["pass"]
        (root / "lib" / "embedded.dart").unlink()

        bad_pin = dict(pin)
        bad_pin["file_count"] = 2
        pin_path.write_text(json.dumps(bad_pin), encoding="utf-8")
        checks["fail_on_pin_count_mismatch"] = not run_gate(root, pin_path, None)["pass"]
    ok = all(checks.values())
    print(json.dumps({"tool": TOOL_VERSION, "selftest": ok, "checks": checks}, indent=2, sort_keys=True))
    return 0 if ok else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--root", type=Path, default=Path(__file__).resolve().parent.parent,
        help="repository root to audit",
    )
    parser.add_argument(
        "--pin", type=Path, default=Path(__file__).resolve().parent / "corpus-expected.json",
        help="committed corpus pin file",
    )
    parser.add_argument(
        "--out", type=Path, default=Path("build/no-media-gate-verdict.json"),
        help="output verdict JSON path",
    )
    parser.add_argument("--selftest", action="store_true", help="run magic-sniff self-tests")
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    verdict = run_gate(args.root.resolve(), args.pin, args.out)
    print(json.dumps(verdict, indent=2, sort_keys=True))
    return 0 if verdict["pass"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
