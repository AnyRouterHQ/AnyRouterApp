# Settings

The Settings tab on iPhone (a sheet from the account row at the bottom of the iPad sidebar): the account row, then three groups without headers: Default Model (`settings.default-model`, opens the model picker), Local Models, AnyRouter Models, Tools, Chat; Appearance and the Haptics switch (`settings.haptics`); Privacy, Diagnostics, About. Chat holds Responses, Presets, Memory, Skills, Chat Behavior, Shortcuts & Controls. About holds Terms and Licenses. A row has the id `settings.<case>`, for example `settings.chat`.

## Sub-features

- `settings-drill` a row opens its page; the navigation bar title matches the row; Back (`BackButton`) returns.
- `settings-keyboard-toggle` Chat, Chat Behavior, "Show keyboard on launch" (`settings-show-keyboard`) persists and focuses the composer at launch.
- `settings-theme` Appearance page: Light, Dark, System apply live and persist after a relaunch.
- `settings-response-details` Chat, Responses, "Show response details" (`settings-show-response-details`) shows or hides the line (`response-details`) under each reply; it survives a relaunch.
- `settings-account` the account card for signed-in and signed-out states (see account.md).
- `settings-privacy` Privacy holds Delete All Conversations (`privacy.deleteAll`, flow `PrivacyTests`).

## How to get to it (user POV)

- iPhone: the `Settings` tab. iPad: `sidebar.settings`, the account row at the bottom of the sidebar (label `Settings`).

## Driving it with the journeys harness

Preconditions:

- Demo launch. Relaunches pass `-ARDemoKeepSettings YES`.

- **Open.** `openSettings(app)`. The navigation bar `Settings` shows.
- **Drill down.** Tap a row (`Chat Behavior`, `Privacy`). The navigation bar title matches. Tap `BackButton`; `Settings` shows again.
- **Toggle.** Reveal `settings-show-keyboard` and flip it; its value becomes `1`. Terminate and relaunch with keep-settings: `app.keyboards` is non-empty at launch. Turn it off and relaunch: no keyboard.
- **Theme.** Settings, `Appearance`, tap `Dark`. Mean screen brightness drops below 0.35 while Settings is open. Relaunch with keep-settings: still dark. Repeat with `Light` (above 0.6).
- **Proof.** Journeys `settings` (light and dark passes; a large-text pass of the root), `theme` (one pass), `response-details` (three passes). Look at `page-*`, `keyboard-toggle-*`, `relaunch-*`, `picked-*`, `toggle-*`.

## Gotchas

- The theme journey assumes the CI simulator starts in light appearance. If not, its first assertion fails and says so.
- Do not pass `-ARAppearance` on a relaunch that tests persistence. It overrides the stored theme.
- The Version row in About hides a diagnostics copy after 7 taps. It writes to the pasteboard and is not automated.
- The Settings tab is one page with no `Close` button (flow `SidebarTests`). The iPad sheet has one.
- On iPhone `openSettings` first pops the open chat (Back to the list, where the tab bar is). The `response-details` journey therefore reopens its chat from the Chats tab after each toggle. That change is pushed and not run yet.
