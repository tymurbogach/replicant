# TASKS.md

> Keep current work here. Summarize completed phases; use Git for detailed history.

## 1. Objective

- Project purpose: Omarchy plugin (Replicant) that backs up, restores and replicates machine setup through one private repo; panel shows per-file status, diffs, previews and command output.
- Audience: Omarchy desktop/laptop users managing dotfiles and settings from the top bar.
- This plan purpose: fix `Show changes` diff viewer truncation (long lines cut at right edge, no wrap) and missing select/copy, and verify sibling viewers still display well.

## 2. Current state

- What works: `Show changes` (`diff` kind) now wraps long lines inside the reader (`Text.WrapAnywhere` unconditional) and offers Copy for `diff` via the same `wl-copy` path as `output`.
- Broken or pending work: none in this plan; live manual open on a long-line diff + narrow-bar capture remain as user-side spot-checks (static + offscreen oracle evidence recorded).
- Git branch: `main` (F01 verified, ready to commit; snapshot `bd260d4` + uncommitted F01).
- Last review: `revision` VERDICT: OK on F01 (only live visual checks pending).
- Existing local changes: `components/TextViewer.qml`, `tests/test-usability.sh`, `manifest.json` (F01) + `TASKS.md` record.
- Required test capabilities and unavailable gates: `qmllint`, `./tests/run-all.sh`, `omarchy plugin validate .` all ran locally; no real browser/service needed; live panel open not available headless.
- Model family limits: orchestrator + `explora`/`critica`/`codigo`/`revision` ran in the same client family; fresh sessions used per role call (recorded once).

## 3. Architecture and technology

- Languages and frameworks: QML (`QtQuick`, `QtQuick.Controls`, Quickshell), JS (`replicant.js`), Bash CLI (`bin/`).
- Relevant structure:
  - `components/TextViewer.qml` — single reader for `diff` and `output` kinds (culprit line 116, header 47–85, body `Flickable` 88–126).
  - `Panel.qml` — viewer state `1413–1431`, `doDiff`/`moveDiff` `865–880`, `copyViewerText` `894–898`, mount `1970`.
  - `components/FileDetails.qml:134–137` — `Show changes` entry point.
  - `replicant.js:651–678` — `lineRole` diff colouring per line.
  - `bin/lib/status.sh:649` — diff header text source.
  - Siblings: `ResultBar.qml` (elided one-liner → `Details` opens `output` viewer), `keyboardHelp` (`Panel.qml:2122–2148`, `WordWrap`, static), `ConfirmDialog` (short prose, external `qs.Ui`).
- Important dependencies: `wl-copy` for copy actions; `Style`, `Commons.Color` theme tokens.
- Durable decisions: diff and output share unconditional `Text.WrapAnywhere` in `TextViewer` (monolithic tokens must fit); diff copy is the header Copy button reusing `copyViewerText` (Copy-only, no per-line selection).

## 4. Required rules

- Follow repository instructions in `docs/SPEC.md` and `CONTRIBUTING.md`.
- Only the orchestrator edits this file. Workers report through report files.
- Execution modes create one commit per verified phase.
- Remote operations require an explicit user request.
- Do not commit failing required tests or force-push without authorization.
- Keep user-facing text in English; bump `manifest.json` patch in the same commit (change under `components/` always ships; `tests/check-version-bump.sh` enforces it).

## 5. Commands

```sh
# shared phase gate, run by the orchestrator before every phase commit
./tests/run-all.sh
omarchy plugin validate .
qmllint components/TextViewer.qml
qmllint Panel.qml  # only if Panel.qml changed
# focused phase checks, listed in each phase
bash tests/test-usability.sh
# delivery gate: full suite + validate + lint of each changed QML file
# run the app: via Omarchy bar plugin (manual visual check of Show changes)
```

Expected environment: Arch + Omarchy with repo at `~/Projects/replicant`. Shared gate runtime not yet measured for this plan.

## 6. Plan debate

- Rounds: 3 (blind sketch + draft critique + final check clean, no new blocking/major; debate closed).
- Changes adopted from blind sketch:
  - Same-file fix in `TextViewer.qml`: wrap for `diff` + reuse generic `copyViewerText` instead of new copy plumbing.
  - Keep `output` kind frozen; siblings (`ResultBar`, `keyboardHelp`, `ConfirmDialog`) verified as no-change.
  - Wrap choice left explicit (`WrapAnywhere` consistent with `output` vs `WordWrap` readability) to decide against the real `hypr/monitors.lua` line.
  - Bar-layout risk recorded (Prev/Next + Copy + Close + elided title in narrow panels).
  - Selection-vs-scroll risk recorded (`MouseArea` click-eater + `Flickable` vs `selectByMouse`); minimal Copy button preferred over per-line selection.
  - Test + bump + lint step as sketched (`test-usability.sh`, `qmllint`, `run-all.sh`, `validate`, patch bump).
- Round-2 critique answers (all accepted):
  - [mayor-1 wrap oracle] Accepted: F01 acceptance now pins oracle (`contentWidth == width`, full text reachable by vertical scroll, evidence note/capture on the real long line).
  - [mayor-2 bar layout] Accepted: narrow-bar criterion added to acceptance (title `ElideMiddle`, Prev/Next + Copy + Close visible without overlap).
  - [mayor-3 test precision] Accepted: exact new asserts fixed — (a) `diff` wraps, (b) `check_false NoWrap` in viewer, (c) copy covers `diff`, (d) `output` asserts retained; section renamed/extended.
  - [menor-4 wrap-mode record] Accepted: writer must record choice + reason and refresh the `TextViewer.qml:114–115` comment to cover `diff`.
  - [menor-5 selection proof] Accepted: Copy-only default; mouse selection only with scroll + click-eater evidence, else revert.
  - [menor-6 sibling measure] Accepted: no-change measured via `git diff --name-only` scope + existing sibling sections green + manual no-change note.
  - [menor-7 single-phase fallback] Accepted: F01 stays single; Copy button alone satisfies the copy criterion, per-line selection optional.
- Open decisions for the user: none; wrap-mode final call is a reversible implementation detail (recommendation: match `output` with `WrapAnywhere` unless visual check proves it harms diff readability).

## 7. Phase plan

| Phase | Title | Status |
|-------|-------|--------|
| F01 | Show-changes wraps and copies | Completed |

## 8. Completed phases

| Phase | Outcome | Verification | Commit |
|-------|---------|--------------|--------|
| F01 | Diff wraps inside reader; Copy offered for diff; output frozen | usability 146/146; run-all 26/0/0; validate 0; qmllint 0; qmltestrunner oracle 1269px→395px/4 lines; revision VERDICT: OK | F01: wrap Show-changes diff lines and offer copy |

Pending live spot-checks (not defects): manual `Show changes` open on long-line diff; narrow-bar capture; sibling visual glance.

## 9. Recommended next action

- Next phase: none (plan complete).
- Resume command: none.
- Recommended effort: low (optional live spot-check only).
