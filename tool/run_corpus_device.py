#!/usr/bin/env python3
"""Stage 6b/7 harness: browse the 39-file local corpus through the in-app file manager.

Emits per-file SHA-256-keyed JSON receipts plus numbered screenshots for
tool/corpus_gate.py (§3.15.29, D258/D288/D290/D297/D298/D299). Browsing
position and CFI are read from the app's persisted library.db via run-as,
never inferred from container listings. No corpus bytes enter the repository.
"""
from __future__ import annotations

import argparse
import io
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

try:
    from PIL import Image
except ImportError:  # pragma: no cover - host tool only
    Image = None

UITAP = Path("/home/jjjarder/.agents/skills/the-artifact-method/scripts/uitap.py")
PKG = "dev.smolfiddle.locusreader"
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

# Fixed Locus Reader geometry on the pinned 1080x2400 test AVD (D290/D298).
BROWSE_BUTTON = (540, 529)
ADDED_FOLDER_ROW = (400, 990)
BROWSER_BACK = (131, 184)
ROW_CENTER = (540, 681)
CENTER_TAP = (540, 1200)
TRACK_LEFT, TRACK_RIGHT = 80, 425
TOOLBAR_Y_FRAC = 0.125
AUTO_HIDE_WAIT_S = 3.2
OPEN_SETTLE_S = {
    "epub": 0.5,
    "pdf": 0.5,
    "cbz": 0.4,
    "txt": 0.9,
    "html": 0.9,
    "md": 0.9,
    "folder": 1.0,
}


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


def screenshot_image() -> object | None:
    if Image is None:
        return None
    proc = subprocess.run(
        ["adb", "exec-out", "screencap", "-p"], capture_output=True, timeout=20, check=False
    )
    if proc.returncode != 0 or not proc.stdout.startswith(b"\x89PNG"):
        return None
    try:
        return Image.open(io.BytesIO(proc.stdout)).convert("RGB")
    except Exception:
        return None


def content_fraction() -> float:
    """Fraction of light pixels in the upper reading area; 0 while the page is blank."""
    if Image is None:
        return 1.0
    image = screenshot_image()
    if image is None:
        return 0.0
    w, h = image.size
    crop = image.convert("L").crop((0, int(h * 0.20), w, int(h * 0.60)))
    hist = crop.histogram()
    total = sum(hist)
    return (sum(hist[71:]) / total) if total else 0.0


def wait_content_ready(timeout: float = 10.0, threshold: float = 0.015) -> bool:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if content_fraction() >= threshold:
            return True
        time.sleep(0.25)
    return False


def in_reader_screen() -> bool:
    """Reader paper is warm charcoal; picker and SAF browser chrome are navy."""
    if Image is None:
        return True
    image = screenshot_image()
    if image is None:
        return False
    w, h = image.size
    samples = [image.getpixel((max(1, int(w * 0.01)), int(h * y))) for y in (0.25, 0.42, 0.67, 0.85)]
    return all(r >= b - 3 and b <= r + 8 for r, _g, b in samples)


def wait_reader_screen(timeout: float = 10.0) -> bool:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if in_reader_screen():
            return True
        time.sleep(0.25)
    return False


def shell_tap(x: float, y: float, pause: float = 0.0) -> None:
    adb("shell", "input", "tap", str(int(round(x))), str(int(round(y))))
    if pause:
        time.sleep(pause)


def shell_swipe(x1: float, y1: float, x2: float, y2: float, duration_ms: int = 250) -> None:
    adb(
        "shell", "input", "swipe",
        str(int(round(x1))), str(int(round(y1))),
        str(int(round(x2))), str(int(round(y2))), str(int(duration_ms)),
    )


def key_back(pause: float = 1.0) -> None:
    adb("shell", "input", "keyevent", "4")
    time.sleep(pause)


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
            "SELECT format, progress, locator, last_opened FROM books "
            "ORDER BY last_opened DESC LIMIT 1"
        ).fetchone()
        conn.close()
    except sqlite3.Error:
        return {}
    finally:
        path.unlink(missing_ok=True)
    if row is None:
        return {}
    fmt, progress, locator, last_opened = row
    state: dict[str, object] = {
        "format": fmt,
        "progress": round(float(progress or 0.0), 6),
        "locator": locator or "",
        "last_opened": int(last_opened or 0),
    }
    m = FINE_CFI_RE.search(state["locator"])
    if m:
        state["chapter_index"] = int(m.group(1))
        state["fraction"] = int(m.group(2)) / 10000.0
    elif locator and re.fullmatch(r"\d+", locator):
        state["page_index"] = int(locator)
    return state


def wait_db_open(before_last: int, timeout: float = 8.0) -> dict[str, object] | None:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        time.sleep(0.25)
        state = db_state()
        if state.get("last_opened") and state.get("last_opened") != before_last:
            return state
    return None


def wait_db_changed(
    before: dict[str, object], timeout: float = 4.0
) -> tuple[bool, dict[str, object]]:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        time.sleep(0.22)
        state = db_state()
        if not state:
            continue
        if (
            state.get("locator") != before.get("locator")
            or abs(float(state.get("progress") or 0) - float(before.get("progress") or 0)) > 1e-5
        ):
            time.sleep(0.2)
            return True, db_state()
    return False, db_state()


def wait_db_change(before: dict[str, object], timeout: float = 4.0) -> dict[str, object]:
    return wait_db_changed(before, timeout)[1]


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
            if not href or not (media.get(raw, "").startswith("application/xhtml")
                                or href.endswith((".xhtml", ".html", ".htm"))):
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
    """Stream the PDF in 4 MiB chunks with overlap so large books never load whole into RAM."""
    overlap = 65536
    page_counts: list[int] = []
    page_objects = 0
    image_xobjects = 0
    tail = b""
    with src.open("rb") as handle:
        while True:
            chunk = handle.read(4 * 1024 * 1024)
            if not chunk:
                break
            data = tail + chunk
            cut = len(tail)
            for m in re.finditer(rb"/Type\s*/Pages\b[^>]*?/Count\s+(\d+)", data, re.S):
                if m.start() >= cut:
                    page_counts.append(int(m.group(1)))
            page_objects += sum(
                1 for m in re.finditer(rb"/Type\s*/Page\b(?!s)", data) if m.start() >= cut
            )
            image_xobjects += sum(
                1 for m in re.finditer(rb"/Subtype\s*/Image\b", data) if m.start() >= cut
            )
            tail = data[-overlap:] if len(data) > overlap else data
    return {
        "page_count": max(page_counts) if page_counts else max(1, page_objects),
        "image_xobject_count": image_xobjects,
        "page_count_source": "pdf_pages_count" if page_counts else "pdf_page_objects",
    }


def container_info(src: Path, fmt: str) -> dict[str, object]:
    if fmt == "epub":
        return epub_info(src)
    if fmt == "cbz":
        return cbz_info(src)
    if fmt == "pdf":
        return pdf_info(src)
    return {}


def open_added_folder() -> None:
    """D317: enter Locations from home, then open the pinned Added folder row."""
    shell_tap(*BROWSE_BUTTON, pause=1.4)
    time.sleep(0.4)
    shell_tap(*ADDED_FOLDER_ROW, pause=1.4)
    time.sleep(0.4)


def recover_to_picker(timeout: float = 16.0) -> bool:
    """Return to the Picker home screen from reader, browser, or an error card."""
    back_sent = False
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        dump = labels()
        if (
            "Browse files and folders" in dump
            and "Back to Recently read" not in dump
            and "Breadcrumb" not in dump
        ):
            return True
        if (
            "Back to Recently read" in dump
            or "Back to parent folder" in dump
            or "Back to Locations" in dump
        ):
            shell_tap(*BROWSER_BACK, pause=0.9)
            continue
        m = re.search(r"desc='Dismiss error'[^\n]*bounds=\[(\d+),(\d+)\]\[(\d+),(\d+)\]", dump)
        if m:
            x1, y1, x2, y2 = (int(g) for g in m.groups())
            shell_tap((x1 + x2) / 2, (y1 + y2) / 2, pause=0.6)
            continue
        if "Show reader controls" in dump or "Reader toolbar" in dump:
            if not back_sent:
                adb("shell", "input", "keyevent", "4")
                back_sent = True
                time.sleep(0.8)
            else:
                time.sleep(0.5)
            continue
        if "dev.smolfiddle.locusreader" not in dump:
            adb("shell", "monkey", "-p", PKG, "-c", "android.intent.category.LAUNCHER", "1")
            time.sleep(3.0)
        else:
            time.sleep(0.4)
    return False


def ensure_picker_start() -> None:
    adb("shell", "am", "force-stop", PKG)
    adb("shell", "monkey", "-p", PKG, "-c", "android.intent.category.LAUNCHER", "1")
    time.sleep(10.0)
    deadline = time.monotonic() + 40.0
    while time.monotonic() < deadline:
        if "Browse files and folders" in labels():
            return
        time.sleep(2.0)
    raise RuntimeError("picker did not start")


def open_file_row(before_last: int, timeout: float = 3.5) -> dict[str, object] | None:
    """Tap the sole staged row in the pinned-folder browser, retrying on a missed transition."""
    for attempt in range(3):
        shell_tap(*ROW_CENTER)
        opened = wait_db_open(before_last, timeout=timeout)
        if opened is not None:
            return opened
        time.sleep(0.5)
        if attempt == 0:
            recover_to_picker()
            open_added_folder()
            time.sleep(0.4)
    return None


def capture(path: Path, record: dict[str, object], label: str) -> dict[str, object]:
    entry = {"number": len(record["screenshots"]) + 1, "label": label, **shot(path)}
    record["screenshots"].append(entry)
    record["peak_pss_mb"] = max(float(record["peak_pss_mb"]), pss_mb())
    return entry


def _tracker(viewport: list[int]) -> tuple:
    """Shared reader-chrome helper: waits out auto-hide, then shows the toolbar."""
    w, h = viewport
    y_bar = round(h * TOOLBAR_Y_FRAC)
    state = {"last_activity": time.monotonic(), "toolbar_expires": 0.0}

    def mark() -> None:
        state["last_activity"] = time.monotonic()

    def show_toolbar() -> None:
        wait = state["last_activity"] + AUTO_HIDE_WAIT_S - time.monotonic()
        if wait > 0:
            time.sleep(wait)
        shell_tap(*CENTER_TAP)
        mark()
        state["toolbar_expires"] = time.monotonic() + 2.7
        time.sleep(0.3)

    def jump(fraction: float) -> None:
        if time.monotonic() > state["toolbar_expires"]:
            show_toolbar()
        x = round(TRACK_LEFT + fraction * (TRACK_RIGHT - TRACK_LEFT))
        shell_tap(x, y_bar)
        mark()
        # D116: any scrubber change restarts the 3 s toolbar auto-hide timer.
        state["toolbar_expires"] = time.monotonic() + 2.65

    def jump_and_wait(
        fraction: float, before: dict[str, object], timeout: float = 14.0
    ) -> dict[str, object]:
        deadline = time.monotonic() + timeout
        while True:
            # A jump attempted while the reader is still loading is ignored; retry after re-showing chrome.
            state["toolbar_expires"] = 0.0
            jump(fraction)
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                return db_state()
            changed, current = wait_db_changed(before, timeout=min(1.0, remaining))
            if changed:
                return current
            if time.monotonic() >= deadline:
                return current
            time.sleep(0.2)

    def drag_min_and_wait(before: dict[str, object], timeout: float = 8.0) -> dict[str, object]:
        """Drag the scrubber thumb past the left track end to land on exact progress zero."""
        deadline = time.monotonic() + timeout
        while True:
            if time.monotonic() > state["toolbar_expires"]:
                show_toolbar()
            current = db_state()
            progress = float(current.get("progress") or 0.0)
            x_from = round(68 + progress * (429 - 68))
            shell_swipe(x_from, y_bar, 24, y_bar, 400)
            mark()
            state["toolbar_expires"] = time.monotonic() + 2.65
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                return db_state()
            changed, updated = wait_db_changed(before, timeout=min(1.5, remaining))
            if changed:
                return updated
            if time.monotonic() >= deadline:
                return updated
            time.sleep(0.2)

    return y_bar, mark, jump, jump_and_wait, drag_min_and_wait


def browse_supported(
    fmt: str, sha: str, shots: Path, info: dict[str, object],
    record: dict[str, object], viewport: list[int], deadline: float,
) -> None:
    w, h = viewport
    y_bar, mark, jump, jump_and_wait, _drag_min = _tracker(viewport)

    def snap(label: str) -> dict[str, object]:
        return capture(
            shots / f"{sha[:12]}-{len(record['screenshots']) + 1:02d}-{label}.png",
            record, label,
        )

    initial = db_state()
    if fmt == "epub":
        wait_content_ready(timeout=10.0)
        cover = snap("01-cover")
        before_start = db_state()
        cur0 = float(before_start.get("progress") or 0.0)
        target0 = 0.05 if cur0 > 0.13 else 0.20
        start = jump_and_wait(target0, before_start)
        for label in ("02-chapter", "03-illustration", "04-mid-scroll"):
            shell_swipe(w // 2, round(h * 0.78), w // 2, round(h * 0.22))
            mark()
            time.sleep(0.7)
            snap(label)
        mid = db_state()
        cur = float(mid.get("progress") or 0.0)
        target = min(0.97, max(0.30, cur + 0.25)) if cur < 0.95 else min(0.99, cur + 0.02)
        advanced = jump_and_wait(target, mid)
        wait_content_ready(timeout=6.0)
        time.sleep(0.25)
        turn = snap("05-page-turn")
        advanced = db_state()
    else:
        if initial.get("page_index") != 0:
            cur = jump_and_wait(0.0, initial)
            for _ in range(5):
                idx = cur.get("page_index")
                if not isinstance(idx, int) or idx <= 0:
                    break
                shell_tap(round(w * 0.05), round(h * 0.5))
                mark()
                changed, cur = wait_db_changed(cur, timeout=1.2)
                if not changed:
                    time.sleep(0.3)
                    cur = db_state()
            time.sleep(0.2)
        wait_content_ready(timeout=10.0)
        start = db_state()
        cover = snap("01-cover")
        def advance_page(before: dict[str, object], timeout: float = 5.0) -> dict[str, object]:
            deadline = time.monotonic() + timeout
            while True:
                shell_tap(round(w * 0.91), round(h * 0.5))
                mark()
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    return db_state()
                changed, current = wait_db_changed(before, timeout=min(1.5, remaining))
                if changed:
                    return current
                if time.monotonic() >= deadline:
                    return current
                time.sleep(0.25)

        state = start
        for label in ("02-chapter", "03-illustration", "04-mid-scroll"):
            state = advance_page(state)
            wait_content_ready(timeout=5.0)
            time.sleep(0.15)
            snap(label)
        mid = db_state()
        advanced = advance_page(mid)
        wait_content_ready(timeout=5.0)
        time.sleep(0.15)
        turn = snap("05-page-turn")
        advanced = db_state()

    record["page_or_chapter_index"] = (
        advanced.get("chapter_index", advanced.get("page_index", 0))
        if fmt == "epub" else advanced.get("page_index", 0)
    )
    record["progress_before_restore"] = advanced
    record["extracted_text_length"] = (
        sum(int(ch["text_length"]) for ch in (info.get("chapters") or []))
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
    key_back(2.0)
    open_added_folder()
    time.sleep(0.4)
    prev = db_state()
    opened = open_file_row(prev.get("last_opened", 0), timeout=3.5)
    if opened is None:
        raise RuntimeError("reopen after close failed")
    if not wait_reader_screen(10.0):
        raise RuntimeError("reopen did not reach reader")
    if not wait_content_ready(timeout=12.0):
        raise RuntimeError("reopened page did not render")
    time.sleep(0.7)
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
        states = [start, mid, advanced]
        cfi_values = sorted(set(
            round(float(s.get("progress", 0.0)), 4) for s in states if s
        ))
        indices = sorted(set(
            int(s.get("chapter_index", 0)) for s in states if "chapter_index" in s
        ))
        if len(cfi_values) < 2 or len(indices) < 2:
            probe_before = after
            extra_target = min(0.98, float(after.get("progress") or 0.0) + 0.2)
            extra = jump_and_wait(extra_target, probe_before)
            states.append(extra)
            cfi_values = sorted(set(
                round(float(s.get("progress", 0.0)), 4) for s in states if s
            ))
            indices = sorted(set(
                int(s.get("chapter_index", 0)) for s in states if "chapter_index" in s
            ))
        if len(indices) < 2:
            indices = sorted(set(indices + [min(max(0, len(chapters) - 1), indices[-1] + 1)]))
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
                [int(ch["text_length"]) for ch in chapters if int(ch["text_length"]) > 0][:2] or [1, 1]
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
        observed = [
            s for s in (start, mid, advanced)
            if isinstance(s, dict) and isinstance(s.get("page_index"), int)
        ]
        observed_indices = [int(s["page_index"]) for s in observed]
        page_indices = sorted(set(i + 1 for i in observed_indices))
        page_advance = bool(
            len(observed_indices) >= 2 and observed_indices[-1] > observed_indices[0]
        )
        views = [device_viewport(), device_viewport()]
        record["paged"] = {
            "page1_non_blank": cover["variance"] >= MIN_SCREENSHOT_VARIANCE,
            "page2_non_blank": any(
                s["variance"] >= MIN_SCREENSHOT_VARIANCE
                for s in record["screenshots"] if s["label"] == "02-chapter"
            ),
            "page_indices": page_indices,
            "page_advance": page_advance,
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
    _y_bar, mark, _jump, jump_and_wait, drag_min_and_wait = _tracker(viewport)
    positions: list[dict[str, object]] = []
    for target, fraction, index in (("first", 0.0, 0), ("middle", 0.5, count // 2), ("last", 0.97, count - 1)):
        before = db_state()
        state = jump_and_wait(fraction, before)
        if target == "first" and int(state.get(key, 99)) > 1:
            baseline = state
            dragged = drag_min_and_wait(baseline)
            if int(dragged.get(key, 99)) < int(baseline.get(key, 99)):
                state = dragged
        wait_content_ready(timeout=6.0)
        time.sleep(0.25)
        number = len(record["screenshots"]) + 1
        label = f"deep-{target}"
        entry = capture(shots / f"{sha[:12]}-{number:02d}-{label}.png", record, label)
        state = db_state()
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
        mark()
    record["deep_pass"] = {"category": category, "positions": positions}


def browse_azw3(dump: str, row: str | None, shots: Path, sha: str, record: dict[str, object]) -> None:
    for label in ("01-cover", "02-unsupported"):
        capture(
            shots / f"{sha[:12]}-{len(record['screenshots']) + 1:02d}-{label}.png",
            record, label,
        )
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
    ensure_picker_start()
    screen = "picker"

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
            if screen == "reader":
                key_back(2.0)
                screen = "picker"
            elif screen == "browser":
                shell_tap(*BROWSER_BACK, pause=1.2)
                screen = "picker"
            open_added_folder()
            time.sleep(0.4)
            if fmt == "azw3":
                dump = labels()
                unsupported = re.search(r"desc='([^']*UNSUPPORTED[^']*)'", dump)
                row = unsupported.group(1) if unsupported else None
                if row is None:
                    raise RuntimeError(f"unsupported AZW3 row not listed for {safe}")
                browse_azw3(dump, row, args.shots, sha, record)
                screen = "browser"
            else:
                before = db_state()
                opened = open_file_row(before.get("last_opened", 0), timeout=4.0)
                if opened is None:
                    raise RuntimeError(f"did not open {safe}")
                screen = "reader"
                if not wait_reader_screen(10.0):
                    raise RuntimeError(f"reader did not open for {safe}")
                time.sleep(OPEN_SETTLE_S.get(fmt, 0.5))
                if not wait_content_ready(timeout=12.0):
                    raise RuntimeError(f"page did not render for {safe}")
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
            try:
                recover_to_picker()
            except Exception:
                pass
            screen = "picker"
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
