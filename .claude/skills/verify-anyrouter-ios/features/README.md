# AnyRouter verification map

This directory is the maintained source for verifying the user-facing behavior of the AnyRouter iOS app. Read the index, then use the matching feature file as the recipe.

## Baseline preconditions

- Everything runs on GitHub Actions through `.github/workflows/verify-ui.yml`. Nothing runs on this host.
- Launch is `-ARDemoData YES`: five chats (`Explain Swift actors` has a markdown answer and a code block; `Trip ideas for Lisbon` is pinned), AnyRouter signed in with cloud models (the model pill starts on `AnyRouter`), Apple Intelligence available, local models Qwen 3.5 0.8B and Llama 3.2 1B Instruct installed, Gemma 3 1B downloading at 42%, Qwen3 1.7B and Llama 3.2 3B not installed, no network.
- Demo engines reply `This is a demo reply.` to any message. Report and Delete Account succeed without a network call.
- Settings are wiped on each launch unless `-ARDemoKeepSettings YES` is passed, so a relaunch test passes it on the second launch.
- Simulator: iPhone 17 Pro class (iPad Pro 13-inch and iPad mini with `ipad=true`), system appearance light, software keyboard.

## Driving conventions

- Start every recipe from the baseline unless its preconditions say otherwise.
- Prefer accessibility ids and labels over coordinates. Navigation bar titles are stable handles.
- iPhone root is a tab bar (`Chats`, `Bots`, `Apps`, `Tasks`, `Settings`). iPad regular width is a split view: the sidebar rows `sidebar-agents`, `sidebar-tasks`, `sidebar-apps` and `sidebar-artifacts` open beside the sidebar, without `Close`.
- Journeys run three passes (light, dark, large text) unless the recipe says once. Flows run once.

## Proof and skip reporting

- Capture the action and the result with `step(...)`, and run `audit(...)` on each new screen.
- Record the feature id and the pass with every claim.
- Report an unreachable path with the attempted route and the unmet precondition. Do not report a skipped entry point as verified through another path.
- A flow without screenshots proves what it asserts and nothing else. Say so.

## Feature entry contract

Each feature file starts with an H1 and one paragraph. It then has exactly four H2 sections in this order: `Sub-features`, `How to get to it (user POV)`, `Driving it with the journeys harness`, `Gotchas`.

## Features

Status is what the last run on record showed. Dec 9 is nightly run 48293145387 on `cbe54e3` (iPhone, before the tab root). Every nightly run from Dec 4 to Dec 11 failed, and from `07cfaf1` (Dec 10) to `d0f8533` the build itself failed (fixed in `2c2fec8`). Treat "passed Dec 9" as stale for any screen the tab root touched.

| Feature | Driven by | Status |
|---|---|---|
| [Home](./home.md) | journey `composer`; flow `LauncherTapTests` (starter rows) | journey failed Dec 9 |
| [Composer and keyboard](./composer.md) | journey `composer`; flows `ChromeTests`, `QueueTests` | journey failed Dec 9 |
| [Chats](./chats.md) | journey `drawer`; flows `SidebarTests`, `SearchTests`, `ThreadActionsTests`, `ThreadMenuTests` | journey passed Dec 9 |
| [Model picker](./model-picker.md) | journey `model-picker`; flows `ModelPickerTests` | journey passed Dec 9 |
| [Settings](./settings.md) | journeys `settings`, `theme`, `response-details` | all three passed Dec 9, before the tab root; `response-details` needed a fix for the tab root, not run |
| [Hub (Local Models)](./hub.md) | journey `hub` | failed Dec 9 |
| [Integrations](./integrations.md) | flow `IntegrationsSettingsTests` | not in the Dec 9 run |
| [Attachments](./attachments.md) | flow `AttachmentTests`, `ChromeTests` | not in the Dec 9 run |
| [Apps](./apps.md) | journey `apps`; `DecisionsTests`, `PaperTests`, `ExtractTests` | journey passed light and dark, failed large text on Dec 9 and Dec 12 (run 48938840579); a fix is pushed and not run |
| [Tasks](./tasks.md) | journey `tasks` | not run yet |
| [Artifacts](./artifacts.md) | flow `ArtifactsFlowTests` (saves screenshots) | not in the Dec 9 run |
| [Account](./account.md) | journey `account`; flows `AccountCardTests`, `FirstLaunchTests` | journey passed light and dark (run 48938840579, Dec 12) |
| [Reply parts](./reply-parts.md) | flows `ReplyPartsTests`, `ToolRowTests`, `ReplySheetsTests`, `ReplyFailureTests` | not in the Dec 9 run |
| [Entry points](./entry-points.md) | flow `ShortcutsSettingsTests` for the Settings page only | system surfaces unreachable |

## Differences from the operator brief

- The hub is one list with Sort and Filter menus. Hugging Face repo search needs the network, so it is not driven.
- The theme is a Settings page (Settings, Appearance, Light, Dark, System), not a toggle.
- There is no drawer on iPhone any more. The journey `drawer` and `openSidebar` keep their names and now mean the Chats list.
