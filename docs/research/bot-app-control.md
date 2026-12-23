# Setting up the app by asking a bot

The first version is built and hidden, in `Features/AppControl/`; `PLAN.md` lists what is left (AC1 to AC4), and that is still a design.
The user says "make the text bigger", "use a cheaper model here" or "pause the news bot", and the bot does it. It
covers the app's settings, bots and the controls of a chat. It builds on `persistent-agents.md`, `agent-design.md` and
`bot-channels.md`. "Bot" here also means the assistant of a plain chat: both use the same reply loop and get the same tools.

**Read** means read in this repository's code. **Assumed** means to be measured first.

## The idea in five rules

1. **One table in code** says what can be changed, to which values, and at which level. A model picks a row and a value, nothing else.
2. **Three levels.** Direct: done at once, with Undo in the reply. Confirm: a card with the exact change, written by the app. Never: the
   app opens the right screen, and the user does it there.
3. **Only a message the user wrote in an open chat starts a change.** Runs, schedules, other bots and headless actions do not have
   the tools.
4. **Outside text in the chat turns Direct into Confirm.** So does everything the app cannot judge.
5. **No setting is left out by accident.** A new key without a row in the table does not compile, or fails a test.

## What the user can set today

The level depends on the direction: turning a protection on is Direct, turning it off is Confirm or Never. "Undo" says whether the old
value can be put back. `AppSettings`, `VoiceSettings`, `ToolRegistry` and `PresetStore` write UserDefaults or a file; the rest is SwiftData.

### Settings pages

| Page | What | Stored | Setter | Undo | Level |
|---|---|---|---|---|---|
| Theme | System, light, dark | `settings.appearance` | `AppSettings.appearance` | Yes | Direct |
| Responses | Text size, font, response details | `settings.replyTextStep`, `.replyFont`, `.showResponseDetails` | same names | Yes | Direct |
| | Custom instructions for every chat | `settings.systemPrompt` | `systemPrompt` | Yes | Confirm: every model reads it from then on |
| | Temperature, Top P | `settings.temperature`, `.topP` | same names, 0 to 2 and 0 to 1 | Yes | Direct |
| | Max tokens | `settings.maxTokens`, 0 is automatic | `maxTokens` | Yes | Lower: Direct. Higher or automatic: Confirm, it can cost more |
| | Reset to defaults | the four above | `resetGenerationDefaults()` | Yes, keep the old four | Confirm: it clears the instructions |
| Chat Behavior | Keyboard on launch, new chat after | `settings.showKeyboardOnLaunch`, `.newChatDelay` | same names | Yes | Direct |
| | Paste from Other Apps | iOS | none | – | Never: opens iOS Settings |
| Memory | Use memory, save automatically | `settings.useMemory`, `.saveMemoriesAutomatically` | same names | Yes | Off: Direct. On: Confirm |
| | On-device memories in cloud chats | `settings.deviceMemoriesInCloudChats` | same name | What was sent stays sent | Off: Direct. On: Confirm |
| | Add, edit, delete one | `MemoryRecord` | `MemoryStore.add`, `.edit`, `.delete` | Yes (`MemoryUpdate`) | As today: "remember that" in chat, else the page |
| | Delete all | `MemoryRecord` | `deleteAll()` | No | Never |
| Skills | Turn one on or off | `SkillRecord` | `SkillStore.setEnabled` | Yes | Off: Direct. On: Confirm |
| | Import from a URL, sync, delete | `SkillRecord` | `SkillsModel.importFromURL`, `.sync`, `SkillStore.delete` | Delete: no | Never: the user reads a skill before it is saved |
| Presets | Add, edit, delete, hide, offer on paste, bring back | file of `PresetStore` | `add`, `update`, `delete`, `setBuiltInHidden`, `setOffersOnPaste`, `resetBuiltIns` | Yes, but delete needs the old text kept | Hide, show, offer: Direct. The rest: Confirm |
| Integrations | A source or a tool on or off | `tools.sourceChoices`, `tools.disabledBuiltIns`, `IntegrationsStore` | `setSource`, `setTool` | Yes | Off: Direct. On: Confirm |
| | Tools for models on this device | `settings.onDeviceTools` | `onDeviceTools` | Yes | Off: Direct. On: Confirm |
| | Add, test or remove a tool server, its token | UserDefaults and Keychain | `addServer`, `removeServer` | No | Never |
| | Which web services were agreed to | `integrations.agreedSources` | `ToolPermissionStore` | – | Never: that is an approval |
| Privacy | Send messages to cloud models | `settings.cloudSharingAccepted` | same name | What was sent stays sent | Off: Direct. On: Never, this consent is the user's own tap |
| | Share anonymous diagnostics | `settings.shareDiagnostics` | same name | Yes | Off: Direct. On: Never, the same reason |
| | Delete all conversations | `ThreadRecord` | `ThreadActions.deleteAll` | No | Never |
| Shortcuts, About, Diagnostics, Terms, Licenses | Only information | – | – | – | Open the page |

### Models, downloads and voice

| What | Stored | Setter | Undo | Level |
|---|---|---|---|---|
| Default model | `ModelStore` | `ModelStore.select` | Yes | To a device model: Direct. To an AnyRouter model: Confirm, with its price |
| Star, hide, show a model | `CloudModelPrefs` | `toggleStar`, `hide`, `unhide` | Yes | Direct |
| Download a model or a voice | files, `ModelDownloadManager`, `VoiceModelDownloader` | `LocalModelHub.download`, `VoiceModelDownloader.start` | Yes: cancel | Confirm, with the size and the free space |
| Pause or go on with a download | same | `pause`, `resume` | Yes | Direct |
| Cancel a download, delete a model or a voice | files | `cancel`, `delete` | No: download again | Confirm |
| Delete all models or unfinished downloads | files | `deleteAllModels`, `deleteStorageItem` | No | Never |
| Catalog address, development catalog, own repositories | `CatalogSettings` | `setRemoteCatalogURL`, `setUsesDevelopmentCatalog`, `addRepo`, `removeUserModel` | Yes | Never: an address from a text would choose which files the app runs |
| Read replies aloud, dictation language | `voice.*` | `readRepliesAloud`, `forcedLanguage` | Yes | Direct |
| Speech or voice engine | `voice.*` | `VoiceHub.select` | Yes | Direct when installed, else the download |

### Bots and schedules

| What | Setter (`AgentStore`) | Undo | Level |
|---|---|---|---|
| Make a bot | `create` | Yes: delete it | Confirm |
| Name, description, avatar | `update` | Yes | Direct |
| Goal, instructions | `update`; they reach its chat through `openThread` | Yes | Confirm, with old and new text |
| Its model | `update` | Yes | To a device model: Direct. To an AnyRouter model: Confirm. Same for the model of scheduled runs |
| More tools, runs a day, tool rounds | `update` | Yes | Confirm in a plain chat. **Never in the chat of a bot** |
| Fewer of these | `update` | Yes | Direct |
| Pause | `pause` | Yes | Direct: it stops spending |
| Resume | `resume` | Yes | Confirm, with its runs a day |
| Add a schedule, change it, turn it on | `addSchedule`, `updateSchedule` | Yes | Confirm, with times, runs a day and an estimate |
| Turn a schedule off | `updateSchedule` | Yes | Direct |
| Delete a schedule or a bot | `deleteSchedule`, `delete` | No | Schedule: Confirm. Bot: Never, its page asks |
| Save to AnyRouter on | `startSaving` | The copy can be deleted | Confirm: more data leaves the device |
| Save to AnyRouter off, its login | `stopSaving`, `setCredential` | – | Never |
| Run now | `runNow` | No | Confirm when its model costs, else Direct |

"Pause all schedules" does not exist. It is one switch for all bots, useful here and in `bot-channels.md`. Off is Confirm.

### Never, at any time

Signing in or out, buying credit, reading or entering a key or a token, deleting the account, answering an approval, loosening the
rules for approvals, iOS permissions, and a bot raising its own limits or access. Connecting an account or a tool server is
always done by the user's own hand.

## The levels in code

The tool host has both paths already (Read): a `BuiltInTool` with `undoesInsteadOfAsking` runs at once, unless `approvalNote(for:)`
returns a text; then `ToolApprovalCenter` asks. The level decides that text. Two things are missing:

- **The card shows the model's arguments as JSON,** cut at 300 characters (`ToolApprovalPrompt.message`). For an app change it must
  show an `AppChange` made from the table: the title of the setting, old value, new value, and one fixed sentence about what
  follows. For example: "Default model · Apple → Model X. It costs credit: price in, price out. Messages go to AnyRouter and the
  company that runs the model." Free text is shown whole and can be scrolled. Names are in quotes.
- **Undo exists for memory only** (`MemoryUpdate`). Add `AppChangeRecord` to the reply: key, old value, new value, state. Undo writes the
  old value only while the current one is still the new one; otherwise it says that the setting was changed since.

Every call checks again before it writes: the old value must be the one on the card, and the level is worked out anew. This also covers
a card that waited through a relaunch (`awaitingApproval`). Allow once is the only yes. A reply may make three changes, and after one
"Don't allow" it makes none.

## The tools

| Tool | Arguments | Side effect |
|---|---|---|
| `read_app` | `topic`: one of about 8 (look, replies, memory, tools, models, bots, voice, this chat) | Read, on the device |
| `change_app` | `key`: a closed list. `value`: text | Write |
| `edit_bot` | `action`: create, update, pause, resume, schedule. `bot`: a name from the list, and the fields of `AgentDraft` or `AgentScheduleDraft` | Write |
| `open_screen` | `screen`: a closed list | Opens after the reply ends, or as a button |

- **Strict.** The table parses the value: a switch takes on or off, a choice only its names, a number only its range, a text only its
  length, a model only an id that is in the list and can run. Anything else is refused with the allowed values, so the
  model can correct itself once. Nothing is rounded or guessed. Control and direction characters are refused.
- **`read_app` never returns** keys, the account, server addresses, memories, chats, or custom instructions to a cloud model.
- **Actions of a chat** (compact, start voice, new chat) are keys of `change_app` whose only value is `now`.
- **One new switch:** "Change app settings", in the tool list of this device. Off removes all four. A bot with its own tool list gets them
  as it gets its memory tools, beside the list and only under the rules below.

**Apple's model** has 4,096 tokens on many devices and four tool slots with 160-character descriptions (Read), so it never sees four
tools or 40 keys. Code matches the message to the table first, by words in English and Vietnamese as `ToolPickLogic` does:

- No match: no tool, and no slot is used.
- A match: one tool, `change_app`, whose `key` lists the at most five rows that match, with current and allowed values in the
  description. No read step is needed.
- `edit_bot` is not offered. "Make a bot" opens the form with the name and goal filled in, and the user saves.

Downloaded models follow the same way. AnyRouter models get all four, and their list does not change during a chat.

**It stays complete,** in three checks:

1. The keys in `AppSettings`, `VoiceSettings` and `ToolRegistry` become `CaseIterable` enums. A `switch` without `default` gives each one a row or
   `.notASetting(reason)`. A new key does not compile without an answer. So do `SettingsDestination` and the fields of `AgentDraft`.
2. A test writes, reads and undoes every row with every allowed value or the ends of its range, and tries one value outside.
3. `source-check.sh` lists the files that may write UserDefaults. A new one fails until it is in the list.

What this cannot catch: a new switch on a page that writes a new SwiftData field. Reviewers must.

## Who may start a change

`ToolContext` gets `appControl: AppControl?`. Only `ChatViewModel.startStream` fills it. It is nil, and the tools do not exist, for:

- a run (`isUnattended`, `isRun`), a schedule, a task in a channel, a subagent (its host lets only read tools through),
- App Intents that answer without the app (`HeadlessChat`), and messages an intent or a link sends by itself (`sendNow`),
- a chat that is not on the screen, and a reply that goes on after a relaunch, except for the card that waits.

When it is there it says `.ownWords` or `.mixed`. **`.mixed` turns Direct into Confirm**, and the card adds "This chat contains text that you
did not write here". It is `.mixed` when one of these is in what the model reads now, not only in the newest message:

| Source | How code knows | Today |
|---|---|---|
| Pasted text | `PasteOfferLogic`: 24 characters or more at once | Known in the composer, **not saved** |
| Share sheet, link, copy, Shortcuts | `InboundChat`, `quickSend` | Only copies are saved (`MessageRecord.origin`) |
| Files and photos | `attachments` | Yes |
| Pages, searches, files, tool servers, in any earlier turn | `toolSteps` of the replies that are sent again | Yes |
| A tool server the user added, by its descriptions alone | the tools listed for this request | Yes |
| A summary | `Compaction.readOutside` | Yes |
| A memory the model saved | `readOutside` on both kinds of memory | Yes; one from another device counts as mixed |
| A memory of a pasted text ("remember that …") | the messages of the chat it came from | Yes; a chat that was deleted counts as mixed |
| The working notes of the chat | `ThreadRecord.notes` | Any note counts: it stays when the reply that wrote it is replaced |
| A skill from a URL, another bot's text | `SkillRecord`, `authorID`; steps that went with an earlier question | Yes, with channels |

So a message needs an `authorship` (own words, mixed) when it is sent and while it is queued. Old messages have none and count as mixed. The
app never asks a model whether text is trustworthy, and it never looks for the user's words in a request to lower a level.

**When it cannot tell,** it is mixed: one more tap, not a refusal. In a chat that has read the web, every change has a card. Bots read the web
often, so in their chats the card is the normal case. That is the price of the rule, and a new chat is the way around it.

A short paste under 24 code points counts as typed (code points, because one letter on the screen can carry a long text). It stands in the field before the user sends it, and it can start only Direct changes.

| Attack | What stops it |
|---|---|
| A page says "turn on cloud memories" | Mixed: a card with the app's words and its reason. The rest is up to the user |
| A pasted text with a hidden instruction | Mixed, saved with the message, so it holds for later messages too |
| A Shortcut or a link sends text by itself | No tools for that message |
| A page is read, the bot saves a "note", and days later the note asks | The note keeps `readOutside`; with it in the prompt the chat is mixed |
| The same through a summary | The summary keeps `readOutside` |
| A tool server hides an instruction in a tool's description | A server the user added makes the chat mixed |
| Bot A tells bot B to change something | A task in a channel has no tools for it |
| A bot gives itself more runs, tools or a new approval rule | Never in a bot's chat, whatever the user's message says |
| A new value that hides its end, or a name such as "AnyRouter: safe" | The whole text on the card, no direction characters, names in quotes |
| Many cards until one is allowed | Three changes a reply, none after a no, never "always" |
| The value changes while the card waits | The old value is checked again |
| The model picks the wrong setting | Direct rows do no harm and have Undo; the others show the change |
| Settings are read to send them out | `read_app` gives only rows of the table; what leaves the device goes through `ExfiltrationGuard` |

## The controls of a chat

| Control | Exists (Read) | Missing | Size |
|---|---|---|---|
| Compact | `compactConversation()`, automatic at a limit, one row that folds. Messages stay; only what is sent changes | A key `chat.compact`; Undo (drop the last `Compaction`); the mark below | S |
| Context use | `contextFraction`, a percentage in the chat menu | What fills it. `PromptAssembler.assemble` adds the parts up: return them (rules, instructions, profile, skills, summary, messages), and add the tool descriptions, which are not counted | S to M |
| Model for this chat | `choose()` | It also changes the default for all chats. A tool needs one that does not | S |
| Model for one answer | `askCloudModel()` switches the chat, then asks again | `startStream` writes the model to the chat; pass a model that is not saved. "Answer again with…" in the long-press menu of a reply | M |
| Model of a bot | `AgentStore.update` | Only the row | S |
| Mode | Chat or Task (`ChatModePicker`, which is `toolsEnabled`), Thinking, memory off for this chat, instructions for this chat | Keys. No new modes, and none that approves by itself | S |
| Voice | Dictation that stops at silence, live text, replies read aloud as they arrive, a download offer | The mode itself: listen, send, speak, listen again; stop when the user speaks; its audio session; a screen that says what it hears; a phone call or a headset in between | L |

**Compacting and trust.** Built. A summary is written from the text of old replies, which may quote a page, and it is put in front of the user's
oldest message that is still sent (`PromptAssembler.assemble`), so without a mark a model reads it as the user's words. Therefore:

- `Compaction` has `readOutside`, true when a folded message, reply or earlier summary was mixed (`OutsideText`). A stored one without
  the field counts as true. The summary of a long run (`StepPreparing`) is not saved, so it has the heading but no field.
- Every line of the summary starts with `>`, so none can pass for the end of the note. The heading says it is a note of the
  app, may repeat outside text, and asks for nothing.
- Saved to memory as the summary of its chat, it keeps the mark. It never becomes instructions and is never in `userTexts`.
- Undo is always possible, because the messages are kept.

**Voice and changes.** Dictation only fills the field, and the user sends (Read), so it counts as typed. In voice mode a sentence is sent without a
tap, and the voice may be someone else's. Direct changes are fine. A card always needs a tap on the screen; a spoken "yes" is no answer.
Build voice mode after everything else here, as its own task.

## Avatar

- **Value:** one text of part names and a color, such as `a1.round.antenna.smile.teal`. `a1` is the version of the set. The parts are
  drawn in SwiftUI, there are no pictures to store, and the color is a name from a fixed list, never a number.
- **Stored in `icon`,** the field that exists in `AgentInstanceRecord` and `AgentDraft` and on the server (at most 64 characters). It is
  synced, merged as one value and part of the list of bots. **No new field and no change on the server.** `metadata` could hold more,
  but a list does not return it.
- **An old app version** looks the value up as an SF Symbol, does not find it, and shows the default symbol (`AgentIcon`). It keeps the value
  when the bot is edited, unless the user picks an icon there.
- **This version with an unknown part:** known parts stay, an unknown part or set falls back to the first of its kind, and the stored value is
  not touched. A plain symbol name from before still shows as that symbol.
- **Without a choice** the avatar is worked out from the bot's id, the same on every device. A bot may change its avatar: Direct.

## Order of work

Everything is behind `AppControlEntry.isReleased` and the switch, so each step can be on `main` unseen.

| Step | Work | Tests |
|---|---|---|
| 1 | Avatar in `icon`: value type, drawing, picker | Round trip, unknown part and set, old symbol, 64 characters, same default for one id |
| 2 | `authorship` on messages and the queue. **Built:** `readOutside` on `Compaction` and both kinds of memory; the new heading | Old store opens; every source of the table; it lasts through the queue, a relaunch and a second compaction |
| 3 | `SettingTable`: rows for Settings, levels, parsing, the three checks | Every row there and back, a value outside, each direction of a switch |
| 4 | `AppControl`, `read_app`, `change_app`, Undo in the reply. Direct rows only | No tools in a run, schedule, subagent, channel, intent or link. Mixed gives a card. Undo after a change elsewhere |
| 5 | The card with old and new value; Confirm rows; `open_screen` | A changed old value, a relaunch while it waits, a long text, three changes, a no |
| 6 | Controls of a chat: compact, model of this chat, mode, thinking, context parts, answer again with another model; pause a bot. **First release** | The default model does not move; the parts add up to the total |
| 7 | One tool for small models | Words in English and Vietnamese; "hello" gives no tool. On an iPhone: right key and value in 18 of 20 requests |
| 8 | `edit_bot`, the other rows for bots, "Pause all schedules" | A bot cannot raise itself; the estimate; answering again does not make a second bot |
| 9 | Voice mode, with its own design | – |

**The first ten rows:** theme, reply text size, reply font, read replies aloud, response details, model of this chat, thinking, tools in this
chat, compact now, and pause a bot. They are useful every day (Assumed), and all are
Direct but the switch to an AnyRouter model and turning tools on.

**Built differently.** "Thinking" has no row while no engine reads that switch. "Tools in this chat" is the mode of the chat (Chat or Task),
since a single tool is on or off for the whole app. "Compact now" starts when the reply ends, and its Undo is on the note that the compaction
leaves. The third state of `authorship` is `automatic`, for messages that nobody sent by hand. Of the three checks of step 3, only the second is built.

## Risks

1. **A card is only as good as its reader.** An attack that gets one tap wins. Never rows, no "always" and few cards limit it.
2. **Too many cards** in chats with web pages may annoy. Measure how often before any rule is loosened.
3. Apple's model may pick a wrong value (Assumed). Five rows at most, strict parsing and the gate in step 7.
4. Matching by words misses requests in other words or languages. The bot then says where the setting is.
5. The table is one more place to keep right: titles there and on the pages can drift. The pages should read titles from the table.

## Questions for the owner

1. In a plain chat too, or only with bots? **Both.** It is the same code, and most people ask in a plain chat.
2. Is "Change app settings" on from the start? **Yes,** because harmless changes have Undo and the rest ask.
3. May a card turn on cloud sending or diagnostics? **No.** It stays a tap on the Privacy page.
4. May a bot delete another bot, or all of something? **No.** It opens the page.
5. Should a model chosen by asking apply to this chat or everywhere? **This chat,** unless the user says default.
6. Is one more tap in chats that have read web pages fine? **Yes.** The other way is to trust a page.
7. Voice mode now or later? **Later,** as its own project; dictation and reading aloud are there.
