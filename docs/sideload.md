# Sideload a debug build

CI builds an unsigned debug IPA you can install on your own iPhone or iPad with Sideloadly or AltStore. They re-sign it with your Apple ID. No paid developer account is needed.

## Get the IPA

1. Open the **CI** workflow in the Actions tab. The `device-build` job packages the IPA while the simulator tests run, so you do not wait for those tests.
2. Open a run whose `device-build` job is green and download **AnyRouter-debug-unsigned** (kept 14 days). Unzip it to get `AnyRouter-debug-unsigned.ipa`. The **Device IPA** workflow is only a manual rebuild.

Or with the CLI: `gh run download --name AnyRouter-debug-unsigned`.

## Install

- **Sideloadly**: connect the device, drag the IPA in, enter your Apple ID, press Start. Trust the developer profile in Settings, General, VPN & Device Management.
- **AltStore**: add the IPA from the My Apps tab (or share it to AltStore from Files).

## Limits of a free Apple ID

- The install expires after **7 days**. Re-install to renew (AltStore can refresh in the background).
- The increased-memory-limit entitlement is dropped when signing with a free account. Large models can run out of memory: **0.8B to 1.7B models are fine, 4B models may crash**.
- Apple Foundation Models needs Apple Intelligence turned on and iOS 26.
- Free accounts allow only a few active app IDs; remove old sideloaded apps if the install is refused.

## Running Inkling 2 Mini on a 12 GB iPhone

Inkling 2 Mini (1-bit) is a 6.9 GB file. How it runs depends on what the signing keeps. Settings › Diagnostics shows each fact for the installed build, so read it there rather than trusting this table.

| Signing | Memory limit | Address space | What the fit check plans for Inkling |
|---|---|---|---|
| Free Apple ID (Sideloadly, AltStore, SideStore) | Standard, about 3.5 GB (read on an iPhone 18 Pro). Some tools keep the increased limit, SideStore drops it. | Standard: the map ends near 17.4 GiB, so the largest single file is about 5.4 GiB (inferred from the kernel source, not measured) | Streamed from storage: CPU only, 8,192-token context. Not Available if the file is bigger than the largest file it can open. |
| Paid team: Xcode, or a re-signer that keeps the entitlements of the `AnyRouter-debug-adhoc` IPA | Increased, about 8 GB | Large, up to 63 GiB | In memory, 8,192-token context, very little room to spare |
| TestFlight | Increased | Large, up to 63 GiB | Same as a paid team |

The streamed tier is the likely one for a sideloaded build. It was measured only on the Simulator so far: 144 s to load and give the first token, 0.3 tokens per second (model-smoke run 46017297401).

Steps:

1. Install the newest **Device IPA** build: `AnyRouter-debug-unsigned` for a free Apple ID, `AnyRouter-debug-adhoc` for a paid team whose tool keeps entitlements.
2. Open Settings › Diagnostics and note: Installed RAM, Memory limit, Increased memory limit, Extended address space, Large address space, Largest file it can open, and the Inkling line under Large models on this device.
3. If Inkling is offered, open Settings › Local Models, pick Inkling 2 Mini 26B (1-bit) and download it on Wi-Fi. It needs about 7.9 GB free (the file plus 1 GB to spare). The download goes on in the background and resumes after a drop.
4. Start a chat with Inkling and send "What is 2+2? Answer with one number." Expect minutes before the first word.
5. Back in Settings › Diagnostics, open the newest **Model load** record. It lists each step with its time and the app's memory: started, mapped (with how it runs), context ready, first token, finished (with tokens per second), or failed with the reason llama.cpp gave. If iOS closed the app, the record ends with "Ended after <step>".
6. A day later, Times iOS ended the app shows whether iOS ended it for memory.

Send back the step 2 values, the Model load record, and any line under Times iOS ended the app.

### Reading a failed load

The failed reply and the newest **Model load** record end with the cause, in this order:

1. The app never refuses a model on its own estimate. A model the estimate doubts still loads; its row says "May not load on this iPhone", and **Fit check for local models** in Diagnostics names the rule and its numbers: the address-space probe (the file against **Largest file it can open**), the streaming class (installed RAM against the class it needs), or the budget. If the probe is the rule and Large address space is **No**, the signing tool dropped both `com.apple.developer.kernel.extended-virtual-addressing` and `com.apple.developer.kernel.increased-memory-limit`; either one is enough to give the large address space. Install the `AnyRouter-debug-adhoc` IPA with a tool that keeps entitlements, or use TestFlight.
2. "llama.cpp said: ..." with the last 20 warning and error lines under it. The first line to read is "error loading model": it names the cause (mmap failed, out of memory, unknown architecture, a missing tensor, a bad or truncated file). A file that was truncated cannot reach this point: every download is checked against its size and the SHA256 pinned in the catalog before it is installed.
3. "Ended after <step>" on the record, with no failure line: iOS ended the app for memory during the load. Check **Times iOS ended the app** and **Memory limit**. A standard limit (about 3.5 GB) cannot load Inkling in memory; it needs the streamed tier, which needs the address space of the first case.

## Keep the memory capabilities when you re-sign

Without either memory entitlement, a phone with more than 3 GB of RAM can map only about 5.4 GiB in one piece (the map ends near 17.4 GiB, the shared region takes 6 to 12 GiB, and the first 4 GiB is empty). A bigger file, such as Inkling 2 Mini at 6.41 GiB, cannot be mapped at all, however much memory the app frees first. This comes from reading the XNU source, not from a device measurement.

Either key gives the large address space (up to 63 GiB), but keep both. The App ID needs both capabilities:

- Extended Virtual Addressing: `com.apple.developer.kernel.extended-virtual-addressing`
- Increased Memory Limit: `com.apple.developer.kernel.increased-memory-limit`

The `AnyRouter-debug-adhoc` IPA carries both. A re-signing tool that drops them is what breaks large models. To check an install, open Settings › Diagnostics: **Large address space** should say Yes, and **Largest file it can open** should be well above the size of the model file. When a load fails with "mmap failed: Cannot allocate memory" on an install that has neither key, the reply says to re-sign with one of them.

To check an IPA before you install it, unzip it and run this on `Payload/AnyRouter.app`:

```sh
codesign -d --entitlements :- AnyRouter.app
```

Look for `com.apple.developer.kernel.increased-memory-limit` and `com.apple.developer.kernel.extended-virtual-addressing`, each set to true. One is enough for the large address space; both is better.

Two ways to install with the keys kept:

- **A paid developer team.** Enable both capabilities on the App ID (Increased Memory Limit and Extended Virtual Addressing), then sign the IPA with a profile for that App ID.
- **AltStore on a free Apple ID.** AltStore has an option to install with the increased memory limit; check AltStore's current docs for where it is and for whether it also adds Extended Virtual Addressing. A free Apple ID cannot enable capabilities on its App ID, so after installing, confirm in Diagnostics that **Large address space** says Yes.

## Extensions in the IPA

The bundle ID is `oneni.anyr.app`. A copy installed under the old ID `dev.anyrouter.app` is a separate app, so delete it first.

The IPA carries the Control Center and Lock Screen controls as an embedded extension (`oneni.anyr.app.controls`, in `AnyRouter.app/PlugIns`). Sideloadly and AltStore re-sign every embedded extension with your Apple ID. Each extension takes one more App ID from the free-account limit, so install it once and renew it, rather than reinstalling. The controls need no App Group: their intents open the app and run there. Add them from Control Center (Edit, Add a Control, AnyRouter) or the Lock Screen.

The IPA also carries the share extension "Ask AnyRouter" (`oneni.anyr.app.share`). It hands images and PDFs to the app through the App Group `group.oneni.anyr.app`. The CI build is unsigned and carries no entitlements, so whether the group exists is up to your signing tool. Apple lists App Groups as available to free accounts, but Sideloadly and AltStore may drop or rename the group. When the group is missing the extension still sends **text and links up to 1,500 characters** to the app through an `anyrouter://` link; images and PDFs show a message instead, and you attach them in the app with + (Photos, Files). The TestFlight build has the group.
