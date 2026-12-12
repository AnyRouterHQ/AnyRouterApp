# Apps

The Apps tab: a native list of small apps that each run one job on a model. Read & extract holds Paper and Extract. Decide holds Custom decision and four bundled decision apps, plus saved apps. Artifacts sits at the top (see artifacts.md).

## Sub-features

- `apps-list` the list and its tiles: `apps-paper`, `apps-extract`, `apps-tile-custom`, `apps-tile-email-triage` and the other bundled ones, `apps-saved-*`. Read & extract comes before Decide, and the custom decision leads the decisions.
- `apps-decision-run` a decision app: Run (`decisions-run`) is disabled until there is text (a sample button `decisions-sample-<title>` fills it); a run ends in `decisions-result-line`.
- `apps-custom` Custom decision: text (`decisions-state`), Add question (`decisions-add-question`, Yes/No, Choice, Score), `decisions-save-app` saves it as an app; swipe deletes.
- `apps-recent` `decisions-recent` opens Recent runs; `Close` returns.
- `apps-photo` a decision with a photo row (flow `PhotoDecisionTests`, `-ARDemoDecisionPhoto YES`).
- `apps-paper` Paper reads a page with Scan Page (`paper.scan`) and shows Page, Markdown and Photo views (flow `PaperTests`).
- `apps-extract` Extract has `extract-source`, `extract-model`, `extract-run`, which needs a document (flow `ExtractTests`, `-ARDemoExtract document`).

## How to get to it (user POV)

- iPhone: the `Apps` tab. iPad: the sidebar row `sidebar-apps`.
- Composer `Add` menu: `composer.decide` (Decide about this, carries the typed text) and `composer.extract`, `composer.read-text` (Paper's device reader).

## Driving it with the journeys harness

Preconditions:

- Demo launch, signed in. Signed out, decision rows say "Sign in to run".

- **Open.** Tap `app.tabBars.buttons["Apps"]` (iPad: `sidebar-apps`). The navigation bar `Apps` and the button `apps-tile-email-triage` exist.
- **Run a decision.** Tap `apps-tile-email-triage`, then the sample `decisions-sample-Needs a reply`. `decisions-run` becomes enabled. Tap it; `decisions-result-line` appears.
- **Proof.** Journey `apps` takes `apps-list` and audits it. Flows `DecisionsTests`, `PaperTests`, `ExtractTests`, `PhotoDecisionTests` assert the rest. Only `PaperTests` saves screenshots.

## Gotchas

- The model answers are canned. Reading a real photo or a real decision needs the network and is not exercised.
- `app.appsEntry` exists only in the flows target. A journey has to inline the tab lookup (the `apps` journey did not build until it did).
- The `apps` journey passed light and dark and failed in the large-text pass on Dec 9 (run 48293145387) and again on Dec 12 (run 48938840579), at "tiles are listed": `apps-tile-email-triage` was not found. The guess is that the lazy list has not built the Decide section at that size. The journey now scrolls for it. Not run yet.
- The camera and document scanner are not available on the Simulator. `paper.scan` uses a built-in sample page in demo mode.
