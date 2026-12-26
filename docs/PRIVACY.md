# Privacy and Data Retention

The app is fully offline: the manifest declares no `INTERNET` permission, and
it stores no secrets, keys, or tokens. No diagnostics, telemetry, crash reports,
book content, or reading metadata leave the device. (D27) (D31) (D44) (NG-8)
(AC-49) (AC-50)

## What is stored

- `library.db` (app internal data dir) is permanent and metadata-only: book
  identity, last URI, folder grant, provider fields, format, title, size, mtime,
  progress, locator, last-opened time, bookmarks, highlights, and notes. No
  table or column stores book bytes. (D3) (D7) (D67) (D90) (AC-51) It is
  excluded from Android Auto Backup so reading history stays on device.
  (D28) (AC-52)
- `session.db` (`cacheDir`) holds chunked bytes of the currently open book for
  non-seekable sources only. (D3) (D6) (AC-4) The no-copy guarantee means no
  new file containing book bytes is created outside `session.db`; app
  preferences, the local diagnostic log, and SQLite sidecar files are permitted.
  (D2) (D55) (D23) (AC-1) (AC-2) (AC-3)
- Reading recent rows show title, format, and progress only; file paths are
  hidden by default. (D30) (AC-65) (AC-66) (AC-113) (AC-114)
- Theme and global accent preferences are UI settings only (enum names such as
  `dark` and `ice`); they hold no book bytes, file paths, or reading history,
  and are never transmitted. (D100) (D147) (D162)

## Session byte deletion

`session.db` is removed by three independent triggers: explicit delete on book
close (Back), a stale `session_*.db` sweep on app start after a crash or kill,
and `onTrimMemory` restricted to closed or stale sessions. An active Tier 3
session is never trimmed and is bounded by the configured cache cap specified in
[FORMATS.md#cap-limits](FORMATS.md#cap-limits). (D11) (D66) (AC-5) (AC-6)
(AC-7) (AC-8)

## User controls

Inside Settings "clear recent books": export recent metadata as JSON and clear
recent books (`library.db` rows). (D9) (D29) (D70) (AC-54) Inside "about /
privacy": the local-only diagnostic log viewer, where failures are recorded
without any network transmission. (D44) (D70) (AC-55) (AC-74)

Metadata export and clear controls never delete the source document; moving or
renaming a source leaves its metadata intact until the user clears it, and
"Re-pick file" re-links by content hash. (D34) (D21) (D29)

There is no cloud sync of book content and no DRM decryption. (D10) (NG-4)
(NG-5)

Third-party component licenses are listed in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
