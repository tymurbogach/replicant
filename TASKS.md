# TASKS.md

> Keep current work here. Summarize completed phases; use Git for detailed history.

## 1. Objective

- Project purpose: Omarchy plugin (Replicant) that backs up, restores and replicates machine setup through one private repo; panel shows per-file status, diffs, previews and command output.
- Audience: Omarchy desktop/laptop users managing dotfiles and settings from the top bar.
- This plan purpose: fix `Show changes` diff viewer truncation (long lines cut at right edge, no wrap) and missing select/copy, and verify sibling viewers still display well.

## 2. Current state

- What works: `Show changes` opens `TextViewer` (`diff` kind) with title + `Previous`/`Next`/`Close`; `output` kind wraps (`Text.WrapAnywhere`) and has a `Copy` button via `wl-copy`.
- Broken or pending work: `diff` kind uses `Text.NoWrap` inside a vertical-only `Flickable`, so long lines (e.g. `hl.monitor{...}` in `hypr/monitors.lua`) clip and cannot be selected/copied; no `selectByMouse`/`TextEdit` exists in repo.
- Git branch: `main` (clean at plan time, base `019cab6`).
- Last review: none for this fix.
- Existing local changes: none.
- Required test capabilities and unavailable gates: `qmllint`, `./tests/run-all.sh`, `omarchy plugin validate .` all expected locally; no real browser/service needed.
- Model family limits: orchestrator + `explora`/`critica` ran in the same client family; fresh sessions used per role call (recorded once).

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
| F01 | Show-changes wraps and copies | Pending |

### F01: Show-changes wraps and copies

- Objective: long diff lines stay inside the reader with line wrap, and the full diff text can be copied; sibling viewers keep their current behaviour.
- Tasks:
  - [ ] Audit `TextViewer` (`diff` vs `output`), `ResultBar`, `keyboardHelp`, `ConfirmDialog` wrap/scroll/copy handling and record no-change scope.
  - [ ] Change `diff` delegate wrap from `Text.NoWrap` to wrapping inside reader width (keep `width: body.width`, `contentWidth: width`, vertical scroll, colours by `lineRole`); record choice (`WrapAnywhere` vs `WordWrap`) + reason against the real long line and refresh the `TextViewer.qml:114–115` comment to cover `diff`.
  - [ ] Expose copy for `diff` kind by reusing `panel.copyViewerText()` (adjust `visible` + generic English label/tooltip; keep Prev/Next visible only for `diff`, Close always; check narrow-bar layout).
  - [ ] Keep Copy-only default; add mouse selection only if scroll + click-eater evidence passes, else revert to Copy-only.
  - [ ] Update `tests/test-usability.sh` (rename/extend section `command output stays inside its reader`): (a) assert `diff` wraps (kind `diff` + wrap, or unconditional wrap), (b) `check_false NoWrap` in `TextViewer.qml`, (c) copy `visible` covers `diff`, (d) retain all `output` asserts unweakened.
  - [ ] Run focused checks + shared gate + `qmllint` on changed QML; manual open of `Show changes` on a long-line diff.
  - [ ] Patch-bump `manifest.json` in the same change.
- Dependencies: none (single implementation phase; plan commit first per bridge rule).
- Acceptance criteria:
  - [ ] Wrap oracle on the real long line (`hypr/monitors.lua` `hl.monitor` line): `contentWidth == width` (no horizontal scroll), full text reachable by vertical scroll, evidence recorded (note/capture from the `run`).
  - [ ] `diff` viewer has a working copy action for the full `viewerText` (same `wl-copy` path as `output`); the Copy button alone satisfies the copy criterion, per-line selection is optional.
  - [ ] Narrow bar: title elides (`ElideMiddle`), `Previous`/`Next` + `Copy` + `Close` visible without overlap (minimal-width capture/note).
  - [ ] `output` kind still wraps and copies; Prev/Next remain `diff`-only; diff colours unchanged on wrapped lines.
  - [ ] Sibling no-change measured: `git diff --name-only` limited to `components/TextViewer.qml` (+ `Panel.qml` only if touched), `tests/test-usability.sh`, `manifest.json`; existing sibling sections in `test-usability.sh` stay green plus manual no-change note (`ResultBar` → `Details`, `keyboardHelp`, confirms).
  - [ ] `tests/test-usability.sh`, `./tests/run-all.sh`, `omarchy plugin validate .`, `qmllint` on changed QML all pass; `manifest.json` version strictly increased.
- Required tests: `bash tests/test-usability.sh`; `./tests/run-all.sh`; `omarchy plugin validate .`; `qmllint components/TextViewer.qml` (plus `Panel.qml` if touched); manual `Show changes` visual check.
- Test evidence: not run (plan mode authorizes no execution).
- Review verdict: pending.
- Files changed: none (plan only).
- Risks: `WrapAnywhere` splits words mid-token vs `WordWrap` leaves monolithic tokens unwrapped; header crowding when Copy joins Prev/Next; mouse selection may conflict with scroll/click-eater; `Repeater` height growth on very large diffs.
- Status: Pending.

## 8. Completed phases

| Phase | Outcome | Verification | Commit |
|-------|---------|--------------|--------|
| — | — | — | — |

## 9. Recommended next action

- Next phase: F01 (after plan approval + explicit `run` request).
- Resume command: `run F01` (separate session with fresh writer; one commit on verify).
- Recommended effort: low (one file + tests + bump; visual check dominates).
