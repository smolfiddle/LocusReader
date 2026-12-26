# Stage 6/8/9 Release Candidate Evidence (v1.0.1)

Artifact: `locus-reader-1.0.1.apk` (77.6 MB)
Version: `1.0.1` (versionCode 3, package `dev.jjjarder.locusreader`)
Signing: locally generated self-signed candidate key kept outside the repo at `/tmp/opencode/locus-release.jks` (keystore SHA-256 `83e702829fedc84d98108eb953b28a7ac07a1f9732420d1cd1b334d608bbcd14`). Supplied via `LOCUS_KEYSTORE`, `LOCUS_STORE_PASSWORD`, `LOCUS_KEY_ALIAS`, and `LOCUS_KEY_PASSWORD`. No signing material or literal password is tracked in git.

| Check | Receipt |
|---|---|
| APK SHA-256 | `862279a27d9d0a2b933e9575631fa4259568df2717d5a61faf823c5ecf849b89` |
| Signature | `apksigner verify --verbose --min-sdk-version 23 --print-certs`: v1 JAR true, v2 true, v3 true, 1 signer, `META-INF/CERT.SF` and `META-INF/CERT.RSA` present |
| Signer cert SHA-256 | `e0b2b8bb51604ca4b973d756f7ba6142c803dd71ea5301987139b6366205d65d`, unchanged from v1.0.0 |
| Notice | SHA-256 `d6b5fd14f2a2db3bba7b0427cd33dec286361182841c0e1f62edf54d8de8a747`, equal in `docs/THIRD_PARTY_NOTICES.md` and APK `assets/THIRD_PARTY_NOTICES.md` |
| Permissions | No `INTERNET` permission in main, debug, or profile manifests. `aapt dump permissions` lists only `dev.jjjarder.locusreader.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` |
| Signing gate | `bash tool/verify-release-signing.sh` PASS all checks (AC-177..AC-181, AC-49, DC-11, versionName, versionCode) |
| Local sweep | `bash tool/sweep.sh` PASS 7 gates, 49 Flutter plus 18 JVM tests, 0 analyzer issues, 0 secret findings |
| AC coverage | `ac-runner.py coverage spec` PASS 181 of 181 (8 flows, 173 manual) |
| Device acceptance | `ac-runner.py run spec` PASS 8 of 8 flows on `Medium_Phone_API_36.1` against the exact v1.0.1 APK |
| Contract | `spec/spec.md` FROZEN revision 23, D1 to D170, 0 OPEN, 181 ACs |

Historical v1.0.0 artifact: `locus-reader-1.0.0.apk` SHA-256 `3f02e43b6904987461363bc6d85e089a4c9dd45176f562c55e91bd75bcb7e4c0`, v2-only signing. Both releases share signer cert `e0b2b8bb51604ca4b973d756f7ba6142c803dd71ea5301987139b6366205d65d`.

Published at `https://github.com/smolfiddle/LocusReader/releases/tag/v1.0.1` under D166/D170. Human acceptance of the 173 manually declared acceptance criteria and on-device install confirmation on the Tecno Spark 30C remain the final quality gates.
