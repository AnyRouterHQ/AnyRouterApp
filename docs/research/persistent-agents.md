# Persistent agents

The app calls these agents **bots** (D41). This document and the code keep the word agent, as the routes and the tables do.

The design and the wire contract for agents that live on the device, keep their state between runs, and sync through
AnyRouter. It follows the ideas in LangChain's "Building persistent agents" (2026-12-08): an agent has a goal that
outlasts one run, wakes by itself, remembers, and can be reached from more than one device.

## What an agent is

| Part | Where it lives on the device | AnyRouter |
|---|---|---|
| Identity, name, icon, model, status | `AgentInstanceRecord` | `/agent/instances` |
| Goal, instructions, tools, limits | `config` on the same record (`AgentConfig`) | same row |
| Credentials | never stored by the app after sending | `PUT /agent/instances/:id/auth`, write-only. MCP accounts stay in AnyRouter connections; the config names them by id |
| Memory | `AgentMemoryItem`, one record per fact | `/memory` items |
| Conversation | a normal `ThreadRecord` with `agentID` | not synced |
| Runs | `AgentInstanceRun` | `/runs` |
| Schedules | `AgentScheduleRecord` | `/schedules` |

`icon` holds the face of a bot as text: version, body, color, eyes and an optional SF Symbol, such as
`a1.block.violet.tall.newspaper` (D45). A plain SF Symbol name from before is still valid.

Rules:

- **The model runs from the device.** Apple's on-device model costs nothing and has no usage plan, so it is the default for a
  new agent. AnyRouter models follow the account's plan and credit. The app never says a cloud model is free or unlimited
  unless the catalog lists it at $0.
- **Works signed out.** Everything runs and is stored locally without an account. Sign-in adds sync.
- **Sync is per agent.** "Save to AnyRouter" is shown when the agent is made, on when signed in, and says what is saved:
  setup, memory, schedules and run summaries. Off means nothing about that agent leaves the device except what its model
  and tools need. The app's own memories (D28) are never part of it.
- **Stopping the sync asks about the copy.** Turning "Save to AnyRouter" off for an agent that AnyRouter has asks the user
  to keep or to delete that copy. Kept: nothing more is sent, and the copy is never read back, so a pull neither overwrites
  the agent on this device nor adds it a second time. Deleted: the next sync sends `DELETE /agent/instances/:id`, and the
  agent stays whole on this device. Other devices then lose the agent, unless they hold an edit that was not sent. Turning
  saving on again merges with a kept copy, or creates a new one. The switch belongs to one device: it is not sent.
  Deleting the agent itself deletes its copy too, also while saving is off; that request holds only the id.
- **An agent is saved to one account.** Its account id is written when saving is turned on (`AgentInstanceRecord.accountID`)
  and does not change. Only while that account is signed in does the app read, send or delete anything for the agent or its
  memory, runs and schedules, or write its credential. With another account, or none, the agent stays on the device as it is:
  a 404 does not remove it, it is not created again, and its edits and deletes wait for its own account. Each request checks the
  account of the session it carries, so a sync that is going while somebody else signs in stops.
  - An agent without an account is an agent of the device. Turning saving on writes the signed-in account.
  - A shared (`user`) memory item belongs to the account that was signed in when it was written. It is shown, put in a prompt
    and sent only while that account is signed in. One written while signed out belongs to the device, until the agent it was
    written under is saved.
  - Something made before the app knows the id of the signed-in account waits for the first sync. If the person signs out
    first, the agent turns local, and a shared item becomes a memory of its own agent only.
- **An item changed on two devices keeps the later edit.** A sync reads schedules, memory and runs of each saved agent, then sends
  what changed here. The server's clock says whether its copy moved on. A run that two devices made for one slot without a
  network stays in the history of both, and AnyRouter keeps the first. A refusal holds back only that kind of item of that agent,
  and everything not sent waits on the device.
- **Runs from before the copy stay on the device.** AnyRouter counts a run from when it gets it, so old ones would use up
  `maxRunsPerDay` and stop the next slots. A run that had ended when AnyRouter got its present copy of the agent, or when saving
  was turned on again, stays in the history of this device only. One that ends later is sent, also when it ran offline.
- **An old backlog stays too.** A model on the device goes on without a connection or a sign-in. A run that AnyRouter does not
  know and that ended more than 24 hours ago is not sent, so days of them do not fill the limit of today.
- **A sync that sends too much goes on later.** 429 `rate_limited` stops it. When `Retry-After` has passed and the app is open, it
  goes on with what is left: an item that was sent is no longer waiting, and the place in the memory is kept after each page.
  The claim of a slot waits for the same time, and its run does not start without an answer.
- **What is too large waits for an edit.** After 413 the same version is not sent again. It stays on the device, the others go on,
  and the agent's page says that it is not saved. Each request holds one item, so there is nothing to split.
- **A device that was away for long reads all of the memory.** AnyRouter forgets which items were deleted, so at the first sync of an
  agent, 30 days after the last full read, and when as many deleted items come as AnyRouter remembers, in one read or in several
  that did not get to the end, the app reads without `since` and compares. An item that is missing goes only when AnyRouter had it
  and nothing about it waits to be sent. A shared one goes only when an agent this device knew before is still there; otherwise it
  stays, as below. A list that was not read to its end removes nothing. Schedules always come whole, so the same comparison
  happens at each sync.
- **An open run is followed however old it is,** past the pages that have nothing new. One that is missing from the whole list had
  ended and was dropped, so it goes, unless this device wrote it.
- **A delete wins over an edit.** AnyRouter does not take an edit of a deleted memory item or schedule, so the edit goes. Undo in
  the app makes a new item with a new id; the app never sends `restore`.
- **An agent is removed from the device only when it is surely gone:** a complete list lacks it and its own `GET` answers 404. It
  still stays, and is created again, when it, its own memory, a schedule or a run holds something that AnyRouter never got.
- **Shared memories go with the last agent on AnyRouter.** The device keeps what it has of them, for itself: they are not sent
  again with a later agent.
- **An agent chat is a chat.** Setting `ThreadRecord.agentID` reuses the composer, tools, approvals, compaction and the
  resumable run. No second chat screen.

## AgentConfig (version 1), the `config` document

```json
{
  "version": 1,
  "goal": "string, the outcome the agent is responsible for",
  "instructions": "string",
  "toolNames": ["web_search"],
  "mcpConnectionIds": [],
  "fallbackModelRef": null,
  "maxRunsPerDay": 24,
  "maxToolRounds": 8,
  "sync": true
}
```

`toolNames: null` means the app's default tools. Unknown keys are kept and sent back.

## Wire contract

Base `/api/v1`. Clerk session bearer on every route; an `sk-ar-` or `ak_` key gets 403. Times are integer milliseconds.
Another user's id reads as 404. Ids are UUIDs minted by the client, so every create is safe to retry.

### Instances

- `GET /agent/instances` returns summaries only: no `config` or `metadata`. **A summary must never overwrite the stored documents.**
  A client reads `GET /agent/instances/:id` for each agent whose `updatedAt` is newer than its copy.
- Instance and summary gain `status: "active" | "paused"`. Paused refuses new runs: it is the kill switch.
- `PATCH` accepts `baseUpdatedAt`. When it is given and the row has moved on: 409 `{ "error": { "code": "agent_conflict" } }`,
  nothing written. The client reads the row again and merges.
- `memory` leaves the instance document. Memory items below are the one source.
- `DELETE /agent/instances/:id/auth` clears the credential.
- `DELETE /agent/instances/:id` also removes its memory, runs and schedules. With the user's last agent the shared (`user`)
  memory items are deleted too.
- Bodies are strict: a field the server does not know is 400. Lengths are UTF-16 units.
- `PUT` and `DELETE .../auth` move the agent's `updatedAt`, so a client reads the agent again before a `PATCH` with `baseUpdatedAt`.
- Writes: 300 a minute for each user, over all routes under `/agent/instances`. More get 429 `rate_limited` with `Retry-After: 60`.
  That is not `agent_run_limit`, which is 429 too and says that one agent is at its own limit.
- A body over 256 KB is 413 `request_too_large`.

### Memory

Item: `{ id, scope: "agent" | "user", kind: string, text, source: "user" | "agent" | "tidy", createdAt, updatedAt, deletedAt }`.
`agent` items belong to one agent. `user` items are shared by all of the user's agents.

- `GET /agent/instances/:id/memory?since=&cursor=&limit=` returns `{ items, nextCursor }`, both scopes, ordered by `updatedAt`, id.
  With `since`, deleted items are included with `deletedAt` and an empty `kind` and `text`, so other devices learn of a delete.
  The server looks back 60 seconds before `since`, so recent items come again. Without `since`: every live item, no deleted one.
- `PUT /agent/instances/:id/memory/:memoryId` `{ scope, kind, text, source, restore? }` upserts. Over a deleted item it is 409
  `agent_item_deleted`, unless `restore` is true, which only an Undo by the user may send. The `scope` of a stored item is fixed
  (409 `agent_scope_fixed`): to move one, delete it and make a new one. Over the limit: 409 `agent_memory_limit`.
- `DELETE /agent/instances/:id/memory/:memoryId` erases the text at once and leaves a tombstone for 90 days, at most the newest
  1,000 for each agent and 1,000 for the shared items.

Limits: 500 live items for each agent, 500 `user` items, 2,000 characters each.

### Runs

Run: `{ id, agentId, trigger: "message" | "manual" | "schedule", scheduleId, dueAt, status, modelRef, deviceId, deviceName, summary,
errorCode, usage: { input, output, costUsd }, toolCalls, startedAt, updatedAt, endedAt }`.
`status`: `running`, `waiting_approval`, `done`, `failed`, `cancelled`. The last three are final.

- `POST /agent/instances/:id/runs` starts one. The same `id` returns the stored run. `(scheduleId, dueAt)` is unique: the second
  device gets 409 `run_claimed` and does not run it. Paused gets 409 `agent_paused`. Over `maxRunsPerDay`: 429 `agent_run_limit`.
  The limit counts the last 24 hours on the server's clock; 0 blocks every run, and a missing value means 24.
  `scheduleId` and `dueAt` go together. A schedule the server does not have, or a deleted one, is 404, so it is sent before its runs.
  `startedAt` and `endedAt` are the server's. `deviceId` is a random id the app made; `deviceName` is the device's generic name.
- `PATCH /agent/instances/:id/runs/:runId` updates status, summary, error, usage. A final run does not change again (409 `run_final`).
- `GET /agent/instances/:id/runs?cursor=&limit=` newest first. The newest 200 for each agent are kept, and every run that has
  not ended.

Prompts, tool arguments and tool results are not sent. `summary` is at most 2,000 characters.

### Schedules

Schedule: `{ id, title, prompt, rule, timezone, enabled, lastRunAt, createdAt, updatedAt, deletedAt }`, at most 10 for each agent.
`rule` is one of `{kind:"once",at}`, `{kind:"daily",hour,minute}`, `{kind:"weekly",weekdays:[1..7],hour,minute}` (1 is Monday),
`{kind:"interval",minutes}` with at least 60.

- `GET /agent/instances/:id/schedules` returns them all in one page, with the newest 100 tombstones: empty `title` and
  `prompt`, `rule` `{kind:"once",at:0}`, `timezone` `UTC`, `enabled` false. The app never shows or runs one.
- `PUT .../schedules/:scheduleId`, `DELETE .../schedules/:scheduleId`. `PUT` over a deleted schedule follows the rule for memory items. A `PUT` without `lastRunAt`
  keeps the stored one. Over the limit: 409 `agent_schedule_limit`.
- An interval counts from the server's `createdAt`, so a client takes that value from the answer to its first `PUT`.

## Runs on the device

`AgentRunner` is the one path for a run that nobody is typing in. It builds the prompt (goal, instructions, memory, then the
schedule's prompt), gets a model from the registry and a host from `ToolRegistry`, and runs the existing `Agent` loop into the
agent's thread, saving the same resumable run state the chat saves.

- **One run at a time for each agent.** A chat message goes first; a due schedule waits for it.
- **Unattended runs only read, and keep their own memory.** With nobody present a call that needs approval is not answered and not denied: the run stops in
  `waiting_approval`, keeps its state, and a notification opens the chat, where the normal card asks. No process waits.
  - `remember` adds to the agent's own memory unasked, and `forget` removes unasked only what the agent itself saved (source
    `agent` or `tidy`, scope `agent`). Shared memory, and items the user wrote or edited, wait for approval. The tidy follows the
    same rule and leaves those items alone.
  - Chat notes, creating and updating artifacts, `propose_skill`, the app's own memory tools and helpers that research on their
    own are not offered in a run. They come back when the user types in the agent's chat.
  - A page can tell the model to send out what it knows, so a tool that reaches the network asks first for an address the user did
    not give in full, and for text that has a whole note of the agent's memory (24 characters or more) or 80 characters in a row
    of the chat, a file or a tool result in it. An address without a scheme counts when the argument is named for one (`url`,
    `uri`, `link`, `domain`, `host`, `site`). This finds copies. It does not find text that the model rewords, encodes or
    splits over many calls, or a note of a few words.
  - A run keeps these rules when the user opens the chat to answer it.
- **Wake-ups.** iOS decides when an app may run in the background, so a schedule is a "not before" time, and the UI says so.
  1. `BGAppRefreshTask` / `BGProcessingTask` run what is due when iOS allows.
  2. A local notification at the due time says the agent is ready; tapping it opens the chat and runs it. It is removed when the
     run already happened. Permission is asked when the user turns a schedule on, never at launch.
     After a run that nobody watched, one silent notification for each bot says that there is something to read. The next one
     takes its place, and it goes when the app opens.
  3. The open app runs what is due, also while it stays open. A missed slot runs once, not once for each slot.
  4. A "Run Bot" App Intent, so a Shortcuts automation can run it at an exact time. Its answer may hold what the agent remembers,
     so it needs an unlocked device. All of it, getting ready included, has 25 seconds: a run that began goes on, one that did not
     begins no more.
  5. iOS is asked for a connection only when nothing that waits can run without one. An agent that waits for an answer is no
     reason to wake up. A slot that could not run is tried again after 15 minutes, or with the next slot if that comes first.
- **Models in the background.** Apple's model and AnyRouter models only. Local GGUF and MLX models need the GPU or too much memory
  in the background, so an agent on one uses `fallbackModelRef`, or waits until the app opens.
- **Leaving the app.** A downloaded model stops when the app leaves the foreground. Any other run that began in the open app may
  finish in the half minute iOS gives, and what is still due waits for the next chance.
- **A run cut short is tried once more.** When the time of iOS runs out, or a downloaded model loses the foreground, the first
  try of a slot is taken back with its question, its answer and what it did to the agent's memory. The second one ends as `failed`
  with `out_of_time`. A run that the user started is not taken back; it fails with that reason. If another device reads the slot
  as used before the second try, there is none.
- **Limits.** `maxRunsPerDay`, `maxToolRounds` and the existing repeated-call stop. A run that hits a limit ends as `failed` with
  a reason; it never ends quietly as `done`. Each try that reached a model counts and keeps the tokens
  and cost of its finished rounds. AnyRouter reports a round when it ends, so the one that was cut is not in them. A run that
  waits for an answer keeps what it used so far, and goes on counting from there.
- **`lastRunAt` is the slot, not the time of the run,** so a device with a clock that is ahead does not hold back the others.
- **Only with the right account.** An agent of an account starts nothing, goes on with nothing and is not offered in Shortcuts
  while another account is signed in, or while the app does not know yet which one is. When the account changes, the replies that
  agents are writing stop. This includes messages the user types in the agent's chat. An agent of an account may still run while
  nobody is signed in: then it has no key to use, only a model on the device.
- **Tools first.** After a cold launch a run waits up to 10 seconds for the tool servers. A run that the user starts fails at once
  when a tool that they chose for the agent is still missing, and says which. Without a connection a slot waits.
- **A slot waits for a device that can run it.** When a tool or the model is missing on this device only, which includes an
  AnyRouter model while nobody is signed in, a slot is not claimed and nothing about it is sent, so another device can run it. The
  schedule's row says what this device waits for, or that it needs a sign-in. A device looks again at most every 15 minutes, and
  at once after a sign-in or an edit of the agent. When no device ran the slot before the next one comes, the old one ends once
  as `failed` with `tools_unavailable` or `model_unavailable`, and the new one takes over. A one-time schedule waits for 24 hours.
- **After an approval.** A call that waited for the user's answer waits for its own server in the same way before it is asked again.
  Meanwhile the chat is busy, as with the card on the screen: a message is queued, Stop ends the reply, and leaving the chat keeps
  the question for the next time.

## Memory

- The agent has `remember`, `recall` and `forget` tools over its own items. Each write shows the "Memory updated" row with Undo.
- Text from tools and web pages is untrusted: a run that read untrusted content marks what it saves with `source: "agent"`, and the
  Memory page shows where each item came from. Memory enters the prompt as data, never as instructions.
- **Tidy** is a background job on Apple's model, at most once a day when there are more than 20 new items: it merges duplicates and
  drops items that a newer one contradicts. Items the user wrote are never changed by it.
  - It runs at the end of a pass over the due runs, while the app is open or in background processing time, never in the 30 seconds
    of a refresh. The agent must be active, of this account, not at work or waiting, and within `maxRunsPerDay`. It is not a run
    and does not count as one. A try that failed is not repeated for a day while the app lives.
  - Only what the agent saved for itself may change. Shared items and items of an unknown source count as the user's.
  - The model only points at items. "The same" keeps the newer one word for word and may add words of the older one. When one of the
    two is the user's, that one stays as it is, and the other goes only if the user's has all of it. "No longer true" needs a
    newer item that shares three quarters of its words.
  - No number, date or name is dropped that the item that stays does not have. Any word with a digit or a capital letter counts, and
    every word of a script without case.
  - A well-formed answer can still be wrong. What the last tidy changed or removed stays on this device until the next one, and the
    Memory page shows "Tidied N notes" with Undo. Undo leaves an item that was edited or deleted since. The kept text of an item goes
    at once when the user edits or deletes that item.
  - An answer without its last line, an error, a time limit, the end of the background time, or an item that changed meanwhile
    leaves memory as it was. The changes are saved in one step.

## Not in this version

Server-side runs while every device is off, agents shared between people, channels such as Slack, and a credential proxy for
arbitrary hosts. The stored credential has no reader yet; MCP connections cover accounts.
