# Changelog

## Unreleased

## [1.4.0 Preview 1](https://github.com/Niklex21/still/releases/tag/v1.4.0-preview.1)

Released December 16, 2026 (build 42).

### Find a screenshot from anywhere

- Press **⌥⇧Space** to search by text, app or subject. Preview results with the arrow keys, press Return to copy an image, **⇧⌘C** for text or **⌘E** to edit. View matching words alongside on-device AI descriptions.
- Still indexes text and meaning in the background. Exact hits appear first. Related results follow as the index fills, and Still reuses it after a restart. Private captures skip search.
- Hover over a pin to pinch and move it with two fingers. Change direction at any screen edge or size limit without getting stuck. Drag one pin without moving the others. **⌘⌫** now closes the pin and keeps the screenshot in History. **⌥⌘⌫** moves it to Trash.

### Markup

- Draw curved arrows and filled rectangles with adjustable corners. Slide two fingers on the trackpad for a straight arrow.
- Highlight text across lines, dim everything around a detail with Focus, or soften an area with Blur. Use solid redaction for sensitive information. **Find Private Text** also flags partial or unformatted numbers beside an SSN label.
- Preview background, corners, padding and shadow directly on the canvas. New window captures have subtly rounded corners.

### Getting started and the Library

- A new drag-to-install window and a shorter Quick Start introduce the shelf, markup and search. Choose shortcuts, check screen access and try three animated examples. Setup resumes after a permission restart.
- Use **⌥⇧5** for private captures. Change shortcuts in **Settings → Shortcuts**. Existing shortcuts and login preferences are preserved.
- Open **Settings** at the bottom of the sidebar. Find more capture modes beside **Capture Area**, filters beside search and saved walkthroughs in the sidebar. Select shots with checkmarks, ⌘, ⇧ or a drag across the grid.
- Moving away from the fourth preview restores the original queue. **Show Shelf** and **Hide Shelf** toggle visibility without clearing it.

## [1.3.0 Preview 1](https://github.com/Niklex21/still/releases/tag/v1.3.0-preview.1)

Released December 14, 2026 (build 37).

### Getting started

- Take the shortest path with **Use Defaults** or choose **Customize** to review shortcuts, the floating shelf and launch at login. Skip setup any time and reopen it from **Help → Quick Start**.
- Use ⇧⌘4 and ⇧⌘3 for Still after releasing them in macOS. Still checks for conflicts before switching and can restore your previous keys.
- Open Settings with **⌘,**, the gear next to Library search or the Still menu. Closing the last window leaves capture shortcuts running in the menu bar.
- The new Dock icon has a single sky-blue background and supports light, dark and tinted appearances.

### The floating shelf

- Swipe sideways over a preview to tuck the shelf away without losing the queue. Restore it with the handle or **⌥⇧−**.
- Choose preview size, starting corner and growth direction in **Settings → Shelf**.
- Click any corner of the sample screenshot in **Settings → Controls** to assign an action. Switch to **Holding ⌥ Option** to configure the other four. The recorder adds ⌥ for you, so pressing K records ⌥K. Hide shortcut hints without disabling the keys.
- **Hide date** now updates the sample immediately in both layouts. When the time is visible, it sits between the lower actions.
- **Copy for Sharing** explains each size. The former “Chat-ready” option is now **Up to 1,600 px wide**. It shrinks only wider images and leaves the original alone.
- A purple lock distinguishes private captures during selection, on previews and in the stack. Timestamps are easier to read on busy images.

### Capture, markup and search

- Capture Still’s own windows while keeping floating previews and pins out of the screenshot.
- Add a background to a single screenshot in the editor. New window captures keep the unframed original so you can replace or remove the background later.
- Change tools with a single letter. Arrows end at the point you choose. Repeated saves preserve the source pixels. Export shows final dimensions and a maximum width field.
- Browse the Library by day, app, pinned or edited screenshots. Choose a thumbnail size, favorite a screenshot or select two to compare. Thumbnails load in the background and search waits for results before showing an empty state.

### Website and Raycast

- Try the [interactive shelf, markup and search demos](https://still.nikanov.me/) and follow the [Raycast guide](https://still.nikanov.me/guide/#raycast).
- Updated two dependencies in the bundled Raycast extension to address security advisories.

## [1.2.0 Preview 1](https://github.com/Niklex21/still/releases/tag/v1.2.0-preview.1)

Released November 16, 2026 (build 31).

- Move the screenshot shelf by dragging the center grip. The bar expands as you approach, and the cursor changes from an open hand to a closed hand as you drag.
- Click Collapse or press **⌥⇧−** to tuck the shelf out of the way. Press the shortcut again to restore your queue. You can change it in Settings → Shortcuts.
- Open History from the clock on the shelf. History now loads thumbnails as you browse, making it faster to open and close large libraries.
- Drag screenshots into upload fields, including the Lovable composer, as temporary PNG files. A successful drop removes the preview and keeps the original in History.
- Area capture shows a crosshair while you aim and drag. Starting another area capture replaces an unfinished selection.

## [1.1.0 Preview 2](https://github.com/Niklex21/still/releases/tag/v1.1.0-preview.2)

Released November 9, 2026.

- Quick Start opens on first launch and shows your configured shortcuts. Help lets you reopen the guide or prepare a bug report.
- Hold Option over a thumbnail for alternate actions, including Prepare for Upload, Copy Text, full-size copy, and immediate Trash.
- Added signed in-app updates for future releases and optional usage counts. Usage reporting defaults to off.

## [1.1.0 Preview 1](https://github.com/Niklex21/still/releases/tag/v1.1.0-preview.1)

Released November 8, 2026.

- Scrolling captures show a live preview beside the selected area. Stitching handles sticky headers and floating buttons.
- Area capture freezes the screen when selection starts. Added private and repeat-region captures.
- Using the last pending screenshot hides the automatic shelf. Added sharing presets, a hover shortcut for copying for sharing, and optional history retention.
- Added editor zoom and pan, inline text editing, aligned image comparisons, and support for longer walkthrough captions.

## [1.0.0 Preview 1](https://github.com/Niklex21/still/releases/tag/v1.0.0-preview.1)

Released November 6, 2026.

- First public universal DMG. Capture a region, window, screen, or scrolling area and drag screenshots from a floating queue.
- Annotate with editable shapes and numbered pins, copy text with OCR, compare images, or combine a batch into a walkthrough.
- Search local history by text, metadata, or visual descriptions. Includes customizable shortcuts and optional Raycast integration.
