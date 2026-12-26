# Comprehensive Final UI/UX Diagnosis (non-normative)

86 findings across 5 deconflicted read-only lenses. Baseline: FROZEN rev 17, D1–D162, screenshots 09–17.

## Diag 1 (spacing/geometry) (14)

| id | severity | where | finding |
|---|---|---|---|
| S01 | high | first_run_banner.dart:64-115 | squashed double-bordered close control; make 48x48 square, single border |
| S02 | high | settings_screen.dart:95-101 | four stacked nested bevel borders; remove inner BevelFrame |
| S03 | medium | first_run_banner.dart:39-60 | banner text column ~5.6dp right of 24dp heading column; align |
| S04 | medium | reader_sheets.dart:521-523 | 0dp gap between text size label and minus button; add 8dp |
| S05 | medium | reader_sheets.dart:156-313 | annotation sheet four different left columns; unify to 12/16dp |
| S06 | medium | settings_screen.dart:518-525 | SafeArea outside BevelFrame in log sheet; move inside |
| S07 | medium | reader_sheets.dart:29-77 | TOC list text 5dp right of header; unify to 24dp |
| S08 | low | settings_screen.dart:639-669 | section header 16dp vs content 12dp; align |
| S09 | low | reader_screen.dart:614-626 | loading progress 16dp vs 24dp page inset; align |
| S10 | low | reader_bevel_button.dart:51-107 | double borders on 48dp buttons; single border |
| S11 | low | settings_screen.dart:109-114 | error card ~3dp left of section column; align |
| S12 | low | picker/settings app bars | PreferredSize(64) under-reports ~88dp actual; fix |
| S13 | low | chrome.dart:334-406 | recent-row progress bar vs badge height mismatch; unify 24dp |
| S14 | low | legacy screenshots 09/11/12/14 | pre-polish evidence; re-capture |

## Diag 2 (typography/tokens) (21)

| id | severity | where | finding |
|---|---|---|---|
| TY-01 | high | chrome.dart:155-163 | BevelButton label 14sp -> 16sp w600 |
| TY-02 | high | reader_sheets.dart:626-638 | _SheetShell title 24sp -> 20sp metric |
| TY-03 | high | reader_screen.dart:661-663 | reader title 22sp -> 20sp metric; fix AC-175 comment |
| TY-04 | high | theme.dart / header icons | accentOnHeader defined but unused; use on header icons |
| TY-05 | medium | chrome.dart:247-257 | sub-56 header 16sp -> 18sp section metric |
| TY-06 | medium | settings_screen.dart:95-102 | nested BevelFrames -> single frame pair |
| TY-07 | medium | chrome.dart:29-47 | outline + separate bevel double border -> collapse |
| TY-08 | medium | chrome.dart:202-221 | header border tokens wrong per theme; use >=3:1 header border |
| TY-09 | medium | settings_* | 12sp details/subtitles -> 13sp helper metric |
| TY-10 | medium | reader_screen.dart:844-847 | _ReaderErrorCard 14sp -> 13sp helper |
| TY-11 | medium | picker_recent_screen.dart:340-354 | recent title 14sp -> 16sp |
| TY-12 | medium | reader_sheets.dart:205-212 | Saved annotations 14sp -> 18sp |
| TY-13 | medium | reader_sheets.dart:440-448 | _BevelRadioRow 14sp regular -> 16sp w600 |
| TY-14 | medium | reader_sheets.dart:487-501 | sheet prose 14sp -> 13sp; switch title 16sp w600 |
| TY-15 | medium | picker_recent_screen.dart:155-163 | busy indicator -> token colors |
| TY-16 | medium | dialogs | square bevel dialogs, token colors, remove hardcoded Colors.white |
| TY-17 | low | badges | unify 11/12sp badge copy to 13sp w600 |
| TY-18 | low | settings_controls.dart:200-209 | swatch label 15sp -> 16sp; subheading metric |
| TY-19 | low | settings_controls.dart | hardcoded #F5F7FA/#0B1622/Colors.white -> tokens |
| TY-20 | low | settings_screen.dart:445-451 | JSON/log 14/11sp -> 13sp/monospace |
| TY-21 | low | reader_sheets.dart:171-185 | TextField labelStyle/style bound to tokens |

## Diag 3 (UX states) (14)

| id | severity | where | finding |
|---|---|---|---|
| L-01 | high | picker/settings reload action | bypass confirmation / no-op; gate on active session |
| L-02 | high | reader_screen.dart:401 | error repick uses pickFileAndOpen; route to repickSession |
| L-03 | high | reader font size for EPUB | size control does not affect native WebView; hide/pass size |
| L-04 | high | reader_screen.dart:186-214 | reload dialog leaves reloadPending stuck on dismissal; cancel in whenComplete |
| L-05 | medium | app.dart:84-94 | appearance write failures swallowed; log/propagate |
| L-06 | medium | picker_recent_screen.dart:69-91 | use matchedRepickSessionUuid(errorUri) |
| L-07 | medium | picker_recent_screen.dart:101 | disable recent rows while busy |
| L-08 | medium | settings_screen.dart:132-141 | busy state for tree grant |
| L-09 | medium | LocusErrorCard | dismissible error when action none |
| L-10 | medium | notice/repick | dismiss confirmation notice; fix copy |
| L-11 | low | reader TOC | loading state |
| L-12 | low | settings export/log | loading state |
| L-13 | low | annotation sheet | disable empty save; refresh list |
| L-14 | low | PopScope | single Reader back handler |

## Diag 4 (accessibility) (13)

| id | severity | where | finding |
|---|---|---|---|
| A11Y-01 | blocker | reader_screen.dart | TalkBack page-turn actions missing; add Previous/Next page Semantics |
| A11Y-02 | high | reader_screen.dart | toolbar auto-hide removes all actions; keep accessible reveal |
| A11Y-03 | high | settings_controls.dart:195-198 | accent swatch checked/inMutuallyExclusiveGroup |
| A11Y-04 | high | reader_screen.dart:809 | double text scaling at 2x; remove manual scale |
| A11Y-05 | high | settings_screen.dart:210-214 | switch thumb/track contrast >=3:1 in light/sepia |
| A11Y-06 | medium | theme.dart/chrome.dart | bevel/pressed fill contrast >=3:1 |
| A11Y-07 | medium | chrome.dart:213-221 | header bottom border >=3:1 |
| A11Y-08 | medium | picker_recent_screen.dart:317-361 | nested TalkBack buttons in recent rows |
| A11Y-09 | medium | first_run_banner.dart | title row overflow at 2x |
| A11Y-10 | medium | reader_progress.dart | percentage badge overflow at 2x |
| A11Y-11 | medium | settings_controls.dart | accent grid overflow at 2x/360dp |
| A11Y-12 | low | semantics strings | human-readable swatch labels, loading label, no duplication |
| A11Y-13 | low | chrome.dart:118-122 | disabled text contrast in light |

## Diag 5 (spotlessness) (24)

| id | severity | where | finding |
|---|---|---|---|
| SPOT-01 | high | reader_screen.dart:28-41 | dead BookmarkQuery chain; call bridge.isBookmarked directly |
| SPOT-02 | high | docs/features/* | stale system-follow theme docs |
| SPOT-03 | high | README/docs/app.dart | stale "persistence not wired" claims |
| SPOT-04 | medium | README.md | stale receipts/open loops |
| SPOT-05 | medium | HANDOFF.md | stale rev 9 / D1-D97 descriptor |
| SPOT-06 | medium | RELEASE-CANDIDATE/BUILD-TIME | stale 116 manual -> 168 |
| SPOT-07 | medium | notices/docs | stale libpdfium.so -> libmodpdfium.so |
| SPOT-08 | medium | settings_controls.dart | dead SettingsBevelCheckbox |
| SPOT-09 | medium | app.dart:951-955 | analyzer suppressions unnecessary |
| SPOT-10 | medium | lib/** | finding-ID changelog comment tags -> D citations |
| SPOT-11 | medium | picker_recent_screen.dart:112 | D175 -> AC-175 |
| SPOT-12 | medium | reader_sheets.dart:332 | D25/D72 -> D100/D101/D102/D146 |
| SPOT-13 | medium | docs | stale 27 Flutter + 17 JVM -> 47 Flutter + 18 JVM |
| SPOT-14 | low | app.dart | unused getters |
| SPOT-15 | low | contracts/logging/cards | unused constants/helper |
| SPOT-16 | low | progress widgets | duplicate FramedProgress / ReaderFramedProgress |
| SPOT-17 | low | message cards | shared cards in picker feature -> lib/core |
| SPOT-18 | low | docs/ARCHITECTURE | lib/core list omits chrome/icons |
| SPOT-19 | low | README | evidence/build-times.json not tracked |
| SPOT-20 | low | receipt.json in root | stray receipts |
| SPOT-21 | low | ADRs | stale D1-D97 range |
| SPOT-22 | low | spec §6 | Locked Decisions Log ends D93; pointer for D94-D162 |
| SPOT-23 | low | theme.dart/app.dart | dead platformBrightness parameter |
| SPOT-24 | low | docs | duplicated D99 prose |
