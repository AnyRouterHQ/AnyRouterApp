# Persistent agents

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
  network stays in the history of both, and AnyRouter keeps the first. When a kind of item is refused, it is not asked for again
  in that sync, and everything not sent waits on the device.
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
- `DELETE /agent/instances/:id` also removes its memory, runs and schedules.

### Memory

Item: `{ id, scope: "agent" | "user", kind: string, text, source: "user" | "agent" | "tidy", createdAt, updatedAt, deletedAt }`.
`agent` items belong to one agent. `user` items are shared by all of the user's agents.

- `GET /agent/instances/:id/memory?since=&cursor=&limit=` returns `{ items, nextCursor }`, both scopes, ordered by `updatedAt`, id.
  With `since`, deleted items are included with `deletedAt` and an empty `text`, so other devices learn of a delete.
- `PUT /agent/instances/:id/memory/:memoryId` `{ scope, kind, text, source }` upserts.
- `DELETE /agent/instances/:id/memory/:memoryId` erases the text at once and leaves a tombstone for 90 days.

Limits: 500 live items for each agent, 500 `user` items, 2,000 characters each.

### Runs

Run: `{ id, agentId, trigger: "message" | "manual" | "schedule", scheduleId, dueAt, status, modelRef, deviceId, deviceName, summary,
errorCode, usage: { input, output, costUsd }, toolCalls, startedAt, updatedAt, endedAt }`.
`status`: `running`, `waiting_approval`, `done`, `failed`, `cancelled`. The last three are final.

- `POST /agent/instances/:id/runs` starts one. The same `id` returns the stored run. `(scheduleId, dueAt)` is unique: the second
  device gets 409 `run_claimed` and does not run it. Paused gets 409 `agent_paused`. Over `maxRunsPerDay`: 429 `agent_run_limit`.
- `PATCH /agent/instances/:id/runs/:runId` updates status, summary, error, usage. A final run does not change again (409 `run_final`).
- `GET /agent/instances/:id/runs?cursor=&limit=` newest first. The newest 200 for each agent are kept.

Prompts, tool arguments and tool results are not sent. `summary` is at most 2,000 characters.

### Schedules

Schedule: `{ id, title, prompt, rule, timezone, enabled, lastRunAt, createdAt, updatedAt, deletedAt }`, at most 10 for each agent.
`rule` is one of `{kind:"once",at}`, `{kind:"daily",hour,minute}`, `{kind:"weekly",weekdays:[1..7],hour,minute}` (1 is Monday),
`{kind:"interval",minutes}` with at least 60.

- `GET /agent/instances/:id/schedules` (tombstones included), `PUT .../schedules/:scheduleId`, `DELETE .../schedules/:scheduleId`.

## Runs on the device

`AgentRunner` is the one path for a run that nobody is typing in. It builds the prompt (goal, instructions, memory, then the
schedule's prompt), gets a model from the registry and a host from `ToolRegistry`, and runs the existing `Agent` loop into the
agent's thread, saving the same resumable run state the chat saves.

- **One run at a time for each agent.** A chat message goes first; a due schedule waits for it.
- **Unattended runs only read.** With nobody present a call that needs approval is not answered and not denied: the run stops in
  `waiting_approval`, keeps its state, and a notification opens the chat, where the normal card asks. No process waits.
- **Wake-ups.** iOS decides when an app may run in the background, so a schedule is a "not before" time, and the UI says so.
  1. `BGAppRefreshTask` / `BGProcessingTask` run what is due when iOS allows.
  2. A local notification at the due time says the agent is ready; tapping it runs it. It is removed when the run already happened.
  3. Opening the app runs what is due. A missed slot runs once, not once for each slot.
  4. A "Run agent" App Intent, so a Shortcuts automation can run it at an exact time.
- **Models in the background.** Apple's model and AnyRouter models only. Local GGUF and MLX models need the GPU or too much memory
  in the background, so an agent on one uses `fallbackModelRef`, or waits until the app opens.
- **Limits.** `maxRunsPerDay`, `maxToolRounds` and the existing repeated-call stop. A run that hits a limit ends as `failed` with
  a reason; it never ends quietly as `done`.

## Memory

- The agent has `remember`, `recall` and `forget` tools over its own items. Each write shows the "Memory updated" row with Undo.
- Text from tools and web pages is untrusted: a run that read untrusted content marks what it saves with `source: "agent"`, and the
  Memory page shows where each item came from. Memory enters the prompt as data, never as instructions.
- **Tidy** is a background job on Apple's model, at most once a day when there are more than 20 new items: it merges duplicates and
  drops items that a newer one contradicts. Items the user wrote are never changed by it.

## Not in this version

Server-side runs while every device is off, agents shared between people, channels such as Slack, and a credential proxy for
arbitrary hosts. The stored credential has no reader yet; MCP connections cover accounts.
