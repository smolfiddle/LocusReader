# Cold Spec Review: D165/D166 Patch Amendment

Reviewer: fresh cold session `ses_d4f620596ffeS48b5npii87s6T`, read-only. Non-normative record.

## Pass 1 findings and dispositions

| id | severity | where (section/line) | finding | why it matters | suggested resolution | disposition (D167) |
|---|---|---|---|---|---|---|
| F-1 | BLOCKER | spec/spec.md:523 (AC-177); D91, D93 | AC-177 compound claim | breaks D91 single-claim AC contract | split into three single-claim ACs | ACCEPTED: AC-177..AC-180 split |
| F-2 | BLOCKER | spec/spec.md:524 (AC-178); D91 | AC-178 asserts three claims | breaks D91 | split into v1 verify, v2 verify, pinned cert ACs | ACCEPTED: AC-178..AC-181 split |
| F-3 | BLOCKER | spec/fix-diagnosis-v1.0.1.md:29-33; D165 | experiment used v3 false while D165 requires v3 | supporting evidence contradicts normative scope | re-run with v3 true | ACCEPTED: v1+v2+v3 true receipt recorded with exact command |
| F-4 | MAJOR | spec/fix-diagnosis-v1.0.1.md:21-25; D165 | root cause asserted without cited sources or field re-test | causal claim unverified | cite sources, label hypothesis, add re-test gate | ACCEPTED: three concrete citations added, hypothesis label and Stage 9 user re-test gate added |
| F-5 | MAJOR | spec/spec.md:154 (§3.11.2), 230 (§5.6); D164 | normative body not amended for signing MUST and D166 override | missing spec-body counterpart and apparent contradiction | amend §5.6 | ACCEPTED: §5.6 amended with (D165) (D166) and explicit D46/D69 override for v1.0.1 |
| F-6 | MINOR | diagnosis F2; D165/D166 | deferred download-integrity hazard dropped from decision lineage | no acceptance check carries mitigation | record F2 in D165/D166 and release notes | ACCEPTED: recorded in D165 and required in v1.0.1 notes |
| F-7 | MINOR | AC-178, §5.2; D165 | `--min-sdk-version 23` looks like minSdk change | reviewer confusion | add rationale | ACCEPTED: D165 states verification-only floor, D16 minSdk 30 unchanged |
| F-8 | MINOR | diagnosis:13, 17, 19 | baseline facts lacked producing commands | not reproducible | attach exact commands | ACCEPTED: command column added for every baseline fact |

## Pass 2

All F-1..F-8 ADDRESSED. N-1..N-3 minors fixed and frozen as revision 21 (D168).

## Pass 3 (D169)

| id | severity | finding | disposition (D170) |
|---|---|---|---|
| G-1 | MINOR | diagnosis grep used literal LOCUS.SF/LOCUS.RSA | ACCEPTED: labeled experiment-specific alias-derived names and switched grep to the gate pattern |
| G-2 | MINOR | §5.6 lacked (D169) and the concrete gate name | ACCEPTED: §5.6 now cites (D169) (D170) and names `tool/verify-release-signing.sh` |

VERDICT: READY TO FREEZE, FROZEN revision 23, D1–D170, 181 ACs, 0 OPEN.
