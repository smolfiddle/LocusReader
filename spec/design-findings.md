# Stage 5 Design Findings (gate-check-ready, non-normative)

| id | class | author | gate | evidence | decision |
|---|---|---|---|---|---|
| UX-01 | Omission | design-ux | Stage 7 acceptance walk (Settings/Picker system back) | lib/app.dart:727-735 PopScope only handles reader; back trapped in Settings/Picker | fix |
| UX-02 | Labeling or UX drift | design-ux | Stage 7 first-run acceptance walk (AC-63/64) | first_run_banner.dart:51-65 + app.dart:320-328 dismiss X calls setBannerDismissed permanently before first open; D8/§3.4.6 require after first successful open | fix |
| UX-03 | Omission | design-ux | Stage 7 first-run acceptance walk (AC-63) | first_run_banner.dart:26-68 has no action pointing to Pick a file or file-manager VIEW flow | fix |
| UX-04 | Labeling or UX drift | design-ux | Stage 7 acceptance walk (AC-60) | lib/app.dart:406-411 re-invokes takeTreeGrant on every Open image folder tap; §3.1.4/D64 requires existing folder_grant | fix |
| UX-05 | Omission | design-ux | Stage 7 acceptance walk (AC-36/37/108) | reader_screen.dart:199-200 maps repick action to pickFileAndOpen fresh open, losing progress/bookmarks; D34/D60/D90 | fix |
| UX-06 | Labeling or UX drift | design-ux | Stage 7 acceptance walk (AC-91/123) | picker_recent_screen.dart:67-76 falls back to recents.first for repick, linking to unrelated row; D83/D90 | fix |
| UX-07 | Omission | design-ux | Stage 7 acceptance walk (AC-57/98) | app.dart:223-225 writes rejected VIEW to controller._error but reader_screen.dart:97-106 ignores it | fix |
| UX-08 | Omission | design-ux | Stage 7 acceptance walk (AC-105) | reader_screen.dart:31,208-226 bookmark state never seeded; reopening bookmarked book shows Add bookmark and deletes on tap | fix |
| UX-09 | Omission | design-ux | Stage 7 external-edit reload walk (AC-42/96/97) | app.dart:539-581 reload migrates identity without user confirmation; D37/D79/D85 | fix |
| UX-10 | Labeling or UX drift | design-ux | Stage 7 EPUB reader settings walk | reader_sheets.dart:354-368 ON/OFF description inverted vs WebView/Flutter styled view | fix |
| UX-11 | Omission | design-ux | Stage 7 TalkBack accessibility inspection (AC-75) | outer Semantics(button/toggled) has no onTap/onChanged while ExcludeSemantics removes child action; TalkBack cannot activate reader toolbar, Settings back, switches, sheet close; D42 | fix |
| UX-12 | Harness complacency | design-ux | Stage 7 TalkBack accessibility inspection (AC-75) | bridge_test.dart only checks flags.isButton/label and hit-test taps, not SemanticsAction.tap; D42/D50 | fix |
| UX-13 | Omission | design-ux | Stage 7 TalkBack accessibility inspection (AC-75) | error/notice Semantics(button:true, label: whole message) wraps real TextButton without ExcludeSemantics, creating phantom non-actionable button | fix |
| UX-14 | Omission | design-ux | Stage 7 sheet states walk (DC-5) | reader_sheets.dart:192-227 FutureBuilder maps waiting/error to "No annotations yet." | fix |
| UX-15 | Omission | design-ux | Stage 7 Settings error-state walk (AC-54/74) | app.dart:642-648 export failure returns '{}', presented as empty success | fix |
| UX-16 | Over-strict validation | design-ux | Stage 7 reader gesture walk (AC-68) | reader_screen.dart:334-339 velocity.abs() > 350 gate blocks deliberate slow swipes; D24 | fix |
| UX-17 | Omission | design-ux | Stage 7 loading-state walk (DC-5) | app.dart _busy disables buttons but picker shows no progress indicator | fix |
| UX-18 | Omission | design-ux | Stage 7 Settings error-state walk (DC-10/121) | settings_screen.dart:44-58 shows error message with no recovery button | defer |
| V-01 | Omission | design-visual | Stage 7 screenshots | theme.dart:106,142-159 serif only fontFamilyFallback on Roboto; Latin titles/body sans; DC-2 | fix |
| V-02 | Omission | design-visual | Stage 7 screenshots | launch_background.xml / values-night/styles.xml hardcode white splash in night; DC-3, AC-72 | fix |
| V-03 | Omission | design-visual | Stage 7 screenshots | LocusPlugin.kt:1005-1033 EpubPlatformView WebView lacks theme/background injection; DC-3, AC-72 | fix |
| V-04 | Omission | design-visual | Stage 7 screenshots | reader_screen.dart requires _page.data.isEmpty() for native EPUB view while EpubRenderer.render returns XHTML; raw markup shown; DC-2/DC-3, AC-17 | fix |
| V-05 | Layout occlusion | design-visual | Stage 7 screenshots | reader_screen.dart:356-382 fixed top inset 120dp and ignores viewPadding.bottom; DC-2/DC-4/DC-5 | fix |
| V-06 | Omission | design-visual | Stage 7 screenshots | reader_sheets.dart:192-205 missing loading/error states for annotations; DC-5 | fix |
| V-07 | Labeling or UX drift | design-visual | design swarm | settings_screen.dart:44-58 error card omits buttonLabel recovery control; DC-10/DC-5 | fix |
| V-08 | Labeling or UX drift | design-visual | design swarm | error/notice cards styled inconsistently across picker/reader/settings; DC-2 | fix |
| V-09 | Labeling or UX drift | design-visual | design swarm | filled icons mixed with outlined icons in same bars/sheets; DC-2 | defer |
| V-10 | Omission | design-visual | design swarm | theme.dart:81,217 sepia outline #9E8669 has 2.83:1 contrast on #F3E7D1 (<3:1); DC-3/DC-2 | fix |
| V-11 | Layout occlusion | design-visual | Stage 7 screenshots | reader_screen.dart:430-468 unspaced percentage text against three 48dp icons at large dynamic type; DC-4/DC-2 | defer |
