#!/usr/bin/env python3
"""D32/§3.13.1/§3.14.9, AC-2/AC-207: mechanical no-copy invariant gate.

Combines static forbidden write-mode and file:// scanning of production sources
with before/after fixture hashes and a run-as app-data inventory diff. Book
bytes may live only in memory or session.db; no binary book fixture is read from
a committed path. All analysis is stdlib-only and host-local.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import tempfile
from pathlib import Path

from fixtures import base_fixtures, generate, v11_fixtures

TOOL_VERSION = "no-copy-gate/1"
PRODUCTION_DIRS = ("lib", "android/app/src/main")
SOURCE_SUFFIXES = frozenset({".kt", ".java", ".dart", ".cpp", ".h", ".c"})
FORBIDDEN_MODES = frozenset({"w", "rw", "rwt", "rwd", "wt", "wa", "w+", "r+", "rwa"})
PFD_MODE_RE = re.compile(
    r"open(?:Asset)?FileDescriptor\s*\([^)]*?[\"']([^\"']+)[\"']",
    re.DOTALL,
)
FORBIDDEN_WRITE_API_RE = re.compile(
    r"\b(?:FileOutputStream|FileWriter|RandomAccessFile|openOutputStream|"
    r"MediaStore\.Images\.Media\.insertImage|getExternalStorageDirectory|"
    r"getExternalFilesDir|createTempFile|writeAsBytesSync|writeAsStringSync)\b"
)
FILE_URI_RE = re.compile(r"[\"']file://")
DIRECT_PFD_OPEN_RE = re.compile(r"ParcelFileDescriptor\.open\s*\(")
DIRECT_WRITE_OUTSIDE_OPEN_RE = re.compile(r"\bMODE_(?:WRITE_ONLY|READ_WRITE|CREATE|TRUNCATE|APPEND)\b")
SESSION_DB_RE = re.compile(r"^databases/session_[A-Za-z0-9_-]+\.db(?:-(?:journal|wal|shm))?$")
METADATA_DB_RE = re.compile(r"^databases/library\.db(?:-(?:journal|wal|shm))?$")
SHARED_PREF_RE = re.compile(r"^shared_prefs/[A-Za-z0-9_.-]+\.xml$")


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def source_files(root: Path) -> list[Path]:
    files: list[Path] = []
    for rel in PRODUCTION_DIRS:
        base = root / rel
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*")):
            if path.is_file() and path.suffix.lower() in SOURCE_SUFFIXES:
                files.append(path)
    return files


def scan_static(root: Path) -> tuple[list[dict[str, object]], int]:
    """Return findings and number of scanned production source files."""
    findings: list[dict[str, object]] = []
    files = source_files(root)
    for path in files:
        rel = path.relative_to(root).as_posix()
        try:
            text = path.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError):
            continue
        for lineno, line in enumerate(text.splitlines(), 1):
            if FILE_URI_RE.search(line):
                findings.append({"file": rel, "line": lineno, "kind": "file_uri", "detail": line.strip()[:120]})
            if FORBIDDEN_WRITE_API_RE.search(line):
                findings.append({"file": rel, "line": lineno, "kind": "forbidden_write_api", "detail": line.strip()[:120]})
        for match in PFD_MODE_RE.finditer(text):
            mode = match.group(1).strip()
            if mode in FORBIDDEN_MODES or (mode and mode != "r"):
                lineno = text.count("\n", 0, match.start()) + 1
                findings.append({
                    "file": rel,
                    "line": lineno,
                    "kind": "forbidden_pfd_mode",
                    "detail": f"openFileDescriptor mode {mode!r} (D32 requires 'r')",
                })
        for match in DIRECT_PFD_OPEN_RE.finditer(text):
            window = text[match.start():match.start() + 260]
            lineno = text.count("\n", 0, match.start()) + 1
            if ("MODE_READ_ONLY" not in window) or DIRECT_WRITE_OUTSIDE_OPEN_RE.search(window):
                findings.append({
                    "file": rel,
                    "line": lineno,
                    "kind": "forbidden_direct_pfd_mode",
                    "detail": "ParcelFileDescriptor.open must use MODE_READ_ONLY only (D316/D320)",
                })
    return findings, len(files)


def load_inventory(path: Path) -> dict[str, object]:
    payload = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(payload, dict):
        raise ValueError(f"inventory must be a JSON object: {path}")
    fixtures = payload.get("fixtures", {})
    run_as = payload.get("run_as_files", [])
    if not isinstance(fixtures, dict) or not isinstance(run_as, list):
        raise ValueError(f"inventory needs object 'fixtures' and list 'run_as_files': {path}")
    files: list[dict[str, object]] = []
    for item in run_as:
        if isinstance(item, str):
            files.append({"path": item})
        elif isinstance(item, dict) and isinstance(item.get("path"), str):
            files.append(item)
        else:
            raise ValueError(f"invalid run_as_files entry in {path}")
    return {"fixtures": fixtures, "run_as_files": files}


def compare_inventories(
    before: dict[str, object] | None,
    after: dict[str, object] | None,
    known_book_hashes: set[str],
) -> list[str]:
    failures: list[str] = []
    if before is None or after is None:
        return ["before/after inventory pair is required (fail closed)"]
    before_fix = before["fixtures"]
    after_fix = after["fixtures"]
    for name, digest in sorted(before_fix.items()):
        if after_fix.get(name) != digest:
            failures.append(f"fixture hash changed: {name}")
    for name in sorted(set(after_fix) - set(before_fix)):
        failures.append(f"unexpected new fixture: {name}")

    before_paths = {str(item["path"]) for item in before["run_as_files"]}
    for item in after["run_as_files"]:
        rel = str(item["path"])
        if rel.startswith("/"):
            rel = rel.split("/data/data/", 1)[-1]
        book_bytes = item.get("book_bytes") is True
        digest = str(item.get("sha256") or "")
        allowed = (
            SESSION_DB_RE.match(rel) is not None
            or METADATA_DB_RE.match(rel) is not None
            or SHARED_PREF_RE.match(rel) is not None
        )
        if book_bytes and SESSION_DB_RE.match(rel) is None:
            failures.append(f"book bytes outside session.db: {rel}")
        if digest in known_book_hashes and SESSION_DB_RE.match(rel) is None:
            failures.append(f"book-content hash outside session.db: {rel}")
        if rel not in before_paths and not allowed:
            failures.append(f"new non-metadata file in run-as inventory: {rel}")
    return failures


def run_gate(
    root: Path,
    before_path: Path | None,
    after_path: Path | None,
    fixture_dir: Path | None,
    out_path: Path | None,
) -> dict[str, object]:
    static_findings, scanned = scan_static(root)
    known_hashes = {hashlib.sha256(v).hexdigest() for v in base_fixtures().values()}
    known_hashes.update(hashlib.sha256(v).hexdigest() for v in v11_fixtures().values())
    before = load_inventory(before_path) if before_path else None
    after = load_inventory(after_path) if after_path else None
    if fixture_dir is not None and fixture_dir.is_dir():
        live = {
            path.relative_to(fixture_dir).as_posix(): sha256_bytes(path.read_bytes())
            for path in sorted(fixture_dir.rglob("*"))
            if path.is_file()
        }
        if after is None:
            after = {"fixtures": live, "run_as_files": []}
        elif live:
            after = {"fixtures": {**after["fixtures"], **live}, "run_as_files": after["run_as_files"]}
    dynamic_failures = compare_inventories(before, after, known_hashes)
    failures = [
        f"{item['file']}:{item['line']} {item['kind']}: {item['detail']}"
        for item in static_findings
    ] + dynamic_failures
    verdict: dict[str, object] = {
        "tool": TOOL_VERSION,
        "scanned_source_files": scanned,
        "static_findings": static_findings,
        "dynamic_failures": dynamic_failures,
        "inventory_before": str(before_path) if before_path else None,
        "inventory_after": str(after_path) if after_path else None,
        "pass": not failures,
        "failures": failures,
    }
    if out_path is not None:
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(json.dumps(verdict, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return verdict


def selftest(root: Path) -> int:
    checks: dict[str, bool] = {}
    with tempfile.TemporaryDirectory(prefix="locus_no_copy_") as tmp:
        base = Path(tmp)
        checks["static_clean_on_repo"] = not scan_static(root)[0]
        fixtures = base / "fixtures"
        emitted = generate(fixtures, v11=True)
        before = {"fixtures": emitted, "run_as_files": []}
        after = {
            "fixtures": emitted,
            "run_as_files": [
                {"path": "databases/session_abc123.db", "book_bytes": False},
                {"path": "shared_prefs/reading.xml", "book_bytes": False},
            ],
        }
        before_path = base / "before.json"
        after_path = base / "after.json"
        before_path.write_text(json.dumps(before), encoding="utf-8")
        after_path.write_text(json.dumps(after), encoding="utf-8")
        checks["pass_on_clean_inventory"] = run_gate(root, before_path, after_path, None, None)["pass"]

        bad_fixture = dict(emitted)
        bad_fixture["sample.epub"] = "0" * 64
        after_path.write_text(
            json.dumps({"fixtures": bad_fixture, "run_as_files": after["run_as_files"]}),
            encoding="utf-8",
        )
        checks["fail_on_fixture_hash_change"] = not run_gate(root, before_path, after_path, None, None)["pass"]

        after_path.write_text(
            json.dumps({
                "fixtures": emitted,
                "run_as_files": after["run_as_files"] + [{"path": "files/copied.epub", "book_bytes": True}],
            }),
            encoding="utf-8",
        )
        checks["fail_on_book_bytes_outside_session"] = not run_gate(root, before_path, after_path, None, None)["pass"]

        after_path.write_text(
            json.dumps({
                "fixtures": emitted,
                "run_as_files": after["run_as_files"] + [{"path": "files/page.png"}],
            }),
            encoding="utf-8",
        )
        checks["fail_on_new_non_metadata_file"] = not run_gate(root, before_path, after_path, None, None)["pass"]

        after_path.write_text(json.dumps(after), encoding="utf-8")
        probe = base / "probe"
        (probe / "lib").mkdir(parents=True)
        (probe / "lib" / "bad.dart").write_text('resolver.openFileDescriptor(uri, "rwt")\n', encoding="utf-8")
        checks["fail_on_write_mode"] = bool(scan_static(probe)[0])
        (probe / "lib" / "bad.dart").write_text('final u = "file:///sdcard/book.epub";\n', encoding="utf-8")
        checks["fail_on_file_uri"] = bool(scan_static(probe)[0])
        (probe / "lib" / "bad.dart").write_text(
            'val pfd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)\n',
            encoding="utf-8",
        )
        checks["allow_direct_read_only_pfd"] = not scan_static(probe)[0]
        (probe / "lib" / "bad.dart").write_text(
            'val pfd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_WRITE)\n',
            encoding="utf-8",
        )
        checks["fail_on_direct_write_pfd"] = bool(scan_static(probe)[0])
    ok = all(checks.values())
    print(json.dumps({"tool": TOOL_VERSION, "selftest": ok, "checks": checks}, indent=2, sort_keys=True))
    return 0 if ok else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--root", type=Path, default=Path(__file__).resolve().parent.parent,
        help="repository root",
    )
    parser.add_argument("--before", type=Path, default=None, help="before inventory JSON")
    parser.add_argument("--after", type=Path, default=None, help="after inventory JSON")
    parser.add_argument("--fixture-dir", type=Path, default=None, help="live fixture directory to hash")
    parser.add_argument(
        "--out", type=Path, default=Path("build/no-copy-gate-verdict.json"),
        help="output verdict JSON path",
    )
    parser.add_argument("--selftest", action="store_true", help="run static and inventory self-tests")
    args = parser.parse_args()
    if args.selftest:
        return selftest(args.root.resolve())
    verdict = run_gate(args.root.resolve(), args.before, args.after, args.fixture_dir, args.out)
    print(json.dumps(verdict, indent=2, sort_keys=True))
    return 0 if verdict["pass"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
