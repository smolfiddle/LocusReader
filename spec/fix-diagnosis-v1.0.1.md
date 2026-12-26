# Stage 8 Diagnosis: Tecno Spark 30C Parse Error (v1.0.1)

Lane: brownfield-fix. Baseline: FROZEN revision 19, D1 to D164, 176 ACs, `main` at `0c313a8`, published tag `v1.0.0`.

## User-observed symptom

Installing `locus-reader-1.0.0.apk` on a Tecno Spark 30C fails with "There was a problem parsing the package".

## Device and artifact facts (commands and receipts)

| Check | Command | Receipt |
|---|---|---|
| Device OS, SoC, ABI | Web research: `https://www.tecno.com/phones/tech-specs/techspecs/spark-30c`, `https://www.gsmarena.com/tecno_spark_30c-13310.php`, `https://www.deviceinfo.app/devices/tecno/spark-30c` | Android 14 (API 34), MediaTek Helio G81, arm64-v8a |
| APK minSdk / targetSdk | `aapt dump badging release/v1.0.0/locus-reader-1.0.0.apk` | `sdkVersion:'30'`, `targetSdkVersion:'36'` (compatible with API 34) |
| APK ABIs | `aapt dump badging ... \| grep native-code` | `arm64-v8a`, `armeabi-v7a`, `x86_64` |
| APK integrity | `sha256sum release/v1.0.0/locus-reader-1.0.0.apk /tmp/opencode/dl2/locus-reader-1.0.0.apk` | 77,550,708 bytes, SHA-256 `3f02e43b6904987461363bc6d85e089a4c9dd45176f562c55e91bd75bcb7e4c0`, matches published `SHA256SUMS` |
| ZIP alignment | Python `zipfile` plus local-header `struct.unpack('<IHHHHHIIIHH', ...)` over `classes.dex`, `resources.arsc`, all `.so` | `classes.dex` and `resources.arsc` 4-byte aligned; all uncompressed `.so` 4096-byte aligned; zero misaligned entries |
| Signature schemes | `apksigner verify --verbose release/v1.0.0/locus-reader-1.0.0.apk` | v1 false, v2 true, v3 false, v3.1 false, v4 false |
| JAR certificate entries | `unzip -l release/v1.0.0/locus-reader-1.0.0.apk \| grep 'META-INF/LOCUS'` | None (`META-INF/LOCUS.SF` and `META-INF/LOCUS.RSA` absent) |

## Root cause hypothesis and competing cause

The release APK is signed with APK Signature Scheme v2 only. Android 7.0 and later accept v2 at the platform level, but some OEM package installers and file managers inspect `META-INF/*.SF` and `META-INF/*.RSA` JAR certificates before handing the APK to the platform installer, and report the generic "There was a problem parsing the package" error when those entries are absent. Concrete published cases:

- AOSP App signing guidance recommends signing with v1, v2, and v3 for maximum compatibility (`https://source.android.com/docs/security/features/apksigning`).
- `ddertmo/sonora` PR #7 (2026-12-15): "There was a problem parsing the package" from a system/file-manager installer on a v2-only APK, resolved by enabling v1+v2 signing (`https://github.com/ddertmo/sonora/pull/7`).
- `AperturePrism/AperturePrism-AI-Review` issue #199 and PR #200 (2026-12-15): OEM installer on Huawei P50 Pocket / HarmonyOS 4.2 rejected a v2-only APK ("the installation package does not contain any certificate"), resolved by re-signing with v1+v2+v3 (`https://github.com/AperturePrism/AperturePrism-AI-Review/pull/200`).

This is a hypothesis until the v1.0.1 APK is installed on the reported Tecno Spark 30C. A second independent cause of the exact same message is a truncated or corrupted download. Stage 9 therefore carries two human gates: download size and SHA-256 verification, and on-device install of v1.0.1 on the Tecno Spark 30C.

## Reproduced fix experiment

Command:

```
cd /tmp/opencode && cp /home/jjjarder/Desktop/PROJECTS/SMOLFIDDLE/WeebReader/release/v1.0.0/locus-reader-1.0.0.apk v1v2v3-test.apk
apksigner sign --ks "$LOCUS_KEYSTORE" --ks-pass "pass:$LOCUS_STORE_PASSWORD" --ks-key-alias "$LOCUS_KEY_ALIAS" \
  --key-pass "pass:$LOCUS_KEY_PASSWORD" --v1-signing-enabled true --v2-signing-enabled true \
  --v3-signing-enabled true --min-sdk-version 23 v1v2v3-test.apk
apksigner verify --verbose --min-sdk-version 23 --print-certs v1v2v3-test.apk
unzip -l v1v2v3-test.apk | grep -E 'META-INF/[^/]+\.(RSA|SF)|META-INF/MANIFEST.MF'
```

Receipt: v1 scheme true, v2 scheme true, v3 scheme true, signer certificate SHA-256 unchanged `e0b2b8bb51604ca4b973d756f7ba6142c803dd71ea5301987139b6366205d65d`, and `META-INF/MANIFEST.MF` plus alias-derived `<ALIAS>.SF` and `<ALIAS>.RSA` (`LOCUS.SF` and `LOCUS.RSA` in this manual experiment; AGP 8.11 emits `CERT.SF` and `CERT.RSA` in the v1.0.1 release APK, D169).

## Pinned acceptance baseline

- `bash tool/sweep.sh`: PASS 7 gates, 49 Flutter tests plus 18 JVM tests
- `ac-runner.py coverage spec`: PASS 176 of 176
- `ac-runner.py run spec`: PASS 8 of 8 flows on `Medium_Phone_API_36.1` against released v1.0.0 APK
- 168 manual declarations unchanged
- No `INTERNET` permission, notices SHA-256 unchanged

## Gate-check-ready findings

| id | class | author | gate | evidence | decision |
|---|---|---|---|---|---|
| F1 | Packaging omission | stage-8-diagnosis | release signing verification | `apksigner verify --verbose` v1 false and no `META-INF/*.RSA` on v1.0.0 | fix |
| F2 | Harness hazard (download integrity) | stage-8-diagnosis | checksum re-verify by download | published `SHA256SUMS` and downloaded asset hash equality; user-side size/SHA-256 check required in v1.0.1 notes | defer (external hazard, user-side check documented) |
| F3 | Security axis (key continuity) | stage-8-diagnosis | certificate fingerprint comparison | signer SHA-256 unchanged after re-sign experiment | fix |
