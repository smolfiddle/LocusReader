#!/usr/bin/env python3
"""D52/AC-81/AC-82: deterministic generated test books with golden SHA-256 sums.

Every byte is derived from stdlib serializers with fixed timestamps and zeroed
metadata so checksums are stable across machines and Python runs. No binary book
fixture is committed to the repository (AC-82).
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import io
import json
import re
import struct
import sys
import zipfile
import zlib
from pathlib import Path

FIXED_ZIP_TIME = (1980, 1, 1, 0, 0, 0)
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
WEBP_SIGNATURE = b"RIFF"
ENTITY_TABLE_NAME = "xhtml-entities.json"
ENTITY_TABLE_SIZE = 253
AZW3_UNSUPPORTED_COPY = (
    "Unsupported format. Pick a supported file or enable its format handler in Settings."
)
FINE_CFI_RE = re.compile(
    r"^epubcfi\(/6/(\d+)(?:\[([^\]]*)\])?!/2\[c(\d+):f(\d{5})\]\)$"
)


def _png_chunk(kind: bytes, data: bytes) -> bytes:
    return (
        struct.pack(">I", len(data))
        + kind
        + data
        + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    )


def png_page(index: int) -> bytes:
    """8x8 RGB PNG with a deterministic per-page pattern and no ancillary chunks."""
    width, height = 8, 8
    scanlines = bytearray()
    for y in range(height):
        scanlines.append(0)
        for x in range(width):
            scanlines.extend(
                (
                    (x * 17 + y * 31 + index * 13) & 0xFF,
                    (x * 7 + y * 11 + index * 29) & 0xFF,
                    (x * 3 + y * 5 + index * 37) & 0xFF,
                )
            )
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return (
        PNG_SIGNATURE
        + _png_chunk(b"IHDR", ihdr)
        + _png_chunk(b"IDAT", zlib.compress(bytes(scanlines), 9))
        + _png_chunk(b"IEND", b"")
    )


def shot_png(index: int, width: int = 64, height: int = 24) -> bytes:
    """Deterministic high-variance RGB PNG for screenshot-evidence self-tests."""
    scanlines = bytearray()
    for y in range(height):
        scanlines.append(0)
        for x in range(width):
            scanlines.extend(
                (
                    (x * 17 + y * 31 + index * 13) & 0xFF,
                    (x * 7 + y * 11 + index * 29) & 0xFF,
                    (x * 3 + y * 5 + index * 37) & 0xFF,
                )
            )
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return (
        PNG_SIGNATURE
        + _png_chunk(b"IHDR", ihdr)
        + _png_chunk(b"IDAT", zlib.compress(bytes(scanlines), 9))
        + _png_chunk(b"IEND", b"")
    )


def screenshot_variance(path: Path) -> float:
    """Stdlib PNG grayscale variance on IDAT bytes after zlib inflate (coarse non-blank check).

    Shared by the corpus gate and device driver so both apply the same threshold
    to numbered browsing screenshots (D299).
    """
    data = path.read_bytes()
    if not data.startswith(PNG_SIGNATURE) or len(data) < 100:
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


def _zip_bytes(entries: list[tuple[str, bytes, int]]) -> bytes:
    """ZIP with fixed DOS timestamps, DOS create_system, and zeroed attributes."""
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w") as archive:
        for name, payload, compression in entries:
            info = zipfile.ZipInfo(filename=name, date_time=FIXED_ZIP_TIME)
            info.compress_type = compression
            info.create_system = 0
            info.create_version = 20
            info.extract_version = 20
            info.flag_bits = 0
            info.external_attr = 0
            info.internal_attr = 0
            archive.writestr(
                info,
                payload,
                compresslevel=9 if compression == zipfile.ZIP_DEFLATED else None,
            )
    return buffer.getvalue()


def cbz_bytes() -> bytes:
    return _zip_bytes(
        [(f"page-{i:02d}.png", png_page(i), zipfile.ZIP_DEFLATED) for i in range(1, 4)]
    )


def epub_bytes() -> bytes:
    mimetype = b"application/epub+zip"
    container = (
        b'<?xml version="1.0" encoding="UTF-8"?>\n'
        b'<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">\n'
        b"  <rootfiles>\n"
        b'    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>\n'
        b"  </rootfiles>\n"
        b"</container>\n"
    )
    opf = (
        b'<?xml version="1.0" encoding="UTF-8"?>\n'
        b'<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="BookId">\n'
        b"  <metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\" "
        b'xmlns:opf="http://www.idpf.org/2007/opf">\n'
        b"    <dc:title>Locus Reader Fixture</dc:title>\n"
        b"    <dc:language>en</dc:language>\n"
        b'    <dc:identifier id="BookId">urn:locus-reader:fixture:1</dc:identifier>\n'
        b"  </metadata>\n"
        b"  <manifest>\n"
        b'    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>\n'
        b'    <item id="css" href="style.css" media-type="text/css"/>\n'
        b'    <item id="chapter1" href="chapter1.xhtml" media-type="application/xhtml+xml"/>\n'
        b"  </manifest>\n"
        b'  <spine toc="ncx">\n'
        b'    <itemref idref="chapter1"/>\n'
        b"  </spine>\n"
        b"</package>\n"
    )
    ncx = (
        b'<?xml version="1.0" encoding="UTF-8"?>\n'
        b'<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">\n'
        b"  <head><meta name=\"dtb:uid\" content=\"urn:locus-reader:fixture:1\"/></head>\n"
        b"  <docTitle><text>Locus Reader Fixture</text></docTitle>\n"
        b"  <navMap>\n"
        b'    <navPoint id="np1" playOrder="1">\n'
        b"      <navLabel><text>Chapter 1</text></navLabel>\n"
        b'      <content src="chapter1.xhtml"/>\n'
        b"    </navPoint>\n"
        b"  </navMap>\n"
        b"</ncx>\n"
    )
    css = b"body { font-family: serif; margin: 1em; }\n"
    xhtml = (
        b'<?xml version="1.0" encoding="UTF-8"?>\n'
        b'<html xmlns="http://www.w3.org/1999/xhtml">\n'
        b"<head><title>Chapter 1</title><link rel=\"stylesheet\" type=\"text/css\" href=\"style.css\"/></head>\n"
        b"<body><h1>Chapter 1</h1><p>Locus Reader deterministic EPUB fixture.</p></body>\n"
        b"</html>\n"
    )
    return _zip_bytes(
        [
            ("mimetype", mimetype, zipfile.ZIP_STORED),
            ("META-INF/container.xml", container, zipfile.ZIP_DEFLATED),
            ("OEBPS/content.opf", opf, zipfile.ZIP_DEFLATED),
            ("OEBPS/toc.ncx", ncx, zipfile.ZIP_DEFLATED),
            ("OEBPS/style.css", css, zipfile.ZIP_DEFLATED),
            ("OEBPS/chapter1.xhtml", xhtml, zipfile.ZIP_DEFLATED),
        ]
    )


class _LsbBitWriter:
    """VP8L bitstream writer: WebP lossless codes are packed least-significant-bit first."""

    def __init__(self) -> None:
        self._buffer = bytearray()
        self._bits = 0
        self._accum = 0

    def write(self, value: int, count: int) -> None:
        for shift in range(count):
            self._accum |= ((value >> shift) & 1) << self._bits
            self._bits += 1
            if self._bits == 8:
                self._buffer.append(self._accum)
                self._bits = 0
                self._accum = 0

    def finish(self) -> bytes:
        if self._bits:
            self._buffer.append(self._accum)
        return bytes(self._buffer)


def webp_page(index: int, width: int = 8, height: int = 8) -> bytes:
    """Deterministic lossless WebP (VP8L) opaque solid color, valid for ImageDecoder.

    D193/§3.13.18: no external image codec; a one-symbol Huffman code per channel
    yields a full solid-color image with zero pixel-symbol bits.
    """
    red = (index * 41 + 17) & 0xFF
    green = (index * 23 + 31) & 0xFF
    blue = (index * 59 + 47) & 0xFF
    writer = _LsbBitWriter()
    writer.write(0, 1)  # no transforms
    writer.write(0, 1)  # no color cache
    writer.write(0, 1)  # single Huffman group
    for symbol in (green, red, blue, 0xFF, 0):  # green, red, blue, alpha, distance
        writer.write(1, 1)  # simple Huffman code
        writer.write(0, 1)  # one symbol
        writer.write(1, 1)  # 8-bit symbol
        writer.write(symbol, 8)
    header = b"\x2f" + struct.pack("<I", (width - 1) | ((height - 1) << 14))
    payload = header + writer.finish()
    chunk = b"VP8L" + struct.pack("<I", len(payload)) + payload
    if len(payload) & 1:
        chunk += b"\0"
    riff = b"WEBP" + chunk
    return WEBP_SIGNATURE + struct.pack("<I", len(riff)) + riff


def cbz_webp_bytes() -> bytes:
    return _zip_bytes(
        [(f"page-{i:02d}.webp", webp_page(i), zipfile.ZIP_DEFLATED) for i in range(1, 4)]
    )


def _epub_container() -> bytes:
    return (
        b'<?xml version="1.0" encoding="UTF-8"?>\n'
        b'<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">\n'
        b"  <rootfiles>\n"
        b'    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>\n'
        b"  </rootfiles>\n"
        b"</container>\n"
    )


def _epub_chapter(title: str, body: bytes, prolog: bytes = b"") -> bytes:
    return (
        b'<?xml version="1.0" encoding="UTF-8"?>\n'
        + prolog
        + b'<html xmlns="http://www.w3.org/1999/xhtml">\n'
        + b"<head><title>"
        + title.encode("ascii")
        + b"</title></head>\n"
        + b"<body><h1>"
        + title.encode("ascii")
        + b"</h1><p>"
        + body
        + b"</p></body>\n"
        + b"</html>\n"
    )


def _epub_opf(items: list[bytes], spine_ids: list[str], extra_metadata: bytes = b"") -> bytes:
    return (
        b'<?xml version="1.0" encoding="UTF-8"?>\n'
        b'<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="BookId">\n'
        b"  <metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\" "
        b'xmlns:opf="http://www.idpf.org/2007/opf">\n'
        b"    <dc:title>Locus Reader Fixture</dc:title>\n"
        b"    <dc:language>en</dc:language>\n"
        b'    <dc:identifier id="BookId">urn:locus-reader:fixture:v11</dc:identifier>\n'
        + extra_metadata
        + b"  </metadata>\n"
        b"  <manifest>\n"
        + b"".join(items)
        + b"  </manifest>\n"
        b'  <spine toc="ncx">\n'
        + b"".join(b'    <itemref idref="' + name.encode("ascii") + b'"/>\n' for name in spine_ids)
        + b"  </spine>\n"
        b"</package>\n"
    )


def _epub_ncx(chapters: list[str]) -> bytes:
    nav = b"".join(
        b'    <navPoint id="np'
        + str(i).encode("ascii")
        + b'" playOrder="'
        + str(i).encode("ascii")
        + b'">\n'
        + b"      <navLabel><text>Chapter "
        + str(i).encode("ascii")
        + b"</text></navLabel>\n"
        + b'      <content src="chapter'
        + str(i).encode("ascii")
        + b'.xhtml"/>\n'
        + b"    </navPoint>\n"
        for i in range(1, len(chapters) + 1)
    )
    return (
        b'<?xml version="1.0" encoding="UTF-8"?>\n'
        b'<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">\n'
        b'  <head><meta name="dtb:uid" content="urn:locus-reader:fixture:v11"/></head>\n'
        b"  <docTitle><text>Locus Reader Fixture</text></docTitle>\n"
        b"  <navMap>\n"
        + nav
        + b"  </navMap>\n"
        b"</ncx>\n"
    )


def _epub_with_chapter(
    chapter_xhtml: bytes,
    opf: bytes | None = None,
    extra_entries: list[tuple[str, bytes, int]] | None = None,
) -> bytes:
    items = [
        b'    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>\n',
        b'    <item id="chapter1" href="chapter1.xhtml" media-type="application/xhtml+xml"/>\n',
    ]
    entries: list[tuple[str, bytes, int]] = [
        ("mimetype", b"application/epub+zip", zipfile.ZIP_STORED),
        ("META-INF/container.xml", _epub_container(), zipfile.ZIP_DEFLATED),
        ("OEBPS/content.opf", opf or _epub_opf(items, ["chapter1"]), zipfile.ZIP_DEFLATED),
        ("OEBPS/toc.ncx", _epub_ncx(["Chapter 1"]), zipfile.ZIP_DEFLATED),
        ("OEBPS/chapter1.xhtml", chapter_xhtml, zipfile.ZIP_DEFLATED),
    ]
    if extra_entries:
        entries.extend(extra_entries)
    return _zip_bytes(entries)


def epub_dtd_standalone_bytes() -> bytes:
    """§3.13.17/§3.14.3: standalone PUBLIC/SYSTEM DOCTYPE stripped, allowlisted entities mapped."""
    prolog = (
        b'<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Strict//EN" '
        b'"http://www.w3.org/TR/xhtml1/DTD/xhtml1-strict.dtd">\n'
    )
    body = b"Standalone DOCTYPE and &nbsp;&amp;&lt;&gt;&quot;&apos;&copy; entities."
    return _epub_with_chapter(_epub_chapter("Chapter 1", body, prolog))


def epub_dtd_xxe_internal_bytes() -> bytes:
    """§3.13.17: DOCTYPE internal subset with ENTITY declaration must be rejected before parsing."""
    prolog = (
        b'<!DOCTYPE html [\n'
        b'  <!ENTITY xxe SYSTEM "file:///etc/passwd">\n'
        b']>\n'
    )
    body = b"Rejected XXE payload reference: &xxe;"
    return _epub_with_chapter(_epub_chapter("Chapter 1", body, prolog))


def epub_dtd_xxe_external_bytes() -> bytes:
    """§3.13.17: external parameter entity in DOCTYPE internal subset must be rejected."""
    prolog = (
        b'<!DOCTYPE html [\n'
        b'  <!ENTITY % xxe SYSTEM "file:///etc/passwd">\n'
        b"  %xxe;\n"
        b']>\n'
    )
    body = b"Rejected external parameter entity."
    return _epub_with_chapter(_epub_chapter("Chapter 1", body, prolog))


def _deterministic_text(seed: str, size: int) -> bytes:
    """Incompressible deterministic base64 text derived only from SHA-256 counter blocks."""
    blocks = bytearray()
    counter = 0
    while len(blocks) < size:
        blocks.extend(hashlib.sha256(f"{seed}:{counter}".encode("ascii")).digest())
        counter += 1
    return base64.b64encode(bytes(blocks[:size]))[:size]


def epub_large_6ch_bytes() -> bytes:
    """6-chapter >4 MB EPUB with WebP + PNG cover art (§3.14.19, AC-248/254/255)."""
    chapter_size = 1_040_000  # base64 of pseudo-random bytes: ~0.75 ZIP ratio
    items = [
        b'    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>\n',
        b'    <item id="cover-webp" href="cover.webp" media-type="image/webp" properties="cover-image"/>\n',
        b'    <item id="cover-png" href="cover.png" media-type="image/png"/>\n',
    ]
    entries: list[tuple[str, bytes, int]] = [
        ("mimetype", b"application/epub+zip", zipfile.ZIP_STORED),
        ("META-INF/container.xml", _epub_container(), zipfile.ZIP_DEFLATED),
        ("OEBPS/cover.webp", webp_page(7, 64, 64), zipfile.ZIP_STORED),
        ("OEBPS/cover.png", png_page(7), zipfile.ZIP_STORED),
    ]
    for i in range(1, 7):
        ident = f"chapter{i}"
        items.append(
            b'    <item id="'
            + ident.encode("ascii")
            + b'" href="'
            + ident.encode("ascii")
            + b'.xhtml" media-type="application/xhtml+xml"/>\n'
        )
        entries.append(
            (
                f"OEBPS/{ident}.xhtml",
                _epub_chapter(f"Chapter {i}", _deterministic_text(ident, chapter_size)),
                zipfile.ZIP_DEFLATED,
            )
        )
    opf = _epub_opf(
        items,
        [f"chapter{i}" for i in range(1, 7)],
        extra_metadata=b'    <meta name="cover" content="cover-webp"/>\n',
    )
    entries.extend([
        ("OEBPS/content.opf", opf, zipfile.ZIP_DEFLATED),
        ("OEBPS/toc.ncx", _epub_ncx([f"Chapter {i}" for i in range(1, 7)]), zipfile.ZIP_DEFLATED),
    ])
    return _zip_bytes(entries)


def load_entity_table(path: Path | None = None) -> dict[str, str]:
    """§3.15.5/D305/D310: load the pinned 252 HTML4 + XML apos (253) entity table."""
    table_path = path or (Path(__file__).resolve().parent / ENTITY_TABLE_NAME)
    table = json.loads(table_path.read_text(encoding="utf-8"))
    if not isinstance(table, dict) or len(table) != ENTITY_TABLE_SIZE:
        raise ValueError(f"entity table must contain {ENTITY_TABLE_SIZE} names")
    for name, codepoint in table.items():
        if not re.fullmatch(r"[A-Za-z][A-Za-z0-9]*", name) or not str(codepoint).isdigit():
            raise ValueError(f"invalid entity table entry: {name!r} -> {codepoint!r}")
    return {name: str(codepoint) for name, codepoint in table.items()}


def fine_cfi(raw_itemref_index: int, linear_ordinal: int, ticks: int = 0, idref: str = "") -> str:
    """§3.15.12/D303: exact fine CFI generator with raw itemref step and linear ordinal."""
    if raw_itemref_index < 0 or linear_ordinal < 0 or not 0 <= ticks <= 10000:
        raise ValueError("invalid fine CFI indices or ticks")
    if idref and not re.fullmatch(r"[A-Za-z0-9_.-]+", idref):
        raise ValueError(f"invalid idref: {idref!r}")
    step = 2 * (raw_itemref_index + 1)
    id_clause = f"[{idref}]" if idref else ""
    return f"epubcfi(/6/{step}{id_clause}!/2[c{linear_ordinal}:f{ticks:05d}])"


def decode_fine_cfi(cfi: str) -> tuple[int, int, int, str]:
    """§3.15.12/D303: reverse fine_cfi into (raw_itemref_index, linear_ordinal, ticks, idref)."""
    match = FINE_CFI_RE.match(cfi)
    if not match:
        raise ValueError(f"invalid fine CFI: {cfi!r}")
    step, idref, ordinal, ticks = match.groups()
    raw = int(step) // 2 - 1
    if raw < 0 or int(step) != 2 * (raw + 1):
        raise ValueError(f"odd CFI spine step: {cfi!r}")
    return raw, int(ordinal), int(ticks), idref or ""


def epub_entities_253_bytes() -> bytes:
    """§3.15.5/D305/D310: EPUB exercising all 253 pinned named entities before XML re-scan."""
    table = load_entity_table()
    entities = " ".join(f"&{name};" for name in sorted(table))
    chapter1 = _epub_chapter(
        "Chapter 1",
        ("All 253 entity references: " + entities + ".").encode("ascii"),
    )
    chapter2 = _epub_chapter("Chapter 2", b"Second chapter after entity expansion.")
    items = [
        b'    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>\n',
        b'    <item id="cover-webp" href="cover.webp" media-type="image/webp" properties="cover-image"/>\n',
        b'    <item id="chapter1" href="chapter1.xhtml" media-type="application/xhtml+xml"/>\n',
        b'    <item id="chapter2" href="chapter2.xhtml" media-type="application/xhtml+xml"/>\n',
    ]
    entries: list[tuple[str, bytes, int]] = [
        ("mimetype", b"application/epub+zip", zipfile.ZIP_STORED),
        ("META-INF/container.xml", _epub_container(), zipfile.ZIP_DEFLATED),
        ("OEBPS/cover.webp", webp_page(11, 64, 64), zipfile.ZIP_STORED),
        ("OEBPS/content.opf", _epub_opf(
            items, ["chapter1", "chapter2"],
            extra_metadata=b'    <meta name="cover" content="cover-webp"/>\n',
        ), zipfile.ZIP_DEFLATED),
        ("OEBPS/toc.ncx", _epub_ncx(["Chapter 1", "Chapter 2"]), zipfile.ZIP_DEFLATED),
        ("OEBPS/chapter1.xhtml", chapter1, zipfile.ZIP_DEFLATED),
        ("OEBPS/chapter2.xhtml", chapter2, zipfile.ZIP_DEFLATED),
    ]
    return _zip_bytes(entries)


def epub_linear_no_cfi_bytes() -> bytes:
    """§3.15.12/D303: EPUB with linear="no" itemref at index 0 for fine-CFI step coverage."""
    items = [
        b'    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>\n',
        b'    <item id="cover-webp" href="cover.webp" media-type="image/webp" properties="cover-image"/>\n',
        b'    <item id="cover-page" href="cover-page.xhtml" media-type="application/xhtml+xml"/>\n',
        b'    <item id="chapter1" href="chapter1.xhtml" media-type="application/xhtml+xml"/>\n',
        b'    <item id="chapter2" href="chapter2.xhtml" media-type="application/xhtml+xml"/>\n',
    ]
    opf = (
        b'<?xml version="1.0" encoding="UTF-8"?>\n'
        b'<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="BookId">\n'
        b"  <metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\" "
        b'xmlns:opf="http://www.idpf.org/2007/opf">\n'
        b"    <dc:title>Linear No CFI Fixture</dc:title>\n"
        b"    <dc:language>en</dc:language>\n"
        b'    <dc:identifier id="BookId">urn:locus-reader:fixture:v12:linear-no</dc:identifier>\n'
        b'    <meta name="cover" content="cover-webp"/>\n'
        b"  </metadata>\n"
        b"  <manifest>\n"
        + b"".join(items)
        + b"  </manifest>\n"
        b'  <spine toc="ncx">\n'
        b'    <itemref idref="cover-page" linear="no"/>\n'
        b'    <itemref idref="chapter1"/>\n'
        b'    <itemref idref="chapter2"/>\n'
        b"  </spine>\n"
        b"</package>\n"
    )
    ncx = (
        b'<?xml version="1.0" encoding="UTF-8"?>\n'
        b'<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">\n'
        b'  <head><meta name="dtb:uid" content="urn:locus-reader:fixture:v12:linear-no"/></head>\n'
        b"  <docTitle><text>Linear No CFI Fixture</text></docTitle>\n"
        b"  <navMap>\n"
        b'    <navPoint id="np1" playOrder="1"><navLabel><text>Chapter 1</text></navLabel>'
        b'<content src="chapter1.xhtml"/></navPoint>\n'
        b'    <navPoint id="np2" playOrder="2"><navLabel><text>Chapter 2</text></navLabel>'
        b'<content src="chapter2.xhtml"/></navPoint>\n'
        b"  </navMap>\n"
        b"</ncx>\n"
    )
    entries: list[tuple[str, bytes, int]] = [
        ("mimetype", b"application/epub+zip", zipfile.ZIP_STORED),
        ("META-INF/container.xml", _epub_container(), zipfile.ZIP_DEFLATED),
        ("OEBPS/cover.webp", webp_page(13, 64, 64), zipfile.ZIP_STORED),
        ("OEBPS/content.opf", opf, zipfile.ZIP_DEFLATED),
        ("OEBPS/toc.ncx", ncx, zipfile.ZIP_DEFLATED),
        ("OEBPS/cover-page.xhtml", _epub_chapter("Title Page", b"Non-linear title page."), zipfile.ZIP_DEFLATED),
        ("OEBPS/chapter1.xhtml", _epub_chapter("Chapter 1", b"First linear chapter of the fixture."), zipfile.ZIP_DEFLATED),
        ("OEBPS/chapter2.xhtml", _epub_chapter("Chapter 2", b"Second linear chapter of the fixture."), zipfile.ZIP_DEFLATED),
    ]
    return _zip_bytes(entries)


def azw3_bytes() -> bytes:
    """Synthetic PalmDOC/BOOKMOBI container header with no DRM and no book payload."""
    name = b"Locus Reader Synthetic AZW3".ljust(32, b"\0")
    pdb_header = bytearray()
    pdb_header.extend(name)
    pdb_header.extend(struct.pack(">HHIIIIII", 0, 1, 0, 0, 0, 0, 0, 0))
    pdb_header.extend(b"BOOK")  # offset 60: type
    pdb_header.extend(b"MOBI")  # offset 64: creator
    pdb_header.extend(struct.pack(">IIH", 1, 0, 1))  # uniqueIDseed, nextRecordList, recordCount
    record0_offset = len(pdb_header) + 8 + 2
    pdb_header.extend(struct.pack(">IBH", record0_offset, 0, 1))  # record 0 entry
    pdb_header.extend(b"\0\0")  # two-byte gap between record list and record data
    mobi_header = bytearray(b"MOBI")
    mobi_header.extend(struct.pack(">IHHII", 24, 2, 65001, 1, 1))  # header len, type, encoding, uid, version
    text = (
        b"Synthetic BOOKMOBI fixture for Locus Reader unsupported-format tests. "
        b"No DRM, no decryption, no book bytes.\n"
    )
    return bytes(pdb_header) + bytes(mobi_header) + text


class NonSeekableStream(io.RawIOBase):
    """Deterministic non-seekable Tier 3 stream (D4/D6/D12/D56/D57/D78).

    Exposes bounded reads and refuses seek/tell so ChunkWriter + ChunkResolver
    are the only possible consumption paths.
    """

    def __init__(self, data: bytes, chunk_size: int = 4096, max_chunks: int | None = None) -> None:
        if chunk_size <= 0:
            raise ValueError("chunk_size must be positive")
        self._data = data
        self._chunk_size = chunk_size
        self._max_chunks = max_chunks
        self._position = 0
        self.chunks_emitted = 0

    def readable(self) -> bool:
        return True

    def seekable(self) -> bool:
        return False

    def tell(self) -> int:
        raise io.UnsupportedOperation("Tier 3 stream is non-seekable")

    def seek(self, offset: int, whence: int = io.SEEK_SET) -> int:
        raise io.UnsupportedOperation("Tier 3 stream is non-seekable")

    def readinto(self, buffer) -> int:
        if self._max_chunks is not None and self.chunks_emitted >= self._max_chunks:
            return 0
        limit = min(len(buffer), self._chunk_size)
        chunk = self._data[self._position : self._position + limit]
        if not chunk:
            return 0
        buffer[: len(chunk)] = chunk
        self._position += len(chunk)
        self.chunks_emitted += 1
        return len(chunk)

    def read(self, size: int = -1) -> bytes:
        if size is None or size < 0:
            return bytes(self._data[self._position :])
        return super().read(size)


def tier3_stream_manifest(
    source: bytes,
    chunk_size: int = 4096,
    max_chunks: int | None = None,
    include_chunks: bool = False,
) -> dict[str, object]:
    """Deterministic manifest for a non-seekable Tier 3 byte stream (no bytes committed)."""
    stream = NonSeekableStream(source, chunk_size=chunk_size, max_chunks=max_chunks)
    chunks: list[str] = []
    while True:
        chunk = stream.read(chunk_size)
        if not chunk:
            break
        chunks.append(hashlib.sha256(chunk).hexdigest())
    result: dict[str, object] = {
        "tool": "tier3-stream/1",
        "seekable": False,
        "chunk_size": chunk_size,
        "max_chunks": max_chunks,
        "total_bytes": len(source),
        "chunk_count": len(chunks),
        "stream_sha256": hashlib.sha256(source).hexdigest(),
        "chunk_chain_sha256": hashlib.sha256("\n".join(chunks).encode("ascii")).hexdigest(),
    }
    if include_chunks:
        result["chunks"] = chunks
    return result


def pdf_bytes() -> bytes:
    """Single-page ASCII PDF with an exact xref table and no /Info timestamp."""
    stream = b"BT /F1 18 Tf 72 720 Td (Locus Reader fixture) Tj ET\n"
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] "
        b"/Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R >>",
        b"<< /Length " + str(len(stream)).encode("ascii") + b" >>\nstream\n" + stream + b"endstream",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    ]
    out = bytearray(b"%PDF-1.4\n")
    offsets: list[int] = []
    for number, obj in enumerate(objects, start=1):
        offsets.append(len(out))
        out.extend(f"{number} 0 obj\n".encode("ascii"))
        out.extend(obj)
        out.extend(b"\nendobj\n")
    xref_offset = len(out)
    out.extend(f"xref\n0 {len(objects) + 1}\n".encode("ascii"))
    out.extend(b"0000000000 65535 f \n")
    for offset in offsets:
        out.extend(f"{offset:010d} 00000 n \n".encode("ascii"))
    out.extend(
        f"trailer\n<< /Size {len(objects) + 1} /Root 1 0 R >>\n"
        f"startxref\n{xref_offset}\n%%EOF\n".encode("ascii")
    )
    return bytes(out)


def text_fixtures() -> dict[str, bytes]:
    txt = (
        b"Locus Reader deterministic text fixture\n"
        b"\n"
        b"Chapter 1\n"
        b"Line one of the generated plain-text book.\n"
        b"Line two exercises progressive character-offset locators.\n"
    )
    html = (
        b"<!doctype html>\n"
        b'<html lang="en"><head><meta charset="utf-8"><title>Locus Reader Fixture</title></head>\n'
        b"<body><h1>Chapter 1</h1><p>Generated HTML fixture for Locus Reader.</p></body></html>\n"
    )
    md = (
        b"# Locus Reader Fixture\n\n"
        b"## Chapter 1\n\n"
        b"Generated Markdown fixture for Locus Reader.\n"
    )
    return {"sample.txt": txt, "sample.html": html, "sample.md": md}


# D52/AC-81: golden SHA-256 sums for the v1.0 deterministic fixture set.
GOLDEN_HASHES: dict[str, str] = {
    "images/page-01.png": "5db12b0fab76ab17e32cf1783ccd8da16438e5ffe5887e5c1506e15f60393ed5",
    "images/page-02.png": "b4f4194424bf2b9fe3eca29a438face95a5d30dfdd31354101293c2cadfd8cf1",
    "images/page-03.png": "8933a8e57b7aade1d2e560519034523c93e6708b0acaddbfca0ad71f5e52e437",
    "sample.cbz": "a76e0fe4c3c1133299ccb11e8b3f22ecd9abe463cf68c744b259f7208f422eca",
    "sample.epub": "fe5fa45f91fcfc1849fa11463caf7a884d128d4bc958cd8b8a9b7d56caf5031d",
    "sample.html": "b64ace6c6ed47b50ab7b87c695636b13a0865e773455a372e8f88892aa8608b3",
    "sample.md": "f090bb79adffe303e7557055d5184e29b259247c13811b5a4b918eca31a0a2ab",
    "sample.pdf": "74ed3ff1a54aa5cef9ae5fc090fad40aa50c2ebb5075e609adf7306b8ab40fc2",
    "sample.txt": "9e2f6138fbcb93e519cedad9401d5ab26da483a213a533b6768c8ba19270315c",
}

# D193/D222/§3.14.19: golden SHA-256 sums for v1.1 deterministic fixtures.
# No binary book bytes are committed; every byte comes from these stdlib generators.
V11_GOLDEN_HASHES: dict[str, str] = {
    "images/page-01.webp": "39ed2973148da5564adbdf7fde7ec2f0b4b567df31dbb089c1009a4914b7ed1b",
    "images/page-02.webp": "09b3d9247fd5aeeb5c43d621517f9a379e0db592ef262df49446a8a95dbf6b41",
    "images/page-03.webp": "2c6f8ab0851e557eb4997cf20b81f3663c953375cce12a33378f1a416723a057",
    "sample_webp.cbz": "c31074ee5ef0f53a5d37b18d59311d10271a86e0026ae32cd0bf0c721145db4e",
    "dtd_standalone.epub": "f9bc26bec594b88506d6678460f70c1fda1fb81379fa34eb6450fd1cd82df937",
    "dtd_xxe_internal.epub": "795d30ca1ca11bb23de93f90182d4ef29a5de36448d3a37b0e60217d765236e4",
    "dtd_xxe_external.epub": "adcb2bbcca2981fd4b1e25869d413c1df348c5c50632787051d4dafaf149fead",
    "large_6ch.epub": "a3e53979825675d0ec088a791094cb7701093acbb91e4f4aea5779a1d44d7a64",
    "sample.azw3": "4307f4af8625c0d3d2b811fa81fcf3b60e8595623f0a676fef2dc18cb32547ce",
}

# D303/D305/D310: v1.2 deterministic fixtures for the 253-name entity table and
# linear="no" itemref at index 0 (fine CFI raw step vs linear ordinal).
V12_GOLDEN_HASHES: dict[str, str] = {
    "entities_253.epub": "766f1f925d595ab3240ace4915159f959678d533a66a82f74c3410b225ff160e",
    "linear_no_cfi.epub": "ba437787a258d32b5be40826f8295267efe54aff563a4c15c52919f74996afe2",
}

V12_CFI_GOLDEN: dict[str, str] = {
    "linear_no_index0": fine_cfi(0, 0, 0, "cover-page"),
    "first_linear_index1": fine_cfi(1, 0, 0, "chapter1"),
    "second_linear_index2": fine_cfi(2, 1, 0, "chapter2"),
}

# Golden for the default 4096-byte non-seekable Tier 3 stream over large_6ch.epub.
TIER3_GOLDEN: dict[str, object] = {
    "source": "large_6ch.epub",
    "chunk_size": 4096,
    "max_chunks": None,
    "stream_sha256": V11_GOLDEN_HASHES["large_6ch.epub"],
    "chunk_chain_sha256": "6b1788df0a5f0ece4ad25b6893c02b1539b7c8c38d734453b92b310f719a55fa",
    "chunk_count": 1155,
    "total_bytes": 4730274,
}


def base_fixtures() -> dict[str, bytes]:
    files: dict[str, bytes] = {
        "sample.cbz": cbz_bytes(),
        "sample.epub": epub_bytes(),
        "sample.pdf": pdf_bytes(),
    }
    files.update(text_fixtures())
    for i in range(1, 4):
        files[f"images/page-{i:02d}.png"] = png_page(i)
    return files


def v11_fixtures() -> dict[str, bytes]:
    """Deterministic v1.1 fixtures covering WebP, DTD/XXE, >4 MB, and AZW3."""
    files: dict[str, bytes] = {
        "sample_webp.cbz": cbz_webp_bytes(),
        "dtd_standalone.epub": epub_dtd_standalone_bytes(),
        "dtd_xxe_internal.epub": epub_dtd_xxe_internal_bytes(),
        "dtd_xxe_external.epub": epub_dtd_xxe_external_bytes(),
        "large_6ch.epub": epub_large_6ch_bytes(),
        "sample.azw3": azw3_bytes(),
    }
    for i in range(1, 4):
        files[f"images/page-{i:02d}.webp"] = webp_page(i)
    return files


def v12_fixtures() -> dict[str, bytes]:
    """§3.15.5/§3.15.12: deterministic 253-entity and linear=no fine-CFI fixtures."""
    return {
        "entities_253.epub": epub_entities_253_bytes(),
        "linear_no_cfi.epub": epub_linear_no_cfi_bytes(),
    }


def generate(
    output_dir: Path,
    v11: bool = False,
    v11_only: bool = False,
    v12: bool = False,
) -> dict[str, str]:
    """Write fixtures under output_dir and return relpath -> sha256 hex."""
    output_dir.mkdir(parents=True, exist_ok=True)
    files = {} if v11_only else base_fixtures()
    if v11:
        files.update(v11_fixtures())
    if v12:
        files.update(v12_fixtures())
    checksums: dict[str, str] = {}
    for relpath in sorted(files):
        target = output_dir / relpath
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(files[relpath])
        checksums[relpath.replace("\\", "/")] = hashlib.sha256(files[relpath]).hexdigest()
    return checksums


def check_golden(
    checksums: dict[str, str], include_v11: bool, include_v12: bool = False
) -> list[str]:
    expected = dict(GOLDEN_HASHES)
    if include_v11:
        expected.update(V11_GOLDEN_HASHES)
    if include_v12:
        expected.update(V12_GOLDEN_HASHES)
    return [
        f"{name}: expected {digest}, got {checksums.get(name, '<missing>')}"
        for name, digest in sorted(expected.items())
        if checksums.get(name) != digest
    ]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "output_dir",
        nargs="?",
        default="build/generated-fixtures",
        type=Path,
        help="directory to write deterministic fixtures into",
    )
    parser.add_argument("--json", action="store_true", help="emit a JSON checksum map")
    parser.add_argument("--v11", action="store_true", help="generate only the v1.1 fixtures")
    parser.add_argument("--v12", action="store_true", help="generate only the v1.2 fixtures")
    parser.add_argument("--all", action="store_true", help="generate v1.0, v1.1, and v1.2 fixtures")
    parser.add_argument(
        "--check-golden",
        action="store_true",
        help="fail if emitted SHA-256 sums differ from embedded golden pins",
    )
    parser.add_argument("--tier3", action="store_true", help="generate the Tier 3 stream manifest")
    parser.add_argument(
        "--tier3-source",
        default="large_6ch.epub",
        choices=["large_6ch.epub", "sample.epub", "sample.cbz", "sample.pdf"],
        help="deterministic source bytes streamed through NonSeekableStream",
    )
    parser.add_argument("--chunk", type=int, default=4096, help="Tier 3 read chunk size")
    parser.add_argument("--max-chunks", type=int, default=None, help="optional Tier 3 chunk cap")
    parser.add_argument(
        "--include-chunks", action="store_true", help="include per-chunk hashes in Tier 3 manifest"
    )
    args = parser.parse_args()
    if args.tier3:
        sources = v11_fixtures()
        sources.update(v12_fixtures())
        sources.update(base_fixtures())
        manifest = tier3_stream_manifest(
            sources[args.tier3_source],
            chunk_size=args.chunk,
            max_chunks=args.max_chunks,
            include_chunks=args.include_chunks,
        )
        args.output_dir.mkdir(parents=True, exist_ok=True)
        (args.output_dir / "tier3-manifest.json").write_text(
            json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8"
        )
        if (
            args.tier3_source == TIER3_GOLDEN["source"]
            and args.chunk == TIER3_GOLDEN["chunk_size"]
            and args.max_chunks == TIER3_GOLDEN["max_chunks"]
        ):
            for key in (
                "stream_sha256",
                "chunk_chain_sha256",
                "chunk_count",
                "total_bytes",
            ):
                if manifest[key] != TIER3_GOLDEN[key]:
                    print(f"ERROR: Tier 3 golden mismatch on {key}", file=sys.stderr)
                    return 2
        print(json.dumps(manifest, indent=2, sort_keys=True))
        return 0
    include_v11 = args.v11 or args.all
    include_v12 = args.v12 or args.all
    prefix = ""
    if args.v11 or args.v12:
        prefix = "v11/" if args.v11 else "v12/"
        output_dir = args.output_dir / ("v11" if args.v11 else "v12")
        checksums = generate(
            output_dir,
            v11=args.v11,
            v11_only=True,
            v12=args.v12,
        )
        expected = V11_GOLDEN_HASHES if args.v11 else V12_GOLDEN_HASHES
        mismatches = [
            f"{name}: expected {digest}, got {checksums.get(name, '<missing>')}"
            for name, digest in sorted(expected.items())
            if checksums.get(name) != digest
        ]
    else:
        checksums = generate(args.output_dir, v11=args.all, v12=args.all)
        mismatches = check_golden(checksums, include_v11=include_v11, include_v12=include_v12)
    if (args.check_golden or include_v11 or include_v12) and mismatches:
        for line in mismatches:
            print(f"ERROR: golden mismatch {line}", file=sys.stderr)
        return 2
    if args.json:
        print(json.dumps({prefix + k: v for k, v in checksums.items()}, indent=2, sort_keys=True))
    else:
        for relpath, digest in checksums.items():
            print(f"{digest}  {prefix}{relpath}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
