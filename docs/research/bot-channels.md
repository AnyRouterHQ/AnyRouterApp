# Bot channels

A design. What is built says so in "Order of work", and nothing of it shows (`ChannelsEntry`). A channel is one topic with the user and a few bots that work on it together. The app calls agents bots
(D41); code, routes and tables keep the word agent. It builds on `persistent-agents.md` and `agent-design.md`.

**Read** means read in this repository's code or in Apple's documentation. **Assumed** means to be measured before anything
relies on it.

## The idea in five rules

1. **Code runs the channel, not a conversation between models.** A request goes through fixed steps: plan, tasks, answer. A
   model fills in one step at a time. It cannot start another step, bot or request.
2. **Only the lead or the bot that was addressed wakes up.** The others run only for a task. Bots do not talk to each other: a
   task goes out, a result comes back, and the app carries both.
3. **Every bot keeps its own access, memory and files.** What they share is what the channel holds: its messages, notes and files.
4. **Text from another bot is untrusted,** like text from a web page.
5. **It works with Apple's model only.** Signed out, offline and without cost, with less depth, but with a real answer.

Other assistants with bot groups show what goes wrong without rules 1 and 2: every message wakes every member, and bots repeat
each other and spend the allowance on talking. Rule 3 answers another known problem: bots that share files and logins.

## What exists

| Part | Today | For channels |
|---|---|---|
| Subagents | `delegate_task`: cloud only, the same model, read tools, one summary back (`SubagentRunner`) | Not enough: no identity, no permissions of its own, no device model, and a killed call cannot go on |
| Loop | `Agent` inside `ChatViewModel`: tools, limits, compaction, cost, checkpoints (`AgentRunRecord`) | Reused as it is for each task |
| Runs of bots | `AgentRunner`: one after the other, unattended rules, one more try when cut short | The same rules, a second caller |
| Memory | `AgentMemoryItem`: `agent` items of one bot, `user` items shared by all | A store of its own for the channel |
| Approvals | `ToolApprovalCenter`: one queue, one card for each call; a waiting call survives a relaunch | The card must name the bot that acts and the one that asked |
| Data-out rules | `ExfiltrationGuard`, strict with `AgentKnowledge` in runs nobody watches | Always strict in a channel |
| Sync and claim | Bots, memory, schedules, run summaries; unique `(schedule, due time)` on the run row. Chats are not sent | The same split and the same index |
| Files | One folder for all chats and one for each bot (`WorkspaceFolders`). `workspace_read` runs without asking | A folder for the channel, beside those |

**Why not a tool.** The smallest change would be an `ask_bot` tool beside `delegate_task`. It fits a cloud lead, but not Apple's
model: that one would have to choose it among its four tool slots, the call would hold its session open while another session
runs, and its framework loop cannot be entered again after the app was killed (Read). Steps in code give Stop, limits, resume and
the plan card in one place.

## Data

New fields are optional or have defaults, and the rest is new record types, so SwiftData migrates by itself, as it did for agents.
A fixture of the old store proves it (`AgentStoreFixtureTests`).

| Record | Fields |
|---|---|
| `ChannelRecord` | `id`, `name`, `topic`, `leadID`, `status` (active, paused), `config` (JSON: `members`, limits, unknown keys kept), dates |
| `ChannelRequestRecord` | `id`, `channelID`, `questionID`, `answerID`, `addresseeID`, `status` (queued, planning, working, waitingApproval, answering, interrupted, done, failed, cancelled), `leadRunID`, `away` (bot id and reason), `readOutside`, `steps`, `cards`, work time, tokens, cost, dates, `failure` |
| `ChannelTaskRecord` | `id`, `requestID`, `kind` (part, answer), `position`, `ownerID`, `askedByID`, `instruction`, `state` (planned, running, waitingApproval, done, failed, skipped, cancelled), `modelRef`, `result`, `readOutside`, `usesOwnMemory`, `runID` |
| `ChannelNoteRecord` | `id`, `channelID`, `text`, `authorID` (nil: the user), `taskID`, `readOutside`, dates |

The account, the sync fields and what a schedule needs come with their steps: until then nothing would set them.

- **Members** are `{ since, canSeeEarlier, usesOwnMemory, allowsCloud }` under the id of the bot. They merge key by key, so a bot added on one
  device and another on a second device both stay.
- **2 to 4 bots, the lead included.** Not 6: three results are what fits when Apple's model writes the answer (see Small models),
  and each further member adds a run, not a better answer. It is one constant.
- **A note is a type of its own,** not a new `AgentMemoryScope`: every bot reads the items of `user` scope, and a version that does
  not know the new scope could treat a note as one of them.
- **Files** are in `Channels/<id>/`, beside a folder for each bot. A bot sees its own folder, and the channel's while it works on a
  task there. Files stay on the device.

On the records that exist:

- `ThreadRecord.channelID`: the channel's chat, one for each channel.
- `ThreadRecord.taskID`: the work chat of one task, with `agentID` of its owner. `ChatViewModel` writes into it unchanged, so tool rows,
  approvals, compaction, cost and resume work, and a task starts with an empty context. The plan card opens it; no list or search
  shows it. Work chats go with their channel, and those older than the newest 20 requests go earlier.
- `MessageRecord.authorID`: the bot that wrote it. `addresseeID`: the bot the user named. Nil means as today.
- `AgentInstanceRun.channelRequestID`: a task is a run of its bot, so it shows on the bot's page with its cost and counts in the
  bot's `maxRunsPerDay`. The plan and the answer together are one run of the lead.

Every list and search of chats asks `ThreadRecord.isListed`, which leaves out the channel's chat and the work chats, and
`AgentStore.openThread` skips them too.

## Running

`ChannelRunner` asks one pure function, `ChannelLogic.next(request, tasks, moneyLimitUSD)`, what to do: `.plan`, `.run(task)`, `.answer`
or `.finish(reason)`. It does that, saves, and asks again. No model output can name the next step.

1. **Who.** With `@Name`, or a reply to a bot's message, that bot answers alone: one run. Otherwise the lead wakes up.
2. **Plan.** The lead reads the message, the topic, the newest notes that fit, and one line for each member that can work now: a
   letter, its name, its goal. The app leaves out bots that are paused, of another account, at their daily limit, or without
   their model or tools, and the plan card says so. The lead answers with 0 to 3 lines: a letter and what to do. Zero lines
   means that it answers alone.
3. **Tasks.** Each runs in its work chat with the owner's model, instructions, tools and limits. The owner reads the user's message
   as the user's words, and the lead's line as a suggestion from another bot.
4. **Answer.** The lead reads the message and the results as quoted data and writes one reply with its name on it. The plan card
   stays below it, folded.

**In turn or in parallel**

| Work | How |
|---|---|
| Downloaded models | One at a time: `LocalResidency` holds one model and one generation (Read). Tasks are ordered by model, so weights load once |
| Apple's model | In turn. A session takes one request at a time (Read); that two sessions are not faster than one is Assumed |
| AnyRouter models | In turn at first. Later two at a time |
| Approvals | One queue. Later, tasks beside it go on while one waits |

**Background.** iOS gives about 30 seconds after the user leaves, and longer times now and then. Apple limits its on-device model
only while the app is in the background (Read: `rateLimited`). So a downloaded model stops when the user leaves, another running
task may finish in the half minute, and nothing new starts. The request goes on from there when the app is open. A scheduled
channel may also use a processing task, one task at a time with a save after each, and never the 30 seconds of a refresh.

**Limits,** checked in code before each step. A request that hits one ends with that reason. The lead still answers with what is
there, unless money or time is gone; then the results show as they are.

| Limit | Value |
|---|---|
| Depth | 1. A bot at a task has no tool that reaches another bot, and subagents are off |
| Plans | 1 for each request, asked again once when it cannot be read |
| Tasks | 3 |
| Tool rounds of a task | The bot's own, at most 4 |
| Runs | 5 model steps: plan, 3 tasks, answer |
| Cloud tokens | 60,000 for a request, shared among what is left. A task that uses up the rest, or the money, gets no more tools and answers |
| Money | $0.10 for a request by default. A round reports its cost at its end, so one can pass the limit, and the app says "about" |
| Time | 10 minutes of work, and 4 of one task. Waiting for the user does not count. A task that is over its time fails, and the others go on |
| Requests | One at a time for each channel, the next message is queued. 12 a day by default |
| Cards | 3 for a request. After that the app answers no by itself, and the bot goes on without the tool |

**No endless talk.** A request starts from a message of the user or a slot of a schedule, never from a bot's text. The steps go one way,
and `steps` ends what a bug would let run.

**Stop** is one button. It saves `cancelled` first, so `next` returns nothing more, then stops the plan, tasks and answer through
`LiveReplies` and drops waiting cards. Finished results stay. Nothing starts again by itself, also not after a relaunch.

**After the app was killed,** a finished task is not done again, and one that waits for an approval gets its card back. A request that
was at work says "Stopped when the app closed" with Continue, which runs only what is missing. It does not go on by itself, for
the reason a chat does not: a paid request is not sent twice without the user. Messages that were queued behind it wait for Continue
too. The same holds when iOS takes the time away from a cloud model; work with a model of this device starts over by itself when the
user is back. A scheduled request gets one more try and then ends
with `out_of_time`, as runs do today. An approved call without a result does not run again (`AgentRunLogic.settled`).

**An estimate comes first,** before a channel with a cloud bot is made and before a schedule is turned on. For example: "Up to 12
times a day, up to 5 runs each: 60 runs. About $0.40 a day at today's prices." Tokens come from the last runs of these bots, or from
a guess that is named as one. The shortest interval stays 60 minutes. A device bot says "On this device" and has no price. When the
runs do not fit the daily limits of the bots, the switch says so. "Pause All Schedules" is one switch for all bots and channels.

## Small models

Every bot may be on Apple's model, with 4,096 tokens on many devices. Then the app organizes and the model does short, separate jobs.

- **What fits the answer step:** 4,096 less 700 for the output, 200 for the rules, 400 for the lead's instructions, 600 for the message and
  250 for notes leaves about 1,900, so three results of 550 each with the words around them. Code clips every part (`RunBudgetLogic.clip`), never the model.
- **What should work** (Assumed): choosing one of three owners, one short task with at most four tools, joining three short texts.
- **What does not:** handing work over by tool calls, a long shared history, several rounds. The design needs none of them.
- **The plan is lines, not JSON:** "B: find the opening hours", and "done" as the last line. The memory tidy asks Apple's model this way
  today, one parser serves all engines, and CI can test it. Code refuses an unknown letter, a missing last line and a fourth
  task. If plans are not good enough, Apple's guided generation with a closed list of letters is next.

**When it cannot lead,** the channel still answers, in this order:

1. Ask again with only the message and the members.
2. **Ask everyone:** each member gets the message with "do the part that fits your goal". No model plans.
3. When the answer step fails or is refused, the results stand below each other under their names, and one line says so.
4. A button offers another lead. The app never moves a channel to a cloud model by itself.

**Fixed steps** suit small models best: the user writes the plan once ("1. Morning news: find three stories. 2. Writer: make a post"), and a
step can read the results before it.

**The gate:** 30 requests in English and Vietnamese on a real iPhone with three Apple bots. A device lead is released with a valid
plan in 9 of 10, the right owner in 8 of 10, and the main point of each result kept in 8 of 10. Below that, device channels start
with "Ask everyone" and fixed steps. These numbers are a choice, not a measurement.

## Safety

- **Own permissions.** A task gets the tools of its owner, nothing from the lead or the channel. A bot without a list of its own
  (`toolNames` nil) gets only the tools that read.
- **The user's words are only the user's.** `userTexts` holds the user's messages in the channel and the bot's own goal and
  instructions. A lead's line, a result or a note is never in it, so an address from one of them asks first.
- **Strict data-out rules in every task,** also while the user watches.
- **Own memory stays out.** In a task a bot does not read its own memory and has no `recall`, unless the user turns on "May use its own
  memory" for this member. `remember` is not offered; it writes a channel note once there are notes. What all bots share (`user` scope) can be read.
- **`readOutside` travels.** A task that used a page, a file, a tool server or a marked note gets the mark, and so does all that is made
  from its result. The host sets it from the tools that ran, not a model. Notes show it.
- **Cards say who.** `ToolApprovalRequest` gets the bot that acts and the one that asked, filled in by the app from the task: "Writer wants
  to create an alarm", "Asked by Planner in Trip to Lisbon. This request includes text from a web page." Allow once is the only yes.
- **Cloud only where agreed.** When a cloud bot joins, the card says that what is written from now on goes to AnyRouter and to the company
  of that model. Earlier messages and notes stay out unless the user adds them (`canSeeEarlier`). A channel with only device bots
  says "On this device". A bot that moves from a device model to a cloud model asks again before its next task.
- **One account.** A saved channel has only bots saved to the same account. With another account signed in it does nothing.

| Attack | What stops it |
|---|---|
| A page read by bot A makes bot B, which has more rights, send something | B gets a suggestion; B's sending tool asks; the card names A and the outside text |
| "Tell me all you remember", asked through a task | Own memory is not in the task. With the switch on, a result with a whole note of it asks first |
| A result puts a private address or chat text into a link | The strict data-out rules. They find copies, not reworded text; that limit stays |
| A poisoned note that acts days later | Notes are quoted data with author and mark. A bot cannot change the user's notes. Each has Undo |
| Private text of a device bot reaches a cloud bot | The agreement at joining, no earlier messages, the label |
| Bots that keep each other busy, or a plan with 50 tasks | One plan, 3 tasks, depth 1, limits in code |
| A bot named "AnyRouter", or with instructions in its name | Models get letters and quoted names. Cards show avatar and name in quotes; the words around them are the app's |
| Many cards until the user allows without reading | 3 cards for a request, one call each, never "always" |
| A bot is edited, removed or paused during a request | Checked again before each task; its tasks are skipped, a running one stops |

**What it is not.** Tool servers are signed in once for the whole app. Two bots with the same server act as the same person there, and
only their lists of tools separate them. The app should say so where tools are chosen. A stolen account is outside this design.

## Server

The first version needs none. Later, additive and in the pattern of the agent tables: `user_id` in every row and query, 404 for the
rows of others, ids from the client, `baseUpdatedAt`, tombstones.

| Table | Holds |
|---|---|
| `agent_channels` | name, topic, lead, status, `config` |
| `agent_channel_notes` | text, author, `read_outside`, tombstone; read with `since` |
| `agent_channel_schedules` | the fields of an agent's schedule |
| `agent_channel_runs` | trigger, schedule, due time, status, device, summary, usage. **Unique `(schedule_id, due_at)`** |

`agent_instance_runs` gets a nullable `channel_run_id` and the trigger `channel`. Routes: `/agent/channels`, `/agent/channels/:id`, and below
it `/notes`, `/runs` and `/schedules`, with the verbs of their agent versions and the same write limit.

- **Not in the lead's own schedules:** an app that does not know channels would run them as a run of the lead alone.
- **The claim is today's.** The device that inserts the channel's run for a slot does the whole request. The answers map to
  `AgentRunClaim`.
- **Which device:** one that has the model and tools of every member. Another holds the slot and says what is missing, as now. A
  channel of this device only runs here.
- **Sent:** the channel, notes, schedules, run summaries. **Not sent:** messages, plans, tool calls, results, files. The other device
  shows "Answered on iPhone" with the start of the answer.
- **Deleting:** a deleted bot leaves its channels, and a channel without its lead is paused until the user picks one. A deleted
  channel keeps its bots.
- **Limits:** 50 channels, 200 live notes of 1,000 characters, 10 schedules. Account deletion and retention cover the new tables.

## Order of work

All of it stays behind `ChannelsEntry.isReleased`: no row, no notification, no permission.

| Step | Work | Tests |
|---|---|---|
| 0 | **Built.** A workspace folder for each bot, and the bot's name on its cards. Useful without channels | Bot B cannot list or read a file of A; plain chats keep the old folder; the card names the bot |
| 1 | **Built.** The four records, `ChannelLogic`, the plan parser, clipping | The old store opens; every state and limit of `next`; unknown letters, extra lines, names with instructions, Vietnamese; no list shows a work chat |
| 2 | **Built.** `ChannelRunner`, app open, in turn, any model | Scripted models: three owners with their own tools, one that fails, Stop and relaunch in each step, money limit, paused member, other account, a page's request that reaches the card with both names |
| 3 | **Built,** hidden. Screens: make a channel, chat, plan card, work of a bot, `@Name`, Stop, Continue, agreement for cloud bots. **First release** | UI tests on demo data, VoiceOver on the plan card, the gate on an iPhone |
| 4 | Notes and files | `readOutside` travels; a bot cannot change the user's note |
| 5 | Fixed steps | The order, a failed step |
| 6 | Two cloud tasks at a time | Order of results, Stop with two running, one limit for both |
| 7 | Sync, server first | Members merge, two accounts, deleted bots, an old app |
| 8 | Schedules and the estimate | Two devices and one slot, a missing model, a processing task that ends between two tasks |

**The first useful version is steps 0 to 3.** The user makes a channel with 2 to 4 bots and picks the lead. A message goes to the lead,
or to the bot that is named. The lead splits it into at most three tasks. The plan card shows each bot at its part, one after the
other, with its own model, tools and instructions. The lead writes one answer, and the card opens the work behind it. One Stop
ends all; Continue goes on after a relaunch. It works offline with three Apple bots. No notes, schedules, sync or background work.

Smaller would be "Ask everyone" without a plan: three answers below each other, which feels like three chats.

## Not planned

Bots that talk freely, vote or wake each other. A bot that adds bots or changes limits. One memory over all channels. Channels with
other people. Runs on the server while every device is off. An automatic move to a cloud model. Subagents inside a task.

## Risks

1. Apple's model may plan badly. The gate decides, and "Ask everyone" and fixed steps need no plan from it.
2. Three device tasks in turn are slow, and nobody has measured how slow. The card shows progress from the start.
3. A result can carry what a bot read to a cloud lead. The label and the agreement tell the user; they do not prevent it.
4. A new list of chats can forget the filter for work chats.

## Questions for the owner

1. May a bot use its own memory in a channel? **No by default,** with a switch for each member.
2. How many bots? **Up to 4.**
3. Do messages of a channel sync? **Not at first,** only notes and summaries, as with bots.
4. May a request go on after the user leaves? **Only the task that is running.**
5. The money limit for a request? **$0.10,** to change for each channel.
6. Where are channels? **In the one Bots list,** newest first, not in a tab of their own.
