# Stage 6/7/9 Release Candidate Evidence (v1.4.1)

Artifact: `locus-reader-1.4.1.apk` (78745161 bytes)
Version: `1.4.1` (versionCode 8, package `dev.jjjarder.locusreader`)
Signing: release keystore outside repo at `~/.locus-signing/locus-release.jks` with backup in `~/Desktop/LocusReader-Signing-Backup/`. Keystore SHA-256 `e3e052aa8ad63027aaa1445b77704a4200a0f5dcd4d2943eaa9ae3d31fa0d865`. Supplied via `LOCUS_KEYSTORE`, `LOCUS_STORE_PASSWORD`, `LOCUS_KEY_ALIAS`, and `LOCUS_KEY_PASSWORD`. No signing material is tracked in git.

| Check | Receipt |
|---|---|
| APK SHA-256 | `e15029bcec96027ea9befc80ec621049569ade77c89beb90393aa18e24cc7ec7` |
| Signature | `apksigner verify --verbose --min-sdk-version 23 --print-certs`: v1 JAR true, v2 true, v3 true, 1 signer |
| Signer cert SHA-256 | `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`, D314 pinned identity |
| Permissions | No `INTERNET` permission. Declares `android.permission.MANAGE_EXTERNAL_STORAGE` plus the Flutter dynamic receiver permission |
| Signing gate | `EXPECTED_VERSION=1.4.1 EXPECTED_CODE=8 bash tool/verify-release-signing.sh` PASS all checks (AC-177..AC-181, AC-49, DC-11, versionName, versionCode) |
| Local sweep | `bash tool/sweep.sh` PASS 14 gates, 111 Flutter tests, 42 JVM unit tests, 0 analyzer issues, 0 secret findings |
| AC coverage | `ac-runner.py coverage spec` PASS 928 of 928 (920 manual declarations, 8 flow cases) |
| Spec gates | `verify-spec-outputs.sh spec --strict-new-ac` PASS, `spec-diff.py spec --snapshot spec/freeze-snapshot.json` PASS |
| Contract | `spec/spec.md` FROZEN revision 39, D1 to D354, 0 OPEN, 928 ACs |
| Emulator receipts | API 36 emulator flow checks and defect fixes recorded in evidence/emulator and docs/V14-VERIFICATION.md |
| Device flows | Not rerun against this build. D354 records this open loop |
| Corpus gate | Not rerun against this build. v1.2.0 evidence retains its partial 30 of 39 receipts. D354 records this open loop |
| Phone acceptance | Pending on the Oracle Tecno Spark 30C, to be installed with gh under D354 |

Historical artifacts: v1.0.0 APK `3f02e43b...`, v1.0.1 APK `862279a2...`, v1.1.0 APK `93784cac...` signed with retired certificate `e0b2b8bb...`. v1.2.0 APK `5f4c7e8c...`, v1.3.0 APK `16aa9f3f...`, and v1.4.0 APK `df500d2b...` signed with the current D314 certificate. Installing v1.4.1 over v1.4.0 works in place.

Public release at https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.1 under D354. Direct phone acceptance remains the final human gate.
