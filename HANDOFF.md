# HANDOFF — Stage 9 v1.0.1 (OEM parse-error fix)

Lane: brownfield-fix (single-agent main context, read-only cold and audit swarms)
Contract: `spec/spec.md` FROZEN revision 23, D1–D170, 0 OPEN, 181 ACs
Contract hash (spec/spec.md): `b375770e438cb290e0349bca58b0ea9ca253931cbdf38ba7ab63b75987af11ff`
Decision log hash: `fdad25970b57c7ba3928395f1bf471c7f5fb5cca1b9d02989477ffee3d329394`
Public repo: `https://github.com/smolfiddle/LocusReader`
Published releases: `v1.0.0` (APK `3f02e43b...`, v2 only), `v1.0.1` (APK `862279a2...`, v1+v2+v3)

State: Stage 8 brownfield-fix D165–D170 closed the Tecno Spark 30C "problem parsing the package" report by enabling v1 JAR plus v2 and v3 APK Signature Schemes, adding fail-fast unsigned release protection, adding `tool/verify-release-signing.sh` as an independent gate, hardening `tool/secret_audit.py`, and adding an ephemeral-keystore signing check to CI. Cold review ran 3 passes and returned READY TO FREEZE. Audit lenses returned 11 packaging findings and 4 security findings, all adjudicated and fixed or deferred with receipts in `spec/fix-diagnosis-v1.0.1.md` and `spec/review-findings-v1.0.1.md`.

Receipts: `bash tool/sweep.sh` PASS 7 gates (49 Flutter plus 18 JVM tests), `bash tool/verify-release-signing.sh` PASS AC-177..AC-181 with unchanged signer cert `e0b2b8bb51604ca4b973d756f7ba6142c803dd71ea5301987139b6366205d65d`, `ac-runner.py coverage spec` PASS 181/181, `ac-runner.py run spec` PASS 8/8 on `Medium_Phone_API_36.1` against the exact v1.0.1 APK; no `INTERNET` permission; notices SHA-256 `d6b5fd14f2a2db3bba7b0427cd33dec286361182841c0e1f62edf54d8de8a747`.

## What's next?

1. Confirm on the reported Tecno Spark 30C that `locus-reader-1.0.1.apk` installs after checking the published SHA-256. This is the Stage 9 human field gate for the root-cause hypothesis (D165) (D166).
2. Human acceptance signature on the 173 manually declared acceptance criteria.
3. Open loops remain: one emulator only, unminified APK, no no-method timing baseline, CI skips TAM structural spec scripts because they are not installed on GitHub runners (local sweep enforces both), and CI checks the signing configuration without a full cold release build (local `tool/verify-release-signing.sh` enforces the signed artifact).
