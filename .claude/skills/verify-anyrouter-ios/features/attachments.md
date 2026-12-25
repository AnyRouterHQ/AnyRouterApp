# Attachments

What goes into a message besides text. The composer's `Add` menu offers Photos, Camera and Files. A staged file shows as a chip above the field and enables Send without any typing. A photo in a reply opens a zoomable viewer.

## Sub-features

- `attach-menu` `Add` opens a menu with `composer.add-photos`, `composer.add-camera`, `composer.add-files`, `composer.tools` in Task mode, and `composer.more` (Presets, Plugins, Read text, Extract fields, Decide about this).
- `attach-chip` a staged file shows `attachment-chip.<filename>` with a `Remove <filename>` button.
- `attach-viewer` a photo in a message (`attachment.<filename>`) opens `image-viewer`; `Close` returns (flow `ReplyPartsTests`).

## How to get to it (user POV)

- Tap `Add` next to the composer and choose Photos, Camera or Files.
- Share a photo or file to the app from another app (Share extension, not reachable here).

## Driving it with the journeys harness

Preconditions:

- Demo launch. `-ARDemoAttachFile YES` stages `notes.txt`.

- **Menu.** Flow `ChromeTests`: tap `Add`. `composer.add-photos` and `composer.add-files` exist. `composer.add-camera` exists and is disabled.
- **Chip.** Flow `AttachmentTests`: `attachment-chip.notes.txt` appears, `Send` is enabled with no text. Tap `Remove notes.txt`: the chip goes.
- **Proof.** Flow result lines only. No journey and no screenshots.

## Gotchas

- The Simulator has no camera, so Camera is disabled and the live camera screens (`camera.*`) are not driven. The photo picker and file importer are system UI and are not driven either. Only the staged-file path is.
- Opening a photo needs the `Reply parts` chat (`-ARDemoParts YES`). See reply-parts.md.
