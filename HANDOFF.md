# HANDOFF — v1.3 file manager and EPUB scroll fixes verified locally (unreleased)

Lane: `brownfield-extension` · Risk tier: `Full`
Contract: `spec/spec.md` FROZEN revision 35, D1–D321, 0 OPEN, 696 single-claim ACs
Contract hash: `0f170bc4efa0b498c65f265e7523e94e1eb413fa4f7b8f6849a6145f601bca8e`
Baseline: v1.2.0 release commit `b3d09e1` (FROZEN rev 34, 576 ACs; APK SHA-256 `5f4c7e8c1e45ea8624c7104a052c7798203666a6d3240edf739c873126177574`)
Review ledger: `spec/review-findings-v13.md` (cold pass, two verification loops, NO BLOCKERS OR MAJORS)

## State
- v1.3 spec frozen after cold review and two disposition loops. New decisions D316 (All Files Access + SAF fallback, direct read-only Tier 1), D317 (single Browse files entry and in-place Platinum file manager), D318 (EPUB main-thread events, trailing-slash base href, null-safe style JS, no initial zero-fraction report), D319 (abstract confirmed), D320 (v1.3 gate/test maintenance), D321 (freeze closure).
- Picker now has one `Browse files` action (semantics `Browse files and folders`). In-place file manager: Locations (Internal storage, mounted removable volumes, Added folders, Add folder, Allow file access), folder view with tappable breadcrumb, folders-first natural sorting, dotfile omission, compact rows, disabled P0 handling with `Settings → Format handlers`, informational image rows, `Open as image folder`, and no file-management actions. Settings area 1 adds All files access status + Manage file access while keeping Grant folder access and pinned grants.
- Android: `MANAGE_EXTERNAL_STORAGE` declared; `storageAccessStatus`, `requestStorageAccess`, `browserLocations` added; `browserChildren` accepts direct directory handles and fixes SAF child enumeration to use the current document id; `open` accepts `formatHint: image_folder`; `cover` accepts direct handles; `TierSelector` opens direct files via `MODE_READ_ONLY` Tier 1; `ImageFolderRenderer` supports direct file URIs; metadata export redacts direct absolute paths; direct rows store `authority=local`, null `provider_root`, internal `file:` last_uri.
- EPUB reader fixed: `EpubPlatformView.emitEpubEvent` posts to main thread; base href has trailing slash; theme/typography JS guards null root and reapplies on page finish; initial zero-fraction scroll report removed so fine CFI restore persists.
- Gates updated under D320: `no_copy_gate.py` rejects direct PFD opens without MODE_READ_ONLY and write modes; `grants_gate.py` requires `MANAGE_EXTERNAL_STORAGE`. Corpus driver navigation adapted to the single-entry picker.
- Verification: `bash tool/sweep.sh` PASS 14 gates (94 Flutter tests, 40 JVM unit tests, 0 analyzer issues, 0 secret findings); spec verifiers PASS; `ac-runner.py coverage spec` PASS 696/696; API 36 emulator receipts for direct/SAF browsing, Settings, image folder, Tearmoon scroll and restore in `docs/V13-VERIFICATION.md` and `docs/verification/v13/`.
- Documentation synced: README, ARCHITECTURE, PRIVACY, FORMATS, feature READMEs, V13-INTERFACES, ADR 0004, V13-VERIFICATION, evidence notes.
- No commit, push, tag, version bump, signing, or public release for v1.3 yet (D46/D69).

## Open loops
- 39-file real browsing corpus gate not rerun to green on v1.3 (partial 30/39 receipts from v1.2 remain in `../release/v1.2.0/evidence/corpus/`).
- 8 mapped ac-runner device flows not rerun on v1.3; three flow selector lists updated for the new picker.
- Physical Tecno Spark 30C acceptance of v1.3, including OEM All files access grant flow, pending.
- Release instruction, version bump, signed release APK, and GitHub release for v1.3 pending.
- Live Tier 3 streaming provider tests and human acceptance signature remain open.
