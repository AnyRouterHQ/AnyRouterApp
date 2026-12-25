# Model picker

The sheet (iPhone) or popover (iPad) opened from the model pill: search, three scopes (Cloud, On-device, Local), a Free section, a checkmark on the selected model, fit badges for local models, a "Not available" list with reasons, and a sign-in row when signed out.

## Sub-features

- `picker-open` opens from the pill (`Model`).
- `picker-tabs` a segmented control with `Cloud`, `On-device` and `Local`. On-device lists `model-row.apple/foundation` and has no filter button. Apple's Private Cloud Compute (`model-row.apple/pcc`, `-ARDemoPCC available`) is under Cloud, because messages leave the device. Local lists the downloaded models and `model-picker.browse`.
- `picker-search` `Search models` filters by name.
- `picker-select` choosing a row closes the picker and updates the pill.
- `picker-switch-mid-chat` the next message uses the new model and the chat shows a `chat.event.model` line.
- `picker-free` the Free section (`model-picker.free`) and the free-only filter (flow `ModelPickerTests`).
- `picker-unavailable` `model-picker.not-available` lists what cannot be used and why (flow `ModelPickerTests`).

## How to get to it (user POV)

- Tap the title button `Model` in the chat top bar. Its accessibility value is the selected model name.

## Driving it with the journeys harness

Preconditions:

- Demo launch, signed in. The pill starts on `AnyRouter` (the router picks the model).

- **Open.** Tap `Model`. `app.tabsControl` appears.
- **Tabs.** Tap `On-device`: `model-row.apple/foundation` exists. Tap `Local`: `model-picker.browse` exists. Tap `Cloud`: cloud rows `model-row.anyrouter/<provider>/<model>` show.
- **Filter and select.** Tap `Search models`, type `sonnet`, tap `model-row.anyrouter/anthropic/claude-sonnet-4-6`. The pill value is `Claude Sonnet 4.6`.
- **Switch mid-conversation.** Send a message, reopen, choose `Gemini 2.5 Pro`, send another. Two `This is a demo reply.` texts exist and `chat.event.model` shows.
- **Proof.** Screenshots `picker-on-device-tab`, `picker-local-tab`, `picker-anyrouter-tab`, `picker-anyrouter-filtered-*`, `chose-claude`, `first-reply`, `second-reply-after-switch`. Journey `model-picker`.

## Gotchas

- The demo engine does not say which model answered. The pill value and `chat.event.model` are the proof, not the reply text.
- A sheet closes with `Close`. The iPad popover closes with a tap outside it.
- The signed-out row (`model-picker.sign-in`) needs `-ARDemoSignedOut YES`. No journey covers it.
- The chat picker has no kind control (flow `ModelKindPickerTests`). The kind control (`model-picker.kind`) shows only where an app needs more than one kind.
- At large text the picker truncates long model names. Judge from the screenshot.
