# Stage 6 Release Candidate Evidence (non-normative)

Artifact: `build/app/outputs/flutter-apk/app-release.apk` (77.6 MB)
Built at: local Stage 6 package gate; no public release (D46/D69)
Signing: locally generated self-signed candidate key kept outside the repo at
`/tmp/opencode/locus-release.jks` (SHA-256 of keystore:
`01b7c76838bbd21afbbae2ff5ff9936393e5a1584d5e1d8b58c1b3f6cf9dc6da`), supplied
via `LOCUS_KEYSTORE` / `LOCUS_STORE_PASSWORD` / `LOCUS_KEY_ALIAS` /
`LOCUS_KEY_PASSWORD`; no signing material is tracked in git (SEC-02).

| Check | Receipt |
|---|---|
| APK SHA-256 | `090a5fc2970f9cca82bfe3a26607b9dc9f596b319a3b9f5d361bbf59a3b27ae7` |
| Signature | `apksigner verify` PASS (APK Signature Scheme v2, 1 signer) |
| Signer cert DN | `CN=Locus Reader Local Candidate, OU=Development, O=jjjarder` |
| Signer cert SHA-256 | `a823ad31e0fa5d0af6b2f76b669ed666f8ef480d42e812034164926f216cc775` |
| Permissions | `aapt dump permissions`: no `android.permission.INTERNET` (D27/AC-49); only AndroidX `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` |
| Notices asset parity | `unzip -p <apk> assets/THIRD_PARTY_NOTICES.md` SHA-256 `4da00bc589cb0aa95632c9fb32a6cb30e1489602bdc565a22eca146ee6f4d532` == `docs/THIRD_PARTY_NOTICES.md` (AC-53/AC-111) |
| Package / minSdk | `dev.jjjarder.locusreader`, minSdk 30 (D16/DC-1) |
| Minification | `isMinifyEnabled=false` on this low-memory host; R8 exceeded 900 s and was killed cleanly (no OOM). Recorded open loop for Stage 9 signing/optimization. |
| Full local sweep | `bash tool/sweep.sh` PASS (7 gates) at commit `9743495` |

No push, tag, or public release has been performed. Stage 9 remains a human
acceptance gate.
