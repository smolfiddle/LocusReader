# ADR 0001 — No-copy architecture

Status: Accepted (frozen spec rev 18, D1–D163)

## Context

On Android 11+ (min API 30, D16), a document from a file manager arrives as a
`content://` URI rather than a path. Resolving it to a filesystem path, handing
off a `file://` URI, or proxying through a third-party reader is unsupported or
blocked. (D2) (NG-6) Readers that copy the source into an internal library
folder create persistent duplicates; this artifact's defining success criterion
is source byte integrity and zero persistent duplicates. (D23) (D2)

## Decision

Locus Reader is a viewer, not a library: no import, auto-scan, accumulating
library folder, or cover grid on launch. (D1) (D10) Every source is opened
read-only with `ContentResolver.openFileDescriptor(uri, "r")` and no code path
uses a write mode. (D32) Book bytes are never written outside a disposable
`session.db` in `cacheDir`; prefs, local diagnostic logs, and SQLite sidecars
are explicitly permitted by the no-copy guarantee. (D2) (D3) (D55)

Permanent state lives in a separate metadata-only `library.db` excluded from
Android Auto Backup. (D3) (D7) (D28) Book identity is full-content SHA-256,
with a `session_uuid` placeholder backfilled on stream completion and atomic
merge of duplicate rows and annotations. (D21) (D13) (D67) (D75) Three
independent cleanup triggers remove `session.db`. (D11) (D66)

## Consequences

- Positive: the source file's SHA-256 and size stay unchanged on every open;
  a leaked or backed-up `library.db` reveals reading metadata, never book
  bytes. (AC-2) (AC-92) (AC-51) (AC-52)
- Positive: content-hash identity keeps progress, bookmarks, highlights, and
  notes across moves, renames, and re-picks. (D7) (D21) (D34)
- Trade-off: backfill, duplicate-row merging, external-edit re-keying, and
  re-pick disambiguation add transactional complexity to `library.db`.
  (D75) (D79) (D85) (D88) (D90)
- Trade-off: non-seekable sources require a bounded temporary cache in
  `cacheDir` and can block on far-page jumps, in exchange for never creating a
  persistent duplicate. (D6) (D9) (D12) (D35) (D77)
- Trade-off: no DRM decryption, cloud content sync, or library chrome.
  (D10) (NG-4) (NG-5)

Implementation and contract details: [ARCHITECTURE.md](../ARCHITECTURE.md);
retention and user controls: [PRIVACY.md](../PRIVACY.md).
