# Entry points

Ways into the app that are not a tap on its icon: Siri and Shortcuts actions, Control Center and Lock Screen controls, the Share extension, the clipboard offer, and Paper's "Read text". Only the in-app parts can be driven here.

## Sub-features

- `entry-settings-page` Settings, Shortcuts & Controls lists the Siri phrases (for example "Fix my English with AnyRouter") and each way to reach the app, with how to add it. Driven.
- `entry-clipboard` copied text makes the chat offer quick actions (for example `composer.suggestion.preset.fix-english`); one tap sends the copy and the message carries `message.clipboard-badge`. Driven by flow `ClipboardQuickSendUITests` with `-ARDemoClipboard YES`.
- `entry-read-text` the composer's `composer.read-text` opens Paper on its device reader (see apps.md).
- `entry-intents` App Intents: Ask AnyRouter, Reply to this, Fix my English, Run preset, Summarize, Translate, Ask with model, Read Text from Image, New chat, Start voice, Read text. Not driven.
- `entry-controls` Control Center and Lock Screen controls (`Controls/`). Not driven.
- `entry-share` the Share extension (`Share/`, App Group `group.oneni.anyr.app`). Not driven.

## How to get to it (user POV)

- Settings tab, `Shortcuts & Controls`.
- Shortcuts app or Siri for intents. Control Center or the Lock Screen for controls. The share sheet of another app for the extension.

## Driving it with the journeys harness

Preconditions:

- Demo launch.

- **Settings page.** Flow `ShortcutsSettingsTests`: open the page; `settings-shortcuts` exists; a label containing "Fix my English with AnyRouter" exists; scroll to "Read text from a photo"; a label containing "How to add" exists.
- **Clipboard.** Flow `ClipboardQuickSendUITests`: the runner puts text on the pasteboard, taps `composer.suggestion.preset.fix-english` (and `Allow Paste` if iOS asks); `message.clipboard-badge` appears and the offer is gone.
- **Proof.** Flow result lines only.

## Gotchas

- Intents, controls and the Share extension are verified-unreachable here. XCUITest drives only the app under test. Siri, Shortcuts, Control Center, the Lock Screen and other apps' share sheets are system surfaces. The prerequisite is a real device or a Simulator session with those apps driven by hand. Do not report them as verified through the Settings page.
- The Share extension degrades with a message where App Groups are unavailable (a free-Apple-ID sideload). CI builds are unsigned, so that path is not exercised.
- Intent behavior is covered by unit tests (`Tests/`), not by this skill.
