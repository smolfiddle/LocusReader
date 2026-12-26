# ADR 0003 — Tier selection and caps

Status: Accepted (frozen spec rev 25, D1–D216)

## Context

SAF document providers expose different capabilities: local SD-card sources
usually provide seekable descriptors, granted trees provide re-resolvable child
documents, and cloud or pipe providers provide sequential streams. The app must
handle all three without copying sources to internal storage, without network
fetching, and with bounded cache usage. (D4) (D27) (D78)

## Decision

Tier precedence is fixed once at open: seekable descriptor without tree grant →
Tier 1 `DirectSource`; seekable child under persistent tree grant → Tier 2
`PersistentSource`; non-seekable stream → Tier 3 `ChunkResolver`. Seekability
is probed with `Os.lseek(fd, 0, SEEK_CUR)`, and every parser depends only on
`SeekableSource`. (D4) (D5) (D73) (D61) Tier 2 requires an explicit
`ACTION_OPEN_DOCUMENT_TREE` grant from Settings. (D38) (D64)

Tier 3 streams into 4 MB rows in `session.db` with a default 256 MB cap
configurable in Settings. (D6) (D9) (PT-4) At the cap, chunk writes stop with a
bounded-cache notice while reading to EOF continues solely for SHA-256 hashing,
so identity backfill always completes. (D35) (D57) A `ChunkResolver` wait for
a chunk beyond the cap aborts after 5 s; an in-cap `ChunkWriter` stall or
failure aborts after 10 s; both preserve a displayed page only if a page is
currently displayed. (D77) (D82) (D84) Head-first formats render progressively;
sequential ZIP and non-linearized PDF need a full buffer bounded by the cap.
(D12) (D56) (D78) No ranged or HTTP-range tier exists. (D78)

Untrusted archive entries are validated in a bounded worker before any
`library.db` write. (D33) (D65)

## Consequences

- Positive: Tier 1/2 support direct random access, meeting the Tier 1 latency
  budgets for large CBZ and EPUB opens. (PT-1) (PT-2) (PT-5) (D43) (D80)
- Positive: cache disk usage is bounded by a user-visible cap and identity
  hashing is decoupled from retention. (D9) (D35) (D57)
- Trade-off: on Tier 3, ZIP-based formats (CBZ, EPUB) and non-linearized PDF
  render no pages if required bytes lie beyond the cap, and far-page jumps wait
  on the background writer. (D56) (AC-21) (AC-22) (D12) (PT-6)
- Trade-off: Tier 2 depends on a user-granted tree URI and probes seekability
  per child; non-seekable child streams fall through to Tier 3. (D64) (D61)
- Trade-off: there is no fourth ranged tier for cloud providers, so progressive
  rendering is limited to head-first formats on sequential streams. (D78)

Format eligibility and cap values: [FORMATS.md](../FORMATS.md); tier mechanics
and cleanup: [ARCHITECTURE.md](../ARCHITECTURE.md).
