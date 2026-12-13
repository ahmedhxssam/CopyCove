# CopyCove

**Copy a few things. Paste them in order.** A local clipboard history picker for macOS 14+ on Apple silicon and Intel. Press **Shift + Command + V** to search, then **Return** to copy a result and **Command + V** to paste. Clipboard history works offline. No account or analytics.

[**Download for Mac**](https://github.com/ahmedhxssam/CopyCove/releases/latest/download/CopyCove.dmg) · [Verify your download](#install) · [Build from source](#build-from-source) · [Keyboard shortcuts](#keyboard-shortcuts) · [Updates](#updates) · [How it works](docs/how-it-works.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/batch-dark.png">
  <img width="722" src="docs/batch.png" alt="Three clips selected in reverse copy order with a live comma-separated preview of Ferry Building, Pier 39, North Beach">
</picture>

## Install

**The public app is ad hoc signed and has no Apple notarization.** macOS may block the first launch. Prefer to compile it yourself? [Use the tagged source installer](#build-from-source).

1. Download [CopyCove.dmg](https://github.com/ahmedhxssam/CopyCove/releases/latest/download/CopyCove.dmg) from the [official release](https://github.com/ahmedhxssam/CopyCove/releases/latest). Quit any running copy before updating.
2. Verify the original download. In Terminal, run `shasum -a 256 ~/Downloads/CopyCove.dmg` and compare the full result's hash with **CopyCove.dmg** on the release page. Stop if it differs. GitHub CLI users can also verify [build provenance](#verify-the-build).
3. Open the disk image. In Finder, drag **CopyCove** onto the **Applications** folder. Eject the image and open CopyCove from Applications. The [ZIP](https://github.com/ahmedhxssam/CopyCove/releases/latest/download/CopyCove-macOS.zip) contains the same app.
4. If macOS says the developer can't be verified, only proceed if you trust the source and have verified the download. After the first attempt, go to **System Settings → Privacy & Security → Open Anyway** for CopyCove and confirm. Follow [Apple’s guidance](https://support.apple.com/en-us/102445). Stop for damage or malware warnings.
5. Choose whether to keep encrypted history, then select **Start CopyCove**. Capture starts with your next copy. If macOS asks for clipboard access, only grant it if you want to save copies.

<img width="660" src="docs/installer.png" alt="CopyCove disk image layout from v1.2.0. Drag the app on the left to the Applications folder on the right.">

The illustrated Finder window comes with v1.2.0. Earlier images use the same drag gesture. If Finder doesn't open a window, select **CopyCove** under **Locations** in the Finder sidebar.

### Verify the build

Starting with v1.1.0, GitHub Actions attests both release downloads. From the download folder, use a current [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify). The release notes also give a command pinned to that release's commit. Use `CopyCove-macOS.zip` in place of `CopyCove.dmg` for the ZIP.

```sh
gh attestation verify CopyCove.dmg -R ahmedhxssam/CopyCove --source-ref refs/heads/main --signer-workflow ahmedhxssam/CopyCove/.github/workflows/build.yml
```

This verifies the file's origin in the project workflow. Apple notarization is a separate check. The installer leaves Gatekeeper and quarantine settings alone.

## Updates

**Coming from v1.2.0 or earlier?** Make sure **Keep encrypted history on disk** is on and there is no storage error if you want to keep clips. Quit CopyCove, open the [new DMG](https://github.com/ahmedhxssam/CopyCove/releases/latest/download/CopyCove.dmg), drag the app into the same Applications folder and choose **Replace**. Reopen the installed app. No uninstall is needed. If you built from source, you can instead rerun the [source installer](#build-from-source).

**From v1.3.0 onward**, choose **Settings → Check for Updates** or right-click the menu bar icon. If a newer version is available, select **Download Update**, then **Install and Reopen**. Updates are optional. Only use this with your own writable copy of CopyCove in Applications or your home Applications folder. If your Mac prevents replacement, use the DMG instructions above. macOS may ask for permission to open the new version or access the Keychain.

Restarting loses unsaved memory-only clips and any queue. Saved clips and pins live outside the app and remain subject to the retention settings. See [how updates work](docs/how-it-works.md#updates) for the verification steps.

## Paste several clips

**One paste.** Copy three names separately, open **Shift + Command + V** and press **Shift + Return** three times. The list starts with the newest copy, so **Command + R** restores the original copy order. Choose **Join with → Comma** to get `Ava, Sam, Leo`. Press **Return**, then **Command + V**. The preview updates as you reorder or remove clips, even when you search or switch filters.

- Set a **Default separator** in Settings. Choose a new line, blank line, space, comma and space, tab, or no separator. **Shift + Command + J** accepts a custom separator for the current picker session, including literal spaces, up to 64 UTF-8 bytes.
- Combine file groups into one paste of up to 256 file references. Mixed formats, multiple images and larger file groups use the queue. Destinations decide how to handle files or images.

**Separate fields.** Select clips in field order. Press **Option + Return** to copy the first one immediately, then **Command + V** to paste it. Move to the next field, press **Control + Shift + V** to copy the next clip, then **Command + V**. Repeat at your own pace. Ordinary **Command + V** never advances the queue.

<img width="462" src="docs/indicator.png" alt="Three clips left. Control Shift V copies the next one, then Command V pastes it.">

The menu bar shows how many clips remain. Starting in v1.2.0, a small indicator also shows the next shortcut near the bottom of the screen while the picker is closed. It leaves your destination focused, lets clicks pass through, and keeps clip contents hidden. Switch off **Settings → Show floating queue indicator** to use only the menu bar.

If **Control + Shift + V** is unavailable, use the right-click menu or reopen the picker and press **Option + Return** without selecting clips. Cancel via **Command + Period** in the picker or **Cancel Queue** in the menu. A new picker output replaces the queue. It also ends after five minutes of inactivity, display sleep, session switch, quit, or removal of a pending clip. The current system clipboard stays in place when you cancel.

**Optional direct paste.** In Settings, enable **Paste directly** and grant Accessibility access to have each action send **Command + V** for you. The destination is the app in front when you open the picker or request the next clip. If you switch apps or the clipboard changes before the keystroke, CopyCove skips it. Check the current clipboard before pasting manually. A queue advances on a successful clipboard write. The app cannot confirm that a destination accepted the paste.

## Keyboard shortcuts

| Keys | In the picker |
| --- | --- |
| Shift + Command + V | Open or close history from any app. Switch to Control + Option + V in Settings if needed. |
| Command + Slash | Show or hide the shortcut guide. |
| Command + F · Up Arrow or Down Arrow | Focus search or move through results. Search text, source apps and paths. |
| Tab · Shift + Tab | Cycle filters forward or backward. |
| Return · Command + Return | Use the selection or force copy-only. Double-click uses one result. |
| Command + 1–9 | Use that numbered result immediately. |
| Shift + Return | Select or deselect the highlighted clip, then advance. |
| Option + Command + 1–9 · Command + Click | Toggle a specific result without using it immediately. |
| Command + R · Option + Command + Up Arrow or Down Arrow | Reverse the order or move a highlighted selection up or down. |
| Shift + Command + Delete | Remove the last item in the selection. |
| Command + J · Shift + Command + J | Cycle separators or type a custom one. |
| Option + Return · Control + Shift + V | Start a queue or use the next clip. The latter works globally only while queued. |
| Command + Period | Cancel the queue. |
| Command + P · Shift + Command + P | Toggle pin or pause and resume capture. |
| Command + Delete | Delete the highlighted clip from history when search is empty. |
| Escape | Go back, clear the selection or search, or close the picker. |
| Command + Comma · Command + Q | Open Settings or quit. |

<details>
<summary>See the picker and keyboard guide</summary>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/dark.png">
  <img width="722" src="docs/light.png" alt="CopyCove with recent clips on the left and a pinned note in the preview pane">
</picture>

<img width="722" src="docs/shortcuts.png" alt="Keyboard guide for navigation, selection, history and queues">

</details>

## What gets saved

- **Plain text and web links.** Up to 1 MiB per copy. Formatting is discarded. Copying the same content again moves it to the top.
- **Images.** One PNG, TIFF or JPEG up to 12 MiB and 24 megapixels. The picker generates thumbnails on demand.
- **Files.** Up to 256 local file references per copy. CopyCove saves paths only. Moving or deleting a file can break the reference.
- **History.** Defaults to 200 unpinned clips and seven days. Choose up to 1,000 recent clips or turn off time-based expiry. Pins survive normal expiry. The total payload limit is 50 MiB, including up to 25 pins occupying at most 25 MiB.

CopyCove checks for clipboard changes about four times a second while running. It starts with the next copy and cannot recover previous clipboard contents. Very rapid changes, unsupported formats, and items copied while paused may be skipped.

## Clear history

Open **Settings → Clear history**. Choose **Clear unpinned** to keep pins or **Clear all** to include pins and locked history. Review the scope, click **Continue**, check the acknowledgment, then click the red delete button. **Cancel**, **Return** or **Escape** backs out. Clearing all ends the queue. It leaves the current Mac clipboard, original files, settings, Keychain key and backups alone. There is no undo. Check Settings for errors if removal is incomplete.

Turning off **Keep encrypted history on disk** also requires two confirmations. It removes saved clips but keeps the current session in memory. Individual clip deletion, automatic expiry and reducing history limits work separately. Those actions can remove clips immediately.

## Privacy

History, search and paste run locally. When you request an update check or download, CopyCove contacts GitHub over HTTPS. GitHub receives normal request information such as the IP address. CopyCove sends no clipboard data, app list or search terms. If you enable persistence, it encrypts each clip and the index with AES-GCM using a random 256-bit key in your login Keychain. Data lives in `~/Library/Application Support/CopyCove/History`. A new build may trigger a Keychain prompt. Disabling saved history removes the on-disk history after confirmation and keeps the current session in memory. Clearing history leaves the system clipboard and original files untouched.

**Pause before copying secrets.** The app skips several password managers and clipboard data marked concealed, transient, autogenerated or remote. Exclusions use the foreground app and available source metadata. Apps can omit those markers, and the foreground app can change between checks. Unmarked passwords and codes may be saved. Encrypted history does not protect an unlocked picker or the system clipboard. macOS services such as Universal Clipboard and backups operate independently.

Removing just the app normally leaves saved history and preferences on your Mac. To remove clips too, turn off Launch at Login, pause capture, clear all history, verify removal, quit CopyCove and remove the app. You can remove the residual **CopyCove history** key in Keychain Access after deleting saved clips. Removing the key first makes the saved history unreadable.

## Build from source

Install Xcode 15 or later, or matching Apple Command Line Tools with Swift 5.9 or later. If needed, run `xcode-select --install` first. The app uses Apple frameworks only. Review the tagged source and installer before running them.

```sh
git clone https://github.com/ahmedhxssam/CopyCove.git && cd CopyCove &&
git switch --detach "$(git describe --tags --abbrev=0 --match 'v[0-9]*')" && bash scripts/install.sh
```

You can also double-click **Install.command** in a trusted checkout. Both paths compile for your Mac and launch **~/Applications/CopyCove.app** without administrator privileges. Add `--no-open` to install without launching. To update, quit CopyCove and run the installer from a fresh checkout of the new release. It checks the existing app's bundle ID and signature before swapping in the validated build. It leaves **/Applications** untouched. Keep only one installed copy to avoid login-item confusion.

## Contribute

Run `swift test` and `bash scripts/test-install.sh` before opening a pull request. Set `COPYCOVE_RENDER_FIXTURES=1` for sample windows in `.build/previews/`. Test with synthetic data and a private pasteboard. Keep real clipboard data out of issue reports and screenshots. For manual testing, try both appearances, a filtered selection, a comma-separated paste, a two-field queue, cancellation and pause/resume.

Run `bash scripts/package.sh` for the universal DMG, ZIP, checksums and a Finder layout preview in `dist/`. Packaging the DMG uses Python 3.11+ and downloads the hash-pinned tools in `scripts/dmg-requirements.txt` into a temporary virtual environment. For offline packaging, set `COPYCOVE_DMG_PYTHON` to a Python executable with those packages installed. The native source installer needs none of these tools.

Packaging remounts the compressed image read-only to check the app signature, Applications shortcut, window settings, icon positions and 1x/2x artwork. The preview uses the mounted background and system icons. Finder draws the actual icons and labels. For a visual check, open `dist/CopyCove.dmg` in Finder, confirm both icons flank the arrow, then eject it. See [maintainer signing instructions](docs/signing.md) for the separate Developer ID build.

[MIT](LICENSE) · Created by Ahmed Mohamed
