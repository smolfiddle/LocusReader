# Stage 6/7/9 Release Candidate Evidence (v1.5.2)

Artifact: `locus-reader-1.5.2.apk` (41851555 bytes, compressed native libraries under D399)
Version: `1.5.2` (versionCode 15, package `dev.smolfiddle.locusreader`)
Signing: release keystore outside repo at `~/.locus-signing/locus-release.jks` with backup in `~/Desktop/LocusReader-Signing-Backup/`. Keystore SHA-256 `e3e052aa8ad63027aaa1445b77704a4200a0f5dcd4d2943eaa9ae3d31fa0d865`. Supplied via `LOCUS_KEYSTORE`, `LOCUS_STORE_PASSWORD`, `LOCUS_KEY_ALIAS`, and `LOCUS_KEY_PASSWORD`. No signing material is tracked in git.

| Check | Receipt |
|---|---|
| APK SHA-256 | `f95636132073251f20cb512300f9e3d7d682ea6e0dc51356f389366632a53842` |
| Signature | `apksigner verify --verbose --min-sdk-version 23 --print-certs`: v1 JAR true, v2 true, v3 true, 1 signer |
| Page alignment | `zipalign -c -P 16 -v 4`: Verification successful; native libraries compressed via `useLegacyPackaging = true` (D399) |
| Signer cert SHA-256 | `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`, D314 pinned identity |
| Permissions | No `INTERNET` permission. Declares `android.permission.MANAGE_EXTERNAL_STORAGE` plus `dev.smolfiddle.locusreader.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` |
| Signing gate | `EXPECTED_VERSION=1.5.2 EXPECTED_CODE=15 bash tool/verify-release-signing.sh` PASS all checks (AC-177..AC-181, AC-49, DC-11, versionName, versionCode) |
| Local sweep | `bash tool/sweep.sh` PASS 14 gates, 160 Flutter tests, 49 JVM unit tests, 0 analyzer issues, 0 secret findings |
| AC coverage | `ac-runner.py coverage spec` PASS 1130 of 1130 |
| Spec gates | `verify-spec-outputs.sh spec --strict-new-ac` PASS, `spec-diff.py spec --snapshot spec/freeze-snapshot.json` PASS, `gate-check.py spec/ui-fix-findings.md` PASS |
| Contract | `spec/spec.md` FROZEN revision 50, D1 to D399, 0 OPEN, 1130 ACs, SHA-256 `be03e012bfac6462c6439843e63ce71fcc754c696716a39be8ff7fa627224121` |
| Emulator receipts | Stock Android 14 `Locus_API34_Test` installed the compressed-native-library APK cleanly and rendered native Pdfium PDF pages; API 36 `Medium_Phone_API_36.1` (1536 MB, 2 cores, swiftshader_indirect, no snapshot) installed in place over v1.5.1. v5 migration collapsed two baseline Pictures rows into one. Page 3 saved 50 percent progress and two reopens restored page 3 with one row. Dark, Sepia, and Light Horizontal backgrounds, status bar polarity, Picker back to Recently read, equal-height Grid tiles, Sort sheet bevel, zoom-reset clearance, and 2x zoom stationary center tap verified in 12 numbered screenshots with receipts in evidence/emulator |
| Device flows | Not rerun against this build. D397 records this open loop |
| Corpus gate | Not rerun against this build. v1.2.0 evidence retains its partial 30 of 39 receipts. D397 records this open loop |
| Phone acceptance | Pending on the Oracle Tecno Spark 30C |

Historical artifacts: v1.0.0 APK `3f02e43b...`, v1.0.1 APK `862279a2...`, v1.1.0 APK `93784cac...` signed with retired certificate `e0b2b8bb...`. v1.2.0 APK `5f4c7e8c...`, v1.3.0 APK `16aa9f3f...`, v1.4.0 APK `df500d2b...`, v1.4.1 APK `e15029bc...`, v1.4.2 APK `0786e9bc...`, v1.4.3 APK `7184dafd...`, v1.4.4 APK `f89ca88f...`, v1.4.5 APK `33e8f4cf...`, v1.5.0 APK `2b4a98d7...`, and v1.5.1 APK `c92d33ab...` signed with the current D314 certificate. Installing v1.5.2 updates v1.5.1 in place and keeps v1.4.4 alongside it because the application ID changed in v1.4.5.

Public release at https://github.com/smolfiddle/LocusReader/releases/tag/v1.5.2 under D397. Direct phone acceptance remains the final human gate.
