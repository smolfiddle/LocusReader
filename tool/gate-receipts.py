#!/usr/bin/env python3
"""§3.13.23/§3.14.19, AC-272..AC-275/AC-399..AC-401: receipt schemas and AC enforcement.

Validates cold-review, correctness/security audit, and corpus receipt schemas,
enforces that declared mechanical v1.1 ACs each name a gate receipt and remain
manual until real Stage 7 browsing receipts exist (D306), and checks that the
mechanical gate scripts are wired into tool/sweep.sh or the Stage 7 driver
receipt chain. Stdlib only.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import tempfile
from pathlib import Path

from corpus_gate import (
    DEEP_PASS_SHAS,
    MAX_PSS_MB,
    PER_FILE_TIMEOUT_S,
    TEST_AVD_RAM_MIB,
    evaluate_record,
    sha256_bytes,
)

TOOL_VERSION = "gate-receipts/1"
FROZEN_REVISION = 32
HEX64_RE = re.compile(r"^[0-9a-f]{64}$")
ISO_TS_RE = re.compile(r"^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}:\d{2}")
MECHANICAL_ACS = frozenset(f"AC-{n}" for n in range(382, 402))
BROWSING_CHECKS: tuple[str, ...] = (
    "source_sha256_unchanged", "logcat_clean", "numbered_screenshots_verified",
    "position_restore_applicability", "extracted_text_length_recorded",
    "decoded_image_count_recorded", "page_or_chapter_index_recorded",
)
REQUIRED_SWEEP_SCRIPTS = (
    "no_copy_gate.py",
    "no_media_gate.py",
    "grants_gate.py",
    "gate-receipts.py",
    "corpus_gate.py",
)
RECEIPT_FILES = {
    "AC-272": ("cold-review.receipt.json", "cold-review", None),
    "AC-273": ("correctness-audit.receipt.json", "audit", "correctness"),
    "AC-274": ("security-audit.receipt.json", "audit", "security"),
    "AC-275": ("corpus.receipt.json", "corpus", None),
}
COMMON_REQUIRED = (
    "tool", "kind", "verdict", "spec_revision", "spec_sha256",
    "session_id", "timestamp", "evidence",
)


def validate_receipt(receipt: object, expected_kind: str | None = None,
                     expected_swarm: str | None = None) -> list[str]:
    errors: list[str] = []
    if not isinstance(receipt, dict):
        return ["receipt must be a JSON object"]
    for key in COMMON_REQUIRED:
        if key not in receipt:
            errors.append(f"missing required key: {key}")
    if errors:
        return errors
    if not isinstance(receipt["tool"], str) or not receipt["tool"]:
        errors.append("tool must be a non-empty string")
    kind = receipt["kind"]
    if kind not in ("cold-review", "audit", "corpus"):
        errors.append(f"invalid kind: {kind!r}")
    elif expected_kind is not None and kind != expected_kind:
        errors.append(f"kind {kind!r} != expected {expected_kind!r}")
    if receipt["verdict"] not in ("PASS", "FAIL"):
        errors.append(f"invalid verdict: {receipt['verdict']!r}")
    if receipt["spec_revision"] != FROZEN_REVISION:
        errors.append(f"spec_revision must be {FROZEN_REVISION}")
    if not isinstance(receipt["spec_sha256"], str) or not HEX64_RE.match(receipt["spec_sha256"]):
        errors.append("spec_sha256 must be 64 lowercase hex")
    if not isinstance(receipt["session_id"], str) or not receipt["session_id"].strip():
        errors.append("session_id must be non-empty")
    if not isinstance(receipt["timestamp"], str) or not ISO_TS_RE.match(receipt["timestamp"]):
        errors.append("timestamp must be ISO-8601")
    evidence = receipt["evidence"]
    if not isinstance(evidence, list) or not evidence:
        errors.append("evidence must be a non-empty list")
    else:
        for i, item in enumerate(evidence):
            if not isinstance(item, dict) or not all(
                isinstance(item.get(key), str) and item[key].strip()
                for key in ("claim", "source", "result")
            ):
                errors.append(f"evidence[{i}] needs claim/source/result strings")

    if kind == "cold-review":
        if not isinstance(receipt.get("passes"), int) or receipt["passes"] < 1:
            errors.append("cold-review requires passes >= 1")
        if not isinstance(receipt.get("findings"), list):
            errors.append("cold-review requires findings list")
        if not isinstance(receipt.get("verdict_reason"), str) or not receipt["verdict_reason"].strip():
            errors.append("cold-review requires verdict_reason")
    elif kind == "audit":
        if receipt.get("swarm") not in ("correctness", "security"):
            errors.append("audit swarm must be correctness or security")
        elif expected_swarm is not None and receipt["swarm"] != expected_swarm:
            errors.append(f"swarm {receipt['swarm']!r} != expected {expected_swarm!r}")
        if not isinstance(receipt.get("findings"), list) or not isinstance(receipt.get("fixes"), list):
            errors.append("audit requires findings and fixes lists")
        if not isinstance(receipt.get("recheck_command"), str) or not receipt["recheck_command"].strip():
            errors.append("audit requires recheck_command")
    elif kind == "corpus":
        if not isinstance(receipt.get("corpus_sha256"), str) or not HEX64_RE.match(receipt["corpus_sha256"]):
            errors.append("corpus_sha256 must be 64 lowercase hex")
        if not isinstance(receipt.get("pin_sha256"), str) or not HEX64_RE.match(receipt["pin_sha256"]):
            errors.append("pin_sha256 must be 64 lowercase hex")
        if receipt.get("file_count") != 39:
            errors.append("corpus file_count must be 39")
        for key, expected in (
            ("timeout_s", PER_FILE_TIMEOUT_S),
            ("max_pss_mb", MAX_PSS_MB),
            ("avd_ram_mib", TEST_AVD_RAM_MIB),
        ):
            if receipt.get(key) != expected:
                errors.append(f"corpus {key} must be {expected}")
        if not isinstance(receipt.get("verdict_json"), str) or not receipt["verdict_json"].strip():
            errors.append("corpus requires verdict_json path")
        results = receipt.get("results")
        if not isinstance(results, dict) or not all(HEX64_RE.match(k) for k in results):
            errors.append("corpus results must be keyed by corpus SHA-256")
    return errors


def check_receipt(path: Path, expected_kind: str | None = None,
                  expected_swarm: str | None = None, allow_fail: bool = False) -> dict[str, object]:
    try:
        receipt = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        return {"path": str(path), "pass": False, "errors": [f"unreadable: {exc}"]}
    errors = validate_receipt(receipt, expected_kind, expected_swarm)
    if not allow_fail and receipt.get("verdict") != "PASS":
        errors.append("verdict is not PASS")
    return {"path": str(path), "pass": not errors, "errors": errors}


def stage7_receipts_green(receipts_dir: Path | None, root: Path) -> tuple[bool, list[str]]:
    """D306: prove real executed Stage 7 browsing flows before AC conversion.

    A green schema receipt plus a green verdict are necessary but not sufficient:
    every pinned corpus SHA-256 must have a re-evaluable per-file driver receipt
    carrying numbered screenshots, clean logcat, and real browsing checks.
    """
    reasons: list[str] = []
    if receipts_dir is None or not receipts_dir.is_dir():
        return False, ["no Stage 7 receipts directory"]
    receipt_path = receipts_dir / "corpus.receipt.json"
    schema = check_receipt(receipt_path, expected_kind="corpus")
    if not schema["pass"]:
        return False, [f"corpus receipt invalid: {schema['errors']}"]
    receipt = json.loads(receipt_path.read_text(encoding="utf-8"))
    evidence_text = json.dumps(receipt.get("evidence"), ensure_ascii=False)
    if "run_corpus_device.py" not in evidence_text:
        reasons.append("corpus receipt lacks run_corpus_device.py driver evidence")
    verdict_rel = receipt.get("verdict_json")
    if not isinstance(verdict_rel, str) or not verdict_rel.strip():
        return False, ["corpus receipt lacks verdict_json"]
    verdict_path = Path(verdict_rel)
    if not verdict_path.is_absolute():
        verdict_path = root / verdict_path
    try:
        verdict = json.loads(verdict_path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        return False, [f"corpus verdict unreadable: {exc}"]
    if verdict.get("pass") is not True:
        reasons.append("corpus verdict is not green")
    pin_path = root / "tool/corpus-expected.json"
    try:
        pin = json.loads(pin_path.read_text(encoding="utf-8"))
        entries = pin["files"]
    except (OSError, UnicodeDecodeError, json.JSONDecodeError, KeyError, TypeError) as exc:
        return False, [f"corpus pin unreadable: {exc}"]
    by_digest = {str(item["sha256"]): item for item in entries}
    results = verdict.get("results")
    if not isinstance(results, dict) or set(results) != set(by_digest):
        return False, ["corpus verdict results do not cover all pinned SHA-256 digests"]
    for digest, outcome in results.items():
        if not isinstance(outcome, dict) or outcome.get("pass") is not True:
            reasons.append(f"{digest[:12]} verdict result not green")
            continue
        checks = outcome.get("checks")
        if not isinstance(checks, dict) or any(checks.get(k) is not True for k in BROWSING_CHECKS):
            reasons.append(f"{digest[:12]} missing real browsing checks")
        if digest in DEEP_PASS_SHAS and checks.get("deep_pass_first_middle_last") is not True:
            reasons.append(f"{digest[:12]} deep browsing pass missing")
    receipt_dirs = (
        receipts_dir / "per-file",
        verdict_path.parent / "per-file",
        verdict_path.parent / "corpus-receipts",
        verdict_path.parent,
        receipts_dir,
    )
    for digest, entry in by_digest.items():
        per_file = next((d / f"{digest}.json" for d in receipt_dirs if (d / f"{digest}.json").is_file()), None)
        if per_file is None:
            reasons.append(f"{digest[:12]} missing per-file driver receipt")
            continue
        try:
            record = json.loads(per_file.read_text(encoding="utf-8"))
        except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
            reasons.append(f"{digest[:12]} per-file receipt unreadable: {exc}")
            continue
        if not isinstance(record, dict):
            reasons.append(f"{digest[:12]} per-file receipt is not an object")
            continue
        evaluated = evaluate_record(
            record, entry, None, DEEP_PASS_SHAS.get(digest)
        )
        if not evaluated["pass"]:
            reasons.append(f"{digest[:12]} per-file receipt fails: {','.join(evaluated['failures'])}")
    return not reasons, reasons[:12]


def verify_ac(mapping_path: Path, root: Path, receipts_dir: Path | None,
              driver_wiring: Path | None) -> dict[str, object]:
    failures: list[str] = []
    try:
        mapping = json.loads(mapping_path.read_text(encoding="utf-8"))
        cases = mapping["cases"] if isinstance(mapping, dict) else mapping
    except (OSError, UnicodeDecodeError, json.JSONDecodeError, KeyError, TypeError) as exc:
        return {"pass": False, "failures": [f"acceptance-flows.json unreadable: {exc}"]}
    if not isinstance(cases, list):
        return {"pass": False, "failures": ["acceptance-flows.json cases must be a list"]}
    by_ac = {
        str(item["ac"]): item
        for item in cases
        if isinstance(item, dict) and "ac" in item
    }
    # D306 preserves AUD-13: mechanical ACs stay manual until Stage 7 executes
    # real flows; each must name its gate script explicitly.
    ungated_mechanical = sorted(
        ac for ac in MECHANICAL_ACS if not by_ac.get(ac, {}).get("gate")
    )
    missing_mechanical = sorted(ac for ac in MECHANICAL_ACS if ac not in by_ac)
    if ungated_mechanical:
        failures.append(f"mechanical ACs without a declared gate (D306): {ungated_mechanical}")
    if missing_mechanical:
        failures.append(f"missing mechanical AC mappings (D306): {missing_mechanical}")
    real_stage7, stage7_reasons = stage7_receipts_green(receipts_dir, root)
    non_manual = sorted(ac for ac in MECHANICAL_ACS if by_ac.get(ac, {}).get("kind") != "manual")
    if not real_stage7 and non_manual:
        failures.append(
            f"D306: mechanical ACs must stay manual until real Stage 7 receipts exist: {non_manual}"
        )
    if real_stage7 and non_manual:
        decisions = (root / "spec/decisions.md").read_text(encoding="utf-8")
        if not re.search(r"D30[16].*(?:converted|conversion executed)", decisions, re.I):
            failures.append(
                "D306: D301 conversion requires a recorded decision after real Stage 7 receipts"
            )

    sweep = root / "tool/sweep.sh"
    sweep_text = sweep.read_text(encoding="utf-8") if sweep.is_file() else ""
    wired_scripts = {
        name for name in REQUIRED_SWEEP_SCRIPTS if name in sweep_text
    }
    if driver_wiring is not None:
        try:
            payload = json.loads(driver_wiring.read_text(encoding="utf-8"))
        except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
            failures.append(f"driver wiring unreadable: {exc}")
            payload = {}
        names = payload.get("wired_scripts", []) if isinstance(payload, dict) else []
        wired_scripts.update(str(name) for name in names)
    for script in REQUIRED_SWEEP_SCRIPTS:
        if script not in sweep_text and script not in wired_scripts:
            failures.append(f"sweep/driver wiring missing: {script}")
    no_copy_wired = "no_copy_gate.py" in sweep_text or "no_copy_gate.py" in wired_scripts
    no_media_wired = "no_media_gate.py" in sweep_text or "no_media_gate.py" in wired_scripts
    grants_wired = "grants_gate.py" in sweep_text or "grants_gate.py" in wired_scripts
    receipts_wired = "gate-receipts.py" in sweep_text or "gate-receipts.py" in wired_scripts
    corpus_wired = "corpus_gate.py" in sweep_text or "corpus_gate.py" in wired_scripts
    if not (no_copy_wired and no_media_wired):
        failures.append("AC-400: no-copy and no-media gates not wired")
    if not (grants_wired and receipts_wired and corpus_wired):
        failures.append("AC-401: grants, receipt, and corpus gates not wired")

    spec_path = root / "spec/spec.md"
    spec_sha = sha256_bytes(spec_path.read_bytes()) if spec_path.is_file() else None
    receipt_checks: dict[str, object] = {}
    if receipts_dir is not None:
        for ac, (filename, kind, swarm) in RECEIPT_FILES.items():
            path = receipts_dir / filename
            if not path.is_file():
                receipt_checks[ac] = {"pass": False, "errors": [f"missing {filename}"]}
                failures.append(f"{ac}: missing receipt {filename}")
                continue
            result = check_receipt(path, expected_kind=kind, expected_swarm=swarm)
            receipt_checks[ac] = result
            if not result["pass"]:
                failures.append(f"{ac}: invalid receipt {filename}: {result['errors']}")
            else:
                payload = json.loads(path.read_text(encoding="utf-8"))
                if spec_sha and payload["spec_sha256"] != spec_sha:
                    failures.append(f"{ac}: receipt spec_sha256 is stale")
    return {
        "tool": TOOL_VERSION,
        "mechanical_ac_count": len(MECHANICAL_ACS),
        "ungated_mechanical": ungated_mechanical,
        "non_manual_mechanical": non_manual,
        "real_stage7_receipts": real_stage7,
        "stage7_receipt_reasons": stage7_reasons,
        "spec_sha256": spec_sha,
        "sweep_wired": {
            "no_copy": no_copy_wired, "no_media": no_media_wired,
            "grants": grants_wired, "receipts": receipts_wired, "corpus": corpus_wired,
        },
        "receipt_checks": receipt_checks,
        "pass": not failures,
        "failures": failures,
    }


def emit_receipt(kind: str, out_path: Path, spec_sha256: str, session_id: str,
                 claim: str, source: str, result: str, **extra: object) -> dict[str, object]:
    receipt: dict[str, object] = {
        "tool": TOOL_VERSION,
        "kind": kind,
        "verdict": "PASS",
        "spec_revision": FROZEN_REVISION,
        "spec_sha256": spec_sha256,
        "session_id": session_id,
        "timestamp": "2026-12-26T00:00:00",
        "evidence": [{"claim": claim, "source": source, "result": result}],
    }
    receipt.update(extra)
    errors = validate_receipt(receipt)
    if errors:
        raise ValueError(f"emitted receipt invalid: {errors}")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return receipt


def selftest(root: Path) -> int:
    checks: dict[str, bool] = {}
    spec_sha = sha256_bytes((root / "spec/spec.md").read_bytes())
    with tempfile.TemporaryDirectory(prefix="locus_receipts_") as tmp:
        base = Path(tmp)
        cold = emit_receipt(
            "cold-review", base / "cold.json", spec_sha, "selftest-session",
            "cold review closed", "spec/spec.md", "READY TO FREEZE",
            passes=4, findings=[], verdict_reason="READY TO FREEZE",
        )
        checks["valid_cold_receipt"] = not validate_receipt(cold, "cold-review")
        audit = emit_receipt(
            "audit", base / "audit.json", spec_sha, "selftest-session",
            "static scan clean", "flutter analyze", "0 issues",
            swarm="security", findings=[], fixes=[], recheck_command="bash tool/sweep.sh",
        )
        checks["valid_security_audit"] = not validate_receipt(audit, "audit", "security")
        checks["audit_swarm_mismatch"] = bool(validate_receipt(audit, "audit", "correctness"))
        corpus = emit_receipt(
            "corpus", base / "corpus.json", spec_sha, "selftest-session",
            "39 corpus files pass", "tool/corpus_gate.py", "PASS",
            corpus_sha256="1" * 64, pin_sha256="2" * 64, file_count=39,
            timeout_s=120, max_pss_mb=512, avd_ram_mib=768,
            verdict_json="build/corpus-gate-verdict.json", results={"3" * 64: {"pass": True}},
        )
        checks["valid_corpus_receipt"] = not validate_receipt(corpus, "corpus")
        bad = dict(corpus)
        bad["max_pss_mb"] = 513
        checks["fail_on_pss_cap_drift"] = bool(validate_receipt(bad, "corpus"))
        bad = dict(cold)
        bad["evidence"] = []
        checks["fail_on_missing_evidence"] = bool(validate_receipt(bad, "cold-review"))

        mapping = base / "acceptance-flows.json"
        cases = [
            {
                "ac": f"AC-{n}",
                "kind": "manual",
                "reason": "mechanical gate",
                **({"gate": "tool/sweep.sh"} if n >= 382 else {}),
            }
            for n in range(1, 402)
        ]
        mapping.write_text(json.dumps({"cases": cases}), encoding="utf-8")
        wiring = base / "driver-wiring.json"
        wiring.write_text(json.dumps({"wired_scripts": list(REQUIRED_SWEEP_SCRIPTS)}), encoding="utf-8")
        receipts = base / "receipts"
        receipts.mkdir()
        (receipts / "cold-review.receipt.json").write_text(json.dumps(cold), encoding="utf-8")
        (receipts / "correctness-audit.receipt.json").write_text(
            json.dumps(emit_receipt(
                "audit", base / "ca.json", spec_sha, "selftest-session",
                "unit tests", "flutter test", "PASS", swarm="correctness",
                findings=[], fixes=[], recheck_command="bash tool/sweep.sh",
            )), encoding="utf-8",
        )
        (receipts / "security-audit.receipt.json").write_text(json.dumps(audit), encoding="utf-8")
        (receipts / "corpus.receipt.json").write_text(json.dumps(corpus), encoding="utf-8")
        checks["pass_on_compliant_ac_mapping"] = verify_ac(
            mapping, root, receipts, wiring
        )["pass"]
        cases[-1].pop("gate")  # AC-401 loses its declared gate
        mapping.write_text(json.dumps({"cases": cases}), encoding="utf-8")
        checks["fail_on_ungated_mechanical_ac"] = not verify_ac(
            mapping, root, receipts, wiring
        )["pass"]
        cases[-1]["gate"] = "tool/sweep.sh"
        cases[381]["kind"] = "flow"  # AC-382 converted before Stage 7 receipts
        mapping.write_text(json.dumps({"cases": cases}), encoding="utf-8")
        checks["fail_on_premature_d306_conversion"] = not verify_ac(
            mapping, root, receipts, wiring
        )["pass"]

        # Mechanically generated Stage 7-shaped receipts for D306 enforcement tests only.
        from corpus_gate import DEEP_PASS_SHAS, passing_record

        pin = json.loads((root / "tool/corpus-expected.json").read_text(encoding="utf-8"))
        stage7_dir = base / "stage7"
        per_file = stage7_dir / "per-file"
        shots = stage7_dir / "shots"
        per_file.mkdir(parents=True)
        shots.mkdir()
        deep_categories = iter(("light_novel", "manga", "pdf"))
        results: dict[str, dict[str, object]] = {}
        for seed, entry in enumerate(pin["files"], start=1):
            digest = str(entry["sha256"])
            category = DEEP_PASS_SHAS.get(digest)
            suffix = Path(str(entry["name"])).suffix.lower()
            if category is None and suffix in (".epub", ".cbz", ".pdf"):
                try:
                    category = next(deep_categories)
                except StopIteration:
                    category = None
            record = passing_record(entry, shots, seed, category)
            (per_file / f"{digest}.json").write_text(json.dumps(record), encoding="utf-8")
            results[digest] = {
                "name": entry["name"],
                "pass": True,
                "checks": {k: True for k in BROWSING_CHECKS}
                | ({"deep_pass_first_middle_last": True} if category else {}),
            }
        verdict_path = stage7_dir / "corpus-gate-verdict.json"
        verdict_path.write_text(
            json.dumps({
                "tool": "corpus-gate/1",
                "corpus_sha256": "a" * 64,
                "pin_sha256": "b" * 64,
                "pass": True,
                "results": results,
            }),
            encoding="utf-8",
        )
        stage7_corpus = dict(corpus)
        stage7_corpus["corpus_sha256"] = "a" * 64
        stage7_corpus["pin_sha256"] = "b" * 64
        stage7_corpus["results"] = results
        stage7_corpus["verdict_json"] = str(verdict_path)
        stage7_corpus["evidence"] = [{
            "claim": "39 corpus files browsed",
            "source": "tool/run_corpus_device.py",
            "result": "PASS",
        }]
        stage7_receipts = stage7_dir / "receipts"
        stage7_receipts.mkdir()
        (stage7_receipts / "corpus.receipt.json").write_text(
            json.dumps(stage7_corpus), encoding="utf-8"
        )
        checks["real_stage7_receipts_recognized"] = stage7_receipts_green(
            stage7_receipts, root
        )[0]
        (per_file / f"{pin['files'][0]['sha256']}.json").unlink()
        checks["fail_on_missing_per_file_receipt"] = not stage7_receipts_green(
            stage7_receipts, root
        )[0]
        checks["fail_on_conversion_without_recorded_decision"] = not verify_ac(
            mapping, root, stage7_receipts, wiring
        )["pass"]
    ok = all(checks.values())
    print(json.dumps({"tool": TOOL_VERSION, "selftest": ok, "checks": checks}, indent=2, sort_keys=True))
    return 0 if ok else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=["check", "verify-ac", "emit", "schema", "selftest"])
    parser.add_argument("path", nargs="?", default=None, help="receipt path or emit output path")
    parser.add_argument("--kind", choices=["cold-review", "audit", "corpus"], default=None)
    parser.add_argument("--swarm", choices=["correctness", "security"], default=None)
    parser.add_argument("--allow-fail", action="store_true", help="validate schema only")
    parser.add_argument(
        "--root", type=Path, default=Path(__file__).resolve().parent.parent,
        help="repository root",
    )
    parser.add_argument(
        "--mapping", type=Path, default=None,
        help="acceptance-flows.json path (default: <root>/spec/acceptance-flows.json)",
    )
    parser.add_argument("--receipts", type=Path, default=None, help="directory of green gate receipts")
    parser.add_argument("--driver-wiring", type=Path, default=None, help="Stage 7 driver wiring JSON")
    parser.add_argument("--spec-sha256", default=None, help="SHA-256 of frozen spec/spec.md")
    parser.add_argument("--session-id", default="gate-receipts", help="reviewer/session identifier")
    parser.add_argument("--claim", default="claim", help="evidence claim for emit")
    parser.add_argument("--source", default="command", help="evidence source for emit")
    parser.add_argument("--result", default="PASS", help="evidence result for emit")
    parser.add_argument("--out", type=Path, default=Path("build/gate-receipts-verdict.json"))
    args = parser.parse_args()
    root = args.root.resolve()
    if args.command == "selftest":
        return selftest(root)
    if args.command == "schema":
        print(json.dumps({
            "tool": TOOL_VERSION,
            "kinds": ["cold-review", "audit", "corpus"],
            "common_required": list(COMMON_REQUIRED),
            "cold_review_required": ["passes", "findings", "verdict_reason"],
            "audit_required": ["swarm", "findings", "fixes", "recheck_command"],
            "corpus_required": [
                "corpus_sha256", "pin_sha256", "file_count", "timeout_s",
                "max_pss_mb", "avd_ram_mib", "verdict_json", "results",
            ],
            "mechanical_acs": sorted(MECHANICAL_ACS),
        }, indent=2, sort_keys=True))
        return 0
    if args.command == "check":
        if args.path is None:
            print("ERROR: check requires a receipt path", file=sys.stderr)
            return 2
        result = check_receipt(Path(args.path), args.kind, args.swarm, args.allow_fail)
        print(json.dumps(result, indent=2, sort_keys=True))
        return 0 if result["pass"] else 1
    if args.command == "emit":
        if args.path is None:
            print("ERROR: emit requires an output path", file=sys.stderr)
            return 2
        if args.kind is None:
            print("ERROR: emit requires --kind", file=sys.stderr)
            return 2
        spec_sha = args.spec_sha256 or sha256_bytes((root / "spec/spec.md").read_bytes())
        extra: dict[str, object] = {}
        if args.kind == "cold-review":
            extra.update(passes=1, findings=[], verdict_reason="READY TO FREEZE")
        elif args.kind == "audit":
            extra.update(swarm=args.swarm or "correctness", findings=[], fixes=[],
                         recheck_command="bash tool/sweep.sh")
        else:
            extra.update(
                corpus_sha256="0" * 64, pin_sha256="0" * 64, file_count=39,
                timeout_s=120, max_pss_mb=512, avd_ram_mib=768,
                verdict_json="build/corpus-gate-verdict.json", results={},
            )
        try:
            emit_receipt(
                args.kind, Path(args.path), spec_sha, args.session_id,
                args.claim, args.source, args.result, **extra,
            )
        except ValueError as exc:
            print(f"ERROR: {exc}", file=sys.stderr)
            return 1
        return 0
    mapping = args.mapping or (root / "spec/acceptance-flows.json")
    verdict = verify_ac(mapping, root, args.receipts, args.driver_wiring)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(verdict, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(verdict, indent=2, sort_keys=True))
    return 0 if verdict["pass"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
