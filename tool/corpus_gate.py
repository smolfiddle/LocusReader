#!/usr/bin/env python3
"""§3.13.2/§3.14.18, AC-382..AC-398: fail-closed local corpus gate.

Requires an explicitly provided LOCUS_CORPUS_ROOT (or --corpus-root) and the
committed relative-name/size/SHA-256 pin tool/corpus-expected.json. No user
bytes are committed or printed: the verdict is keyed by corpus SHA-256 only.
All JSON verdicts come from device/driver evidence or --runner, never invented.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shlex
import subprocess
import sys
import tempfile
from pathlib import Path

from fixtures import AZW3_UNSUPPORTED_COPY, base_fixtures, v11_fixtures

TOOL_VERSION = "corpus-gate/1"
PER_FILE_TIMEOUT_S = 120
MAX_PSS_MB = 512
TEST_AVD_RAM_MIB = 768
HEX64_RE = re.compile(r"^[0-9a-f]{64}$")
PIN_ALLOWED_TOP = frozenset({"tool", "purpose", "file_count", "total_bytes", "files"})
PIN_ALLOWED_ENTRY = frozenset({"name", "bytes", "sha256"})
MAGIC_SIGNATURES = (
    b"PK\x03\x04", b"%PDF-", b"\x89PNG\r\n\x1a\n", b"RIFF",
    b"\xff\xd8\xff", b"GIF87a", b"GIF89a", b"Rar!\x1a\x07", b"BOOKMOBI",
)


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def is_number(value: object) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def validate_pin(pin_path: Path) -> tuple[dict[str, dict[str, object]], list[str]]:
    """AC-382/383: validate the committed pin file; return name -> entry and failures."""
    failures: list[str] = []
    try:
        raw = pin_path.read_bytes()
        pin = json.loads(raw.decode("utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        return {}, [f"pin unreadable or invalid JSON: {exc}"]
    if not isinstance(pin, dict):
        return {}, ["pin root must be an object"]
    if pin.get("tool") != "corpus-expected/1":
        failures.append("pin tool must be corpus-expected/1")
    extra_top = set(pin) - PIN_ALLOWED_TOP
    if extra_top:
        failures.append(f"pin has unexpected top-level keys: {sorted(extra_top)}")
    entries = pin.get("files")
    if not isinstance(entries, list) or not entries:
        return {}, failures + ["pin files must be a non-empty list"]
    by_name: dict[str, dict[str, object]] = {}
    total_bytes = 0
    for item in entries:
        if not isinstance(item, dict):
            failures.append("pin entry is not an object")
            continue
        extra = set(item) - PIN_ALLOWED_ENTRY
        if extra:
            failures.append(f"pin entry has unexpected keys: {sorted(extra)}")
        name = item.get("name")
        size = item.get("bytes")
        digest = item.get("sha256")
        if not isinstance(name, str) or not name or "\\" in name:
            failures.append(f"invalid relative name: {name!r}")
            continue
        posix = Path(name)
        if posix.is_absolute() or ".." in posix.parts or "://" in name or name.startswith("~"):
            failures.append(f"unsafe relative name: {name!r}")
            continue
        if name in by_name:
            failures.append(f"duplicate pin name: {name!r}")
            continue
        if not isinstance(size, int) or isinstance(size, bool) or size < 0:
            failures.append(f"invalid size for {name!r}")
            continue
        if not isinstance(digest, str) or not HEX64_RE.match(digest):
            failures.append(f"invalid sha256 for {name!r}")
            continue
        if any(sig in name.encode("utf-8") for sig in MAGIC_SIGNATURES):
            failures.append(f"pin contains magic bytes in {name!r}")
        by_name[name] = {"name": name, "bytes": size, "sha256": digest}
        total_bytes += size
    if pin.get("file_count") != len(by_name):
        failures.append("pin file_count mismatch")
    if pin.get("total_bytes") != total_bytes:
        failures.append("pin total_bytes mismatch")
    if any(sig in raw for sig in MAGIC_SIGNATURES):
        failures.append("pin file contains embedded media magic bytes")
    return by_name, failures


def corpus_digest(by_name: dict[str, dict[str, object]]) -> str:
    canonical = json.dumps(
        [[entry["name"], entry["bytes"], entry["sha256"]] for _, entry in sorted(by_name.items())],
        separators=(",", ":"),
        ensure_ascii=False,
    )
    return sha256_bytes(canonical.encode("utf-8"))


def scan_live_corpus(root: Path, by_name: dict[str, dict[str, object]]) -> tuple[dict[str, str], list[str]]:
    failures: list[str] = []
    if not root.is_dir():
        return {}, [f"LOCUS_CORPUS_ROOT is not a directory: {root}"]
    live: dict[str, Path] = {}
    for path in root.rglob("*"):
        if path.is_symlink():
            failures.append(f"symlink in corpus root: {path.relative_to(root).as_posix()}")
            continue
        if path.is_file():
            name = path.relative_to(root).as_posix()
            live[name] = path
    missing = sorted(set(by_name) - set(live))
    extra = sorted(set(live) - set(by_name))
    if missing:
        failures.append(f"missing pinned corpus files ({len(missing)}): {missing[:5]}")
    if extra:
        failures.append(f"unpinned files in corpus root ({len(extra)}): {extra[:5]}")
    digests: dict[str, str] = {}
    for name, entry in by_name.items():
        path = live.get(name)
        if path is None:
            continue
        size = path.stat().st_size
        if size != entry["bytes"]:
            failures.append(f"size mismatch for {name!r}: {size} != {entry['bytes']}")
        digest = sha256_file(path)
        digests[digest] = name
        if digest != entry["sha256"]:
            failures.append(f"SHA-256 mismatch for {name!r}: {digest} != {entry['sha256']}")
    return digests, failures


def format_from_name(name: str) -> str:
    suffix = Path(name).suffix.lower()
    return {
        ".epub": "epub",
        ".pdf": "pdf",
        ".cbz": "cbz",
        ".cbr": "cbz",
        ".azw3": "azw3",
    }.get(suffix, "unknown")


def evaluate_record(record: dict[str, object], entry: dict[str, object]) -> dict[str, object]:
    """§3.14.18 format-specific and common mechanical PASS predicates."""
    checks: dict[str, bool] = {}
    fmt = str(record.get("format") or format_from_name(str(entry["name"])))
    name = str(entry["name"])
    expected_sha = str(entry["sha256"])

    checks["source_sha256_unchanged"] = record.get("source_sha256_after") == expected_sha
    for key in ("crash", "anr", "fatal_logcat", "oom_kill"):
        checks[f"zero_{key}"] = record.get(key) is False
    checks["timeout_120s"] = record.get("timeout_s") == PER_FILE_TIMEOUT_S
    elapsed = record.get("elapsed_s")
    checks["elapsed_within_120s"] = is_number(elapsed) and 0 <= elapsed <= PER_FILE_TIMEOUT_S
    pss = record.get("peak_pss_mb")
    checks["peak_pss_le_512mb"] = is_number(pss) and 0 <= pss <= MAX_PSS_MB
    if "avd_ram_mib" in record:
        checks["avd_ram_768mib"] = record.get("avd_ram_mib") == TEST_AVD_RAM_MIB
    checks["format_matches_name"] = fmt == format_from_name(name)

    if fmt == "epub":
        epub = record.get("epub") if isinstance(record.get("epub"), dict) else {}
        checks["epub_first_spine_non_blank"] = epub.get("first_spine_non_blank") is True
        scroll = epub.get("scroll_viewports")
        checks["epub_scroll_ge_1_viewport"] = is_number(scroll) and scroll >= 1.0
        cfi = epub.get("cfi_progress")
        checks["epub_cfi_strictly_increasing"] = (
            isinstance(cfi, list)
            and len(cfi) >= 2
            and all(is_number(v) for v in cfi)
            and all(b > a for a, b in zip(cfi, cfi[1:]))
        )
    elif fmt in ("pdf", "cbz"):
        paged = record.get("paged") if isinstance(record.get("paged"), dict) else {}
        checks["page1_non_blank"] = paged.get("page1_non_blank") is True
        checks["page2_non_blank"] = paged.get("page2_non_blank") is True
        indices = paged.get("page_indices")
        checks["page_index_advances"] = (
            isinstance(indices, list)
            and len(indices) >= 2
            and all(isinstance(v, int) and not isinstance(v, bool) for v in indices)
            and indices[0] == 1
            and all(b > a for a, b in zip(indices, indices[1:]))
        )
        views = paged.get("viewports")
        checks["viewport_fixed"] = (
            isinstance(views, list)
            and len(views) >= 2
            and all(
                isinstance(v, list)
                and len(v) == 2
                and all(isinstance(d, int) and d > 0 for d in v)
                for v in views
            )
            and all(v == views[0] for v in views)
        )
    elif fmt == "azw3":
        azw3 = record.get("azw3") if isinstance(record.get("azw3"), dict) else {}
        checks["azw3_exact_unsupported_copy"] = (
            azw3.get("unsupported_copy") == AZW3_UNSUPPORTED_COPY
            or azw3.get("browser_unsupported") is True
        )
        checks["azw3_no_decryption"] = azw3.get("decryption_attempted") is False
    else:
        checks["known_corpus_format"] = False

    failures = [key for key, ok in checks.items() if not ok]
    return {"format": fmt, "pass": not failures, "checks": checks, "failures": failures}


def load_evidence(evidence: Path | None, runner: str | None, by_name: dict[str, dict[str, object]],
                  root: Path) -> tuple[dict[str, dict[str, object]], list[str], str]:
    failures: list[str] = []
    records: dict[str, dict[str, object]] = {}
    if evidence is not None:
        if evidence.is_file():
            try:
                payload = json.loads(evidence.read_text(encoding="utf-8"))
            except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
                return {}, [f"evidence file unreadable: {exc}"], "invalid"
            candidates = payload.get("results") if isinstance(payload, dict) else None
            if isinstance(candidates, dict):
                records.update({str(k): v for k, v in candidates.items() if isinstance(v, dict)})
            elif isinstance(payload, dict) and HEX64_RE.match(str(payload.get("sha256", ""))):
                records[str(payload["sha256"])] = payload
            else:
                failures.append("evidence JSON must be keyed by corpus SHA-256")
        elif evidence.is_dir():
            for path in sorted(evidence.glob("*.json")):
                try:
                    payload = json.loads(path.read_text(encoding="utf-8"))
                except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
                    failures.append(f"evidence {path.name} invalid: {exc}")
                    continue
                if isinstance(payload, dict):
                    candidates = payload.get("results") if isinstance(payload, dict) else None
                    if isinstance(candidates, dict):
                        records.update({str(k): v for k, v in candidates.items() if isinstance(v, dict)})
                    elif isinstance(payload.get("sha256"), str):
                        records[payload["sha256"]] = payload
                    else:
                        records[path.stem] = payload
        else:
            failures.append(f"evidence path does not exist: {evidence}")
    if runner:
        for entry in sorted(by_name.values(), key=lambda e: str(e["name"])):
            name = str(entry["name"])
            digest = str(entry["sha256"])
            cmd_text = runner.format(
                name=name, sha256=digest, path=str(root / name), timeout=PER_FILE_TIMEOUT_S
            )
            try:
                proc = subprocess.run(
                    shlex.split(cmd_text),
                    capture_output=True,
                    text=True,
                    timeout=PER_FILE_TIMEOUT_S,
                    check=False,
                )
            except (OSError, subprocess.TimeoutExpired, ValueError) as exc:
                records[digest] = {"error": str(exc), "timeout_s": PER_FILE_TIMEOUT_S}
                continue
            if proc.returncode != 0:
                records[digest] = {"error": f"runner exit {proc.returncode}", "timeout_s": PER_FILE_TIMEOUT_S}
                continue
            try:
                payload = json.loads(proc.stdout)
            except json.JSONDecodeError as exc:
                records[digest] = {"error": f"runner stdout invalid JSON: {exc}", "timeout_s": PER_FILE_TIMEOUT_S}
                continue
            if isinstance(payload, dict):
                inner = payload.get("results")
                if isinstance(inner, dict) and digest in inner:
                    records[digest] = inner[digest]
                else:
                    records[digest] = payload
    if not evidence and not runner:
        failures.append("no per-file driver evidence or --runner provided (fail closed)")
    source = (
        "evidence+runner" if evidence is not None and runner
        else "runner" if runner
        else "evidence" if evidence is not None
        else "none"
    )
    return records, failures, source


def run_gate(
    root: Path | None,
    pin_path: Path,
    evidence: Path | None,
    runner: str | None,
    verdict_path: Path | None,
) -> dict[str, object]:
    failures: list[str] = []
    if root is None:
        failures.append("AC-384: LOCUS_CORPUS_ROOT must be explicitly provided")
    by_name, pin_failures = validate_pin(pin_path)
    failures.extend(pin_failures)
    digests: dict[str, str] = {}
    if root is not None:
        digests, scan_failures = scan_live_corpus(root, by_name)
        failures.extend(scan_failures)
    pin_bytes = pin_path.read_bytes() if pin_path.is_file() else b""
    results: dict[str, dict[str, object]] = {}
    evidence_source = "none"
    if by_name and root is not None:
        records, evidence_failures, evidence_source = load_evidence(evidence, runner, by_name, root)
        failures.extend(evidence_failures)
        for entry in sorted(by_name.values(), key=lambda e: str(e["name"])):
            digest = str(entry["sha256"])
            record = records.get(digest)
            if not isinstance(record, dict):
                results[digest] = {
                    "name": entry["name"],
                    "pass": False,
                    "checks": {},
                    "failures": ["missing per-file evidence"],
                }
                continue
            evaluated = evaluate_record(record, entry)
            results[digest] = {"name": entry["name"], **evaluated}
            if not evaluated["pass"]:
                failures.append(f"{digest[:12]} {entry['name']}: {','.join(evaluated['failures'])}")

    verdict: dict[str, object] = {
        "tool": TOOL_VERSION,
        "corpus_sha256": corpus_digest(by_name) if by_name else None,
        "pin_sha256": sha256_bytes(pin_bytes) if pin_bytes else None,
        "pin_file_count": len(by_name),
        "pin_total_bytes": sum(int(e["bytes"]) for e in by_name.values()),
        "live_file_count": len(digests),
        "timeout_s": PER_FILE_TIMEOUT_S,
        "max_pss_mb": MAX_PSS_MB,
        "avd_ram_mib": TEST_AVD_RAM_MIB,
        "evidence_source": evidence_source,
        "results": results,
        "pass": not failures,
        "failures": failures,
    }
    if verdict_path is not None:
        verdict_path.parent.mkdir(parents=True, exist_ok=True)
        verdict_path.write_text(json.dumps(verdict, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return verdict


def passing_record(entry: dict[str, object]) -> dict[str, object]:
    fmt = format_from_name(str(entry["name"]))
    common: dict[str, object] = {
        "format": fmt,
        "source_sha256_after": entry["sha256"],
        "crash": False,
        "anr": False,
        "fatal_logcat": False,
        "oom_kill": False,
        "timeout_s": PER_FILE_TIMEOUT_S,
        "elapsed_s": 2.5,
        "peak_pss_mb": 180,
        "avd_ram_mib": TEST_AVD_RAM_MIB,
    }
    if fmt == "epub":
        common["epub"] = {
            "first_spine_non_blank": True,
            "scroll_viewports": 1.4,
            "cfi_progress": [0.0, 0.25, 0.6, 1.0],
        }
    elif fmt in ("pdf", "cbz"):
        common["paged"] = {
            "page1_non_blank": True,
            "page2_non_blank": True,
            "page_indices": [1, 2],
            "viewports": [[1080, 1920], [1080, 1920]],
        }
    else:
        common["azw3"] = {
            "unsupported_copy": AZW3_UNSUPPORTED_COPY,
            "decryption_attempted": False,
        }
    return common


def selftest() -> int:
    """Exercise pin/live/evidence predicates with generated deterministic fixtures."""
    checks: dict[str, bool] = {}
    with tempfile.TemporaryDirectory(prefix="locus_corpus_gate_") as tmp:
        base = Path(tmp)
        root = base / "corpus"
        root.mkdir()
        fixtures = base_fixtures()
        fixtures.update(v11_fixtures())
        names = [
            "dtd_standalone.epub",
            "dtd_xxe_internal.epub",
            "large_6ch.epub",
            "sample.cbz",
            "sample_webp.cbz",
            "sample.pdf",
            "sample.epub",
            "sample.azw3",
        ]
        entries = []
        records = {}
        for name in names:
            data = fixtures[name]
            (root / name).write_bytes(data)
            entry = {"name": name, "bytes": len(data), "sha256": sha256_bytes(data)}
            entries.append(entry)
            records[entry["sha256"]] = passing_record(entry)
        pin = {
            "tool": "corpus-expected/1",
            "purpose": "selftest",
            "file_count": len(entries),
            "total_bytes": sum(e["bytes"] for e in entries),
            "files": entries,
        }
        pin_path = base / "corpus-expected.json"
        pin_path.write_text(json.dumps(pin, indent=2), encoding="utf-8")
        evidence = base / "evidence.json"
        evidence.write_text(json.dumps({"results": records}, indent=2), encoding="utf-8")

        checks["pass_on_valid_corpus"] = run_gate(
            root, pin_path, evidence, None, base / "verdict.json"
        )["pass"]
        checks["fail_closed_without_root"] = not run_gate(
            None, pin_path, evidence, None, None
        )["pass"]
        checks["fail_closed_without_evidence"] = not run_gate(
            root, pin_path, None, None, None
        )["pass"]

        extra = root / "unpinned.bin"
        extra.write_bytes(b"unexpected")
        checks["fail_on_extra_file"] = not run_gate(root, pin_path, evidence, None, None)["pass"]
        extra.unlink()

        mutations = {
            "epub_cfi": ("epub", "cfi_progress", [0.5, 0.5]),
            "epub_scroll": ("epub", "scroll_viewports", 0.5),
            "epub_blank": ("epub", "first_spine_non_blank", False),
            "paged_blank": ("paged", "page2_non_blank", False),
            "paged_index": ("paged", "page_indices", [1, 1]),
            "paged_viewport": ("paged", "viewports", [[1080, 1920], [720, 1280]]),
            "azw3_decrypt": ("azw3", "decryption_attempted", True),
            "azw3_copy": ("azw3", "unsupported_copy", "Unsupported format."),
        }
        for label, (group, key, bad_value) in mutations.items():
            target = next(e for e in entries if format_from_name(e["name"]) == (
                "epub" if group == "epub" else "azw3" if group == "azw3" else "pdf"
            ))
            digest = target["sha256"]
            original = records[digest][group][key]
            records[digest][group][key] = bad_value
            evidence.write_text(json.dumps({"results": records}, indent=2), encoding="utf-8")
            checks[f"fail_on_{label}"] = not run_gate(root, pin_path, evidence, None, None)["pass"]
            records[digest][group][key] = original

        audit_mutations = {
            "pss": ("peak_pss_mb", 513),
            "timeout": ("timeout_s", 121),
            "elapsed": ("elapsed_s", 121),
            "crash": ("crash", True),
            "anr": ("anr", True),
            "fatal_logcat": ("fatal_logcat", True),
            "oom": ("oom_kill", True),
            "sha": ("source_sha256_after", "0" * 64),
        }
        first = entries[0]["sha256"]
        for label, (key, bad_value) in audit_mutations.items():
            original = records[first][key]
            records[first][key] = bad_value
            evidence.write_text(json.dumps({"results": records}, indent=2), encoding="utf-8")
            checks[f"fail_on_{label}"] = not run_gate(root, pin_path, evidence, None, None)["pass"]
            records[first][key] = original

        # Source mutation must be detected even when driver claims unchanged hash.
        target = root / entries[0]["name"]
        target.write_bytes(target.read_bytes() + b"x")
        checks["fail_on_modified_source"] = not run_gate(root, pin_path, evidence, None, None)["pass"]

        evidence.write_text(json.dumps({"results": records}, indent=2), encoding="utf-8")
        checks["one_verdict_keyed_by_corpus_sha256"] = all(
            HEX64_RE.match(key) for key in run_gate(root, pin_path, evidence, None, None)["results"]
        )
    ok = all(checks.values())
    print(json.dumps({"tool": TOOL_VERSION, "selftest": ok, "checks": checks}, indent=2, sort_keys=True))
    return 0 if ok else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--corpus-root",
        type=Path,
        default=None,
        help="explicit corpus root (equivalent to LOCUS_CORPUS_ROOT environment variable)",
    )
    parser.add_argument(
        "--evidence",
        type=Path,
        default=None,
        help="JSON verdict or directory of per-file receipts keyed by corpus SHA-256",
    )
    parser.add_argument(
        "--runner",
        default=None,
        help="shlex command template with {name}, {sha256}, {path}, {timeout} (120 s)",
    )
    parser.add_argument(
        "--pin",
        type=Path,
        default=Path(__file__).resolve().parent / "corpus-expected.json",
        help="committed corpus pin file",
    )
    parser.add_argument(
        "--verdict",
        type=Path,
        default=Path("build/corpus-gate-verdict.json"),
        help="output path for the single JSON verdict",
    )
    parser.add_argument("--selftest", action="store_true", help="run mechanical predicate self-tests")
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    root = args.corpus_root
    env_root = os.environ.get("LOCUS_CORPUS_ROOT", "").strip()
    if root is None and env_root:
        root = Path(env_root)
    verdict = run_gate(root, args.pin, args.evidence, args.runner, args.verdict)
    print(json.dumps(verdict, indent=2, sort_keys=True))
    return 0 if verdict["pass"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
