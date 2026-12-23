# Reply parts

What a reply is made of and what you can do with it. A reply is a list of parts: reasoning, tool steps, a subagent card, text, files and photos, a compaction marker. Under it sits a footer. A failed reply stays in the chat with one plain sentence and an action.

## Sub-features

- `reply-reasoning` `reasoning.row` ("Thought for 12s") opens `reasoning.text`.
- `reply-tools` `tool.chain` folds the calls into one line; open it for `tool.row` rows ("Searched the web for ..."); a row opens to its result.
- `reply-subagent` `subagent.card` ("Subagent · Research · 4 steps") opens to the model and steps.
- `reply-compaction` `compaction.divider` opens `compaction.summary`. Right after Compact Now the note is an open card instead (`compaction.card`, `compaction.undo`), until the next question.
- `reply-photo` `attachment.<file>` opens `image-viewer`.
- `reply-sources` `reply.sources` ("5 sources") opens the Sources sheet.
- `reply-details` the footer's price or more button (`reply.more`) opens "Reply details" with `reply.details.copy-all`.
- `reply-memories` `reply.memories` opens "Memories used"; swipe a memory for Forget.
- `reply-failure` `reply-failure` shows a sentence, `reply-failure.retry`, Details (`reply-failure.detail`) and Copy; it survives a relaunch; Retry replaces it.
- `reply-report` long-press the reply text, choose Report Reply, pick a reason in "Report this reply", see "Thanks. Your report was sent."
- `reply-footer` `reply.copy`, `reply.share`, `reply.readAloud`, `reply.regenerate`.

## How to get to it (user POV)

- Open a chat that has such a reply. Demo chats: `Reply parts` (`-ARDemoParts YES`), `Latest Swift news` (`-ARDemoTools YES`), `Swift actors with sources` (`-ARDemoSources YES`), `Switch models in a chat`.
- Failure: `-ARDemoFail rateLimited`, send a message.

## Driving it with the journeys harness

Preconditions:

- Demo launch with the flag named in the sub-feature. Open the chat from the Chats list (`app.revealSidebar(whenVisible: row)`, then tap the row).

- **Reasoning, subagent, compaction, photo.** Flow `ReplyPartsTests`: scroll the element into view (swipe down, then up), tap it, assert the opened id.
- **Tools.** Flow `ToolRowTests`: open `Latest Swift news`, tap `tool.chain`, tap the `tool.row` whose label begins "Searched the web for". The result text "typed throws everywhere" appears only after the tap.
- **Sources, details, memories.** Flow `ReplySheetsTests`.
- **Failure.** Flow `ReplyFailureTests`: send with `-ARDemoFail rateLimited -ARDemoStore fresh`; relaunch with `-ARDemoStore keep`; the failure is still there; Retry gives `This is a demo reply.` once.
- **Report.** No test drives it. Recipe, unproven: long-press the reply text (`app.replyText("Key points:").press(forDuration: 1.0)`, as flow `ReplySelectionTests` does for Copy), tap `app.menuItems["Report Reply"]`, pick a reason in the dialog, assert the alert "Thanks. Your report was sent."
- **Proof.** Flow result lines only. No journey and no screenshots yet.

## Gotchas

- Report Reply lives in the text-selection menu, not the footer. It is offered on a reply that is not streaming. In demo mode the send is a no-op, so the alert proves the dialog, not the server call (`POST /api/v1/me/report`).
- The report menu item is a system edit-menu action. Whether `menuItems["Report Reply"]` resolves on iOS 26 is unproven. Expect to adjust the query.
- Reply text paragraphs are text views. Find them by value with `app.replyText(...)`, not as static texts.
- The demo engine never produces reasoning, tools or sources by itself. The seeded chats do. A new reply cannot be made to show them.
