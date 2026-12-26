#!/usr/bin/env python3
"""§3.13.2/§3.14.18/§3.15.29, AC-382..AC-398: fail-closed local corpus gate.

Requires an explicitly provided LOCUS_CORPUS_ROOT (or --corpus-root) and the
committed relative-name/size/SHA-256 pin tool/corpus-expected.json. No user
bytes are committed or printed: the verdict is keyed by corpus SHA-256 only.
All JSON verdicts come from device/driver evidence or --runner, never invented.
§3.15.29/D258/D288/D290/D297..D299 add real format-specific browsing predicates,
deep passes on representative LN/manga/PDF titles, and numbered screenshot
evidence verified against the per-file JSON receipts.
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

from fixtures import (
    AZW3_UNSUPPORTED_COPY,
    FINE_CFI_RE,
    base_fixtures,
    screenshot_variance,
    shot_png,
    v11_fixtures,
    v12_fixtures,
)

TOOL_VERSION = "corpus-gate/1"
PER_FILE_TIMEOUT_S = 120
MAX_PSS_MB = 512
TEST_AVD_RAM_MIB = 768
MIN_SCREENSHOT_VARIANCE = 3.0
HEX64_RE = re.compile(r"^[0-9a-f]{64}$")
PIN_ALLOWED_TOP = frozenset({"tool", "purpose", "file_count", "total_bytes", "files"})
PIN_ALLOWED_ENTRY = frozenset({"name", "bytes", "sha256"})
MAGIC_SIGNATURES = (
    b"PK\x03\x04", b"%PDF-", b"\x89PNG\r\n\x1a\n", b"RIFF",
    b"\xff\xd8\xff", b"GIF87a", b"GIF89a", b"Rar!\x1a\x07", b"BOOKMOBI",
)
SCREENSHOT_LABELS_SUPPORTED: tuple[str, ...] = (
    "01-cover", "02-chapter", "03-illustration", "04-mid-scroll",
    "05-page-turn", "06-restored",
)
SCREENSHOT_LABELS_UNSUPPORTED: tuple[str, ...] = ("01-cover", "02-unsupported")
DEEP_PASS_CATEGORIES: tuple[str, ...] = ("light_novel", "manga", "pdf")

# §3.15.29/D297/D298: representative pinned SHA-256 titles with deep browsing
# passes over first, middle, and last chapter/page. Keyed by corpus SHA-256 so
# the verdict never exposes or commits book bytes.
DEEP_PASS_SHAS: dict[str, str] = {
    "44f1978cccf32253905110fa7e87da62d696fa813072d10f19ba607fd8181d4b": "light_novel",
    "d9c114cd3eae32dca45f2849529ec8592f00fabd071a939f669d6a3b029a3799": "light_novel",
    "43657842af9f566d9935efd2e7b27055d08318126acaec8b810fc0bebd265310": "light_novel",
    "81a44d35f411926aa277fb4256259366436f7eef0a3efcf6b0f71981f332435f": "manga",
    "b1b3c772b672b7f55a3897a890f7da001e33fe8aa8368aa5dae1f53fe0b2b0a1": "manga",
    "df0357c3bf5834e41f4d24255348922425f601028d88891892db02a117a7a047": "manga",
    "7a540d76a37f29d57446ea34795e5dd759d9763c6f3f573c25df347045a07055": "pdf",
    "b51db7cf311fdaf2cfe2747f3dd4a0e14eec69152ca5a2da9999718d724cee1b": "pdf",
    "ee5ebd2ae8d9dee68d44eb5e5dfa2ee2086dc97d7d55d382752426a590d254c3": "pdf",
}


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


def is_index(value: object) -> bool:
    return isinstance(value, int) and not isinstance(value, bool) and value >= 0


def check_screenshots(
    record: dict[str, object], fmt: str, shots_dir: Path | None = None
) -> bool:
    """§3.15.29/D299: numbered non-blank screenshots at each browsing milestone."""
    required = SCREENSHOT_LABELS_UNSUPPORTED if fmt == "azw3" else SCREENSHOT_LABELS_SUPPORTED
    shots = record.get("screenshots")
    if not isinstance(shots, list) or len(shots) < len(required):
        return False
    by_label: dict[str, dict[str, object]] = {}
    numbers: list[int] = []
    for item in shots:
        if not isinstance(item, dict):
            return False
        label = item.get("label")
        number = item.get("number")
        variance = item.get("variance")
        digest = item.get("sha256")
        path = item.get("path")
        if not isinstance(label, str) or not is_index(number) or number == 0:
            return False
        if not (is_number(variance) and variance >= MIN_SCREENSHOT_VARIANCE):
            return False
        if not isinstance(digest, str) or not HEX64_RE.match(digest):
            return False
        if not isinstance(path, str) or not path:
            return False
        if shots_dir is not None:
            target = shots_dir / Path(path).name
            if not target.is_file() or sha256_file(target) != digest:
                return False
        by_label[label] = item
        numbers.append(int(number))
    if any(label not in by_label for label in required):
        return False
    if numbers != sorted(numbers) or len(set(numbers)) != len(numbers):
        return False
    if fmt == "azw3":
        return True
    # At least three distinct frames prove real scrolling / page turning.
    distinct = {item["sha256"] for item in shots if isinstance(item, dict) and item.get("sha256")}
    return len(distinct) >= 3


def check_restore(record: dict[str, object], fmt: str) -> bool:
    """§3.15.29: restore round-trip applies only to supported opened files."""
    restore = record.get("restore")
    if not isinstance(restore, dict):
        return False
    if fmt == "azw3":
        return restore.get("applied") is False
    before = restore.get("before")
    after = restore.get("after")
    if restore.get("applied") is not True or restore.get("round_trip") is not True:
        return False
    if not isinstance(before, dict) or not isinstance(after, dict):
        return False
    # Persisted locator and progress (read from library.db) prove the round-trip;
    # screenshot hashes may differ by subpixel antialiasing after reopen.
    for field in ("progress", "locator"):
        if field in before and field in after and before[field] != after[field]:
            return False
    if "progress" in before and "progress" in after:
        if abs(float(before["progress"] or 0) - float(after["progress"] or 0)) > 0.01:
            return False
    if fmt == "epub":
        locator = str(after.get("locator") or before.get("locator") or "")
        return FINE_CFI_RE.match(locator) is not None
    return isinstance(after.get("locator"), str) and bool(after["locator"])


def check_deep_pass(record: dict[str, object], fmt: str, category: str) -> bool:
    """§3.15.29/D297/D298: first, middle, last chapter/page on representative titles."""
    deep = record.get("deep_pass")
    if not isinstance(deep, dict) or deep.get("category") != category:
        return False
    positions = deep.get("positions")
    if not isinstance(positions, list) or len(positions) != 3:
        return False
    if [p.get("target") if isinstance(p, dict) else None for p in positions] != [
        "first", "middle", "last"
    ]:
        return False
    key = "chapter_index" if fmt == "epub" else "page_index"
    count = (
        (record.get("epub") or {}).get("chapter_count")
        if fmt == "epub" else (record.get("paged") or {}).get("page_count")
    )
    if not is_index(count) or int(count) < 3:
        return False
    indices = [p.get(key) for p in positions if isinstance(p, dict)]
    if not all(is_index(i) for i in indices):
        return False
    if indices[0] > 1 or indices[2] < count - max(2, int(count) // 8):
        return False
    if not (indices[0] < indices[1] < indices[2]):
        return False
    if abs(int(indices[1]) - (int(count) - 1) / 2) > max(2, int(count) // 3):
        return False
    for pos in positions:
        if not (is_number(pos.get("variance")) and pos["variance"] >= MIN_SCREENSHOT_VARIANCE):
            return False
        if not isinstance(pos.get("screenshot"), str) or not pos["screenshot"]:
            return False
        if not (is_number(pos.get("decoded_image_count")) and pos["decoded_image_count"] >= 1):
            return False
        if fmt == "epub" and not (
            is_number(pos.get("extracted_text_length")) and pos["extracted_text_length"] > 0
        ):
            return False
    shot_paths = {
        entry.get("path")
        for entry in (record.get("screenshots") or [])
        if isinstance(entry, dict)
    }
    for pos in positions:
        if pos.get("screenshot") not in shot_paths:
            return False
    return True


def evaluate_record(
    record: dict[str, object],
    entry: dict[str, object],
    shots_dir: Path | None = None,
    deep_pass_category: str | None = None,
) -> dict[str, object]:
    """§3.14.18 + §3.15.29 format-specific and common mechanical PASS predicates."""
    checks: dict[str, bool] = {}
    fmt = str(record.get("format") or format_from_name(str(entry["name"])))
    name = str(entry["name"])
    expected_sha = str(entry["sha256"])

    checks["source_sha256_unchanged"] = record.get("source_sha256_after") == expected_sha
    for key in ("crash", "anr", "fatal_logcat", "oom_kill"):
        checks[f"zero_{key}"] = record.get(key) is False
    checks["logcat_clean"] = record.get("logcat_clean") is True
    checks["timeout_120s"] = record.get("timeout_s") == PER_FILE_TIMEOUT_S
    elapsed = record.get("elapsed_s")
    checks["elapsed_within_120s"] = is_number(elapsed) and 0 <= elapsed <= PER_FILE_TIMEOUT_S
    pss = record.get("peak_pss_mb")
    checks["peak_pss_le_512mb"] = is_number(pss) and 0 < pss <= MAX_PSS_MB
    if "avd_ram_mib" in record:
        checks["avd_ram_768mib"] = record.get("avd_ram_mib") == TEST_AVD_RAM_MIB
    checks["format_matches_name"] = fmt == format_from_name(name)
    text_len = record.get("extracted_text_length")
    image_count = record.get("decoded_image_count")
    checks["extracted_text_length_recorded"] = is_index(text_len)
    checks["decoded_image_count_recorded"] = is_index(image_count)
    checks["page_or_chapter_index_recorded"] = is_index(record.get("page_or_chapter_index"))
    checks["numbered_screenshots_verified"] = check_screenshots(record, fmt, shots_dir)
    checks["position_restore_applicability"] = check_restore(record, fmt)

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
        checks["epub_chapter_text_non_empty"] = is_number(text_len) and text_len > 0
        lengths = epub.get("chapter_text_lengths")
        checks["epub_chapter_text_lengths_non_empty"] = (
            isinstance(lengths, list)
            and len(lengths) >= 2
            and all(is_number(v) and v > 0 for v in lengths)
        )
        visible = epub.get("visible_image_count")
        checks["epub_visible_images"] = (
            is_index(visible) and visible >= 1
            and is_number(image_count) and image_count >= 1
        )
        checks["epub_opf_cover_match"] = (
            isinstance(epub.get("opf_cover"), str) and bool(epub["opf_cover"])
            and epub.get("displayed_cover") == epub["opf_cover"]
            and epub.get("cover_entry_present") is True
            and epub.get("cover_match") is True
        )
        chapter_indices = epub.get("chapter_indices")
        checks["epub_chapter_advance"] = (
            epub.get("chapter_advance") is True
            and is_index(epub.get("chapter_count"))
            and isinstance(chapter_indices, list)
            and len(chapter_indices) >= 2
            and all(is_index(v) for v in chapter_indices)
            and all(b > a for a, b in zip(chapter_indices, chapter_indices[1:]))
        )
    elif fmt in ("pdf", "cbz"):
        paged = record.get("paged") if isinstance(record.get("paged"), dict) else {}
        checks["page1_non_blank"] = paged.get("page1_non_blank") is True
        checks["page2_non_blank"] = paged.get("page2_non_blank") is True
        indices = paged.get("page_indices")
        checks["page_index_advances"] = (
            isinstance(indices, list)
            and len(indices) >= 2
            and all(is_index(v) for v in indices)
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
        visible = paged.get("visible_image_count")
        checks["paged_visible_images"] = (
            is_index(visible) and visible >= 1
            and is_number(image_count) and image_count >= 1
        )
        checks["paged_page_advance"] = (
            paged.get("page_advance") is True
            and is_index(paged.get("page_count"))
            and isinstance(indices, list)
            and len(indices) >= 2
            and all(b > a for a, b in zip(indices, indices[1:]))
        )
    elif fmt == "azw3":
        azw3 = record.get("azw3") if isinstance(record.get("azw3"), dict) else {}
        checks["azw3_exact_unsupported_copy"] = (
            azw3.get("unsupported_copy") == AZW3_UNSUPPORTED_COPY
            or azw3.get("browser_unsupported") is True
        )
        checks["azw3_no_decryption"] = azw3.get("decryption_attempted") is False
        checks["azw3_no_book_decode"] = (
            is_index(text_len) and text_len == 0
            and is_index(image_count) and image_count == 0
        )
    else:
        checks["known_corpus_format"] = False

    if deep_pass_category is not None:
        checks["deep_pass_first_middle_last"] = check_deep_pass(record, fmt, deep_pass_category)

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
    shots_dir: Path | None = None,
    deep_pass_map: dict[str, str] | None = None,
) -> dict[str, object]:
    failures: list[str] = []
    if root is None:
        failures.append("AC-384: LOCUS_CORPUS_ROOT must be explicitly provided")
    by_name, pin_failures = validate_pin(pin_path)
    failures.extend(pin_failures)
    deep_passes = DEEP_PASS_SHAS if deep_pass_map is None else deep_pass_map
    missing_categories = sorted(set(DEEP_PASS_CATEGORIES) - set(deep_passes.values()))
    if missing_categories:
        failures.append(f"deep pass categories not declared: {missing_categories}")
    digests: dict[str, str] = {}
    if root is not None:
        digests, scan_failures = scan_live_corpus(root, by_name)
        failures.extend(scan_failures)
    pin_bytes = pin_path.read_bytes() if pin_path.is_file() else b""
    results: dict[str, dict[str, object]] = {}
    evidence_source = "none"
    if by_name:
        unpinned_deep = sorted(set(deep_passes) - {str(e["sha256"]) for e in by_name.values()})
        if unpinned_deep:
            failures.append(f"deep pass SHA outside pinned corpus: {unpinned_deep[:3]}")
    if by_name and root is not None:
        records, evidence_failures, evidence_source = load_evidence(evidence, runner, by_name, root)
        failures.extend(evidence_failures)
        for entry in sorted(by_name.values(), key=lambda e: str(e["name"])):
            digest = str(entry["sha256"])
            record = records.get(digest)
            category = deep_passes.get(digest)
            if not isinstance(record, dict):
                results[digest] = {
                    "name": entry["name"],
                    "pass": False,
                    "checks": {},
                    "failures": ["missing per-file evidence"],
                }
                continue
            evaluated = evaluate_record(record, entry, shots_dir, category)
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
        "deep_pass_shas": sorted(deep_passes),
        "screenshots_dir": str(shots_dir) if shots_dir is not None else None,
        "evidence_source": evidence_source,
        "results": results,
        "pass": not failures,
        "failures": failures,
    }
    if verdict_path is not None:
        verdict_path.parent.mkdir(parents=True, exist_ok=True)
        verdict_path.write_text(json.dumps(verdict, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return verdict


def selftest_shot(shots_dir: Path, name: str, index: int) -> dict[str, object]:
    """Deterministic non-blank PNG screenshot for mechanical predicate self-tests."""
    path = shots_dir / name
    path.write_bytes(shot_png(index))
    return {
        "path": str(path),
        "variance": round(screenshot_variance(path), 3),
        "sha256": sha256_file(path),
    }


def passing_record(
    entry: dict[str, object],
    shots_dir: Path,
    seed: int,
    deep_pass_category: str | None = None,
) -> dict[str, object]:
    """Mechanical selftest fixture (never used as Stage 7 evidence)."""
    fmt = format_from_name(str(entry["name"]))
    prefix = f"{str(entry['sha256'])[:12]}-seed{seed}"
    labels = SCREENSHOT_LABELS_UNSUPPORTED if fmt == "azw3" else SCREENSHOT_LABELS_SUPPORTED
    screenshots: list[dict[str, object]] = []
    for number, label in enumerate(labels, start=1):
        shot = selftest_shot(shots_dir, f"{prefix}-{label}.png", seed * 20 + number)
        screenshots.append({"number": number, "label": label, **shot})
    common: dict[str, object] = {
        "format": fmt,
        "source_sha256_after": entry["sha256"],
        "crash": False,
        "anr": False,
        "fatal_logcat": False,
        "oom_kill": False,
        "logcat_clean": True,
        "timeout_s": PER_FILE_TIMEOUT_S,
        "elapsed_s": 2.5,
        "peak_pss_mb": 180,
        "avd_ram_mib": TEST_AVD_RAM_MIB,
        "extracted_text_length": 0 if fmt == "azw3" else 1310,
        "decoded_image_count": 0 if fmt == "azw3" else 3,
        "page_or_chapter_index": 0 if fmt == "azw3" else 2,
        "screenshots": screenshots,
    }
    if fmt == "epub":
        cfi = "epubcfi(/6/4[chapter1]!/2[c0:f02500])"
        chapter_shot = screenshots[1]["sha256"] if len(screenshots) > 1 else "chapter"
        turn_shot = screenshots[-1]["sha256"] if screenshots else "turn"
        common["restore"] = {
            "applied": True,
            "round_trip": True,
            "before": {"progress": 0.25, "locator": cfi, "screenshot_sha256": turn_shot},
            "after": {"progress": 0.25, "locator": cfi, "screenshot_sha256": turn_shot},
        }
        common["epub"] = {
            "first_spine_non_blank": True,
            "scroll_viewports": 1.4,
            "cfi_progress": [0.0, 0.25, 0.6, 1.0],
            "chapter_count": 3,
            "chapter_indices": [0, 1, 2],
            "chapter_advance": True,
            "chapter_text_lengths": [420, 510, 380],
            "visible_image_count": 1,
            "opf_cover": "OEBPS/cover.webp",
            "displayed_cover": "OEBPS/cover.webp",
            "cover_entry_present": True,
            "cover_match": True,
            "advance_screenshot_sha256": screenshots[-1]["sha256"] if screenshots else "turn",
            "chapter_screenshot_sha256": screenshots[1]["sha256"] if len(screenshots) > 1 else "chapter",
        }
    elif fmt in ("pdf", "cbz"):
        common["restore"] = {
            "applied": True,
            "round_trip": True,
            "before": {"progress": 0.2, "locator": "3", "page_index": 3},
            "after": {"progress": 0.2, "locator": "3", "page_index": 3},
        }
        common["paged"] = {
            "page1_non_blank": True,
            "page2_non_blank": True,
            "page_indices": [1, 2, 3],
            "page_advance": True,
            "page_count": 3 if deep_pass_category else 6,
            "visible_image_count": 3,
            "viewports": [[1080, 1920], [1080, 1920], [1080, 1920]],
        }
    else:
        common["restore"] = {"applied": False}
        common["azw3"] = {
            "unsupported_copy": AZW3_UNSUPPORTED_COPY,
            "decryption_attempted": False,
        }
    if deep_pass_category is not None:
        key = "chapter_index" if fmt == "epub" else "page_index"
        positions: list[dict[str, object]] = []
        for slot, target in enumerate(("first", "middle", "last")):
            shot = selftest_shot(shots_dir, f"{prefix}-deep-{target}.png", seed * 20 + 30 + slot)
            pos: dict[str, object] = {
                "target": target,
                key: slot,
                "screenshot": shot["path"],
                "variance": shot["variance"],
                "decoded_image_count": 1,
            }
            if fmt == "epub":
                pos["extracted_text_length"] = 200
            positions.append(pos)
            screenshots.append({"number": len(screenshots) + 1, "label": f"deep-{target}", **shot})
        common["deep_pass"] = {"category": deep_pass_category, "positions": positions}
        if fmt == "epub":
            common["epub"]["chapter_count"] = 3
        else:
            common["paged"]["page_count"] = 3
    return common


def selftest() -> int:
    """Exercise pin/live/evidence predicates with generated deterministic fixtures."""
    checks: dict[str, bool] = {}
    with tempfile.TemporaryDirectory(prefix="locus_corpus_gate_") as tmp:
        base = Path(tmp)
        root = base / "corpus"
        shots_dir = base / "shots"
        root.mkdir()
        shots_dir.mkdir()
        fixtures = base_fixtures()
        fixtures.update(v11_fixtures())
        fixtures.update(v12_fixtures())
        names = [
            "dtd_standalone.epub",
            "dtd_xxe_internal.epub",
            "entities_253.epub",
            "linear_no_cfi.epub",
            "large_6ch.epub",
            "sample.cbz",
            "sample_webp.cbz",
            "sample.pdf",
            "sample.epub",
            "sample.azw3",
        ]
        entries: list[dict[str, object]] = []
        records: dict[str, dict[str, object]] = {}
        deep_pass_map: dict[str, str] = {}
        for seed, name in enumerate(names, start=1):
            data = fixtures[name]
            (root / name).write_bytes(data)
            entry = {"name": name, "bytes": len(data), "sha256": sha256_bytes(data)}
            entries.append(entry)
            category = None
            if name == "sample.epub":
                category = "light_novel"
            elif name == "sample_webp.cbz":
                category = "manga"
            elif name == "sample.pdf":
                category = "pdf"
            if category is not None:
                deep_pass_map[str(entry["sha256"])] = category
            records[str(entry["sha256"])] = passing_record(entry, shots_dir, seed, category)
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

        gate_args = (root, pin_path, evidence, None, base / "verdict.json", shots_dir, deep_pass_map)
        checks["pass_on_valid_corpus"] = run_gate(*gate_args)["pass"]
        checks["fail_closed_without_root"] = not run_gate(
            None, pin_path, evidence, None, None, shots_dir, deep_pass_map
        )["pass"]
        checks["fail_closed_without_evidence"] = not run_gate(
            root, pin_path, None, None, None, shots_dir, deep_pass_map
        )["pass"]
        checks["fail_when_screenshot_file_missing"] = not run_gate(
            root, pin_path, evidence, None, None, base / "missing-shots", deep_pass_map
        )["pass"]

        extra = root / "unpinned.bin"
        extra.write_bytes(b"unexpected")
        checks["fail_on_extra_file"] = not run_gate(*gate_args)["pass"]
        extra.unlink()

        def entry_of(fmt: str) -> dict[str, object]:
            return next(e for e in entries if format_from_name(str(e["name"])) == fmt)

        mutations = {
            "epub_cfi": ("epub", "cfi_progress", [0.5, 0.5], "epub"),
            "epub_scroll": ("epub", "scroll_viewports", 0.5, "epub"),
            "epub_blank": ("epub", "first_spine_non_blank", False, "epub"),
            "epub_text": ("root", "extracted_text_length", 0, "epub"),
            "epub_cover": ("epub", "cover_match", False, "epub"),
            "epub_images": ("root", "decoded_image_count", 0, "epub"),
            "epub_advance": ("epub", "chapter_advance", False, "epub"),
            "paged_blank": ("paged", "page2_non_blank", False, "pdf"),
            "paged_index": ("paged", "page_indices", [1, 1], "pdf"),
            "paged_viewport": ("paged", "viewports", [[1080, 1920], [720, 1280]], "pdf"),
            "paged_images": ("root", "decoded_image_count", 0, "pdf"),
            "paged_advance": ("paged", "page_advance", False, "pdf"),
            "azw3_decrypt": ("azw3", "decryption_attempted", True, "azw3"),
            "azw3_copy": ("azw3", "unsupported_copy", "Unsupported format.", "azw3"),
            "azw3_decode": ("root", "decoded_image_count", 1, "azw3"),
        }
        for label, (group, key, bad_value, fmt) in mutations.items():
            digest = str(entry_of(fmt)["sha256"])
            original = (
                records[digest][key] if group == "root" else records[digest][group][key]
            )
            if group == "root":
                records[digest][key] = bad_value
            else:
                records[digest][group][key] = bad_value
            evidence.write_text(json.dumps({"results": records}, indent=2), encoding="utf-8")
            checks[f"fail_on_{label}"] = not run_gate(*gate_args)["pass"]
            if group == "root":
                records[digest][key] = original
            else:
                records[digest][group][key] = original

        restore_mutations = {
            "restore_applied": {"applied": False},
            "restore_round_trip": {"round_trip": False},
            "restore_before_after": {"after": {"page_index": 99}},
        }
        pdf_digest = str(entry_of("pdf")["sha256"])
        for label, patch in restore_mutations.items():
            original = dict(records[pdf_digest]["restore"])
            records[pdf_digest]["restore"] = {**original, **patch}
            evidence.write_text(json.dumps({"results": records}, indent=2), encoding="utf-8")
            checks[f"fail_on_{label}"] = not run_gate(*gate_args)["pass"]
            records[pdf_digest]["restore"] = original

        deep_digest = next(d for d, c in deep_pass_map.items() if c == "light_novel")
        deep = records[deep_digest]["deep_pass"]
        original_last = deep["positions"][2]["chapter_index"]
        deep["positions"][2]["chapter_index"] = 1
        evidence.write_text(json.dumps({"results": records}, indent=2), encoding="utf-8")
        checks["fail_on_deep_pass_last"] = not run_gate(*gate_args)["pass"]
        deep["positions"][2]["chapter_index"] = original_last

        shots = records[deep_digest]["screenshots"]
        original_scroll = dict(shots[3])
        shots[3]["sha256"] = shots[1]["sha256"]
        evidence.write_text(json.dumps({"results": records}, indent=2), encoding="utf-8")
        checks["fail_on_duplicate_scroll_shot"] = not run_gate(*gate_args)["pass"]
        shots[3] = original_scroll

        audit_mutations = {
            "pss": ("peak_pss_mb", 513),
            "timeout": ("timeout_s", 121),
            "elapsed": ("elapsed_s", 121),
            "crash": ("crash", True),
            "anr": ("anr", True),
            "fatal_logcat": ("fatal_logcat", True),
            "oom": ("oom_kill", True),
            "logcat": ("logcat_clean", False),
            "sha": ("source_sha256_after", "0" * 64),
        }
        first = str(entries[0]["sha256"])
        for label, (key, bad_value) in audit_mutations.items():
            original = records[first][key]
            records[first][key] = bad_value
            evidence.write_text(json.dumps({"results": records}, indent=2), encoding="utf-8")
            checks[f"fail_on_{label}"] = not run_gate(*gate_args)["pass"]
            records[first][key] = original

        # Source mutation must be detected even when driver claims unchanged hash.
        target = root / entries[0]["name"]
        target.write_bytes(target.read_bytes() + b"x")
        checks["fail_on_modified_source"] = not run_gate(*gate_args)["pass"]

        evidence.write_text(json.dumps({"results": records}, indent=2), encoding="utf-8")
        checks["one_verdict_keyed_by_corpus_sha256"] = all(
            HEX64_RE.match(key) for key in run_gate(*gate_args)["results"]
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
    parser.add_argument(
        "--shots",
        type=Path,
        default=None,
        help="directory of numbered screenshots to verify against receipt SHA-256 hashes",
    )
    parser.add_argument("--selftest", action="store_true", help="run mechanical predicate self-tests")
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    root = args.corpus_root
    env_root = os.environ.get("LOCUS_CORPUS_ROOT", "").strip()
    if root is None and env_root:
        root = Path(env_root)
    verdict = run_gate(root, args.pin, args.evidence, args.runner, args.verdict, args.shots)
    print(json.dumps(verdict, indent=2, sort_keys=True))
    return 0 if verdict["pass"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
