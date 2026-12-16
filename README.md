# Still for Mac

**Screenshots that stick around.** Still is a free, open-source screenshot app for Mac. Take a few screenshots in a row, drag one into a message, mark up another and leave the rest on the shelf. You can find them again from Still or [Raycast](#raycast).

[**Download for Mac**](https://github.com/Niklex21/still/releases/download/v1.3.0-preview.1/Still-1.3.0-preview.1-universal.dmg) · [Watch the 22-second demo](https://still.nikanov.me/#features) · [Try Still in your browser](https://still.nikanov.me/) · [Raycast extension](#raycast) · [Build from source](#build-and-install)

[![Still’s floating shelf with three separate screenshots of poppies, a design layout and a swimmer. Each preview shows its capture time.](docs/assets/screenshots/shelf-detail.jpg)](docs/assets/screenshots/shelf.png)

## Download

[Still 1.3 Preview 1](https://github.com/Niklex21/still/releases/tag/v1.3.0-preview.1) runs on Apple silicon and Intel Macs with **macOS 14 or later**. The [universal DMG](https://github.com/Niklex21/still/releases/download/v1.3.0-preview.1/Still-1.3.0-preview.1-universal.dmg) contains the whole app. No account, subscription or developer tools required.

1. Open the DMG, drag **Still** to **Applications** and open it there.
2. This preview is ad hoc signed and **hasn’t been notarized by Apple**. If macOS blocks it, check the [release and checksum](https://github.com/Niklex21/still/releases/tag/v1.3.0-preview.1). Only if you trust the download, choose **Open Anyway** in **System Settings → Privacy & Security**. [Apple’s guide](https://support.apple.com/en-us/102445)
3. Choose **Use Defaults** or **Customize** in [Quick Start](#first-launch). Grant **Screen & System Audio Recording** access to Still and reopen it if prompted.

Already using Still 1.1 Preview 2 or later? Choose **Check for Updates…** from the Still menu. For earlier versions, use the DMG.

[First five minutes](https://still.nikanov.me/guide/) · [Privacy](docs/privacy.md) · [Security](SECURITY.md) · [MIT license](LICENSE) · [![Checks](https://github.com/Niklex21/still/actions/workflows/checks.yml/badge.svg)](https://github.com/Niklex21/still/actions/workflows/checks.yml)

## What it does

Press **⌥⇧1** to capture a region. The newest three screenshots wait on the shelf and older ones stack behind them. Drag one into another app or hover and press **⌘C** to copy. A successful drop or copy clears that preview and keeps the image in History. Press **⌥⇧0** to bring the shelf back.

### A look inside

| [Mark it up](https://still.nikanov.me/#markup) | [Find it again](https://still.nikanov.me/#search) |
| --- | --- |
| [![Still’s editor with a red circle drawn around a radio button.](docs/assets/screenshots/editor-detail.jpg)](docs/assets/screenshots/editor.png) | [![Six screenshots in History, including poppies and a festival ticket.](docs/assets/screenshots/history-detail.jpg)](docs/assets/screenshots/library.png) |
| Hover and press **⌘E**. Circle a detail, add an arrow, number the steps or cover private text. Reopen a saved edit to move a mark. | Press **⌘F** in Still. Search for a word on a ticket, filter by app or date, or find a photo by what’s in it. |

Try **“red wildflowers”** in the [sample library](https://still.nikanov.me/#search). The poppy photo has no text. On [supported Macs](#requirements), Still can describe the image locally and Smart Search can match related phrases. You can inspect the description. Text recognition works without Apple Intelligence.

- Capture a [window, a full screen or a scrolling page](https://still.nikanov.me/guide/#scroll). Pin a screenshot above other windows for reference.
- [Copy text from an image](https://still.nikanov.me/guide/#markup), resize it for sharing or [prepare a file for an upload form](https://still.nikanov.me/guide/#share).
- [Compare two versions or build a walkthrough](https://still.nikanov.me/guide/#batch) with captions. Export an image, a PDF or Markdown.

See [default shortcuts](#default-shortcuts) and [all screenshot workflows](#the-screenshot-workflow).

## Raycast

Take a screenshot from Raycast and it stays on Still’s floating shelf. Mark it up, drag it into a conversation or leave it there while you capture the next one. Use **Show Screenshot Shelf** to bring the shelf back.

In Raycast, choose the **Search Screenshots** command labeled **Still**. Type a word you remember and preview the match. Press **Return** to copy the image, **⇧⌘C** to copy recognized text, **⌘E** to edit in Still or **⌘U** to prepare the file for upload.

Still bundles the [extension source](Raycast/). Import it once with a signed-in [Raycast](https://developers.raycast.com/basics/getting-started) account and [Node.js](https://nodejs.org/) (version 24 recommended).

1. Install Still in `/Applications`. In **Still → Settings → General**, click **Open Raycast Extension Folder**.
2. In Finder, press **⌘↑** and copy the entire **Raycast** folder to a writable location such as Documents. Keep that copy in place.
3. Run **Import Extension** in Raycast and select the copied folder. Try **Search Screenshots**, **Capture Screenshot**, **Capture Scrolling Screenshot** or **Show Screenshot Shelf**.

The extension reads the local index every two seconds. It calls Still for semantic ranking and uses `still://` actions for changes to your library. [Raycast setup guide](https://still.nikanov.me/guide/#raycast)

<details>
<summary>Run the extension from a source checkout</summary>

From the repository root, run

```sh
cd Raycast
npm ci
npm run dev
```

</details>

## Requirements

| Component | Requirement |
| --- | --- |
| App | macOS 14 or later |
| Building the full app | Xcode 27 SDK, including its command-line tools |
| Capture | Screen & System Audio Recording permission for Still |
| OCR | Apple's built-in Vision framework; no separate model or service |
| Semantic ranking | Apple's English sentence embedding model, when available |
| Generated image descriptions | macOS 27+, an eligible Apple Intelligence Mac, Apple Intelligence enabled, and the system vision model ready |
| Raycast extension | Raycast and Node.js; Node 24 recommended (22.22.2+ required by the extension build tools) |

The app checks model availability at runtime. Capture, annotation, history, OCR, and literal search remain usable without image descriptions. Semantic ranking falls back to literal results when the sentence model is unavailable.

## Build and install

To build the published preview from source, clone its release tag and build locally.

```sh
git clone --branch v1.3.0-preview.1 https://github.com/Niklex21/still.git
cd still
./scripts/build.sh
```

The script builds a release executable, assembles `dist/Still.app`, creates its icon sizes, includes the Raycast extension source, and signs the app ad hoc by default. Builds after 1.1 preview 1 bundle the pinned Sparkle updater. Its version and revision are recorded in Package.resolved.

In Finder, open `dist` and move **Still.app** to **Applications**, then launch it. Or inspect and run the local installer:

```sh
./scripts/install.sh
# Optional user-local destination:
# STILL_INSTALL_DIR="$HOME/Applications" ./scripts/install.sh
```

The installer builds locally, verifies the bundle, and installs it without launching it. When replacing a local Apple Development build, it reuses the same identity and checks its signing requirement before swapping the app. Quit an existing Still process first. It does not download or run a prebuilt app, use sudo, or disable macOS security controls.

Install at `/Applications/Still.app` for Raycast semantic search. The extension invokes the app’s executable there.

For a stable local signing identity:

```sh
STILL_SIGNING_IDENTITY="Your signing identity" ./scripts/build.sh
```

Keep the same identity across rebuilds where possible. A changed signature can cause macOS to request screen-capture access again. The source build uses a fixed app identifier so normal rebuilds share preferences and library state; signing and notarization for redistribution are separate steps.

### First launch

The public preview (build 37) uses the setup shown below. **Source builds from build 38** open with a short introduction, then let you keep or change shortcuts. Launch at login starts on for new installs. Open System Settings on the screen access step and turn on Still. If it’s missing, drag the Still icon into the list or use **+** to select the app in Applications. Setup checks for changes and returns to this step after a required restart. The last screen has animated examples and optional usage counts.

When you first open Still, **Quick Start** walks you through setup. Choose **Skip setup** or press Escape at any point. Reopen it from **Help → Quick Start**. If you leave the floating shelf off, your first practice capture opens in the Library.

1. Choose **Use Defaults** to go straight to screen access, or **Customize** to choose shortcuts, shelf controls and login preferences. Still points out unavailable shortcuts. You can always make changes later in **Settings** (⌘,).
2. Choose **Allow Screen Access**. If macOS asks you to reopen Still, setup resumes at the permission step. You can review this later in **System Settings → Privacy & Security → Screen & System Audio Recording**.
3. Choose **Take a Screenshot** and drag to select an area. Double-click the preview to edit it, or drag it into another app. Usage sharing is optional and starts off.

**Prefer Apple’s screenshot keys?** Choose **Use macOS screenshot shortcuts in Still…** in Quick Start or **Settings → Shortcuts**. In macOS, go to **System Settings → Keyboard → Keyboard Shortcuts → Screenshots** and uncheck only **⇧⌘4** and **⇧⌘3**. Return to Still and choose **Switch to Still** (**Use Both** in build 37). Still checks for conflicts first. **⇧⌘5** still opens Apple’s screenshot toolbar. To switch back, choose **Manage macOS screenshot shortcuts… → Restore Previous Keys** and re-enable the two shortcuts in macOS.

| Quick Start | Customize the four corners |
| --- | --- |
| [![Quick Start with Use Defaults and Customize.](docs/assets/screenshots/quick-start.png)](docs/assets/screenshots/quick-start.png) | [![Holding Option shows a second set of four configurable actions.](docs/assets/screenshots/controls-option.png)](docs/assets/screenshots/controls-option.png) |

**Help → Report a Bug…** opens an editable GitHub issue with the app and macOS versions. **Check for Updates…** looks for signed Still releases and offers to install an available update.

For **Settings**, click Still’s viewfinder icon in the Mac menu bar. You can also open Still and choose **Still → Settings…** (**⌘,**) or click the gear next to Library search. In build 38, **Settings** is at the bottom of the Library sidebar.

**Launch at login** starts Still quietly when you sign in. Turn it off in Settings if you prefer to open Still yourself. It keeps running when you close its windows. **⌘Q** closes Still’s windows. Choose **Quit Still** from its menu to stop the app and its shortcuts.

## The screenshot workflow

### Queue, shelf, and History

A new capture appears in the floating shelf. Up to three captures from the current batch have separate previews; older queued captures form an offset stack. Move the pointer near the small pill above the previews to reveal Collapse and History. Drag its center to move all previews together. Drag a screenshot itself to attach its PNG file. Click the down chevron to minimize the queue into a movable handle. Press **⌥⇧−** (Option–Shift–Minus) to collapse or restore it from any app. Customize the binding in Settings → Shortcuts. New captures collect there until you click the stack icon or press the shelf shortcut (default **⌥⇧0**) to restore it. Hover or click the older stack to expand it, or use the shelf shortcut.

Swipe left or right over the floating previews to collapse the shelf without clearing it. **Settings → Shelf** lets you choose a size and a starting corner, then grow the queue inward in either direction. Dragging the handle overrides that corner until you choose **Return to Starting Corner**.

In **Settings → Controls**, click a corner of the sample screenshot and choose an action. Switch to **Holding ⌥ Option** to customize the other four. The recorder adds ⌥ automatically here. Pressing **K** records **⌥K**. Press Escape to cancel or click the clear button to unbind. Each shortcut follows its action across previews. Hiding keyboard hints keeps shortcuts active.

While hovering, **⌘Delete** dismisses the preview and keeps it in History. **⌥⌘Delete** immediately moves the hovered screenshot and its original to macOS Trash. You can change both shortcuts in Settings.

Hover over a preview to see shortcut hints. Hold **Option** to see matching alternate actions, then click the button or press its displayed shortcut. Dismiss becomes Trash and Copy for Sharing becomes Copy Full-Size Image with the default bindings. In History, the outlined trash can asks for confirmation; the filled red can skips it. Pin changes to Prepare for Upload and Annotate changes to Copy Text. Release Option to switch back.

The sample in **Settings → Controls** shows what you’ll see on hover. Toggle **Hide date** to show or hide the time between the two lower buttons. Adjust button size and dimming in the same panel.

- A successful drag into another app removes the image from the queue and keeps it in History. A canceled drag keeps it queued.
- Copying, exporting, editing, or pinning also consumes its queue entry. Older images do not move into newly empty preview slots.
- Closing the shelf dismisses the **entire pending queue**, including its older stack. Those images remain in History and do not return with the next capture.
- Viewing an image clears its unread count without necessarily consuming it. The counter reflects queued images still waiting for attention.
- In build 40 the expanded stack collapses when you move away. Its queued screenshots stay until you act on them or dismiss them. A shelf opened explicitly stays open until you dismiss it. The clock in the hover bar opens History; hovering the older stack expands only the pending queue.
- In History, **Move to Trash** deletes the capture's stored image files, rather than just removing its preview.

The queue starts at the bottom left. **Pin to Screen** creates a separate floating image at the bottom right; additional pins overlap in a diagonal stack. Both remember moved positions. Drag a pin to move it, Option-drag to export it, and resize from a corner. Pins survive app restarts. In build 40, hover over a pin and pinch to resize it. Move both fingers together to reposition it, including during a pinch.

### Live scrolling capture

Press **⌥⇧4**, select the content area, then scroll downward. A click-through outline marks the selected area while a small movable preview beside it grows with the stitched image. The preview is excluded from the capture; it stays visible without flashing. Press the scrolling shortcut again or click the checkmark to finish. The × cancels. If a scroll jumps beyond the available overlap, move back slightly and continue more slowly.

Normal area captures use the frozen screen shown during selection, so switching apps immediately afterward cannot change their pixels. There are no intentional waits before normal capture. Encoding and thumbnail preparation happen in the background; only Delayed Capture uses a countdown.

### Repeat, delay, sharing, and privacy

The menu bar includes **Repeat Last Region**, **Delayed Region**, and **Private Region**. Assign any of them a shortcut in Settings. Repeating validates the previous region against connected displays; if it is no longer available, select a new region. Set the delay to 3, 5, or 10 seconds in General; the small countdown has a cancel button.

With the pointer over a screenshot, **⌘C** uses **Copy for Sharing**. The default, **Up to 1,600 px wide**, copies a PNG and only shrinks wider images. A 3,200 × 2,000 screenshot becomes 1,600 × 1,000 on the clipboard. **⌥⌘C** copies the full resolution. Both keep your edits and leave the original on disk untouched.

Choose a different default in **Settings → Controls**. **Full size** keeps every pixel. **Screen size · 1×** uses the display scale if known. **JPEG under 2 MB** compresses the copy, shrinks it if needed and turns transparent areas white.

**Settings → Privacy** offers private captures and optional history retention. Retention is off by default and protects queued captures, favorites, pins, and saved walkthrough sources. A purple lock identifies private captures on the shelf and in the stack. They use temporary files for drag and drop and are excluded from indexing and history. Read [data handling and redaction limitations](docs/privacy.md).

### Default shortcuts

All of these can be changed or disabled in **Settings → Shortcuts**. Defaults apply to fresh settings; upgrades preserve custom bindings.

| Action | Default |
| --- | --- |
| Region capture | ⌥⇧1 |
| Window capture | ⌥⇧2 |
| Main-screen capture | ⌥⇧3 |
| Scrolling capture | ⌥⇧4 |
| Toggle shelf | ⌥⇧0 |
| Collapse or restore the shelf | ⌥⇧− |
| Search the open Library | ⌘F in Still |
| Floating screenshot search (build 39) | ⌥⇧Space |
| Private area (build 38) | ⌥⇧5 |
| Import / paste an image | ⌘O / ⌘V in Still |

These shortcuts apply while you hover over a screenshot.

| Action | Default |
| --- | --- |
| Copy for Sharing / original image | ⌘C / ⌥⌘C |
| Copy recognized text | ⌥⌘E |
| Annotate / pin or unpin | ⌘E / ⌘P |
| Export / prepare for upload | ⌘S / ⌥⌘P |
| Show description / reveal in Finder | ⌘I / ⌘R |
| Mark viewed / remove from queue | ⌘K / ⌘⌫ |
| Move directly to Trash | ⌥⌘⌫ |

In History, the remove action asks to move the capture to Trash. Hover shortcuts release when an editing window opens, so its normal keyboard commands can take over.

### Editable markup and text

In the updated editor, press **V** to select, **A** for an arrow, **R** for a rectangle, **O** for an ellipse, **P** for the pen, **T** for text or **N** for a numbered pin. **H** highlights, **B** covers details, **C** crops and **X** selects text. Hover a tool to see its key.

Double-click a screenshot or choose **Annotate**. Choose **Select** to move or resize existing marks; double-click text or a numbered pin to edit its label. Delete removes the selected mark. Hold Shift while drawing or resizing a figure for a square or perfect circle.

In build 40, slide two fingers over the trackpad without clicking to draw a straight arrow from the pointer. Lift to finish. Hold Space and drag to pan.

- Press **W** and draw a curve for a freehand arrow. Press **D** for a colored rectangle. The corner control remembers your last setting for both filled and outlined rectangles.
- Press **H** to highlight, **F** to focus, or **U** to blur. Click a detected word or drag across several lines. Option-drag selects a rectangle anywhere. Blur can leave information readable. Use **B** for a solid blackout.
- **Find Private Text** suggests blackouts on your Mac. Check each suggestion and inspect the exported image. The detector can miss sensitive details.
- Open **Background** and choose a tile. Corners, padding and shadow update on the canvas. Choose **Original** to remove the frame. Window captures use a 2% corner radius by default.

Use **⌘S** to save and **⌘Z / ⇧⌘Z** to undo or redo. A crop changes the exported extent while retaining the base image and annotations; **Reset Crop** restores that extent. **Revert Original** resets the editing session to the original capture. Previously flattened edits cannot be reconstructed as separate marks.

Choose **Select Text** to recognize the rendered image. Click a word or drag over words to collect text. The sidebar allows ordinary text selection, including copying only part of a line.

In build 40, the magnifying glass beside the background button suggests redactions for common email addresses, SSNs, long card-number patterns, and secret/token patterns. Review individual suggestions or apply all. These are heuristics and can miss sensitive content. Accepted redactions produce opaque masks in rendered exports. **Originals and editable bases remain in the local library**. Redaction does not erase those source files.

### Scrolling capture and window backgrounds

For a scrolling screenshot, select the moving content and scroll slowly downward. Keep roughly a third of the preceding content visible between frames. Finish saves the stitched image; Cancel discards the session. Large fixed headers, repeated patterns, animation, and changing layouts can prevent a reliable match. Still rejects unmatched frames rather than silently joining them.

Use the photo button in the editor to preview a background on just one screenshot. You can remove or replace the frame of a new window capture, even after saving. Existing screenshots with a background already baked into the PNG can only be framed as a whole. Normal Still windows stay visible during capture. Pins and the shelf are hidden.

Window captures are centered on your wallpaper by default. **Settings → Background** offers wallpaper, a gradient, a solid color, a custom image, or transparency, with padding, shadow, and dimming controls.

### History and local search

In build 40, press **⌥⇧Space** from any app to open Still’s floating search panel. Search by app, text or subject. Exact matches appear first. Use ↑ and ↓ to preview a result, Return to copy the image, **⇧⌘C** to copy recognized text, **⌘E** to edit or Escape to close. The preview highlights matching words and shows the on-device AI description when available. Use its copy button for the description alone. You can also drag the preview into another app. Search works independently of the Library filters and excludes private captures.

Press **⌘F** in Still to search the Library. The Library groups source, date, capture type, tag and text filters under **Filters**. Use **Reset Filters** to clear them while keeping your search.

**Smart Search** combines exact matches with local sentence-vector similarity over image descriptions, OCR chunks, and metadata. Turn it off for literal matching. The current semantic model is English; literal matching is still useful for other languages.

**Show Description** displays the stored image summary and visual tags. Add personal tags, notes, or a source URL there. New captures record the frontmost application's identity and available window title; Still does not infer a website URL from pixels.

On supported Macs, image analysis runs one capture at a time in the background. **Settings → Search** shows availability and progress, and lets you pause or retry it. Descriptions can be imperfect or refused by the system model. Saving an edit invalidates old OCR and descriptions, then indexes the new rendered pixels. Late results cannot overwrite a newer revision or restore a deleted image.

### Walkthroughs and comparison

In the Library, pick up to 50 saved screenshots and click **New Walkthrough…**. Use **Select** in build 37. In build 38, click the checkmark that appears on hover, ⌘-click individual shots, ⇧-click a range or start dragging in a gap between shots. You can also start in **Walkthroughs**. Reorder steps with the arrow buttons and add titles or captions. Choose **Walkthrough**, **Vertical**, or **Side by Side**. Two selected images also offer **Compare**, with an interactive reveal slider.

Save the editable project and reopen it from **Walkthroughs** in the sidebar. PNG combines the images, PDF puts one step on each page and Markdown creates a folder with the document and rendered images. Choose **Side by Side** to export a comparison as one image.

Composite images and captures have a 30,000-pixel dimension limit and a 150-megapixel allocation limit. Use a multipage PDF instead of an enormous composite when appropriate.

### Export and upload dialogs

**Export / Resize** controls format, percentage scale, maximum pixel width, and compressed-format quality. A maximum width of **0** uses the chosen scale without a width cap. Aspect ratio stays locked. JPEG composites transparent pixels on white.

For websites that only accept an Upload button, **Prepare for Upload** copies a file path. In the macOS file chooser, press **⌘⇧G**, paste the path with **⌘V**, and press Return. The corner helper uses the current PNG; the export window can first generate a resized or compressed copy. Neither action uploads a file automatically.

## Local data and privacy

Still stores its library at:

```text
~/Library/Application Support/Still/
├── library.json   # captures, queue state, metadata, descriptions, editable documents
├── Images/        # rendered PNGs, originals, and editable base images
├── Exports/       # resized/compressed copies prepared for upload
└── Walkthroughs/  # editable batch projects
```

Back up the entire directory together. User preferences, shortcuts, and remembered panel positions are managed separately by macOS preferences.

OCR, sentence embeddings, and image description generation run locally through Apple frameworks. The app has no cloud upload fallback or screenshot-sharing service. Opening a source URL, exporting a file, or dropping an image into another application is an explicit user action; that destination has its own data handling.

## Development and testing

The [website](docs/index.html) and [guide](docs/guide/) use static files. From the repository root, run these commands and open [the local preview](http://127.0.0.1:4187/).

```sh
python3 scripts/check-site.py
python3 -m http.server 4187 --bind 127.0.0.1 --directory docs
```

The checker verifies page links, screenshots, demo files and release URLs. See [publishing the website](docs/releases.md#keep-the-public-download-current) for the deployment checklist.

Run core tests:

```sh
CLANG_MODULE_CACHE_PATH="$PWD/.build/module-cache" \
SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/module-cache" \
swift test --disable-sandbox --cache-path "$PWD/.build/cache"
```

After building the app, run native integration checks from a logged-in macOS desktop session:

```sh
dist/Still.app/Contents/MacOS/Still --self-test
dist/Still.app/Contents/MacOS/Still --visual-search-self-test
```

The native suite uses temporary libraries and restores the clipboard. It exercises editable-document persistence and failed-save recovery, OCR geometry, redaction pixels, image formats, walkthrough/PDF rendering, queue behavior, pins, and shortcut registration. It also requires the system sentence embedding model. The visual pipeline suite uses a controlled analyzer to check edit/delete races, pause/resume, and retries.

To test the actual Apple Intelligence vision model on synthetic fixtures:

```sh
dist/Still.app/Contents/MacOS/Still --visual-model-test
```

That check requires an eligible Mac and a ready model. Do not treat a skipped or unavailable-model check as a successful model test. Native drag-and-drop tests require normal macOS file access; a restricted shell sandbox can prevent their temporary file representations from loading.

An isolated demo avoids importing fixtures into your real library:

```sh
STILL_DATA_DIR="$(mktemp -d /tmp/still-demo.XXXXXX)" \
  dist/Still.app/Contents/MacOS/Still --demo
```

Check the Raycast extension:

```sh
cd Raycast
npm ci
npm run typecheck
npm test
npm run build
```

To create a downloadable app or perform Developer ID signing and notarization, see [Release packaging](docs/releases.md).

See [Architecture](docs/architecture.md) for the source map, data model, and integration boundaries, and [Contributing](CONTRIBUTING.md) for change and validation guidance.

## Status and limitations

Still is an early macOS app with a downloadable universal preview and source builds. The preview is unnotarized. Use the DMG to upgrade from a build that predates the in-app updater. Scrolling stitching depends on visual overlap. AI descriptions and redaction suggestions need review. English semantic ranking and optional macOS 27 image understanding have the model requirements described above. There is no video/GIF recorder or cloud sharing backend.

## License

[MIT](LICENSE). See the [app icon notes](Resources/Icon-notes.md) and [website credits](docs/credits.md).

## Checks and release status

Run `./scripts/check.sh` to execute Swift tests, synthetic native workflows, visual-index pipeline checks, and Raycast tests/build/audit. The workflow tests use temporary libraries, a separate clipboard, and offscreen bitmap rendering. They do not take screenshots of your desktop. UI snapshots contain synthetic fixtures and are written to `.build/qa-snapshots`.

GitHub Actions repeats these checks on a separate Mac and assembles a universal DMG. CodeQL covers the optional Raycast JavaScript/TypeScript; the Swift app is not claimed to have a CodeQL audit. Dependencies are proposed for update by Dependabot. See [contributing](CONTRIBUTING.md), [security](SECURITY.md), and [the release QA matrix](docs/release-qa.md).

Automated checks do not validate macOS privacy prompts, first launch from a browser download, every drag destination, Intel execution, or real scrolling behavior. Those remain explicit manual release checks. No public preview is represented as notarized or independently audited.

[Made with ♥ in SF](https://github.com/Niklex21/still)
