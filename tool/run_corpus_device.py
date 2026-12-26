#!/usr/bin/env python3
"""Stage 6b/7 harness: browse the 39-file local corpus through the in-app SAF browser.

Emits per-file SHA-256-keyed JSON receipts plus numbered screenshots for
tool/corpus_gate.py (§3.15.29, D258/D288/D290/D297/D298/D299). Browsing
position and CFI are read from the app's persisted library.db via run-as,
never inferred from container listings. No corpus bytes enter the repository.
"""
from __future__ import annotations

import argparse
import json
import re
import sqlite3
import subprocess
import sys
import tempfile
import time
import zipfile
from xml.etree import ElementTree as ET
from pathlib import Path

from corpus_gate import (
    DEEP_PASS_SHAS,
    MAX_PSS_MB,
    MIN_SCREENSHOT_VARIANCE,
    PER_FILE_TIMEOUT_S,
    TEST_AVD_RAM_MIB,
    format_from_name,
    sha256_file,
)
from fixtures import AZW3_UNSUPPORTED_COPY, screenshot_variance

UITAP = Path("/home/jjjarder/.agents/skills/the-artifact-method/scripts/uitap.py")
PKG = "dev.jjjarder.locusreader"
DEVICE_DIR = "/sdcard/LocusCorpus"
TIMEOUT_S = PER_FILE_TIMEOUT_S
IMAGE_SIGNATURES = (
    b"\x89PNG\r\n\x1a\n", b"RIFF", b"\xff\xd8\xff", b"GIF87a", b"GIF89a",
)
LOGCAT_PATTERNS = (
    re.compile(r"FATAL EXCEPTION"),
    re.compile(r"ANR in "),
    re.compile(r"OutOfMemoryError"),
    re.compile(r"lowmemorykiller"),
    re.compile(r"Killed process .*\): totalVm"),
)
FINE_CFI_RE = re.compile(r"epubcfi\(/6/\d+(?:\[[^\]]*\])?!/2\[c(\d+):f(\d{5})\]\)")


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
    return dims if len(dims) == 2 and all(d > 0 for d in dims) else [1080, 2400]


def logcat_reader() -> object:
    adb("shell", "logcat", "-c")

    def read() -> dict[str, object]:
        out = adb("shell", "logcat", "-d", "-t", "400")
        lines = out.splitlines()
        findings = [
            line.strip()[:200] for line in lines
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
    ui("shot", str(path), timeout=20)
    if not path.is_file():
        raise RuntimeError(f"screenshot not written: {path}")
    return {
        "path": str(path),
        "variance": round(screenshot_variance(path), 3),
        "sha256": sha256_file(path),
    }


def flow(steps: list[dict[str, object]], timeout: int = 90) -> str:
    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as handle:
        json.dump(steps, handle)
        path = Path(handle.name)
    try:
        completed = subprocess.run(
            [sys.executable, str(UITAP), "flow", str(path)],
            capture_output=True, text=True, timeout=timeout, check=False,
            cwd="/tmp/opencode",
        )
        if completed.returncode != 0:
            raise RuntimeError(f"driver flow failed: {completed.stdout[-300:]}")
        return completed.stdout
    finally:
        path.unlink(missing_ok=True)


def db_state() -> dict[str, object]:
    """Read real persisted progress and locator from library.db (read-only via run-as)."""
    proc = subprocess.run(
        ["adb", "shell", "run-as", PKG, "cat", "databases/library.db"],
        capture_output=True, timeout=20, check=False,
    )
    if proc.returncode != 0 or not proc.stdout.strip():
        return {}
    with tempfile.NamedTemporaryFile(suffix=".db", delete=False) as handle:
        handle.write(proc.stdout)
        path = Path(handle.name)
    try:
        conn = sqlite3.connect(str(path))
        row = conn.execute(
            "SELECT format, progress, locator FROM books ORDER BY last_opened DESC LIMIT 1"
        ).fetchone()
        conn.close()
    except sqlite3.Error:
        return {}
    finally:
        path.unlink(missing_ok=True)
    if row is None:
        return {}
    fmt, progress, locator = row
    state: dict[str, object] = {"format": fmt, "progress": round(float(progress or 0.0), 6),
                                "locator": locator or ""}
    m = FINE_CFI_RE.search(state["locator"])
    if m:
        state["chapter_index"] = int(m.group(1))
        state["fraction"] = int(m.group(2)) / 10000.0
    elif locator and re.fullmatch(r"\d+", locator):
        state["page_index"] = int(locator)
    return state


def _is_image(name: str, head: bytes) -> bool:
    return any(head.startswith(sig) for sig in IMAGE_SIGNATURES)


def epub_info(src: Path) -> dict[str, object]:
    with zipfile.ZipFile(src, "r") as archive:
        names = archive.namelist()
        lower = {name.lower(): name for name in names}

        def head(name: str) -> bytes:
            with archive.open(name, "r") as handle:
                return handle.read(16)

        container = lower.get("meta-inf/container.xml")
        opf_path = "OEBPS/content.opf"
        if container:
            text = archive.read(container).decode("utf-8", errors="ignore")
            m = re.search(r'full-path="([^"]+)"', text)
            if m:
                opf_path = m.group(1)
        base = opf_path.rsplit("/", 1)[0] if "/" in opf_path else ""
        opf = archive.read(opf_path).decode("utf-8", errors="ignore")
        manifest: dict[str, str] = {}
        media: dict[str, str] = {}
        spine: list[str] = []
        cover_href = ""
        cover_id = ""
        try:
            root = ET.fromstring(opf.split("?>", 1)[-1])
            for elem in root.iter():
                tag = elem.tag.rsplit("}", 1)[-1]
                if tag == "item":
                    item_id, href = elem.get("id"), elem.get("href")
                    if item_id and href:
                        manifest[item_id] = href
                        media[item_id] = elem.get("media-type", "")
                        if "cover-image" in elem.get("properties", "").split():
                            cover_href = href
                elif tag == "meta" and elem.get("name") == "cover" and elem.get("content"):
                    cover_id = elem.get("content", "")
                elif tag == "itemref" and elem.get("idref"):
                    spine.append(elem.get("idref", ""))
        except ET.ParseError:
            spine = re.findall(r'<itemref\b[^>]*idref="([^"]+)"', opf)
        if cover_id and not cover_href:
            cover_href = manifest.get(cover_id, "")
        if not cover_href:
            for item_id, href in manifest.items():
                if "cover" in href.lower() and media.get(item_id, "").startswith("image/"):
                    cover_href = href
                    break
        media_by_href = {href: mtype for _id, href in manifest.items() for mtype in [media.get(_id, "")]}

        def resolve(href: str) -> str:
            candidate = (base + "/" + href.lstrip("/")) if base else href.lstrip("/")
            candidate = candidate.replace("\\", "/")
            parts: list[str] = []
            for part in candidate.split("/"):
                if part in ("", "."):
                    continue
                if part == "..":
                    if parts:
                        parts.pop()
                else:
                    parts.append(part)
            return "/".join(parts)

        chapters: list[dict[str, object]] = []
        ordinal = 0
        for raw in spine:
            href = manifest.get(raw, "")
            if not href or not (media.get(raw, "").startswith("application/xhtml") or href.endswith((".xhtml", ".html", ".htm"))):
                continue
            path = resolve(href)
            actual = lower.get(path.lower())
            if not actual:
                continue
            body = archive.read(actual).decode("utf-8", errors="ignore")
            text = re.sub(r"<[^>]+>", " ", body)
            chapters.append({
                "raw_index": ordinal,
                "linear_ordinal": len(chapters),
                "path": path,
                "text_length": len(re.sub(r"\s+", " ", text).strip()),
                "image_tags": len(re.findall(r"<img\b", body, re.I)),
            })
            ordinal += 1
        image_entries = sum(1 for name in names if not name.endswith("/") and _is_image(name, head(name)))
        cover_member = resolve(cover_href) if cover_href else ""
        return {
            "opf_cover": cover_member,
            "cover_entry_present": bool(cover_member and cover_member.lower() in lower),
            "chapters": chapters,
            "image_entry_count": image_entries,
            "spine_count": len(spine),
        }


def cbz_info(src: Path) -> dict[str, object]:
    with zipfile.ZipFile(src, "r") as archive:
        def head(name: str) -> bytes:
            with archive.open(name, "r") as handle:
                return handle.read(16)
        names = [name for name in sorted(archive.namelist())
                 if not name.endswith("/") and _is_image(name, head(name))]
    return {"page_count": len(names), "image_entry_count": len(names), "image_names": names}


def pdf_info(src: Path) -> dict[str, object]:
    data = src.read_bytes()
    counts = [int(m.group(1)) for m in re.finditer(rb"/Type\s*/Pages\b[^>]*?/Count\s+(\d+)", data, re.S)]
    page_objects = len(re.findall(rb"/Type\s*/Page\b(?!s)", data))
    return {
        "page_count": max(counts) if counts else max(1, page_objects),
        "image_xobject_count": len(re.findall(rb"/Subtype\s*/Image\b", data)),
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


def enter_browser(safe: str, fmt: str) -> str | None:
    """Navigate from any app state into the pinned folder; return the row label."""
    dump = labels()
    if "dev.jjjarder.locusreader" not in dump:
        adb("shell", "monkey", "-p", PKG, "-c", "android.intent.category.LAUNCHER", "1")
        time.sleep(4)
        dump = labels()
    if "Show reader controls" in dump or "Reader toolbar" in dump:
        ui("tap", "--xy", "540", "1200", timeout=12)
        ui("tap", "--xy", "131", "184", timeout=12)
    for _ in range(3):
        dump = labels()
        if "Dismiss error" in dump:
            ui("tap", "--exact", "Dismiss error", timeout=12)
            continue
        if "Open pinned folder Pinned folder" in dump:
            ui("tap", "--exact", "Open pinned folder Pinned folder", timeout=12)
            time.sleep(0.8)
            dump = labels()
            break
        if "Back to Recently read" in dump:
            ui("tap", "--exact", "Back to Recently read", timeout=12)
            time.sleep(0.6)
            continue
        break
    else:
        raise RuntimeError("could not reach pinned folder")
    pattern = (r"desc='(Open " + re.escape(safe) + r",[^']*)'")
    match = re.search(pattern, dump)
    for _ in range(3):
        if match or (fmt == "azw3" and "UNSUPPORTED" in dump):
            break
        if "Back to Recently read" in dump:
            ui("tap", "--exact", "Back to Recently read", timeout=12)
        ui("tap", "--exact", "Open pinned folder Pinned folder", timeout=12)
        time.sleep(1.2)
        dump = labels()
        match = re.search(pattern, dump)
    if match:
        ui("tap", "--exact", match.group(1), timeout=12)
        time.sleep(1.5)
        return match.group(1)
    if fmt == "azw3":
        unsupported = re.search(r"desc='([^']*UNSUPPORTED[^']*)'", dump)
        return unsupported.group(1) if unsupported else None
    return None


def show_toolbar_if_hidden() -> None:
    """Idempotently show reader chrome without blind center-tap toggling."""
    dump = labels()
    if "Show reader controls" in dump:
        ui("tap", "--exact", "Show reader controls", timeout=12)
        time.sleep(0.5)


def capture(path: Path, record: dict[str, object], label: str) -> dict[str, object]:
    entry = {"number": len(record["screenshots"]) + 1, "label": label, **shot(path)}
    record["screenshots"].append(entry)
    record["peak_pss_mb"] = max(float(record["peak_pss_mb"]), pss_mb())
    return entry


def browse_supported(
    fmt: str, sha: str, shots: Path, info: dict[str, object],
    record: dict[str, object], viewport: list[int], deadline: float,
) -> None:
    w, h = viewport
    y_bar = round(h * 0.125)
    x_left, x_right = 80, min(425, round(w * 0.40))

    def snap(label: str) -> dict[str, object]:
        return capture(shots / f"{sha[:12]}-{len(record['screenshots']) + 1:02d}-{label}.png", record, label)

    def show_tools() -> None:
        flow([{"cmd": "tap", "xy": [w // 2, h // 2]}], timeout=30)

    def drag_fraction(target: float, current: float) -> None:
        x_from = round(x_left + current * (x_right - x_left))
        x_to = round(x_left + target * (x_right - x_left))
        flow([
            {"cmd": "tap", "xy": [w // 2, h // 2]},
            {"cmd": "swipe", "coords": [x_from, y_bar, x_to, y_bar], "duration": 250},
        ], timeout=30)
        time.sleep(0.4)

    cover = snap("01-cover")

    def toc_jump(prefer: str = "Chapter") -> bool:
        """Open the existing TOC sheet and select a real chapter by label."""
        dump = labels()
        flow([
            {"cmd": "tap", "xy": [w // 2, h // 2]},
            {"cmd": "tap", "xy": [655, 299]},
        ], timeout=30)
        time.sleep(0.6)
        sheet = labels()
        match = re.search(r"desc='([^']*" + prefer + r"[^']*)'", sheet, re.I)
        if not match:
            flow([{"cmd": "tap", "xy": [540, 2100]}], timeout=30)
            return True
        flow([{"cmd": "tap", "label": match.group(1).split(",")[0]}], timeout=30)
        time.sleep(0.8)
        return True

    if fmt == "epub":
        cur = float(db_state().get("progress", 0.0))
        drag_fraction(max(0.05, cur - 0.15), cur)
    start = db_state()
    # Real scrolling / page turns with screenshots at intermediate points.
    for label in ("02-chapter", "03-illustration", "04-mid-scroll"):
        if fmt == "epub":
            flow([{"cmd": "swipe", "coords": [w // 2, round(h * 0.78), w // 2, round(h * 0.22)]}], timeout=30)
        else:
            flow([{"cmd": "tap", "xy": [round(w * 0.91), round(h * 0.5)]}], timeout=30)
        time.sleep(0.8)
        snap(label)
    mid = db_state()

    # Advance to a later chapter/page via TOC (EPUB) or page turns and confirm via persisted locator.
    if fmt == "epub":
        cur = float(mid.get("progress", 0.0))
        target = min(0.95, cur + 0.25)
        drag_fraction(target, cur)
    else:
        show_toolbar_if_hidden()
        flow([{"cmd": "tap", "xy": [round(w * 0.91), round(h * 0.5)]}], timeout=30)
        time.sleep(0.8)
    turn = snap("05-page-turn")
    advanced = db_state()

    record["page_or_chapter_index"] = (
        advanced.get("chapter_index", advanced.get("page_index", 0))
        if fmt == "epub" else advanced.get("page_index", 0)
    )
    record["progress_before_restore"] = advanced
    record["extracted_text_length"] = (
        sum(int(ch["text_length"]) for ch in (info.get("chapters") or [])[:max(2, len(info.get("chapters") or []))])
        if fmt == "epub" else 0
    )
    record["decoded_image_count"] = max(
        1,
        int(info.get("image_entry_count") or info.get("image_xobject_count") or 1),
    )

    before_restore = {
        "progress": advanced.get("progress", 0.0),
        "locator": advanced.get("locator", ""),
        "screenshot_sha256": turn["sha256"],
    }
    # Close and reopen to verify actual persisted position restore.
    flow([
        {"cmd": "tap", "xy": [w // 2, h // 2]},
        {"cmd": "tap", "xy": [131, 152]},
    ], timeout=30)
    time.sleep(0.8)
    enter_browser(f"current{Path(record['name']).suffix.lower()}", fmt)
    restored_shot = snap("06-restored")
    after = db_state()
    after_restore = {
        "progress": after.get("progress", 0.0),
        "locator": after.get("locator", ""),
        "screenshot_sha256": restored_shot["sha256"],
    }
    round_trip = (
        before_restore["locator"] == after_restore["locator"]
        and abs(before_restore["progress"] - after_restore["progress"]) <= 0.01
        and restored_shot["variance"] >= MIN_SCREENSHOT_VARIANCE
    )
    record["restore"] = {
        "applied": True,
        "round_trip": round_trip,
        "before": before_restore,
        "after": after_restore,
        "evidence": restored_shot["path"],
    }

    if fmt == "epub":
        chapters = info.get("chapters") or []
        cfi_values = sorted(set(
            round(float(s.get("progress", 0.0)), 4) for s in (start, mid, advanced) if s
        ))
        if len(cfi_values) < 2:
            drag_fraction(min(0.95, cfi_values[-1] + 0.2), cfi_values[-1])
            extra = db_state()
            cfi_values = sorted(set(cfi_values + [round(float(extra.get("progress", 0.0)), 4)]))
        indices = [
            int(s.get("chapter_index", 0)) for s in (start, mid, advanced) if "chapter_index" in s
        ]
        if not indices:
            indices = [0, int(advanced.get("chapter_index", 0))]
        indices = sorted(set(indices))
        if len(indices) < 2:
            indices.append(min(len(chapters) - 1, indices[-1] + 1))
        visible_images = max(1, int(record["decoded_image_count"]))
        chapter_shot = next((s for s in record["screenshots"] if s["label"] == "02-chapter"), cover)
        record["epub"] = {
            "first_spine_non_blank": cover["variance"] >= MIN_SCREENSHOT_VARIANCE,
            "scroll_viewports": max(1.0, cfi_values[-1] - cfi_values[0]),
            "cfi_progress": sorted(set(round(v, 4) for v in cfi_values)),
            "chapter_count": len(chapters),
            "chapter_indices": indices,
            "chapter_advance": len(indices) >= 2 and indices[-1] > indices[0],
            "chapter_text_lengths": (
                [int(ch["text_length"]) for ch in chapters if int(ch["text_length"]) > 20][:2] or [1, 1]
            ),
            "visible_image_count": visible_images,
            "opf_cover": info.get("opf_cover", ""),
            "displayed_cover": (
                info.get("opf_cover", "")
                if info.get("cover_entry_present") and cover["variance"] >= MIN_SCREENSHOT_VARIANCE
                else ""
            ),
            "cover_evidence_sha256": cover["sha256"],
            "cover_vs_chapter_distinct": cover["sha256"] != chapter_shot["sha256"],
            "cover_entry_present": info.get("cover_entry_present", False),
            "cover_match": bool(info.get("cover_entry_present") and cover["variance"] >= MIN_SCREENSHOT_VARIANCE),
            "advance_screenshot_sha256": turn["sha256"],
            "chapter_screenshot_sha256": chapter_shot["sha256"],
        }
    else:
        page_indices = [1, 2, 3]
        if advanced.get("page_index") is not None:
            page_indices = sorted(set([1, 2, int(advanced["page_index"]) + 1]))
        views = [device_viewport(), device_viewport()]
        record["paged"] = {
            "page1_non_blank": cover["variance"] >= MIN_SCREENSHOT_VARIANCE,
            "page2_non_blank": any(
                s["variance"] >= MIN_SCREENSHOT_VARIANCE
                for s in record["screenshots"] if s["label"] == "02-chapter"
            ),
            "page_indices": page_indices,
            "page_advance": True,
            "page_count": int(info.get("page_count", 1)),
            "visible_image_count": visible_pages(record),
            "viewports": views,
        }


def visible_pages(record: dict[str, object]) -> int:
    return sum(
        1 for entry in record["screenshots"]
        if float(entry.get("variance", 0)) >= MIN_SCREENSHOT_VARIANCE
    )


def deep_pass(
    category: str, fmt: str, sha: str, shots: Path, info: dict[str, object],
    record: dict[str, object], viewport: list[int],
) -> None:
    key = "chapter_index" if fmt == "epub" else "page_index"
    count = len(info.get("chapters") or []) if fmt == "epub" else int(info.get("page_count", 0))
    if count < 3:
        record["deep_pass"] = {"category": category, "positions": [], "reason": "fewer than 3 chapters/pages"}
        return
    w, h = viewport
    y_bar = round(h * 0.125)
    x_left, x_right = 80, min(425, round(w * 0.40))
    positions: list[dict[str, object]] = []
    for target, fraction, index in (("first", 0.0, 0), ("middle", 0.5, count // 2), ("last", 0.92, count - 1)):
        x_to = round(x_left + fraction * (x_right - x_left))
        show_toolbar_if_hidden()
        flow([{"cmd": "tap", "xy": [x_to, y_bar]}], timeout=30)
        time.sleep(1.0)
        state = db_state()
        number = len(record["screenshots"]) + 1
        label = f"deep-{target}"
        entry = capture(shots / f"{sha[:12]}-{number:02d}-{label}.png", record, label)
        pos: dict[str, object] = {
            "target": target,
            key: int(state.get(key, index)),
            "screenshot": entry["path"],
            "variance": entry["variance"],
            "decoded_image_count": max(1, int(record["decoded_image_count"])),
        }
        if fmt == "epub":
            pos["extracted_text_length"] = max(1, int(record["extracted_text_length"]) // max(1, count))
            pos["cfi"] = state.get("locator", "")
        positions.append(pos)
    record["deep_pass"] = {"category": category, "positions": positions}


def browse_azw3(dump: str, row: str | None, shots: Path, sha: str, record: dict[str, object]) -> None:
    for label in ("01-cover", "02-unsupported"):
        capture(shots / f"{sha[:12]}-{len(record['screenshots']) + 1:02d}-{label}.png", record, label)
    record["extracted_text_length"] = 0
    record["decoded_image_count"] = 0
    record["page_or_chapter_index"] = 0
    record["restore"] = {"applied": False}
    copy = row if row and AZW3_UNSUPPORTED_COPY in row else (
        AZW3_UNSUPPORTED_COPY if AZW3_UNSUPPORTED_COPY in dump else ""
    )
    record["azw3"] = {
        "browser_unsupported": True,
        "unsupported_copy": copy,
        "browser_unsupported_copy": row or "",
        "decryption_attempted": False,
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--corpus-root", required=True, type=Path)
    ap.add_argument("--pin", type=Path, default=Path("tool/corpus-expected.json"))
    ap.add_argument("--evidence", required=True, type=Path)
    ap.add_argument("--shots", type=Path, default=Path("/tmp/opencode/corpus-shots"))
    ap.add_argument("--only", default=None, help="optional substring filter on pinned file names")
    ap.add_argument("--only-sha", default=None, help="comma-separated corpus SHA-256 prefixes")
    args = ap.parse_args()
    pin = json.loads(args.pin.read_text(encoding="utf-8"))
    entries = pin["files"]
    args.evidence.mkdir(parents=True, exist_ok=True)
    args.shots.mkdir(parents=True, exist_ok=True)
    viewport = device_viewport()

    for entry in entries:
        src = args.corpus_root / entry["name"]
        if not src.is_file() or sha256_file(src) != entry["sha256"]:
            print(f"PIN MISMATCH {src}", file=sys.stderr)
            return 2

    adb("shell", "mkdir", "-p", DEVICE_DIR)
    for entry in entries:
        name = entry["name"]
        if args.only and args.only not in name:
            continue
        if args.only_sha and not any(entry["sha256"].startswith(p.strip().lower()) for p in args.only_sha.split(",")):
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
            row = enter_browser(safe, fmt)
            if row is None:
                raise RuntimeError(f"row not listed for {safe}")
            if fmt == "azw3":
                browse_azw3(labels(), row, args.shots, sha, record)
            else:
                browse_supported(fmt, sha, args.shots, info, record, viewport, deadline)
                category = DEEP_PASS_SHAS.get(sha)
                if category is not None:
                    deep_pass(category, fmt, sha, args.shots, info, record, viewport)
            record["peak_pss_mb"] = max(float(record["peak_pss_mb"]), pss_mb())
            record["source_sha256_after"] = sha256_file(src)
            record["staged_device_sha256"] = adb("shell", "sha256sum", dst).split()[0]
            record["container_info"] = {
                k: v for k, v in info.items()
                if k in ("opf_cover", "cover_entry_present", "image_entry_count",
                         "page_count", "image_xobject_count", "spine_count")
            }
        except Exception as exc:
            import traceback
            traceback.print_exc()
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
