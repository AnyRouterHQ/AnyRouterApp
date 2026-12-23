# Home

The empty chat a user sees on a new chat: logo, greeting, a subtitle naming the model, and a short list of starter rows above the composer.

## Sub-features

- `home-greeting` the greeting is a button (`home.greeting`).
- `home-tip` tapping the greeting swaps the subtitle (`home.subtitle`) for a tip.
- `home-subtitle` names the active model, for example "Using Apple Intelligence · on device".
- `home-starters` at most three rows (`composer.suggestion.preset.<id>`), then a More row (`composer.suggestion.more`). Tapping a row fills the composer and focuses it.
- `home-mode` the mode of the chat (`chat.more`, then `chat.mode`: `chat.mode.chat` or `chat.mode.task`) changes which starters show.

## How to get to it (user POV)

- Launch the app with no chat to restore. A relaunch can reopen the last chat instead (flow `ResumeTests`).
- Choose `New chat` (`sidebar.compose` on the Chats list, `chat.new` inside a chat).

## Driving it with the journeys harness

Preconditions:

- Demo launch. No chat selected.

- **Greeting.** Wait for `home.greeting`. The composer (`composer.input`) is on screen.
- **Tip.** Tap `home.greeting`. The label of `home.subtitle` changes.
- **Starters.** Flow `LauncherTapTests`: every starter row, tapped in the middle and near each edge, leaves the full prompt in the field, the field focused, the keyboard up and nothing sent. It runs in both modes. `selectMode("Task")` or `"Chat"` chooses it in the Mode menu.
- **Proof.** Journey `composer`, steps `home` and `home-tip`, then `audit(app, "home")`, in all three passes.

## Gotchas

- Demo data launches in Task mode, because the demo model takes tools. The starters differ by mode, so assert that rows exist and follow the mode, not which ids appear.
- The tip tap is not announced as a button (hint "Shows a tip"). Only the composer journey covers it.
- The starters are a plain list, not chips. Chips (`composer.suggestion.*`) appear only inside a chat, above the field.
