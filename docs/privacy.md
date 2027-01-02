# Privacy and diagnostics

What the AnyRouter app collects, where it goes, and how to turn it off.

## What never leaves your device

- Chats, prompts and replies. Local models (Apple's on-device model, GGUF, MLX) run on the device. Messages go to a cloud model only when you pick one. Web search, web tools and saved bots also send data: see below.
- Your AnyRouter sign-in key. It lives in the Keychain.
- Prompts, keys, tokens and email addresses are never written to logs, events, crash reports or breadcrumbs.

## Cloud models

Apple Intelligence (Cloud), where a build and the device have it, sends messages to Apple's Private Cloud Compute. The picker lists it under Cloud. Before the first one the app asks once, naming Apple. Turn it off in **Settings, Privacy, Send messages to Apple Intelligence (Cloud)**, and the app asks again before the next one.

Before the first message to an AnyRouter cloud model, or the first decision in Apps, the app asks once: messages and attachments sent to a cloud model, and the text and photos of a decision, go to AnyRouter and to the company that runs the model, so it can answer. Turn it off in **Settings, Privacy, Send messages to cloud models**, and the app asks again before the next one. A bot, a Shortcut and the Decide tool of a chat cannot ask, so they use a cloud model, of AnyRouter or of Apple, only after you allowed it in the app. Web search goes through AnyRouter when your account has a search tool. Without an account, with an on-device model, without that tool, or while AnyRouter's tools are not connected, it goes to Exa, and the app asks before the first search.

## Bots

A bot runs on your device. With **Save to AnyRouter** on, which is how a new bot starts when you are signed in, its name and description, model, tool list, goal, instructions, limits, memory and schedules go to your AnyRouter account, and for each run its times, model, token counts, cost, the device's name and the start of its answer, so your other devices have them. Its chat, its tool calls and their results are not in that copy. Turn the switch off on the bot's page, and choose whether the copy on AnyRouter is deleted. Notifications about bots are made on the device and hold only the bot's name.

## Your account

Delete your AnyRouter account from **Settings**, the account options menu, **Delete Account**. After you confirm, the app deletes the account, keys and credits on AnyRouter and signs you out. Nothing happens on the web. Chats on this device, and the files they saved, are deleted with **Settings, Privacy, Delete All Conversations**. The files of a bot are deleted with the bot.

## On the device only

- **Logs.** `os.Logger` with the categories `auth`, `chat`, `engine`, `download`, `mcp` and `app`, subsystem `oneni.anyr.app`. They stay in the system log.
- **Crash, hang and metric reports.** iOS (MetricKit) hands the app reports about crashes, hangs, CPU and disk exceptions, and daily metrics, usually the day after. The app keeps the newest 20 as JSON in its own storage. See them in **Settings, Diagnostics**, and share one with the share button. Nothing is sent unless you share it. They are deleted with the app.

## Optional remote reporting (Sentry)

Off unless the build has a Sentry DSN (`SENTRY_DSN`) **and you say yes**. A build without a DSN starts no SDK and makes no network calls for diagnostics. Builds from this repository have no DSN unless the person building sets one.

Even with a DSN, sharing is **off by default**. After your first successful chat the app asks once: "Help improve AnyRouter? Share anonymous crash reports and timings. No messages, keys or emails." Choose Share or Not now. The answer is remembered and the question is not asked again. You can change it any time in **Settings, Privacy, Share anonymous diagnostics**.

When a DSN is set and you chose to share, the app sends:

- Crash and app hang reports from the Sentry SDK.
- Breadcrumbs for these events only: `app_open`, `sign_in_ok`, `sign_in_fail` (a short reason code), `model_selected` (source: apple, gguf, mlx or anyrouter), `message_sent` (source only), `first_token_ms`, `engine_load_ms`, `download_ok`, `download_fail` (reason code), `crash_seen` (kind).

Settings of the SDK: no personal data (`sendDefaultPii` off), no IP address collection, no screenshots or view hierarchy, no network or tap breadcrumbs, no performance traces, no session tracking. Breadcrumb text and data are scrubbed of URL query strings and bearer tokens before they are sent.

Sentry is the only third-party service. There is no analytics SDK.

## Source icons

When a reply used web search, the row under it shows up to three small site icons. The app asks each site itself for its `/favicon.ico` over HTTPS, so that site sees a normal request from your device. No favicon service is involved, and nothing is sent to anyone else. Icons for the list of sources load only when you open it. The icons are not downloaded in demo mode.

## Turn it off

- **Settings, Privacy, Share anonymous diagnostics** off. Events and crash reports are dropped from then on. The SDK itself stops at the next launch. Turning the switch on (or answering Share) starts it at the next launch.
- Or build without a DSN: leave `SENTRY_DSN` empty in `Config/Local.xcconfig` (see `Config/Local.xcconfig.example`) and unset the `SENTRY_DSN` repository secret.
