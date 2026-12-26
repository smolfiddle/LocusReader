# Stage 6/7 Release Candidate Evidence (non-normative)

Artifact: `build/app/outputs/flutter-apk/app-release.apk` (77.6 MB)
Built at: local Stage 6/7 package gate; no public release (D46/D69)
Signing: locally generated self-signed candidate key kept outside the repo at
`/tmp/opencode/locus-release.jks` (SHA-256 of keystore:
`83e702829fedc84d98108eb953b28a7ac07a1f9732420d1cd1b334d608bbcd14`), supplied
via `LOCUS_KEYSTORE` / `LOCUS_STORE_PASSWORD` / `LOCUS_KEY_ALIAS` /
`LOCUS_KEY_PASSWORD`; no signing material is tracked in git (SEC-02).

| Check | Receipt |
|---|---|
| APK SHA-256 | `c529c6430d1fe3a64fcf5f809c03bb37ee627bc036a3f16788d4481c0ada413a` |
| Signature | `apksigner verify` PASS (APK Signature Scheme v2, 1 signer) |
| Signer cert DN | `CN=Locus Reader Local Candidate, OU=Development, O=jjjarder` |
| Signer cert SHA-256 | `e0b2b8bb51604ca4b973d756f7ba6142c803dd71ea5301987139b6366205d65d` |
| Permissions | `aapt dump permissions`: no `android.permission.INTERNET` (D27/AC-49); only AndroidX `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` |
| Notices asset parity (Stage 6 candidate) | `unzip -p <apk> assets/THIRD_PARTY_NOTICES.md` SHA-256 `e32611b5652550cd4c6d05251820e5d07636c9e5b6cd0f598aaa8c1ea9e82a20` == then-current `docs/THIRD_PARTY_NOTICES.md` (AC-53/AC-111); parity pending harness update of `android/app/src/main/assets/THIRD_PARTY_NOTICES.md` for `libmodpdfium.so` |
| Package / minSdk | `dev.jjjarder.locusreader`, minSdk 30 (D16/DC-1) |
| Minification | `isMinifyEnabled=false` on this low-memory host; R8 minification exceeded 900 s. Recorded open loop for Stage 9 optimization. |
| Full local sweep | `bash tool/sweep.sh` PASS (7 gates) |
| Device acceptance | `ac-runner.py run spec` PASS (8/8 flows, 168 manual declarations, 0 waived, 176 ACs mapped) on `Medium_Phone_API_36.1` (768 MiB AVD) |
| Final spotlessness (D163) | 86 findings across 5 diagnostic lenses closed; TalkBack page-turn actions, single bevels, unified type scale, AA state contrast, dialog tokenization, dead-code/doc cleanup; `ac-runner.py run` PASS 8/8; shots 18–20 |
| Stage 8 polish (D160–D162) | generous spacing, airier 16sp/1.55 serif, aligned chrome and single bevels; `ac-runner.py run` PASS 8/8; numbered shots 15–17 |
| UI extension | Platinum-first nostalgic restyle: dark default, light + sepia toggleable, 4 AA-safe accent swatches; numbered `uitap.py shot` receipts 18-spotless-picker, 19-spotless-settings, 20-spotless-reader (plus series 09–17) |
| Renderer smoke on device | TXT, CBZ, EPUB, PDF fixtures opened via `ACTION_OPEN_DOCUMENT` and rendered in place; numbered `uitap.py shot` receipts `01-reader-txt`, `04-reader-cbz`, `06-reader-epub`, `08-reader-pdf` |
| Device fixes | three device-only defects fixed (D99); canonical process prose in [BUILD-TIME.md#stage-39-summary](BUILD-TIME.md#stage-39-summary) |

No push, tag, or public release has been performed. Stage 9 remains a human
acceptance gate.
