# Improvement plans

Written by an advisor audit on 2026-12-03 against commit `47c564b`. Each plan is self-contained: an executor reads only its own file. PLAN.md stays the source of truth for product state; when a plan lands, update PLAN.md as the plan says and set its row here to DONE.

Scope of this run (operator request): professional UI/UX, more model kinds, keep only useful mini apps, OCR and Decisions apps, real camera capture. The operator named these directly, so all six were planned without a selection round.

## Execution order

| # | Plan | Priority | Effort | Risk | Depends on | Status |
|---|---|---|---|---|---|---|
| 006 | [Chrome polish: New chat glyph, large-text drawer, Chat/Task caption, Apps journey](006-chrome-polish-header-drawer-apps.md) | P1 | S | LOW | none | DONE (code, CI green); verify-ui BLOCKED: UITests build fails with a duplicate tabsControl, project.yml exclude "Journeys/**" does not keep Journeys out of AnyRouterUITests (run 47114029543) |
| 001 | [One shared live camera (AVCaptureSession) for composer, Decisions and OCR](001-shared-camera-capture.md) | P1 | M | MED | none | DONE (CameraCaptureView on main, device-build green; main CI test build failed only on another file, fixed in 1cef562; verify-ui not run; camera not run on a device) |
| 003 | [Apps consolidation: one data-driven list, cut 2 apps, Paste into the composer, save custom decisions](003-apps-consolidation.md) | P1 | M | MED | none | DONE (code on main: list, 2 apps cut, paste chip, save as app, sign-in state; unit tests passed in CI run 47131320628, its only failure was the coverage gate, fixed in 06a0e66; latest main CI and verify-ui not confirmed yet) |
| 002 | [Scan Text (OCR) app and one on-device OCR path](002-ocr-app-one-ocr-path.md) | P1 | M | MED | 001 (soft), 003 (soft) | DONE (built as the device reader of the Paper app, PLAN.md D39; no separate Scan Text screen) |
| 004 | [Model kinds: classify image/speech/transcription/other, one catalog fetch, kind-aware requirements](004-model-kinds.md) | P2 | M | MED | none | DONE: kinds classified, `modelsByKind()` is one request, kind-aware requirements and picker control (CI 47145456188 green; verify-ui 47155288149) |
| 005 | [Design system: card surface modifier, scaled frames, stricter native ratchet](005-design-system-cards-and-ratchet.md) | P2 | M | LOW | 006 (both edit chat views; run after) | DONE (code on main, ratchet green in Gitleaks; main CI run 47114272982 failed compiling the AnyRouterTests target, no file of mine; verify-ui not run; CameraCaptureView radii baselined, DecisionCameraView was removed by 001) |
| 007 | [Architecture review and deletion: comments, dead code, one owner per fact, 11 bugs](007-architecture-and-deletion.md) | P1 | L | LOW to HIGH by wave | none | IN PROGRESS: waves 0, 1 and 3 on main (W1-D partly); wave 4: W4-A done, W4-C and W4-G partly, W4-B blocked on a behavior decision |

Run 006 first: it is small and visible. 001 and 003 can run in parallel (different folders). 002 soft-depends on both: it uses `CameraCaptureView` if 001 is DONE (else the old `CameraPicker`) and the Apps registry if 003 is DONE (else a hand-written row). 004 touches `Core/Contract.swift`, so lane A reviews it. 005 widens the ratchet only after its own migration.

## Dependency graph

```
006 ──► 005
001 ──┐
      ├──► 002
003 ──┘
004 (independent; follow-ups below depend on it)
```

## Follow-ups (not planned yet)

- Image generation: ImagePlayground sheet (PLAN.md R7), then cloud image models as a kind (needs 004).
- Cloud speech and transcription as voice engines (needs 004; closes the Vietnamese TTS gap).
- Embeddings and rerank clients for memory recall and web search (needs 004).
- OCR as a pickable model kind for the "Better quality" switch (needs 004 and 002).
- Decisions on a chat model when signed out or offline (calibration is weaker; product call).
- Shortcuts actions for Extract and each decision app (PLAN.md AP1b).

## Considered and rejected

- "Dedupe OCRLogic": its two language helpers serve two different Vision APIs (codes differ). Kept.
- "Remove the decide preset": it is a conversational chat preset that works signed out; Decisions apps call the cloud decisions endpoint. Not a duplicate.
- "Model subtitle fails contrast, switch to .secondary": the title already uses .primary because .secondary failed the audit (verify-ui 46175057758).
- "Drop the 44 pt frame on the header New chat button": it fixes a hit-test bug (verify-ui 46599393298).
- Home suggestion rows truncated, picker tests matching the Chat/Task control: fixed in 10355c6 (audit read older screenshots).
- Replace the iPhone drawer with NavigationSplitView: large, high-risk, and an operator design choice; not planned.
