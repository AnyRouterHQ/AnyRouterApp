# Composer and keyboard

The input at the bottom of the chat: a + menu, a growing text field, and one round button that is voice when the field is empty, Send when there is text and Stop while a reply streams.

## Sub-features

- `composer-focus` tapping the field raises the keyboard.
- `composer-send` text enables `Send`; sending shows the user message and the reply.
- `composer-dismiss` tapping the message area dismisses the keyboard.
- `composer-round` the round button goes `Voice input`, then `Send`, then `Stop` (flow `ChromeTests`, needs `-ARDemoStream 1000@20` to see Stop).
- `composer-queue` messages sent while a reply streams go out in order (flow `QueueTests`).
- `composer-slash` "/" as the first character lists the commands (`mention.command/<name>`); a whole command and `Send` runs it and sends nothing (flow `SlashCommandTests`). A pasted command is text.
- `composer-keyboard-on-launch` the setting "Show keyboard on launch" focuses the field at launch (journey `settings`).

## How to get to it (user POV)

- Tap the field (`composer.input`). Choose `Send`, or press Return on a hardware keyboard (Shift-Return adds a line).
- The + button is labeled `Add`. Its menu holds Presets, Photos, Camera, Files and Tools (see attachments.md).

## Driving it with the journeys harness

Preconditions:

- Demo launch on the home screen.

- **Focus.** Tap `composer.input`. `app.keyboards` becomes non-empty.
- **Type.** `typeText("Hello there")`. The button labeled `Send` exists and is enabled.
- **Send.** Tap `Send`. The static text `Hello there` and the reply text `This is a demo reply.` (a text view, found with `app.replyText(...)`) appear.
- **Dismiss.** Tap the message area at normalized offset (0.5, 0.3). `app.keyboards.count` becomes 0.
- **Proof.** Screenshots `typed`, `sent-and-replied`, `keyboard-dismissed`. Journey: `composer`.

## Gotchas

- The field is a vertical-axis TextField and can surface as a text view. Use the `composer.input` id through `descendants(matching: .any)`.
- At large text the field can still be catching up after `typeText`. The journey waits up to 20 s for the whole text.
- The demo engine answers instantly. Without `-ARDemoStream`, the Stop button never shows.
- Tapping the lower part of the screen can hit the composer and refocus it. Tap above the middle.
