# UI and Recents Fix Round Findings (v1.5.1 baseline)

Consolidated from 2 read-only correctness swarms and 2 read-only design swarms.
Baseline: FROZEN rev 47, D1-D391, contract hash 866e221ee381a5a69444e8bd8ed56784c5814f4be5409e10e3adaa206d1c46d8.

| id | class | author | gate | evidence | decision |
|---|---|---|---|---|---|
| REC-01 | omission | audit-recents | deterministic test | LocusPlugin.kt:1390,1427-1435,1462,1538-1552; LibraryDb.kt:47-51,70-74,103-127 | fix |
| REC-02 | omission | audit-recents | deterministic test | LibraryDb.kt:143-166,171-187,699-720; LocusPlugin.kt:1811-1826; reader_screen.dart:1535-1542 | fix |
| REC-03 | omission | audit-recents | deterministic test | picker_recent_screen.dart:899-911; app.dart:632-646; LocusPlugin.kt:1382-1387 | fix |
| REC-04 | omission | audit-recents | Stage 7 acceptance walk | LibraryDb.kt:597-620,839-842; LocusPlugin.kt:1755-1796 | defer |
| REC-05 | omission | audit-recents | deterministic test | test/fake_locus_bridge.dart:147-153; test/v14_features_test.dart:333-358 | fix |
| A-01 | labeling ux drift | audit-theme | Stage 7 screenshots | reader_screen.dart:224-230; spec/spec.md:333,1541; D369 | fix |
| A-02 | omission | audit-theme | Stage 7 screenshots | spec/spec.md:663,1541; lib/core/theme.dart:186 | fix |
| A-03 | omission | audit-theme | deterministic test | test/v143_features_test.dart:365-383 | fix |
| A-04 | labeling ux drift | audit-theme | Stage 7 screenshots | reader_screen.dart:2897 | fix |
| A-05 | omission | audit-theme | interface V12 | reader_screen.dart:2872-2882,1112-1160 | defer |
| A-06 | omission | audit-theme | interface V12 | EpubPlatformView.kt:69-80,926-939 | defer |
| A-07 | omission | audit-theme | contract | PdfiumBridge.kt, ArchiveRenderer.kt, ImageFolderRenderer.kt, TextRenderer.kt | defer |
| A-08 | omission | audit-theme | D383 | android/app/src/main/res/values-night/styles.xml | defer |
| B-01 | omission | audit-back | AC-642/AC-643 | picker_recent_screen.dart:987-991,1013-1020 | fix |
| B-02 | omission | audit-back | AC-642/AC-643 | picker_recent_screen.dart:717-751 | fix |
| B-03 | omission | audit-back | AC-338/D365 | picker_recent_screen.dart:1045-1051; app.dart:1294-1317 | fix |
| B-04 | omission | audit-back | AC-639 | picker_recent_screen.dart:1433-1446 | fix |
| B-05 | omission | audit-back | AC-643 | picker_recent_screen.dart:1900-1913,1953-1966 | fix |
| B-06 | omission | audit-back | AC-590 | picker_recent_screen.dart:753-759 | defer |
| B-07 | omission | audit-back | UI | picker_recent_screen.dart:2410-2416 | defer |
| B-08 | omission | audit-back | test gate | test/v13_file_manager_test.dart:343-355; test/v143_features_test.dart:209 | fix |
| UI-01 | omission | ui-audit | Stage 7 screenshots | picker_recent_screen.dart:1000-1042; android/app/src/main/res/values/styles.xml:15 | fix |
| UI-02 | omission | ui-audit | Stage 7 screenshots | picker_recent_screen.dart:1003-1008; chrome.dart:242,272-281 | fix |
| UI-03 | omission | ui-audit | Stage 7 screenshots | picker_recent_screen.dart:2700-2718,2776,2822-2844 | fix |
| UI-04 | omission | ui-audit | Stage 7 screenshots | picker_recent_screen.dart:2476-2495,2321-2346 | fix |
| UI-05 | labeling ux drift | ui-audit | Stage 7 screenshots | picker_recent_screen.dart:634,1900-1913,1953-1966 | fix |
| UI-06 | omission | ui-audit | Stage 7 screenshots | picker_recent_screen.dart:3053-3089 | fix |
| UI-07 | omission | ui-audit | Stage 7 screenshots | picker_recent_screen.dart:1044,1062-1064 | fix |
| UI-08 | omission | ui-audit | Stage 7 screenshots | chrome.dart:112-116,141-145; icons.dart:27-40 | fix |
| UI-09 | omission | ui-audit | Stage 7 screenshots | message_cards.dart:60-61,120-121; chrome.dart:472-473 | fix |
| UI-10 | omission | ui-audit | Stage 7 screenshots | picker_recent_screen.dart:1779-1790; chrome.dart:250-253 | fix |
| UI-11 | omission | ui-audit | Stage 7 screenshots | picker_recent_screen.dart:2382-2389 | fix |
| UI-12 | omission | ui-audit | comments review | picker_recent_screen.dart:1214,3151 | fix |
| V-01 | omission | design-visual | Stage 7 screenshots | reader_sheets.dart:1349; reader_bevel_button.dart:45,53-55 | fix |
| V-02 | omission | design-visual | Stage 7 screenshots | reader_screen.dart:2542-2554,2612-2636; reader_progress.dart:65-68 | fix |
| V-03 | omission | design-visual | Stage 7 screenshots | reader_screen.dart:2463-2466; settings_screen.dart:434-440; theme.dart:264-282 | fix |
| V-04 | omission | design-visual | Stage 7 screenshots | reader_screen.dart:226-230,2897 | fix |
| V-05 | omission | design-visual | Stage 7 screenshots | reader_screen.dart:86,2454,2492-2494,2645-2653; reader_bevel_button.dart:140-142 | fix |
| V-06 | omission | design-visual | Stage 7 screenshots | settings_screen.dart:532-538; theme.dart:266-273 | fix |
| V-07 | omission | design-visual | Stage 7 screenshots | reader_sheets.dart:1024-1054 | fix |
| V-08 | omission | design-visual | Stage 5 visual craft | reader_sheets.dart:1788-1796,1818-1823; chrome.dart:247-255 | fix |
| V-09 | labeling ux drift | design-visual | Stage 5 visual craft | reader_sheets.dart:1132-1143; chrome.dart:295-317 | fix |
| V-10 | labeling ux drift | design-visual | Stage 5 visual craft | reader_sheets.dart:86,103,113,128 | fix |
| V-11 | omission | design-visual | Stage 5 visual craft | settings_controls.dart:149-165 | fix |
| V-12 | omission | design-visual | Stage 5 visual craft | settings_screen.dart:656-660 | fix |
| UI-13 | omission | emulator-check | Stage 7 screenshots | reader_screen.dart:1881-1884; zoomed CBZ center tap jitter set _panActive | fix |
