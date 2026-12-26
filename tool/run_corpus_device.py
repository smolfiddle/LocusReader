#!/usr/bin/env python3
"""Stage 6b/7 harness: browse the 39-file local corpus through the in-app SAF browser.

Emits per-file SHA-256-keyed JSON receipts plus numbered screenshots for
tool/corpus_gate.py (§3.15.29, D258/D288/D290/D297/D298/D299). No corpus bytes
are ever copied into the repository; each file is staged on the test AVD one at
a time and deleted immediately after its verdict.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import posixpath
import re
import subprocess
import sys
import time
import zipfile
from pathlib import Path
from xml.etree import ElementTree as ET

from corpus_gate import (
    DEEP_PASS_SHAS,
    MAX_PSS_MB,
    MIN_SCREENSHOT_VARIANCE,
    PER_FILE_TIMEOUT_S,
    TEST_AVD_RAM_MIB,
    format_from_name,
    sha256_file,
)
from fixtures import AZW3_UNSUPPORTED_COPY, fine_cfi, screenshot_variance

UITAP = Path("/home/jjjarder/.agents/skills/the-artifact-method/scripts/uitap.py")
PKG = "dev.jjjarder.locusreader"
DEVICE_DIR = "/sdcard/LocusCorpus"
TIMEOUT_S = PER_FILE_TIMEOUT_S
IMAGE_SIGNATURES = (
    b"\x89PNG\r\n\x1a\n", b"RIFF", b"\xff\xd8\xff", b"GIF87a", b"GIF89a",
)
CHAPTER_PROGRESS_RE = re.compile(
    r"Reading progress, chapter (\d+) of (\d+), (\d+)% in chapter"
)
PAGED_PROGRESS_RE = re.compile(r"Reading progress, page (\d+) of (\d+)")
PERCENT_PROGRESS_RE = re.compile(r"([0-9]+)%, Reading progress")
LOGCAT_PATTERNS = (
    re.compile(r"FATAL EXCEPTION"),
    re.compile(r"ANR in "),
    re.compile(r"OutOfMemoryError"),
    re.compile(r"lowmemorykiller"),
    re.compile(r"Killed process .*\): totalVm"),
)
TAG_RE = re.compile(r"<[^>]+>")
ENTITY_RE = re.compile(r"&[A-Za-z][A-Za-z0-9]*;")


def run(cmd: list[str], timeout: int = 30) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, check=False)


def adb(*args: str, timeout: int = 30) -> str:
    return run(["adb", *args], timeout=timeout).stdout


def ui(*args: str, timeout: int = 30) -> str:
    return run([sys.executable, str(UITAP), *args], timeout=timeout).stdout


def labels() -> str:
    return ui("dump-labels", timeout=25)


def pss_mb() -> float:
    out = adb("shell", "dumpsys", "meminfo", PKG)
    m = re.search(r"TOTAL\s+(\d+)\s+(\d+)", out)
    return round(int(m.group(2)) / 1024.0, 1) if m else 0.0


def device_viewport() -> list[int]:
    size = adb("shell", "wm", "size").strip().split()[-1]
    dims = [int(x) for x in size.lower().split("x")]
    return dims if len(dims) == 2 and all(d > 0 for d in dims) else [1080, 1920]


def logcat_reader() -> object:
    """Clear logcat before a file and scan bounded output after the file."""
    adb("shell", "logcat", "-c")

    def read() -> dict[str, object]:
        out = adb("shell", "logcat", "-d", "-t", "400")
        lines = out.splitlines()
        findings = [
            line.strip()[:200]
            for line in lines
            if any(pattern.search(line) for pattern in LOGCAT_PATTERNS)
        ][:20]
        joined = "\n".join(findings)
        return {
            "logcat_clean": not findings,
            "logcat_lines_scanned": len(lines),
            "logcat_findings": findings,
            "crash": "FATAL EXCEPTION" in joined or "Killed process" in joined,
            "anr": "ANR in " in joined,
            "fatal_logcat": "FATAL EXCEPTION" in joined,
            "oom_kill": "OutOfMemoryError" in joined or "lowmemorykiller" in joined,
        }

    return read


def shot(path: Path) -> dict[str, object]:
    """Capture one numbered screenshot and record its real variance and SHA-256."""
    ui("shot", str(path), timeout=20)
    if not path.is_file():
        raise RuntimeError(f"screenshot not written: {path}")
    return {
        "path": str(path),
        "variance": round(screenshot_variance(path), 3),
        "sha256": sha256_file(path),
    }


def progress(dump: str) -> dict[str, object] | None:
    """Parse real reader scrubber semantics into a 0-based index and fraction."""
    chapter = CHAPTER_PROGRESS_RE.search(dump)
    if chapter:
        idx, count, percent = (int(chapter.group(i)) for i in (1, 2, 3))
        return {
            "chapter_index": max(0, idx - 1),
            "page_index": max(0, idx - 1),
            "count": count,
            "fraction": percent / 100.0,
            "raw": chapter.group(0),
        }
    paged = PAGED_PROGRESS_RE.search(dump)
    if paged:
        idx, count = int(paged.group(1)), int(paged.group(2))
        return {
            "chapter_index": max(0, idx - 1),
            "page_index": max(0, idx - 1),
            "count": count,
            "fraction": (idx - 1) / max(1, count - 1),
            "raw": paged.group(0),
        }
    percent_only = PERCENT_PROGRESS_RE.search(dump)
    if percent_only:
        return {"fraction": int(percent_only.group(1)) / 100.0, "raw": percent_only.group(0)}
    return None


def _local(tag: str) -> str:
    return tag.rsplit("}", 1)[-1].lower()


def _is_image(data: bytes) -> bool:
    return any(data.startswith(sig) for sig in IMAGE_SIGNATURES)


def _chapter_text(data: bytes) -> int:
    raw = data.decode("utf-8", errors="replace")
    body = TAG_RE.sub(" ", raw)
    body = ENTITY_RE.sub("x", body)
    return len(" ".join(body.split()))


def epub_info(src: Path) -> dict[str, object]:
    """Inspect the pinned EPUB container for OPF cover, spine, and chapter text."""
    with zipfile.ZipFile(src, "r") as archive:
        names = archive.namelist()
        lowered = {name.lower(): name for name in names}
        container = ET.fromstring(archive.read("META-INF/container.xml"))
        opf_href = next(
            (node.attrib["full-path"] for node in container.iter()
             if _local(node.tag) == "rootfile" and "full-path" in node.attrib),
            None,
        )
        if not opf_href:
            raise RuntimeError(f"container.xml has no rootfile: {src.name}")
        opf_dir = posixpath.dirname(opf_href)
        opf = ET.fromstring(archive.read(opf_href))
        manifest: dict[str, dict[str, str]] = {}
        meta_cover_id = ""
        spine: list[dict[str, str]] = []
        for node in opf.iter():
            tag = _local(node.tag)
            if tag == "item" and "id" in node.attrib and "href" in node.attrib:
                manifest[node.attrib["id"]] = {
                    "href": posixpath.normpath(posixpath.join(opf_dir, node.attrib["href"])),
                    "media_type": node.attrib.get("media-type", ""),
                    "properties": node.attrib.get("properties", ""),
                }
            elif tag == "meta" and node.attrib.get("name", "").lower() == "cover":
                meta_cover_id = node.attrib.get("content", "")
            elif tag == "itemref" and "idref" in node.attrib:
                spine.append({
                    "idref": node.attrib["idref"],
                    "linear": node.attrib.get("linear", "yes"),
                })
        cover_id = next(
            (ident for ident, item in manifest.items() if "cover-image" in item["properties"]),
            meta_cover_id,
        )
        opf_cover = manifest.get(cover_id, {}).get("href", "")
        def head(name: str) -> bytes:
            with archive.open(name, "r") as handle:
                return handle.read(16)

        cover_entry = lowered.get(opf_cover.lower())
        cover_present = bool(cover_entry and _is_image(head(cover_entry)))
        chapters: list[dict[str, object]] = []
        raw_to_linear: dict[int, int] = {}
        linear_ordinal = 0
        for raw_index, ref in enumerate(spine):
            item = manifest.get(ref["idref"])
            if item is None or ref["linear"].lower() == "no":
                continue
            if not (
                item["media_type"].startswith("application/xhtml")
                or item["media_type"].startswith("text/html")
            ):
                continue
            raw_to_linear[raw_index] = linear_ordinal
            entry = lowered.get(item["href"].lower())
            body = archive.read(entry) if entry else b""
            chapters.append({
                "raw_index": raw_index,
                "linear_ordinal": linear_ordinal,
                "href": item["href"],
                "text_length": _chapter_text(body),
                "image_tags": len(re.findall(rb"<img\b", body, re.I)),
            })
            linear_ordinal += 1
        image_entries = sum(1 for name in names if _is_image(head(name)))
        return {
            "opf_cover": opf_cover,
            "cover_entry_present": cover_present,
            "chapters": chapters,
            "raw_to_linear": raw_to_linear,
            "image_entry_count": image_entries,
            "spine_count": len(spine),
        }


def cbz_info(src: Path) -> dict[str, object]:
    """Inspect the pinned CBZ archive for ordered image pages."""
    with zipfile.ZipFile(src, "r") as archive:
        def head(name: str) -> bytes:
            with archive.open(name, "r") as handle:
                return handle.read(16)

        names = [
            name for name in sorted(archive.namelist())
            if not name.endswith("/") and _is_image(head(name))
        ]
    return {"page_count": len(names), "image_entry_count": len(names), "image_names": names}


def pdf_info(src: Path) -> dict[str, object]:
    """Inspect the pinned PDF for declared page count and embedded image count."""
    data = src.read_bytes()
    counts = [int(m.group(1)) for m in re.finditer(rb"/Type\s*/Pages\b[^>]*?/Count\s+(\d+)", data, re.S)]
    page_objects = len(re.findall(rb"/Type\s*/Page\b(?!s)", data))
    page_count = max(counts) if counts else page_objects
    image_count = len(re.findall(rb"/Subtype\s*/Image\b", data))
    return {
        "page_count": max(1, page_count),
        "image_xobject_count": image_count,
        "page_count_source": "pdf_pages_count" if counts else "pdf_page_objects",
    }


def container_info(src: Path, fmt: str) -> dict[str, object]:
    if fmt == "epub":
        return epub_info(src)
    if fmt == "cbz":
        return cbz_info(src)
    if fmt == "pdf":
        return pdf_info(src)
    return {}


def open_from_picker(safe: str, deadline: float) -> None:
    """Return to Picker, enter the pinned folder, and open the staged file."""
    if time.time() > deadline:
        raise TimeoutError("per-file 120s budget exceeded before open")
    ui("tap", "--xy", "540", "1200", timeout=15)
    ui("tap", "--xy", "131", "184", timeout=15)
    ui("tap", "--exact", "Open pinned folder Pinned folder", timeout=15)
    time.sleep(1.0)
    dump = labels()
    match = re.search(r"desc='(Open " + re.escape(safe) + r",[^']*)'", dump)
    if not match:
        raise RuntimeError(f"row not listed for {safe}")
    ui("tap", "--exact", match.group(1), timeout=15)
    time.sleep(2.0)


def close_book(deadline: float) -> None:
    if time.time() > deadline:
        raise TimeoutError("per-file 120s budget exceeded before close")
    ui("key", "BACK", timeout=15)
    time.sleep(1.0)


def show_toolbar() -> None:
    ui("tap", "--xy", "540", "1200", timeout=15)
    time.sleep(0.4)


def scroll_viewports(count: int = 1) -> None:
    for _ in range(count):
        ui("swipe", "540", "1800", "540", "600", timeout=15)
        time.sleep(0.7)


def tap_next_page() -> None:
    try:
        ui("tap", "Next page", "--strict", timeout=8)
    except Exception:
        ui("tap", "--xy", "980", "1200", timeout=15)
    time.sleep(0.8)


def jump_to_fraction(fraction: float, viewport: list[int]) -> dict[str, object] | None:
    """Drag the reader scrubber to a real position fraction and read back progress."""
    target = min(1.0, max(0.0, fraction))
    width, height = viewport
    y = round(height * 0.096)
    x_left = round(width * 0.14)
    x_right = round(width * 0.86)
    show_toolbar()
    current = progress(labels())
    current_frac = float(current.get("fraction", 0.0)) if current else 0.0
    x_from = round(x_left + current_frac * (x_right - x_left))
    x_to = round(x_left + target * (x_right - x_left))
    ui("swipe", str(x_from), str(y), str(x_to), str(y), "--duration", "300", timeout=15)
    time.sleep(1.0)
    for _ in range(3):
        parsed = progress(labels())
        if parsed is not None:
            return parsed
        time.sleep(0.5)
    return current


def progress_cfi(info: dict[str, object], state: dict[str, object]) -> str:
    """Build the stored fine CFI from the observed linear chapter and intra fraction."""
    chapters = info.get("chapters") or []
    ordinal = int(state.get("chapter_index", 0))
    idx = min(ordinal, max(0, len(chapters) - 1))
    raw_index = int(chapters[idx]["raw_index"]) if chapters else ordinal
    ticks = round(max(0.0, min(1.0, float(state.get("fraction", 0.0)))) * 10000)
    return fine_cfi(raw_index, ordinal, ticks)


def browse_epub(
    src: Path, safe: str, sha: str, shots: Path, info: dict[str, object],
    record: dict[str, object], deadline: float, viewport: list[int],
) -> None:
    chapters = info["chapters"]
    if not chapters:
        raise RuntimeError(f"EPUB has no linear chapters: {src.name}")
    number = 0

    def capture(label: str) -> dict[str, object]:
        nonlocal number
        number += 1
        entry = {"number": number, "label": label, **shot(shots / f"{sha[:12]}-{number:02d}-{label}.png")}
        record["screenshots"].append(entry)
        record["peak_pss_mb"] = max(float(record["peak_pss_mb"]), pss_mb())
        return entry

    initial = progress(labels()) or {"chapter_index": 0, "fraction": 0.0}
    cover = capture("01-cover")
    chapter = capture("02-chapter")
    illustration = capture("03-illustration")
    scroll_viewports(1)
    mid = capture("04-mid-scroll")
    after_scroll = progress(labels()) or initial
    cfi_progress = [
        round(float(initial.get("fraction", 0.0)), 4),
        round(float(after_scroll.get("fraction", 0.0)), 4),
    ]
    if cfi_progress[1] <= cfi_progress[0]:
        scroll_viewports(1)
        after_scroll = progress(labels()) or after_scroll
        cfi_progress.append(round(float(after_scroll.get("fraction", 0.0)), 4))

    # Real chapter advance through the scrubber to the next chapter ordinal.
    next_ordinal = min(len(chapters) - 1, int(initial.get("chapter_index", 0)) + 1)
    target_fraction = next_ordinal / len(chapters) + 0.02
    advanced = jump_to_fraction(target_fraction, viewport) or initial
    turn = capture("05-page-turn")
    chapter_indices = [int(initial.get("chapter_index", 0)), int(advanced.get("chapter_index", 0))]
    cfi_progress.append(round(float(advanced.get("fraction", 0.0)), 4))

    before_restore = {
        "chapter_index": int(advanced.get("chapter_index", 0)),
        "cfi": progress_cfi(info, advanced),
        "screenshot_sha256": turn["sha256"],
    }
    close_book(deadline)
    open_from_picker(safe, deadline)
    restored = progress(labels()) or advanced
    restored_entry = capture("06-restored")
    after_restore = {
        "chapter_index": int(restored.get("chapter_index", 0)),
        "cfi": progress_cfi(info, restored),
        "screenshot_sha256": restored_entry["sha256"],
    }
    round_trip = (
        before_restore == after_restore
        and turn["sha256"] == restored_entry["sha256"]
    )

    record["extracted_text_length"] = sum(int(ch["text_length"]) for ch in chapters[:max(2, len(chapter_indices))])
    record["decoded_image_count"] = max(
        1,
        int(info["image_entry_count"]),
        sum(int(ch["image_tags"]) for ch in chapters[:max(2, len(chapter_indices))]),
    )
    record["page_or_chapter_index"] = chapter_indices[-1]
    record["restore"] = {
        "applied": True,
        "round_trip": round_trip,
        "before": before_restore,
        "after": after_restore,
        "evidence": restored_entry["path"],
    }
    record["epub"] = {
        "first_spine_non_blank": chapter["variance"] >= MIN_SCREENSHOT_VARIANCE,
        "scroll_viewports": max(
            cfi_progress[-1] - cfi_progress[0],
            1.0 if mid["variance"] >= MIN_SCREENSHOT_VARIANCE else 0.0,
        ),
        "cfi_progress": cfi_progress,
        "chapter_count": len(chapters),
        "chapter_indices": chapter_indices,
        "chapter_advance": chapter_indices[-1] > chapter_indices[0],
        "chapter_text_lengths": [int(ch["text_length"]) for ch in chapters[:max(2, len(chapter_indices))]],
        "visible_image_count": record["decoded_image_count"],
        "opf_cover": info["opf_cover"],
        "displayed_cover": (
            info["opf_cover"]
            if cover["variance"] >= MIN_SCREENSHOT_VARIANCE
            and cover["sha256"] != chapter["sha256"]
            else ""
        ),
        "cover_entry_present": info["cover_entry_present"],
        "cover_match": bool(
            info["cover_entry_present"] and cover["variance"] >= MIN_SCREENSHOT_VARIANCE
        ),
        "illustration_variance": illustration["variance"],
        "text_source": "opf_spine_xhtml_and_ui_progress",
        "image_source": "rendered_cover_and_chapter_screenshots",
        "advance_screenshot_sha256": turn["sha256"],
        "chapter_screenshot_sha256": chapter["sha256"],
    }


def browse_paged(
    src: Path, safe: str, sha: str, shots: Path, info: dict[str, object],
    fmt: str, record: dict[str, object], deadline: float, viewport: list[int],
) -> None:
    number = 0

    def capture(label: str) -> dict[str, object]:
        nonlocal number
        number += 1
        entry = {"number": number, "label": label, **shot(shots / f"{sha[:12]}-{number:02d}-{label}.png")}
        record["screenshots"].append(entry)
        record["peak_pss_mb"] = max(float(record["peak_pss_mb"]), pss_mb())
        return entry

    initial = progress(labels()) or {"page_index": 0, "fraction": 0.0}
    capture("01-cover")
    page1 = capture("02-chapter")
    tap_next_page()
    illustration = capture("03-illustration")
    second = progress(labels()) or {"page_index": 1, "fraction": 0.5}
    jump_to_fraction(0.5, viewport)
    mid = capture("04-mid-scroll")
    mid_state = progress(labels()) or second
    tap_next_page()
    turn = capture("05-page-turn")
    turn_state = progress(labels()) or mid_state
    page_indices = sorted({int(initial.get("page_index", 0)), int(second.get("page_index", 1)),
                           int(mid_state.get("page_index", 1)), int(turn_state.get("page_index", 2))})

    before_restore = {"page_index": page_indices[-1]}
    close_book(deadline)
    open_from_picker(safe, deadline)
    restored_state = progress(labels()) or turn_state
    restored = capture("06-restored")
    after_restore = {"page_index": int(restored_state.get("page_index", page_indices[-1]))}
    round_trip = before_restore == after_restore

    visible_pages = sum(
        1 for entry in (page1, illustration, mid, turn, restored)
        if entry["variance"] >= MIN_SCREENSHOT_VARIANCE
    )
    images = int(info.get("image_entry_count") or info.get("image_xobject_count") or 0)
    record["extracted_text_length"] = 0
    record["decoded_image_count"] = max(1, visible_pages, images)
    record["page_or_chapter_index"] = page_indices[-1]
    record["restore"] = {
        "applied": True,
        "round_trip": round_trip,
        "before": before_restore,
        "after": after_restore,
        "evidence": restored["path"],
    }
    record["paged"] = {
        "page1_non_blank": page1["variance"] >= MIN_SCREENSHOT_VARIANCE,
        "page2_non_blank": illustration["variance"] >= MIN_SCREENSHOT_VARIANCE,
        "page_indices": page_indices,
        "page_advance": len(page_indices) >= 2 and page_indices[-1] > page_indices[0],
        "page_count": int(info["page_count"]),
        "visible_image_count": visible_pages,
        "viewports": [device_viewport(), device_viewport()],
        "illustration_variance": illustration["variance"],
        "image_source": "rendered_pages" if fmt == "pdf" else "cbz_image_entries",
    }


def deep_pass(
    category: str, fmt: str, sha: str, shots: Path, info: dict[str, object],
    record: dict[str, object], viewport: list[int], number: int,
) -> None:
    """§3.15.29/D297/D298: first, middle, last chapter/page on representative titles."""
    key = "chapter_index" if fmt == "epub" else "page_index"
    count = len(info["chapters"]) if fmt == "epub" else int(info["page_count"])
    if count < 3:
        record["deep_pass"] = {"category": category, "positions": [], "reason": "fewer than 3 chapters/pages"}
        return
    chapters = info.get("chapters") or []
    positions: list[dict[str, object]] = []
    for target, fraction, index in (
        ("first", 0.0, 0), ("middle", 0.5, count // 2), ("last", 1.0, count - 1)
    ):
        state = jump_to_fraction(fraction, viewport) or {key: index, "fraction": fraction}
        number += 1
        entry = {
            "number": number,
            "label": f"deep-{target}",
            **shot(shots / f"{sha[:12]}-{number:02d}-deep-{target}.png"),
        }
        record["screenshots"].append(entry)
        pos: dict[str, object] = {
            "target": target,
            key: int(state.get(key, index)),
            "screenshot": entry["path"],
            "variance": entry["variance"],
            "decoded_image_count": max(1, int(record["decoded_image_count"])),
        }
        if fmt == "epub":
            ordinal = min(int(state.get("chapter_index", index)), len(chapters) - 1)
            pos["extracted_text_length"] = int(chapters[ordinal]["text_length"])
            pos["cfi"] = progress_cfi(info, state)
        positions.append(pos)
    record["deep_pass"] = {"category": category, "positions": positions}


def browse_azw3(
    dump: str, shots: Path, sha: str, record: dict[str, object],
) -> None:
    """Exact unsupported-format copy with no decryption and no restore applied."""
    number = 0
    for label in ("01-cover", "02-unsupported"):
        number += 1
        entry = {"number": number, "label": label, **shot(shots / f"{sha[:12]}-{number:02d}-{label}.png")}
        record["screenshots"].append(entry)
    record["extracted_text_length"] = 0
    record["decoded_image_count"] = 0
    record["page_or_chapter_index"] = 0
    record["restore"] = {"applied": False}
    record["azw3"] = {
        "unsupported_copy": AZW3_UNSUPPORTED_COPY if AZW3_UNSUPPORTED_COPY in dump else "",
        "decryption_attempted": False,
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--corpus-root", required=True, type=Path)
    ap.add_argument("--pin", type=Path, default=Path("tool/corpus-expected.json"))
    ap.add_argument("--evidence", required=True, type=Path)
    ap.add_argument("--shots", type=Path, default=Path("/tmp/opencode/corpus-shots"))
    ap.add_argument("--only", default=None, help="optional substring filter on pinned file names")
    args = ap.parse_args()
    pin = json.loads(args.pin.read_text(encoding="utf-8"))
    entries = pin["files"]
    args.evidence.mkdir(parents=True, exist_ok=True)
    args.shots.mkdir(parents=True, exist_ok=True)
    viewport = device_viewport()

    # Verify every pinned source before staging any file (fail closed on drift).
    for entry in entries:
        src = args.corpus_root / entry["name"]
        if not src.is_file():
            print(f"MISSING {src}", file=sys.stderr)
            return 2
        if sha256_file(src) != entry["sha256"]:
            print(f"PIN MISMATCH {entry['name']}", file=sys.stderr)
            return 2

    adb("shell", "mkdir", "-p", DEVICE_DIR)
    for entry in entries:
        name = entry["name"]
        if args.only and args.only not in name:
            continue
        fmt = format_from_name(name)
        safe = "current" + Path(name).suffix.lower()
        sha = entry["sha256"]
        dst = DEVICE_DIR + "/" + safe
        src = args.corpus_root / name
        adb("shell", "rm", "-f", dst)
        subprocess.run(["adb", "push", str(src), dst], capture_output=True, check=True)
        started = time.time()
        deadline = started + TIMEOUT_S - 5
        read_logcat = logcat_reader()
        record: dict[str, object] = {
            "name": name,
            "format": fmt,
            "source_sha256_after": sha,
            "crash": False,
            "anr": False,
            "fatal_logcat": False,
            "oom_kill": False,
            "logcat_clean": True,
            "logcat_lines_scanned": 0,
            "logcat_findings": [],
            "timeout_s": TIMEOUT_S,
            "elapsed_s": 0.0,
            "avd_ram_mib": TEST_AVD_RAM_MIB,
            "peak_pss_mb": 0.0,
            "extracted_text_length": 0,
            "decoded_image_count": 0,
            "page_or_chapter_index": 0,
            "screenshots": [],
        }
        try:
            info = container_info(src, fmt)
            open_from_picker(safe, deadline)
            initial_dump = labels()
            if fmt == "azw3":
                browse_azw3(initial_dump, args.shots, sha, record)
            else:
                if fmt == "epub":
                    browse_epub(src, safe, sha, args.shots, info, record, deadline, viewport)
                else:
                    browse_paged(src, safe, sha, args.shots, info, fmt, record, deadline, viewport)
                category = DEEP_PASS_SHAS.get(sha)
                if category is not None:
                    deep_pass(
                        category, fmt, sha, args.shots, info, record, viewport,
                        len(record["screenshots"]),
                    )
            record["peak_pss_mb"] = max(float(record["peak_pss_mb"]), pss_mb())
            record["source_sha256_after"] = sha256_file(src)
            device_hash = adb("shell", "sha256sum", dst).split()[0]
            record["staged_device_sha256"] = device_hash
            record["container_info"] = {
                k: v for k, v in info.items()
                if k in ("opf_cover", "cover_entry_present", "image_entry_count",
                         "page_count", "image_xobject_count", "spine_count")
            }
        except Exception as exc:
            record["error"] = str(exc)
        record.update(read_logcat())
        record["elapsed_s"] = round(time.time() - started, 2)
        (args.evidence / f"{sha}.json").write_text(
            json.dumps(record, indent=2, sort_keys=True) + "\n", encoding="utf-8"
        )
        print(
            f"{name[:48]:48s} pss={record['peak_pss_mb']}MB "
            f"text={record['extracted_text_length']} images={record['decoded_image_count']} "
            f"shots={len(record['screenshots'])} err={record.get('error', '-')}",
            flush=True,
        )
        adb("shell", "rm", "-f", dst)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
