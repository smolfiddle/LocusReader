# Stage 6/7/9 Release Candidate Evidence (v1.2.0)

Artifact: `locus-reader-1.2.0.apk` (78761136 bytes, 78.8 MB)
Version: `1.2.0` (versionCode 5, package `dev.jjjarder.locusreader`)
Signing: new self-signed release candidate key kept outside the repo at `~/.locus-signing/locus-release.jks` with a backup in `~/Desktop/LocusReader-Signing-Backup/`. Keystore SHA-256 `e3e052aa8ad63027aaa1445b77704a4200a0f5dcd4d2943eaa9ae3d31fa0d865`. Supplied via `LOCUS_KEYSTORE`, `LOCUS_STORE_PASSWORD`, `LOCUS_KEY_ALIAS`, and `LOCUS_KEY_PASSWORD`. No signing material is tracked in git.

| Check | Receipt |
|---|---|
| APK SHA-256 | `5f4c7e8c1e45ea8624c7104a052c7798203666a6d3240edf739c873126177574` |
| Signature | `apksigner verify --verbose --min-sdk-version 23 --print-certs`: v1 JAR true, v2 true, v3 true, 1 signer |
| Signer cert SHA-256 | `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`, new identity by D314 |
| Permissions | No `INTERNET` permission. `aapt dump permissions` lists only `dev.jjjarder.locusreader.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` |
| Signing gate | `EXPECTED_VERSION=1.2.0 EXPECTED_CODE=5 bash tool/verify-release-signing.sh` PASS all checks (AC-177..AC-181, AC-49, DC-11, versionName, versionCode) |
| Local sweep | `bash tool/sweep.sh` PASS 14 gates, 86 Flutter tests, 0 analyzer issues, 0 secret findings |
| AC coverage | `ac-runner.py coverage spec` PASS 576 of 576 |
| Device flows | Not rerun against this build. Oracle directed release for direct phone testing under D315 |
| Corpus gate | Partial. The interrupted emulator run recorded 30 of 39 receipts. Not a green 39 of 39 verdict. Oracle override D315 |
| Contract | `spec/spec.md` FROZEN revision 34, D1 to D315, 576 ACs, 0 OPEN |

Historical artifacts: `v1.0.0` APK `3f02e43b...`, `v1.0.1` APK `862279a2...`, `v1.1.0` APK `93784cac...`, all signed with the retired v1.0 to v1.1 certificate `e0b2b8bb...`.

Public release at https://github.com/smolfiddle/LocusReader/releases/tag/v1.2.0 (D313, D314, D315). Direct device testing on the Tecno Spark 30C and human acceptance of the manually declared ACs remain the final quality gates.
