#!/usr/bin/env python3
"""D52/AC-81/AC-82: deterministic generated test books with golden SHA-256 sums.

Every byte is derived from stdlib serializers with fixed timestamps and zeroed
metadata so checksums are stable across machines and Python runs. No binary book
fixture is committed to the repository (AC-82).
"""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import struct
import zipfile
import zlib
from pathlib import Path

FIXED_ZIP_TIME = (1980, 1, 1, 0, 0, 0)
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"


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


def generate(output_dir: Path) -> dict[str, str]:
    """Write every fixture under output_dir and return relpath -> sha256 hex."""
    output_dir.mkdir(parents=True, exist_ok=True)
    files: dict[str, bytes] = {
        "sample.cbz": cbz_bytes(),
        "sample.epub": epub_bytes(),
        "sample.pdf": pdf_bytes(),
    }
    files.update(text_fixtures())
    for i in range(1, 4):
        files[f"images/page-{i:02d}.png"] = png_page(i)

    checksums: dict[str, str] = {}
    for relpath in sorted(files):
        target = output_dir / relpath
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(files[relpath])
        checksums[relpath.replace("\\", "/")] = hashlib.sha256(files[relpath]).hexdigest()
    return checksums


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
    args = parser.parse_args()
    checksums = generate(args.output_dir)
    if args.json:
        print(json.dumps(checksums, indent=2, sort_keys=True))
    else:
        for relpath, digest in checksums.items():
            print(f"{digest}  {relpath}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
