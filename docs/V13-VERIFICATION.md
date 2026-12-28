# v1.3 Verification Summary

Date: 2026-12-28. Contract: FROZEN revision 36, D1–D322, 0 OPEN, 698 ACs
(`spec/spec.md` SHA-256
`516ca2d6c37ae1ff58298b05731fc158e288cb3c5099b2318e42ff5eac0d85b5`).
Baseline: v1.2.0 release commit `b3d09e1`, revision 34, 576 ACs. Release:
v1.3.0 under D322. (D316–D322)

## Automated receipts

| Gate | Command | Result |
|---|---|---|
| Full sweep | `bash tool/sweep.sh` | PASS 14 gates (94 Flutter tests, 40 JVM unit tests, zero analyzer issues, zero secret findings) |
| Spec structure | `verify-spec-outputs.sh spec --strict-new-ac` | PASS (321 decisions D1..D321, 0 OPEN, 744 normative statements traced, status FROZEN) |
| Spec snapshot diff | `spec-diff.py spec --snapshot spec/freeze-snapshot.json` | PASS (0 failures, 0 warnings) |
| AC coverage | `ac-runner.py coverage spec` | PASS (698 ACs accounted) |
| Gate selftests | `no_copy_gate.py --selftest`, `grants_gate.py --selftest` | PASS, including read-only direct PFD allowance and write-mode rejection |
| Release signing | `EXPECTED_VERSION=1.3.0 EXPECTED_CODE=6 bash tool/verify-release-signing.sh` | PASS: v1/v2/v3 schemes, pinned cert, versionName 1.3.0, versionCode 6, no INTERNET, notices parity. APK SHA-256 `16aa9f3f768fdaa289edd45afa6c45f306d25fb2bc0a6ba8e0b043c8a9f2bbf2` |

Raw sweep log and spec outputs are in
[docs/verification/v13/](../docs/verification/v13/).

## Emulator receipts (API 36, 768 MiB AVD)

| Scenario | Observed |
|---|---|
| Single picker entry | Home shows `Browse files` (semantics `Browse files and folders`); no Browse folders or pinned-folder top row |
| Locations without All Files Access | Shows File access is off, `Allow file access`, `Added folders`, `Add folder`, and the prior pinned SAF folder |
| System access screen | `Allow file access` opens `com.android.settings/.spa.SpaActivity` titled `Allow access to manage all files` for Locus Reader |
| Resume refresh | Granting `MANAGE_EXTERNAL_STORAGE` and returning refreshes Locations to Internal storage, SDCARD, and Added folders |
| Direct folder listing | Internal storage lists folders; LocusCorpus lists `Tearmoon.epub EPUB · 16.0 MB` |
| Direct EPUB scroll | Tearmoon opened with `last_uri=file:///storage/emulated/0/LocusCorpus/Tearmoon.epub`, `authority=local`, null `provider_root`; progress advanced 0.3409 → 0.3565 across chapters 29 → 31 with book CSS visible |
| Fine-CFI restore | Close and reopen kept locator `epubcfi(/6/64[chapter21xhtml]!/2[c31:f00930])` (see `tearmoon-restore.txt`) |
| Direct image folder | LocusPics classified as Image folder; Open as image folder rendered Page 1 with `format=image_folder` |
| SAF subfolder navigation | Pinned folder → Sub listed `nested.txt`, confirming current-document-id child enumeration |
| Settings area 1 | Shows `All files access On`, `Manage file access`, `Grant folder access`, added folder row, and Unpin; `Manage file access` opens the system screen |
| Logcat | No WebView console TypeError or refused stylesheet after fixes |

Test notes and raw rows: [docs/verification/v13/TEST_NOTES.md](../docs/verification/v13/TEST_NOTES.md) and [tearmoon-restore.txt](../docs/verification/v13/tearmoon-restore.txt).

## Not yet verified

- Full 39-file corpus gate on this build (the corpus driver was adapted to the
  single-entry picker, but no full run was executed).
- The 8 mapped ac-runner device flows on this build; three flow selector lists
  were updated for the new picker.
- Physical Tecno Spark 30C acceptance remains the next human gate. Release was
  authorized under D322 with corpus rerun, device flows, and phone acceptance
  recorded as open loops. (D46) (D69) (D322)
