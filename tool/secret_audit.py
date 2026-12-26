#!/usr/bin/env python3
"""D31 / AC-102: fail-closed audit for signing material and embedded secrets.

Scans tracked (plus untracked, non-ignored) repository files using the standard
library only. Prints every finding and exits 1 on any hit, 0 when clean.
"""

import argparse
import math
import os
import re
import subprocess
import sys
from pathlib import Path

EXCLUDED_BASENAMES = frozenset({"license", "pubspec.lock", ".gitignore"})
# D222/T-01: the corpus pin file contains only relative names, sizes, and SHA-256 hex.
TOKEN_EXEMPT_FILES = frozenset({"tool/corpus-expected.json"})
SIGNING_SUFFIXES = (".jks", ".keystore")
SIGNING_BASENAMES = frozenset({"key.properties"})
SKIP_DIRS = frozenset({
    ".git", ".dart_tool", ".gradle", ".idea", ".uitap", ".webtap",
    "build",
})

# D31: private key PEM headers and hardcoded signing password assignments must not exist.
PRIVATE_KEY_RE = re.compile(r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----")
SIGNING_PASSWORD_RE = re.compile(
    r"^\s*(?:storePassword|keyPassword)\s*=\s*(.+?)\s*$", re.IGNORECASE
)
# SEC-V1-02: inline CLI signing flags can carry a literal password in prose or scripts.
INLINE_SIGNING_PASS_RE = re.compile(
    r"(?:--(?:ks-pass|key-pass)|-(?:storepass|keypass))\s+(?:\"?pass:)?([^\s\"']+)",
    re.IGNORECASE,
)
# Build scripts may read signing secrets from the environment (D46);
# only such references are exempt, never literal or untraceable values.
ENV_VAR_RE = re.compile(r"\bval\s+(\w+)\s*(?::[^=]+)?=\s*System\.getenv\s*\(")
ENV_GETENV_RE = re.compile(r"\bSystem\.getenv\s*\(")
SHELL_ENV_REF_RE = re.compile(r"\$\{?[A-Za-z_][A-Za-z0-9_]*\}?")
# Long base64/URL-safe blobs: hex digests cap at 4.0 bits/char, so the
# entropy floor excludes golden SHA-256 checksums (D52) while catching keys.
TOKEN_RE = re.compile(r"[A-Za-z0-9+/=_-]{40,}")
PATH_LIKE_RE = re.compile(r"(?:[a-z0-9_.-]+/){2,}|\.[A-Za-z0-9]{1,8}$")
MIN_TOKEN_LENGTH = 40
MIN_TOKEN_ENTROPY = 4.5
MAX_FILE_BYTES = 4 * 1024 * 1024
MAX_PRINTED_FINDINGS = 50


def shannon_entropy(value):
    size = len(value)
    if size == 0:
        return 0.0
    counts = {}
    for char in value:
        counts[char] = counts.get(char, 0) + 1
    return -sum((count / size) * math.log2(count / size) for count in counts.values())


def is_excluded(rel):
    return rel.name.lower() in EXCLUDED_BASENAMES


def walk_fallback(root):
    result = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for filename in filenames:
            full = Path(dirpath) / filename
            rel = full.relative_to(root)
            if not is_excluded(rel):
                result.append(rel.as_posix())
    return result


def candidate_files(root):
    """Tracked files plus untracked non-ignored files (commit candidates)."""
    try:
        proc = subprocess.run(
            ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
            cwd=root,
            capture_output=True,
            check=True,
        )
    except (OSError, subprocess.CalledProcessError):
        return sorted(walk_fallback(root)), "filesystem walk (git unavailable)"
    paths = sorted({
        os.fsdecode(raw)
        for raw in proc.stdout.split(b"\0")
        if raw
    })
    return paths, "git ls-files"


def audit_file(root, rel):
    findings = []
    name = Path(rel).name.lower()
    if name.endswith(SIGNING_SUFFIXES) or name in SIGNING_BASENAMES:
        findings.append((rel, 0, "signing material filename", name))

    path = root / rel
    try:
        if not path.is_file():
            return findings
        data = path.read_bytes()
    except OSError:
        return findings
    if len(data) > MAX_FILE_BYTES or b"\0" in data:
        return findings
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError:
        return findings

    env_vars = set(ENV_VAR_RE.findall(text))
    for lineno, line in enumerate(text.splitlines(), 1):
        if PRIVATE_KEY_RE.search(line):
            findings.append((rel, lineno, "private key header", "PEM header"))
        password = SIGNING_PASSWORD_RE.match(line)
        if password:
            value = password.group(1).strip()
            if not (ENV_GETENV_RE.search(value) or SHELL_ENV_REF_RE.search(value) or value in env_vars):
                findings.append((rel, lineno, "signing password assignment", line.strip()[:80]))
        for inline_pass in INLINE_SIGNING_PASS_RE.finditer(line):
            value = inline_pass.group(1).strip()
            if not (ENV_GETENV_RE.search(value) or SHELL_ENV_REF_RE.search(value) or value in env_vars):
                findings.append((rel, lineno, "inline signing password", line.strip()[:80]))
        if rel not in TOKEN_EXEMPT_FILES:
            for match in TOKEN_RE.finditer(line):
                token = match.group(0).strip("=-_\"' ,")
                if PATH_LIKE_RE.search(token):
                    continue
                if len(token) >= MIN_TOKEN_LENGTH and shannon_entropy(token) >= MIN_TOKEN_ENTROPY:
                    preview = token[:12] + "..." + token[-4:]
                    findings.append((rel, lineno, "high-entropy long token", preview))
    return findings


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--root",
        type=Path,
        default=Path(__file__).resolve().parent.parent,
        help="repository root to audit (default: parent of tool/)",
    )
    args = parser.parse_args(argv)
    root = args.root.resolve()
    if not root.is_dir():
        print(f"ERROR: not a directory: {root}", file=sys.stderr)
        return 2

    paths, source = candidate_files(root)
    candidates = [p for p in paths if not is_excluded(Path(p))]
    findings = []
    for rel in candidates:
        findings.extend(audit_file(root, rel))

    print(f"secret-audit: {len(candidates)} file(s) scanned via {source}")
    if not findings:
        print("PASS: no signing material, private keys, or high-entropy tokens found")
        return 0

    print(f"FAIL: {len(findings)} finding(s)")
    for rel, lineno, reason, detail in findings[:MAX_PRINTED_FINDINGS]:
        location = f"{rel}:{lineno}" if lineno else rel
        print(f"  {location}: {reason} ({detail})")
    if len(findings) > MAX_PRINTED_FINDINGS:
        print(f"  ... {len(findings) - MAX_PRINTED_FINDINGS} more finding(s) suppressed")
    return 1


if __name__ == "__main__":
    sys.exit(main())
