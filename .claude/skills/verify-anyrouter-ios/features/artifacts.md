# Artifacts

Pages, notes, sheets and documents the chats made, plus the signed-in user's list on AnyRouter. One list, one tap to draw any of them inside the app.

## Sub-features

- `artifacts-list` the Artifacts row (`sidebar-artifacts`) at the top of Apps opens two sections: "On this device" and "On AnyRouter". A published device artifact is one row, not two. Rows are `artifacts.row.<id>`.
- `artifacts-viewer` Markdown shows as text (`artifacts.viewer.text`), a page in a web view (the page's own file), an AnyRouter-only artifact in AnyRouter's viewer (`artifacts.viewer.web`). `artifacts.open` links to its page on AnyRouter and shows only for a published one.
- `artifacts-card` a reply that made an artifact shows `artifact.card.<id>` (at least 44 pt tall); tapping it opens the viewer.
- `artifacts-publish` `artifacts.publish` asks "Publish to AnyRouter?" first. After Publish, `artifacts.open` shows and the publish button is gone.
- `artifacts-signed-out` signed out, device rows stay and the AnyRouter section shows `artifacts.signin`.

## How to get to it (user POV)

- iPhone: the `Apps` tab, then the `Artifacts` row. iPad: the sidebar row `sidebar-artifacts`.
- From a chat: tap the artifact card under a reply.

## Driving it with the journeys harness

Preconditions:

- Demo launch seeds two device artifacts (`Lisbon in three days` page, `Launch notes` Markdown) and three on AnyRouter (`Model price sheet`, `Launch checklist`, and the published copy of the page). `-ARDemoArtifactChat YES` adds the chat `Notes for the launch` with a card.

- **List.** Open Apps, tap `sidebar-artifacts`. The navigation bar `Artifacts` shows. The rows `pageRow`, `notesRow`, `sheetRow`, `checklistRow` (ids in the flow) are listed.
- **Open each.** Tap the notes row: `artifacts.viewer.text` exists and `artifacts.open` does not. Tap the page row: a web view draws a label containing `Alfama`. Tap the price sheet: `artifacts.viewer.web` and the text "Drawn by AnyRouter" show and the app stays in the foreground.
- **Publish.** Open the `Notes for the launch` chat, tap its card, tap `artifacts.publish`, confirm the alert with `Publish`.
- **Proof.** Flow `ArtifactsFlowTests` saves `<device>/artifacts/NN-<name>.png` (list, markdown, page, anyrouter-only, reply-card, publish-ask, published, signed-out) and audits each screen twice.

## Gotchas

- Run it as a flow: `run.sh none ArtifactsFlowTests`. There is no journey.
- A device page draws from its own local file. For an AnyRouter-only artifact, demo mode serves canned content (it contains "Drawn by AnyRouter"). Real rendering of AnyRouter's viewer is not proven.
- The signed-out list skips the clipped-text audit on purpose (the screenshot shows whole rows). Do not read that as a pass for clipping.
- Publishing is faked in demo mode. The server side is not exercised.
