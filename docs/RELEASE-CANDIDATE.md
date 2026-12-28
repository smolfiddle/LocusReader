# Stage 6/7/9 Release Candidate Evidence (v1.4.0)

Artifact: `locus-reader-1.4.0.apk` (78745143 bytes)
Version: `1.4.0` (versionCode 7, package `dev.jjjarder.locusreader`)
Signing: release keystore outside repo at `~/.locus-signing/locus-release.jks` with backup in `~/Desktop/LocusReader-Signing-Backup/`. Keystore SHA-256 `e3e052aa8ad63027aaa1445b77704a4200a0f5dcd4d2943eaa9ae3d31fa0d865`. Supplied via `LOCUS_KEYSTORE`, `LOCUS_STORE_PASSWORD`, `LOCUS_KEY_ALIAS`, and `LOCUS_KEY_PASSWORD`. No signing material is tracked in git.

| Check | Receipt |
|---|---|
| APK SHA-256 | `df500d2bcdc80f5abdea2bbb4d563f1480ab4da6b1d91110a5ff4886fcc6f4c3` |
| Signature | `apksigner verify --verbose --min-sdk-version 23 --print-certs`: v1 JAR true, v2 true, v3 true, 1 signer |
| Signer cert SHA-256 | `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`, D314 pinned identity |
| Permissions | No `INTERNET` permission. Declares `android.permission.MANAGE_EXTERNAL_STORAGE` for direct read-only browsing plus the Flutter dynamic receiver permission |
| Signing gate | `EXPECTED_VERSION=1.4.0 EXPECTED_CODE=7 bash tool/verify-release-signing.sh` PASS all checks (AC-177..AC-181, AC-49, DC-11, versionName, versionCode) |
| Local sweep | `bash tool/sweep.sh` PASS 14 gates, 109 Flutter tests, 42 JVM unit tests, 0 analyzer issues, 0 secret findings |
| AC coverage | `ac-runner.py coverage spec` PASS 926 of 926 (918 manual declarations, 8 flow cases) |
| Spec gates | `verify-spec-outputs.sh spec --strict-new-ac` PASS, `spec-diff.py spec --snapshot spec/freeze-snapshot.json` PASS |
| Contract | `spec/spec.md` FROZEN revision 38, D1 to D353, 0 OPEN, 926 ACs |
| Cold review | `spec/review-findings-v14.md` READY TO FREEZE, no blockers or majors |
| Device flows | Not rerun against this build. D353 records this open loop |
| Corpus gate | Not rerun against this build. v1.2.0 evidence retains its partial 30 of 39 receipts. D353 records this open loop |
| Emulator receipts | No v1.4 emulator receipts. Two constrained attempts were aborted (host OOM, then low-memory single-core AVD system not-responding dialog). Automated Flutter and JVM receipts plus the Android build are the evidence |
| Phone acceptance | The Oracle will install this release on the Tecno Spark 30C with gh. Acceptance remains open under D353 |

Historical artifacts: v1.0.0 APK `3f02e43b...`, v1.0.1 APK `862279a2...`, v1.1.0 APK `93784cac...` signed with retired certificate `e0b2b8bb...`. v1.2.0 APK `5f4c7e8c...` and v1.3.0 APK `16aa9f3f...` signed with the current D314 certificate. Installing v1.4.0 over v1.3.0 works in place. Installing over v1.1.0 still requires uninstalling v1.1.0 first because of the v1.2 signing identity change.

Public release at https://github.com/smolfiddle/LocusReader/releases/tag/v1.4.0 under D353. Direct device testing on the Tecno Spark 30C and human acceptance of the manually declared ACs remain the final quality gates.
