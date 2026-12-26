# Stage 6/7/9 Release Candidate Evidence (v1.1.0)

Artifact: `locus-reader-1.1.0.apk` (78.2 MB)
Version: `1.1.0` (versionCode 4, package `dev.jjjarder.locusreader`)
Signing: locally generated self-signed candidate key kept outside the repo at `/tmp/opencode/locus-release.jks` (keystore SHA-256 `83e702829fedc84d98108eb953b28a7ac07a1f9732420d1cd1b334d608bbcd14`). Supplied via `LOCUS_KEYSTORE`, `LOCUS_STORE_PASSWORD`, `LOCUS_KEY_ALIAS`, and `LOCUS_KEY_PASSWORD`. No signing material is tracked in git.

| Check | Receipt |
|---|---|
| APK SHA-256 | `93784cac00849fd623adbb21829e7bd587d8a6d3f369e16a7f7af758530faf8f` |
| Signature | `apksigner verify --verbose --min-sdk-version 23 --print-certs`: v1 JAR true, v2 true, v3 true, 1 signer, `META-INF/CERT.SF` and `CERT.RSA` present |
| Signer cert SHA-256 | `e0b2b8bb51604ca4b973d756f7ba6142c803dd71ea5301987139b6366205d65d`, unchanged from v1.0.0 and v1.0.1 |
| Permissions | No `INTERNET` permission in main, debug, or profile manifests. `aapt dump permissions` lists only `dev.jjjarder.locusreader.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` |
| Signing gate | `EXPECTED_VERSION=1.1.0 EXPECTED_CODE=4 bash tool/verify-release-signing.sh` PASS all checks (AC-177..AC-181, AC-49, DC-11, versionName, versionCode) |
| Local sweep | `bash tool/sweep.sh` PASS 14 gates, 72 Flutter plus 26 JVM tests, 0 analyzer issues, 0 secret findings |
| AC coverage | `ac-runner.py coverage spec` PASS 401 of 401 (8 flows, 393 manual) |
| Device driver | `ac-runner.py run spec` PASS 8 of 8 flows on `Medium_Phone_API_36.1` against the v1.1.0 release candidate |
| Corpus gate | `tool/corpus_gate.py` PASS 39 of 39 files under explicit `LOCUS_CORPUS_ROOT`, 0 failures, 120 s timeout, 512 MB PSS cap, unchanged source hashes |
| Contract | `spec/spec.md` FROZEN revision 30, D1 to D227, 401 ACs, 0 OPEN |

Historical artifacts: `v1.0.0` APK `3f02e43b...`, `v1.0.1` APK `862279a2...`, both with the same signer certificate.

Public release at https://github.com/smolfiddle/LocusReader/releases/tag/v1.1.0 (D228). Human acceptance of the 393 manually declared v1.1 ACs remains the final quality gate.
