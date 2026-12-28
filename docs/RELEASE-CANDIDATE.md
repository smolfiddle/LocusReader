# Stage 6/7/9 Release Candidate Evidence (v1.3.0)

Artifact: `locus-reader-1.3.0.apk` (78777609 bytes, 78.8 MB)
Version: `1.3.0` (versionCode 6, package `dev.jjjarder.locusreader`)
Signing: same release candidate key introduced for v1.2.0 under D314, kept outside the repo at `~/.locus-signing/locus-release.jks` with a backup in `~/Desktop/LocusReader-Signing-Backup/`. Keystore SHA-256 `e3e052aa8ad63027aaa1445b77704a4200a0f5dcd4d2943eaa9ae3d31fa0d865`. Supplied via `LOCUS_KEYSTORE`, `LOCUS_STORE_PASSWORD`, `LOCUS_KEY_ALIAS`, and `LOCUS_KEY_PASSWORD`. No signing material is tracked in git.

| Check | Receipt |
|---|---|
| APK SHA-256 | `16aa9f3f768fdaa289edd45afa6c45f306d25fb2bc0a6ba8e0b043c8a9f2bbf2` |
| Signature | `apksigner verify --verbose --min-sdk-version 23 --print-certs`: v1 JAR true, v2 true, v3 true, 1 signer |
| Signer cert SHA-256 | `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`, D314 pinned identity |
| Permissions | No `INTERNET` permission. Declares `android.permission.MANAGE_EXTERNAL_STORAGE` for direct read-only storage browsing plus the Flutter dynamic receiver permission |
| Signing gate | `EXPECTED_VERSION=1.3.0 EXPECTED_CODE=6 bash tool/verify-release-signing.sh` PASS all checks (AC-177..AC-181, AC-49, DC-11, versionName, versionCode) |
| Local sweep | `bash tool/sweep.sh` PASS 14 gates, 94 Flutter tests, 40 JVM unit tests, 0 analyzer issues, 0 secret findings |
| AC coverage | `ac-runner.py coverage spec` PASS 698 of 698 (690 manual declarations, 8 flow cases) |
| Spec gates | `verify-spec-outputs.sh spec --strict-new-ac` PASS, `spec-diff.py spec --snapshot spec/freeze-snapshot.json` PASS |
| Device flows | Not rerun against this build. Three flow selector lists updated for the single-entry picker. D322 records this open loop |
| Corpus gate | Not rerun against this build. v1.2.0 evidence retains its partial 30 of 39 receipts. D322 records this open loop |
| Emulator receipts | Direct and SAF file browsing, All files access screen, Tearmoon EPUB scroll and restore, direct image folder, Settings status in `docs/V13-VERIFICATION.md` |
| Contract | `spec/spec.md` FROZEN revision 36, D1 to D322, 0 OPEN, 698 ACs |

Historical artifacts: `v1.0.0` APK `3f02e43b...`, `v1.0.1` APK `862279a2...`, `v1.1.0` APK `93784cac...` signed with retired certificate `e0b2b8bb...`. `v1.2.0` APK `5f4c7e8c...` signed with the current D314 certificate.

Public release at https://github.com/smolfiddle/LocusReader/releases/tag/v1.3.0 (D322). Installing over v1.2.0 works in place. Installing over v1.1.0 still requires uninstalling v1.1.0 first because of the v1.2 signing identity change. Direct device testing on the Tecno Spark 30C and human acceptance of the manually declared ACs remain the final quality gates.
