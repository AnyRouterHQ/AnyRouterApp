# Chats

The thread list. iPhone: the Chats tab, a plain list with a search field, Pinned and the rest by date, and a compose button. iPad: the sidebar column with the same rows.

## Sub-features

- `chats-list` Pinned and Recents sections; rows are at least 44 pt tall and show a date.
- `chats-search` iPhone: the field `Search chats` in the list filters it. iPad: `sidebar.search` opens a sheet with the keyboard up; `Close` returns. Archived chats (`chats.archived`) is the first row on iPhone and the last row of View all on iPad.
- `chats-open` tapping a row pushes the chat; `Chats` (the back button) returns to the list.
- `chats-new` `sidebar.compose` starts a blank chat; the chat is listed after its first send.
- `chats-context` More (`chat.more`) › Context (`chat.context`) opens the sheet with `context.heading` and a row for each part (`context.part.<part>`). Files and pages has `context.take-out` and `context.put-back`; `context.compact` compacts and closes the sheet (flow `ChatContextFlowTests`).
- `chats-menu` long-press a row for Pin, Rename, Share, Archive, Delete (`thread.menu.<id>`); Delete asks first.

## How to get to it (user POV)

- Launch the app, then choose `Chats` in the tab bar, or press Back (`Chats`) inside a chat.
- iPad: the column is open in landscape and tucked away in portrait (system sidebar toggle).

## Driving it with the journeys harness

Preconditions:

- Demo launch. `-ARDemoNoPins YES` removes the pinned chat.

- **Open the list.** `openSidebar(app)`. `sidebar.compose` is on screen; `Explain Swift actors` and the pinned `Trip ideas for Lisbon` are listed.
- **Search.** `app.openChatSearch()`. The search field `Search chats` is focused. Type `swift`: `Trip ideas for Lisbon` leaves, `Explain Swift actors` stays.
- **Open a chat.** Tap the `Explain Swift actors` result. The reply text `Key points:` is visible.
- **New chat.** Tap `New chat` (`chat.new` inside a chat). `home.greeting` shows.
- **Menu.** Flow `ThreadActionsTests`: long-press `Dinner with chickpeas`; Pin becomes Unpin, Rename shows the new name, Delete asks and Cancel keeps it. `ThreadMenuTests`: Archive moves it to Archived chats.
- **Proof.** Journey `drawer` (the name is from the old drawer): screenshots `drawer-open`, `search-open`, `search-filtered`, `thread-opened`, `new-chat-home`.

## Gotchas

- The journey id `drawer` and `openSidebar` now mean the Chats list. There is no drawer or dim layer on iPhone.
- While a chat is open, the list's buttons stay in the tree behind it. Test position, not `exists`.
- The row is a button whose label is the title. Match labels, not the static text, when tapping.
- The chat's top bar holds only Back, the model title, More and New chat (flow `ChromeTests`). The start screen hides New chat.
