# Tasks

The Tasks tab: what the bots work on, in the groups Needs You, Running and Done, with a field that gives a bot more work. A task has a page with its status, steps, messages and what it made. A bot can start one from its chat, where a row leads to it.

## Sub-features

- `tasks-list` the list `tasks.list` with the headers `tasks.section.needsYou`, `tasks.section.running`, `tasks.section.done`, the rows `tasks.row.<id>`, what a task made (`tasks.made.<id>`) and the bot filter `tasks.filter`, which shows with two or more bots.
- `tasks-add` the field `task-field.input`, the bot menu `tasks.bot`, `task-field.voice` while the field is empty and `task-field.send` once it has words.
- `tasks-page` `task.status`, `task.steps`, `task.open-chat`, `task.more`, and one of `task.stop`, `task.continue` or `task.accept`.
- `tasks-chat-row` the row `chat.task.<id>` under the reply of a bot that started the task.

## How to get to it (user POV)

- iPhone: the `Tasks` tab. iPad: the sidebar row `sidebar-tasks`.
- The row under a reply in a bot's chat, or the notification of a task that waits.

## Driving it with the journeys harness

Preconditions:

- Demo launch. The tasks are `demo-task-lunch` (needs input), `demo-task-packing` (stopped when the app closed) and `demo-task-visas` (done). The runs of the demo bots are rows too.

- **Open.** Tap `app.tabBars.buttons["Tasks"]` (iPad: `sidebar-tasks`). The navigation bar `Tasks` and `tasks.row.demo-task-lunch` exist.
- **Answer.** Tap `tasks.row.demo-task-lunch`, type in `task-field.input` and tap `task-field.send`. The text `Done` shows in `task.status`.
- **Add.** On the list, type in `task-field.input` and tap `task-field.send`. A button with the title of the task shows.
- **Proof.** Journey `tasks`.

## Gotchas

- The demo models answer with fixed text and call no tool, so a bot that starts a task, moves its steps or stops to ask is covered by `AgentTaskRunnerTests` only.
- The run `Trip planner` waits on another device in the demo data, so it is under Running and has no card.
