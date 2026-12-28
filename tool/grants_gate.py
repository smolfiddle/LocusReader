#!/usr/bin/env python3
"""D178/D179/D204/D222, §3.13.4/§3.14.4/§3.14.6/§3.14.7, AC-188..AC-206.

Static checks for manifest backup exclusion, read-only SAF grant flags, the
metadata-only pinned_grants table and v2→v3 migration; optional runtime grant
inventory enforcement for the Stage 7 driver receipt chain. Stdlib only.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

TOOL_VERSION = "grants-gate/1"
ANDROID_NS = "{http://schemas.android.com/apk/res/android}"
PFD_MODE_RE = re.compile(r"openFileDescriptor\s*\([^)]*?[\"']([^\"']+)[\"']", re.DOTALL)


def source_texts(root: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    for base in (root / "android/app/src/main/kotlin", root / "lib"):
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*")):
            if path.is_file() and path.suffix.lower() in (".kt", ".dart"):
                try:
                    out[path.relative_to(root).as_posix()] = path.read_text(encoding="utf-8")
                except (OSError, UnicodeDecodeError):
                    continue
    return out


def check_manifest(root: Path) -> dict[str, bool]:
    checks: dict[str, bool] = {
        "manifest_present": False,
        "allow_backup_false": False,
        "full_backup_false": False,
        "data_extraction_rules_linked": False,
        "no_internet_permission": False,
        "manage_external_storage_permission": False,
        "no_file_scheme": False,
        "no_broad_document_mime": False,
        "narrow_directory_view": False,
    }
    path = root / "android/app/src/main/AndroidManifest.xml"
    if not path.is_file():
        return checks
    try:
        tree = ET.parse(path)
    except ET.ParseError:
        return checks
    r = tree.getroot()
    checks["manifest_present"] = True
    app = r.find("application")
    if app is not None:
        checks["allow_backup_false"] = app.get(ANDROID_NS + "allowBackup") == "false"
        checks["full_backup_false"] = app.get(ANDROID_NS + "fullBackupContent") == "false"
        checks["data_extraction_rules_linked"] = (
            app.get(ANDROID_NS + "dataExtractionRules") == "@xml/data_extraction_rules"
        )
    text = path.read_text(encoding="utf-8")
    checks["no_internet_permission"] = "android.permission.INTERNET" not in text
    checks["manage_external_storage_permission"] = (
        "android.permission.MANAGE_EXTERNAL_STORAGE" in text
    )
    checks["no_file_scheme"] = 'android:scheme="file"' not in text
    checks["no_broad_document_mime"] = 'android:mimeType="*/*"' not in text
    directory_filter = False
    for filt in r.findall(".//intent-filter"):
        mimes = {d.get(ANDROID_NS + "mimeType") for d in filt.findall("data") if d.get(ANDROID_NS + "mimeType")}
        schemes = {d.get(ANDROID_NS + "scheme") for d in filt.findall("data") if d.get(ANDROID_NS + "scheme")}
        if "vnd.android.document/directory" in mimes and schemes == {"content"}:
            directory_filter = True
    checks["narrow_directory_view"] = directory_filter
    return checks


def check_backup_rules(root: Path) -> dict[str, bool]:
    required_domains = {"database", "sharedpref", "file"}
    checks: dict[str, bool] = {
        "backup_rules_present": False,
        "cloud_backup_excludes_all_domains": False,
        "device_transfer_excludes_all_domains": False,
    }
    path = root / "android/app/src/main/res/xml/data_extraction_rules.xml"
    if not path.is_file():
        return checks
    try:
        r = ET.parse(path).getroot()
    except ET.ParseError:
        return checks
    checks["backup_rules_present"] = True
    for tag, key in (("cloud-backup", "cloud_backup_excludes_all_domains"),
                     ("device-transfer", "device_transfer_excludes_all_domains")):
        node = r.find(tag)
        if node is None:
            continue
        domains = {e.get("domain") for e in node.findall("exclude")}
        checks[key] = required_domains <= domains
    return checks


def check_source_grants(root: Path) -> tuple[dict[str, bool], list[str]]:
    sources = source_texts(root)
    joined = "\n".join(sources.values())
    findings: list[str] = []
    # D179/§3.14.6: the WRITE flag may appear only in masking/revocation expressions.
    write_flag_lines = [
        line for text in sources.values() for line in text.splitlines()
        if "FLAG_GRANT_WRITE_URI_PERMISSION" in line
    ]
    no_positive_write_flag = all(
        ("addFlags" not in line and "takePersistableUriPermission" not in line)
        and ("and " in line or "inv()" in line or "revokeUriPermission" in line)
        for line in write_flag_lines
    )
    checks: dict[str, bool] = {
        "read_flag_present": "FLAG_GRANT_READ_URI_PERMISSION" in joined,
        "no_write_grant_flag": no_positive_write_flag,
        "no_action_open_document": re.search(r"ACTION_OPEN_DOCUMENT(?!_TREE)", joined) is None,
        "take_persistable_uri_permission": "takePersistableUriPermission" in joined,
        "check_uri_permission": "checkUriPermission" in joined,
        "build_document_uri_using_tree": "DocumentsContract.buildDocumentUriUsingTree" in joined,
        "revoke_uri_permission": "revokeUriPermission" in joined,
        "pfd_read_only": True,
        "no_file_uri": True,
    }
    for rel, text in sources.items():
        for match in PFD_MODE_RE.finditer(text):
            mode = match.group(1).strip()
            if mode != "r":
                lineno = text.count("\n", 0, match.start()) + 1
                checks["pfd_read_only"] = False
                findings.append(f"{rel}:{lineno} openFileDescriptor mode {mode!r}")
        for lineno, line in enumerate(text.splitlines(), 1):
            if 'file://' in line:
                checks["no_file_uri"] = False
                findings.append(f"{rel}:{lineno} file:// literal")
    return checks, findings


def check_pinned_table(root: Path) -> tuple[dict[str, bool], list[str]]:
    path = root / "android/app/src/main/kotlin/dev/smolfiddle/locusreader/meta/LibraryDb.kt"
    text = path.read_text(encoding="utf-8") if path.is_file() else ""
    findings: list[str] = []
    match = re.search(r"CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?pinned_grants\s*\((.*?)\)", text, re.DOTALL)
    columns: list[str] = []
    types: list[str] = []
    body = match.group(1) if match else ""
    for chunk in body.split(","):
        found = re.match(r"^\s*([A-Za-z_][A-Za-z0-9_]*)\s+([A-Za-z]+)", chunk.strip())
        if found:
            columns.append(found.group(1).lower())
            types.append(found.group(2).upper())
    version = re.search(r"DATABASE_VERSION\s*=\s*(\d+)", text)
    version_num = int(version.group(1)) if version else 0
    checks: dict[str, bool] = {
        "pinned_grants_table": match is not None,
        "pinned_grants_metadata_only": (
            match is not None
            and all(col in columns for col in ("uri", "label", "created_at"))
            and not any(col in columns for col in ("blob", "bytes", "data", "content", "payload"))
            and "BLOB" not in types
        ),
        "v3_migration": bool(re.search(r"fun\s+migrateToV3\b", text)) and version_num >= 3,
        "prune_revoked_pins": "fun prunePins" in text,
        "single_library_db": 'DATABASE_NAME = "library.db"' in text,
    }
    if not checks["pinned_grants_table"]:
        findings.append("LibraryDb.kt: pinned_grants table is absent (v2→v3 migration incomplete)")
    if not checks["v3_migration"]:
        findings.append(f"LibraryDb.kt: DATABASE_VERSION={version_num}, require >=3 with migrateToV3")
    return checks, findings


def check_grant_inventory(path: Path | None) -> tuple[dict[str, object], list[str]]:
    if path is None:
        return {"status": "not_provided", "runtime_verified": False, "grant_count": 0}, []
    failures: list[str] = []
    try:
        payload = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        return {"status": "invalid", "runtime_verified": False, "grant_count": 0}, [f"grant inventory unreadable: {exc}"]
    grants = payload.get("grants", payload) if isinstance(payload, dict) else payload
    if not isinstance(grants, list):
        return {"status": "invalid", "runtime_verified": False, "grant_count": 0}, ["grant inventory must be a list"]
    seen: set[str] = set()
    for index, item in enumerate(grants):
        if not isinstance(item, dict):
            failures.append(f"grant[{index}] is not an object")
            continue
        uri = str(item.get("uri") or "")
        if not uri.startswith("content://"):
            failures.append(f"grant[{index}] is not a content:// URI")
        if item.get("read_permission") is not True:
            failures.append(f"grant[{index}] lacks read permission")
        if item.get("write_permission") is True:
            failures.append(f"grant[{index}] holds write permission")
        if item.get("pinned") is True and item.get("persistable") is not True:
            failures.append(f"grant[{index}] is pinned without persistable read permission")
        if uri in seen:
            failures.append(f"duplicate grant URI at index {index}")
        seen.add(uri)
    return {
        "status": "checked",
        "runtime_verified": not failures,
        "grant_count": len(grants),
    }, failures


def run_gate(root: Path, grant_inventory: Path | None, out_path: Path | None) -> dict[str, object]:
    checks: dict[str, bool] = {}
    findings: list[str] = []
    for group in (
        check_manifest(root),
        check_backup_rules(root),
    ):
        checks.update(group)
    for checker in (check_source_grants, check_pinned_table):
        group, group_findings = checker(root)
        checks.update(group)
        findings.extend(group_findings)
    runtime, runtime_failures = check_grant_inventory(grant_inventory)
    failures = [f"{key}: required check failed" for key, ok in checks.items() if not ok] + findings + runtime_failures
    verdict: dict[str, object] = {
        "tool": TOOL_VERSION,
        "checks": checks,
        "runtime_inventory": runtime,
        "pass": not failures,
        "failures": failures,
    }
    if out_path is not None:
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(json.dumps(verdict, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return verdict


def _synthetic_project(base: Path, good: bool) -> Path:
    manifest_dir = base / "android/app/src/main"
    (manifest_dir / "res/xml").mkdir(parents=True)
    (base / "android/app/src/main/kotlin/dev/smolfiddle/locusreader/meta").mkdir(parents=True)
    (base / "lib").mkdir(parents=True)
    (manifest_dir / "AndroidManifest.xml").write_text(
        '<manifest xmlns:android="http://schemas.android.com/apk/res/android">'
        '<uses-permission android:name="android.permission.MANAGE_EXTERNAL_STORAGE" />'
        '<application android:allowBackup="false" android:fullBackupContent="false" '
        'android:dataExtractionRules="@xml/data_extraction_rules">'
        '<activity><intent-filter><data android:scheme="content" '
        'android:mimeType="vnd.android.document/directory"/></intent-filter></activity>'
        '</application></manifest>\n',
        encoding="utf-8",
    )
    (manifest_dir / "res/xml/data_extraction_rules.xml").write_text(
        '<data-extraction-rules><cloud-backup><exclude domain="database"/>'
        '<exclude domain="sharedpref"/><exclude domain="file"/></cloud-backup>'
        '<device-transfer><exclude domain="database"/><exclude domain="sharedpref"/>'
        '<exclude domain="file"/></device-transfer></data-extraction-rules>\n',
        encoding="utf-8",
    )
    lib_pins = "fun prunePins(validUris: Set<String>): Int = 0\n" if good else ""
    (base / "android/app/src/main/kotlin/dev/smolfiddle/locusreader/meta/LibraryDb.kt").write_text(
        'const val DATABASE_NAME = "library.db"\n'
        + ("const val DATABASE_VERSION = 3\n" if good else "const val DATABASE_VERSION = 2\n")
        + ('fun migrateToV3(db: SQLiteDatabase) {\n'
           '  db.execSQL("CREATE TABLE IF NOT EXISTS pinned_grants (uri TEXT, label TEXT, created_at INTEGER)")\n'
           '}\n' if good else "")
        + lib_pins,
        encoding="utf-8",
    )
    (base / "lib" / "grants.dart").write_text(
        'const flag = Intent.FLAG_GRANT_READ_URI_PERMISSION;\n'
        'takePersistableUriPermission(uri, flag);\n'
        'checkUriPermission(uri, pid, uid, flag);\n'
        'DocumentsContract.buildDocumentUriUsingTree(tree, child);\n'
        'revokeUriPermission(uri, flag);\n'
        + ("" if good else 'intent.addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)\n'
           'Intent.ACTION_OPEN_DOCUMENT\nfile:///sdcard/book.epub\n'
           'resolver.openFileDescriptor(uri, "rw")\n'),
        encoding="utf-8",
    )
    return base


def selftest() -> int:
    checks: dict[str, bool] = {}
    with tempfile.TemporaryDirectory(prefix="locus_grants_") as tmp:
        base = Path(tmp)
        good = _synthetic_project(base / "good", True)
        checks["pass_on_compliant_project"] = run_gate(good, None, None)["pass"]
        bad = _synthetic_project(base / "bad", False)
        checks["fail_on_write_flag_and_missing_v3"] = not run_gate(bad, None, None)["pass"]

        inventory = base / "grants.json"
        inventory.write_text(json.dumps({"grants": [
            {"uri": "content://com.android.externalstorage.documents/tree/primary",
             "read_permission": True, "write_permission": False,
             "persistable": True, "pinned": True},
        ]}), encoding="utf-8")
        checks["pass_on_readonly_runtime_inventory"] = run_gate(good, inventory, None)["pass"]
        inventory.write_text(json.dumps({"grants": [
            {"uri": "file:///sdcard/book.epub", "read_permission": True,
             "write_permission": True, "persistable": True, "pinned": True},
        ]}), encoding="utf-8")
        checks["fail_on_write_runtime_grant"] = not run_gate(good, inventory, None)["pass"]
        (good / "android/app/src/main/res/xml/data_extraction_rules.xml").write_text(
            "<data-extraction-rules/>", encoding="utf-8"
        )
        checks["fail_on_backup_exclusion_removed"] = not run_gate(good, None, None)["pass"]
    ok = all(checks.values())
    print(json.dumps({"tool": TOOL_VERSION, "selftest": ok, "checks": checks}, indent=2, sort_keys=True))
    return 0 if ok else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--root", type=Path, default=Path(__file__).resolve().parent.parent,
        help="repository root",
    )
    parser.add_argument(
        "--grant-inventory", type=Path, default=None,
        help="Stage 7 driver JSON inventory of held SAF URI permissions",
    )
    parser.add_argument(
        "--out", type=Path, default=Path("build/grants-gate-verdict.json"),
        help="output verdict JSON path",
    )
    parser.add_argument("--selftest", action="store_true", help="run static and inventory self-tests")
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    verdict = run_gate(args.root.resolve(), args.grant_inventory, args.out)
    print(json.dumps(verdict, indent=2, sort_keys=True))
    return 0 if verdict["pass"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
