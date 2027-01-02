# Stage 6/7/9 Release Candidate Evidence (v1.5.3)

Artifact: `locus-reader-1.5.3.apk` (41851567 bytes, compressed native libraries under D399)
Version: `1.5.3` (versionCode 16, package `dev.smolfiddle.locusreader`)
Signing: release keystore outside repo at `~/.locus-signing/locus-release.jks` with backup in `~/Desktop/LocusReader-Signing-Backup/`. Keystore SHA-256 `e3e052aa8ad63027aaa1445b77704a4200a0f5dcd4d2943eaa9ae3d31fa0d865`. Supplied via `LOCUS_KEYSTORE`, `LOCUS_STORE_PASSWORD`, `LOCUS_KEY_ALIAS`, and `LOCUS_KEY_PASSWORD`. No signing material is tracked in git.

| Check | Receipt |
|---|---|
| APK SHA-256 | `fbcce9ef05a873bd93080a81065435728be74008d2ee6f5d159a4ee20e89f4c5` |
| Signature | `apksigner verify --verbose --min-sdk-version 23 --print-certs`: v1 JAR true, v2 true, v3 true, 1 signer |
| Page alignment | `zipalign -c -P 16 -v 4` from Android build-tools 36.1.0: Verification successful; native libraries compressed via `useLegacyPackaging = true` (D399) |
| Signer cert SHA-256 | `90de1cc335be5b16d8e47852b4abcfe017d79b7076684ec0250997ee5b7a8fea`, D314 pinned identity |
| Permissions | No `INTERNET` permission. Declares `android.permission.MANAGE_EXTERNAL_STORAGE` plus `dev.smolfiddle.locusreader.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` |
| Signing gate | `EXPECTED_VERSION=1.5.3 EXPECTED_CODE=16 bash tool/verify-release-signing.sh` PASS all checks (AC-177..AC-181, AC-49, DC-11, versionName, versionCode) |
| Local sweep | `bash tool/sweep.sh` PASS 14 gates, 160 Flutter tests, 49 JVM unit tests, 0 analyzer issues, 0 secret findings |
| AC coverage | `ac-runner.py coverage spec` PASS 1131 of 1131 |
| Spec gates | `verify-spec-outputs.sh spec` PASS, `spec-logical.py validate --spec-dir spec` PASS, `spec-diff.py spec` ruleset-2 delegate PASS |
| Contract | `spec/spec.md` FROZEN revision 51, ruleset 2, D1 to D400, 0 OPEN, 1131 ACs, spec SHA-256 `a7c6c3cf3a0951ea7b8855a9c8123a3b6aef4bf14b90afe96ced158453099936`, ruleset-2 contract hash `a38fb8a8d6613b41bf0c53560b5e42d6b0e16431ec7c6807428d46eef74d6b19` |
| Ruleset-2 migration | `spec/ruleset2-migration.json` migrates legacy revision 50 contract `be03e012bfac6462c6439843e63ce71fcc754c696716a39be8ff7fa627224121` under D400 with per-decision claim mapping, legacy contract digest `b3a033fc67618ed01280f822c4227913e6ef460de2a4e0df5c35cf564c9316c8`, migrated revision 51 |
| Emulator receipts | Not rerun against this build. v1.5.3 is a contract-metadata and version bump release over v1.5.2. Historical v1.5.2 emulator receipts remain in `release/v1.5.2/evidence/emulator` |
| Device flows | Not rerun against this build. D400 records this open loop |
| Corpus gate | Not rerun against this build. v1.2.0 evidence retains its partial 30 of 39 receipts. D400 records this open loop |
| Phone acceptance | Pending on the Oracle Tecno Spark 30C |

Historical artifacts: v1.0.0 APK `3f02e43b...`, v1.0.1 APK `862279a2...`, v1.1.0 APK `93784cac...` signed with retired certificate `e0b2b8bb...`. v1.2.0 APK `5f4c7e8c...`, v1.3.0 APK `16aa9f3f...`, v1.4.0 APK `df500d2b...`, v1.4.1 APK `e15029bc...`, v1.4.2 APK `0786e9bc...`, v1.4.3 APK `7184dafd...`, v1.4.4 APK `f89ca88f...`, v1.4.5 APK `33e8f4cf...`, v1.5.0 APK `2b4a98d7...`, v1.5.1 APK `c92d33ab...`, and v1.5.2 APK `f9563613...` signed with the current D314 certificate. Installing v1.5.3 updates v1.5.2 in place and keeps v1.4.4 alongside it because the application ID changed in v1.4.5.

Public release at https://github.com/smolfiddle/LocusReader/releases/tag/v1.5.3 under D400. Direct phone acceptance remains the final human gate.
