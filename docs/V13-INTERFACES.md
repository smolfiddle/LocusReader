# v1.3 Frozen File Manager and Reader Interfaces (D316-D318)

Frozen normative schema mirror of `spec/spec.md` §3.16 and §5.1. v1.1 and v1.2 rows remain active except where §3.16 supersedes them: `browserChildren` returns the `{children: [...]}` envelope; `epubEvent` freezes the six-event set below; and internal read-only `file:` handles for direct storage supersede the blanket no-`file://` clause in `docs/V11-INTERFACES.md` while never being displayed or handed to another app. (D316) (D318) (D320)

| Channel / surface | Method or payload | Contract | Decision |
|---|---|---|---|
| `MethodChannel("locus/bridge")` | `storageAccessStatus` | No args. Returns `{supported: bool, granted: bool}`. On Android 11+ `granted` is `Environment.isExternalStorageManager()`. | (D316) |
| `MethodChannel("locus/bridge")` | `requestStorageAccess` | No args. Launches the Android all-files-access settings screen for `package:dev.smolfiddle.locusreader` and returns `{requested: bool}`. Dart re-checks status on app resume. | (D316) |
| `MethodChannel("locus/bridge")` | `browserLocations` | No args. Returns `{locations: [{kind: direct|folder, uri, label, removable: bool}]}` with all four keys always present; `direct` roots are Internal storage and mounted removable volumes when All Files Access is granted; `folder` roots are pinned SAF tree grants with `removable` false. Raw paths never appear in `label`. | (D316) (D317) |
| `MethodChannel("locus/bridge")` | `browserChildren` | Args `{uri}`. Returns `{children: [{uri, name, mime, size, isDir, enabled, format?}]}`. Accepts a `content://` tree document URI, enumerating children of `DocumentsContract.getDocumentId(uri)`, or a `file://` directory handle when All Files Access is granted. Dotfiles are omitted from all listings. | (D316) (D317) |
| `MethodChannel("locus/bridge")` | `open` | Adds optional `formatHint` (`"image_folder"` for a direct directory). Accepts `content://` URIs under existing SAF rules and internal `file://` file or directory handles openable at Tier 1 with an `"r"`-only `ParcelFileDescriptor`. Result schema unchanged. | (D316) |
| `MethodChannel("locus/bridge")` | `cover` | Accepts `file://` book URIs and direct image-folder directory handles in addition to `content://` URIs; decode remains bounded in memory with no disk cache. | (D316) |
| `MethodChannel("locus/bridge")` | `pinTree`, `unpinTree`, `takeTreeGrant`, `browserRoots` | Schemas unchanged. Pins remain metadata-only in `library.db` and appear as `Added folders` in `browserLocations`. | (D316) (D317) |
| `MethodChannel("locus/epubView/<id>")` | `epubEvent` | Native-to-Dart event set `{scroll, centerTap, spineEnd, pageFinished, chapterLink, internalLink}` dispatched on the Android main thread before `MethodChannel.invokeMethod`, including calls originating on the JavaBridge thread; asset and external-link failures stay local LogBuffer codes. | (D318) |
| `EpubPlatformView` document | `<base href>` | The sanitized document base href is the chapter directory with a trailing slash; relative head stylesheet links resolve through `VirtualAssetResolver`. Theme and typography JS guards a null document root and reapplies after page finish. | (D318) |

## No-copy and privacy invariants

`"r"`-only descriptors, `SeekableSource`-only parsers, no book bytes outside memory or `session.db`, no `INTERNET` permission, metadata-only `library.db`, redacted diagnostic log, and no filesystem path in UI, error, or log output.


> v1.4 note: `Added folders` was renamed `Pinned folders`, and the v1.4 reading mode, pinned folder, app version, and EPUB view mode methods and `pinned_folders` v4 schema are frozen in [V14-INTERFACES.md](V14-INTERFACES.md). (D334) (D343) (D344)
