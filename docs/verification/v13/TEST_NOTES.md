# Locus Reader v1.3 verification notes

Build under test: debug APK `build/app/outputs/flutter-apk/app-debug.apk` from the v1.3.0 release build (FROZEN rev 36, D1-D322, 698 ACs).

## Automated gates

- `bash tool/sweep.sh`: PASS (14 gates), 94 Flutter tests, 40 JVM unit tests, zero analyzer issues, zero secret findings. Raw log in `sweep.txt`.
- `verify-spec-outputs.sh spec --strict-new-ac`: PASS.
- `spec-diff.py spec --snapshot spec/freeze-snapshot.json`: PASS.
- `ac-runner.py coverage spec`: PASS (698 ACs accounted). Raw output in `spec-verification.txt`.

## API 36 emulator receipts (`Medium_Phone_API_36.1`, 768 MiB AVD)

- Picker home shows a single `Browse files` entry (TalkBack `Browse files and folders`) and no Browse folders button or pinned-folder top row.
- Locations without All Files Access shows `File access is off`, `Allow file access`, `Added folders`, `Add folder`, and the prior pinned SAF folder.
- `Allow file access` opened `com.android.settings/.spa.SpaActivity` with title `Allow access to manage all files` for Locus Reader. After granting via `adb shell appops set dev.jjjarder.locusreader MANAGE_EXTERNAL_STORAGE allow` and returning, the lifecycle refresh showed `Internal storage` and `SDCARD` roots plus `Added folders`.
- Direct browsing Internal storage showed folders only in direct listing, then LocusCorpus showed `Tearmoon.epub EPUB · 16.0 MB`.
- Opening `Tearmoon.epub` directly recorded `last_uri=file:///storage/emulated/0/LocusCorpus/Tearmoon.epub`, `authority=local`, null `provider_root`, and scrolled across chapter boundaries (progress 0.3409 to 0.3565, CFI c29 to c31). Book stylesheet applied (indented paragraphs, italic lines).
- Fine-CFI restore: closed and reopened direct Tearmoon row from Recent; locator stayed `epubcfi(/6/64[chapter21xhtml]!/2[c31:f00930])`; see `tearmoon-restore.txt`.
- Direct image folder: `LocusPics` with two PNGs classified as `Image folder`; `Open as image folder` opened the Reader at `Page 1` with row `format=image_folder`, `authority=local`.
- SAF added folder: opening `Pinned folder` then subfolder `Sub` listed `nested.txt`, confirming child enumeration uses the current document id.
- Settings area 1 showed `All files access On`, `Manage file access`, `Grant folder access`, and the added folder with Unpin. `Manage file access` opened the system all-files-access screen.
- Logcat showed no WebView console errors (`TypeError`, refused stylesheet) after the v1.3 fixes.
- Release signing gate PASS for versionName 1.3.0, versionCode 6, pinned D314 certificate, v1/v2/v3 schemes, no INTERNET permission, notices parity.

## Open gaps

- Release build, signing, version bump, push, tag, and GitHub release for v1.3 are not yet authorized.
- Full 39-file corpus gate not rerun on this build.
- 8 ac-runner device flows not rerun on this build.
- Phone acceptance on the Tecno Spark 30C remains pending.
