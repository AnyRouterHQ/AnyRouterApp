# Hub (Local Models)

The list of local models behind Settings, Local Models, Browse all models: installed ones, ones downloading with progress, ones not installed with a Download button, a fit badge, Sort and Filter menus, and search. The Models tab shows the Local Models screen that leads to it: On This iPhone (Apple, installed models, Storage), Downloading with a Pause or Resume button per row, From Hugging Face (picks with the fit line, Get, and Browse all models), Voice, Advanced.

## Sub-features

- `hub-installed` shows installed models.
- `hub-progress` shows the 42% download.
- `hub-search` filters the list (`Search models`).
- `hub-sort-filter` the Sort (`hub.sort`) and Filter (`hub.filter`) menus open.
- `hub-fit` fit badges per row (screenshot judgment only).
- `hub-storage` `hub.storage` shows storage use; flow `ModelStorageTests` covers listing and clearing what is on disk.
- `hub-hf-search` Hugging Face repo search needs the network and is not driven.

## How to get to it (user POV)

- Settings tab, `Local Models`, then `Browse all models` (`local.browse`).
- The `Models` tab opens Local Models directly.
- The model picker's Local scope also has `model-picker.browse`.

## Driving it with the journeys harness

Preconditions:

- Demo launch. Installed: Qwen 3.5 0.8B and Llama 3.2 1B Instruct. Downloading: Gemma 3 1B at 42%. Not installed: Qwen3 1.7B, Llama 3.2 3B (tight fit).

- **Open.** `openSettings`, tap `Local Models`, then `Browse all models`. `hub.list` exists and a row labeled with `Qwen 3.5 0.8B` is present.
- **Progress.** Scroll until a row with `Gemma 3 1B` is hittable and a progress indicator or `42%` exists.
- **Sort and filter.** Tap `hub.sort`: `Recommended` appears. Tap `hub.filter`: it opens a menu. Tap it again to close.
- **Search.** Tap `Search models`, type `Llama`. The `Qwen 3.5 0.8B` row disappears. `Llama 3.2 1B` stays.
- **Proof.** Screenshots `hub-top`, `hub-download-progress`, `hub-sort-menu`, `hub-filter-menu`, `hub-search-llama`. Journey `hub`, one pass (light).

## Gotchas

- Rows are combined accessibility elements. Match them by label (`CONTAINS`), not by static text.
- Download, Pause and Cancel are no-ops in demo data. Do not claim a real download was verified. Real downloads and fit numbers belong to the model-smoke workflow.
- On Dec 9 (run 48293145387) this journey failed at the second step (`hub-download-progress`; only `light-01-hub-top.png` exists). The cause is not read yet.
- `-ARDemoTooBigInstalled YES` and `-ARDemoOffCatalog YES` add a too-big model and an off-catalog model (flows `SettingsModelsTests`, `ModelStorageTests`).
