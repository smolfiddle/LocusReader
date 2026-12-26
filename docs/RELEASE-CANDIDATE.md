# Stage 6/7 Release Candidate Evidence

Artifact: `build/app/outputs/flutter-apk/app-release.apk` (77.6 MB)
Version: `1.0.0` (versionCode 2, package `dev.jjjarder.locusreader`)
Signing: locally generated self-signed candidate key kept outside the repo at `/tmp/opencode/locus-release.jks` (keystore SHA-256 `83e702829fedc84d98108eb953b28a7ac07a1f9732420d1cd1b334d608bbcd14`). Supplied via `LOCUS_KEYSTORE`, `LOCUS_STORE_PASSWORD`, `LOCUS_KEY_ALIAS`, and `LOCUS_KEY_PASSWORD`. No signing material is tracked in git.

| Check | Receipt |
|---|---|
| APK SHA-256 | `3f02e43b6904987461363bc6d85e089a4c9dd45176f562c55e91bd75bcb7e4c0` |
| Signature | `apksigner verify` PASS, APK Signature Scheme v2, 1 signer |
| Signer cert DN | `CN=Locus Reader Local Candidate, OU=Development, O=jjjarder` |
| Signer cert SHA-256 | `e0b2b8bb51604ca4b973d756f7ba6142c803dd71ea5301987139b6366205d65d` |
| Permissions | `aapt dump permissions` shows no `android.permission.INTERNET`, only AndroidX `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` |
| Notices asset parity | `unzip -p <apk> assets/THIRD_PARTY_NOTICES.md` SHA-256 `e32611b5652550cd4c6d05251820e5d07636c9e5b6cd0f598aaa8c1ea9e82a20` matches `docs/THIRD_PARTY_NOTICES.md` |
| Minification | `isMinifyEnabled=false` on this low-memory host. R8 exceeded 900 seconds and was killed cleanly without OOM |
| Full local sweep | `bash tool/sweep.sh` PASS, 7 gates, 49 Flutter plus 18 JVM tests, 0 analyzer issues, 0 secret hits |
| Device acceptance | `ac-runner.py run spec` PASS, 8 of 8 flows, 168 manual declarations, 0 waived, 176 ACs mapped on Medium_Phone_API_36.1 at 768 MiB |
| Renderer smoke on device | TXT, CBZ, EPUB, and PDF fixtures opened via ACTION_OPEN_DOCUMENT and rendered in place with numbered `uitap.py shot` receipts |
| Final spotlessness | 86 findings across 5 diagnostic lenses closed in `spec/final-diagnosis.md`, numbered shots 18 to 20 |

Published at https://github.com/smolfiddle/LocusReader/releases/tag/v1.0.0 with tag v1.0.0 on green CI. Downloaded APK SHA-256 matches SHA256SUMS. Stage 9 human acceptance of the 168 manual ACs remains the final quality gate.
