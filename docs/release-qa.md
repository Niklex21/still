# Release QA

This matrix separates deterministic checks from desktop behavior that needs a person or a clean interactive Mac. A successful build does not mean every workflow is verified.

## Automated, with synthetic data only

Run `./scripts/check.sh`. It uses temporary libraries and a named clipboard; it does not display app windows or capture the desktop. The native tests need a logged-in macOS session for AppKit and isolated hotkey registration. Some restricted shell sandboxes prevent macOS NSItemProvider from loading its own temporary file; run the test outside that shell sandbox rather than weakening app permissions.

| Area | Coverage |
| --- | --- |
| Images and scrolling | Every-pixel overlap offsets, stitching, orientation, window framing, limits, readable drag-provider files |
| Queue | Current three plus older pending stack; success/cancellation; no backfill; close dismisses all; handled/viewed images do not return on next capture; unread count |
| Setup | Fresh preferences, login opt-out and approval, permission denial and relaunch, shortcut switching and restore, explicit dismissal, menu and sidebar, offscreen SwiftUI layouts |
| Interaction | Hover suppression during scroll, stationary stack-edge resize loop, layout exit guard, manual-open persistence, automatic-empty hiding |
| Editor | Editable round trips, crop/revert, undo/redo, opaque redaction + OCR, save rollback, unchanged-save no-op, inline commit/cancel, zoom anchor and Retina pixel scale, two-finger arrow and cancellation |
| OCR/search | Real Vision words and positions, source/date/tag filters, literal retrieval, local semantic synonyms when available, floating search ranking and keyboard copy |
| Visual descriptions | Controlled analyzer: serialized inference, cancel/stale/edit/delete/restart/retry/unavailable handling. Actual model test is a separate opt-in check |
| Sharing | PNG/JPEG/HEIC decoding, dimensions, original preservation, 1× clipboard preset, bounded JPEG file budget |
| Privacy/cleanup | Private metadata never persists; no private background indexing; final-user lease; retention protections; partial Trash rollback and persistence |
| Compare | Identical images, positive/negative translation, changed pixels, ignored regions, asynchronous comparison, wipe UI rendering |
| Rendering | Offscreen synthetic Library, editor, export, privacy/controls, expanded History shelf, Compare snapshots |
| Raycast | TypeScript check, search/filter tests, production CLI build into isolated output, npm audit |
| Distribution | Universal build, strict code signature verification, DMG integrity/checksum; source installer to an isolated destination |

Comparison fits images into the first capture's canvas without stretching. Translation alignment searches up to 10% of each dimension, capped at 100 comparison pixels. It is not image warping or proof of pixel identity: comparison is bounded to a 2000-pixel longest edge, tolerance is adjustable, and translated non-overlapping edges are excluded from the percentage. Ignored rectangles and comparison settings are session-only.

For Apple's real on-device model, run:

```sh
dist/Still.app/Contents/MacOS/Still --visual-model-test
```

This uses generated chart/shape images and the bundled app icon; it does not analyze your library. System Vision OCR or the semantic model may be unavailable on a virtualized CI runner, even after an OCR CPU retry. `--allow-unavailable-model` explicitly logs only the affected model checks as skipped; failed assertions still fail the run. Strict local tests omit this flag and exercise real OCR/redaction retrieval. A controlled-analyzer pass must never be reported as a real inference pass.

## Manual gate before promoting a public release

Do these in an approved desktop session or on a spare Mac. These are **not implied by the automated checks**:

- Fresh browser download, Gatekeeper warning and documented Open Anyway path; first-launch screen permission, rejection/regrant, reinstall with changed ad-hoc signature.
- Region/window/main-screen capture; Esc cancellation; repeat region after display removal; delayed capture/cancel; confirm focus returns to the original app.
- Window wallpaper framing on Retina and external displays; repeat region on displays with negative coordinates.
- Manual and optional automatic scrolling on browser/document content, including sticky headers and reaching the end.
- Open a new installation with an empty library. Test Skip and Escape, each Back action, shortcut recording, launch at login, screen access denial, macOS relaunch and the first capture. Check that usage sharing stays off. Replay Quick Start from Help.
- On a test account check the optional Mac shortcut switch, first with one key still owned by macOS, then with both keys released. Restore the previous keys in Still and turn the Mac shortcuts back on.
- Open the Library while a pin is visible. Check the application menu, ⌘, and the Settings button at bottom left. Confirm the Dock icon leaves when the last normal window closes. Try recent apps, pinned and edited filters, both thumbnail sizes, and selection with a checkmark, ⌘, ⇧ and a marquee. Open Compare, then start a guide from the Walkthroughs sidebar and confirm the picker stays open.
- Trigger floating search with Still in the background, including over a full-screen app. Type immediately, navigate results, copy, edit and drag into another app. Escape should return focus to the original app. Confirm private shots never appear.
- With Pencil selected, draw with one finger and then two on a trackpad. Check arrow direction with natural scrolling on and off, lifting without inertia, a single undo, pinch to zoom and Space-drag to pan.
- Check the mounted Finder layout with tab bars shown and hidden. Confirm the app and Applications labels fit inside the frame.
- Capture while all windows are closed; launch at login; shortcut conflicts and custom recording; verify an explicit Quit stops capture.
- Move shelf/pins across displays; stack hover without movement; scroll while hovered; corner buttons and keyboard actions; close/delete semantics in queue versus History.
- Drop into Finder, a message composer, browser upload target, and back into Still; cancel a drag; check a destination can read a private dropped file.
- Upload path helper in an actual file chooser; Copy for Sharing into an app that may re-encode images.
- Editor text field focus, Return/Shift-Return/Esc, zoom/pan/tool shortcuts, clipboard and save/export dialogs; inspect all controls in light/dark mode and Reduce Motion.
- Compare unrelated/different-sized captures, ignore a changing clock, export the highlighted result; walkthrough ordering/captions, PDF and Markdown folders.
- Raycast install/search/preview and native commands; actual Intel execution and the oldest supported macOS on separate hardware/VM when available.

## Current release pass

Each entry records what was actually tested for that build. The release manifest includes the source commit, workflow run, supported architectures and DMG checksum. The checklist above covers additional manual tests.

### 2026-12-16 · 1.4.0 Preview 1, build 42

- **Sparkle** — Verified the signature of a fresh public download against the update keys in builds 37 and 42. Changing a single byte in a test copy caused signature verification to fail as expected.
- **Upgrade** — Replaced a development build in Applications on Apple silicon. All existing capture IDs and custom shortcut bindings survived. The installed executable matched the development package. A live capture fixture stopped when the desktop was obstructed. No personal screenshots were used for published materials.
- **Search** — In a 176-item synthetic library, the first partial no-match response took 42 ms while the initial background index took 9.8 seconds. A reopened library returned an exact match in 1 ms, a synonym-only match in 28 ms and a complete miss in 27 ms. All 100 alternating text and semantic queries returned the expected capture. The 95th percentile was 36.5 ms to an actionable result, excluding UI animation. In a separate library with six sample pictures, a search for “red wildflowers” returned the poppy photo. The local description mentioned “red poppies”. The ticket search highlighted “festival” in recognized text.
- **Pins** — Tested with simulated input and real AppKit windows. Saw 93 distinct displayed sizes over 166 input samples and one final save. Eight round trips returned to the same frame. Reversals at all four screen edges, minimum-size reversal, immediate drag handoff, another pin moving independently and 100 alternating zoom deltas passed. Physical trackpad feel still requires a hands-on check.
- **Queue** — One hosted Mac run failed the fourth-preview assertion after a fixed 50 ms wait. In an isolated reproduction, deliberately stalling the main loop for 85 ms produced 16 late reviews in 32 runs, with no lost captures. Waiting for the actual expansion, review and collapse callbacks passed all 32 runs, including 16 stalls. This changes only the self-test.
- **Transparency preview** — The Intel runner aborted in the Metal renderer while opening the background inspector. Replaced its only SwiftUI Canvas with a static checkerboard path, keeping the same pixels on Apple silicon. The original and updated frame inspector snapshots have identical SHA-256 checksums. The [runner issue](https://github.com/actions/runner-images/issues/15251) includes a standalone reproduction of the assertion.
- **CI** — [Checks](https://github.com/Niklex21/still/actions/runs/49769149892) passed for [4097a70](https://github.com/Niklex21/still/commit/4097a70dc01f346bcad31f670976b064deb7fb71) on Apple silicon and macOS 15 Intel. The public download matched the CI image byte for byte.
- **Package** — The published universal DMG passed SHA-256, image verification, strict code-signature inspection, both architecture checks, installer layout and update-key checks. A mounted copy passed 440 native checks, the visual pipeline and the on-device model. 68 unit tests, 438 debug checks, Raycast tests, build and dependency audit passed. This is an ad hoc signed preview without Apple notarization. The Mac under test did not perform a fresh browser install or an end-to-end Sparkle upgrade for this release.
- **Site** — Checked a 390-point mobile viewport and a 1,380-point desktop viewport. Played both 22-second films, checked the keyboard close action, marked up a sample, undid an arrow, searched by concept and moved an individual preview to the right edge without moving its neighbor. Reviewed the updated guide, comparison page and download targets.

### 2026-12-16 · 1.4.0 candidate, build 41

- **Search** — On this Apple silicon Mac, a cold no-match query in a debug build took 9.5 seconds on build 40. On build 41 the first partial response arrived in 39 ms while the initial background pass ran for 8.8 seconds. Reopening the same 146 synthetic captures returned a completed miss in 29 ms, a synonym-only match in 28 ms and an actionable literal match in 1 ms. Timings measure search model callbacks, excluding window animation and painting.
- **Pins** — A native panel showed 95 distinct sizes during 149 simulated samples in 0.8 seconds and saved its final position once. Verified subpixel accumulation, minimum and maximum sizes and unpinning with the dismiss shortcut while retaining a normal capture in History. Physical trackpad feel still needs a hands-on check.
- **Automation** — 68 Swift tests and 426 debug checks passed. Tests cover cold and warm search, corrupt cache recovery, edits, deletion, private exclusion and a new on-device description arriving during an active semantic query. The Raycast extension passed typechecking, five tests, its production build and the dependency audit.

### 2026-12-15 · Local 1.3.0 candidate, build 40

- **Local install** — Built both Mac architectures. Verified the installed signing requirement, executable, existing capture IDs, shortcut settings, a live test-card capture and the search shortcut opening and closing. No public release.
- **Automation** — 66 unit tests, 419 debug checks and 421 signed app checks passed. The controlled visual-index suite and real on-device model suite passed.
- **Search** — On a synthetic library of 146 captures, a cold exact query reached the first actionable result in about 6 ms, down from 6.3 seconds. This measures the model callback, excluding window presentation. Semantic refinement took about 6.5 seconds on its first run. Confirmed separate text and image descriptions using local OCR and Apple Intelligence on the sample ticket.
- **Interaction** — Verified collapse after hovering the fourth capture, the capture button in both appearances, compact toolbar, clickable background tiles, grouped undo, editable curves, word highlights, Focus and Blur. Checked a rendered blackout by inspecting exported pixels and repeating text recognition. Synthetic trackpad sequences cover adjacent contacts, missed gesture starts, momentum, cancellation and concurrent pin movement and scaling.
- **Hands-on check remaining** — Test close two-finger drags and simultaneous pin translation and resizing on physical trackpads. Event injection cannot test how the hardware distinguishes nearby contacts.

### 2026-12-15 · Local 1.3.0 candidate, build 39

- **Automation** — 62 unit tests, 390 debug checks and 392 signed bundle checks passed. Reviewed the permission, recovery, deferred setup and tour states with synthetic data. The new search binding has coverage for registration conflicts and saved choices.
- **In-place upgrade** — Verified both architectures, strict signature validation and compatibility with the installed development identity. Verified that the existing Library IDs and previous shortcut assignments survived the update. The installed build captured its own synthetic test window and excluded the covering shelf. Pressing ⌥⇧Space opened and closed the floating panel with the Library active.
- **Scope** — This pass used an existing permission grant. The first grant, any macOS restart prompt and search over a different full-screen app remain manual checks. No public release was made.

### 2026-12-15 · Local 1.3.0 candidate, build 38

- **Automation** — 62 unit tests and 383 native debug checks passed. The setup checks use simulated permission and login states. Editor checks exercise gesture phases, changing a pencil stroke to an arrow, cancellation, tiny movements and undo.
- **Interface** — Inspected light and dark Library windows, empty Walkthroughs, selection and the floating panel with sample images in an isolated AppKit test. Invoked the walkthrough and range handlers to check the picker remains visible. Inserted text into the focused search field, checked a single match and tested keyboard copy on a separate pasteboard.
- **Local DMG** — Inspected Finder with its tab bar showing. Verified both architectures, the Applications link, standard and Retina backgrounds, SHA-256 and strict code signature on the mounted volume. On Apple silicon the packaged app passed 385 native checks, the controlled visual pipeline and real on-device model checks.
- **Remaining** — Physical two-finger gestures, a clean Mac’s permission prompts and restart, a cross-app shortcut and drag pass including full-screen Spaces, and running this candidate on Intel. This build is ad hoc signed and has no notarization ticket.

### 2026-12-14 · 1.3.0 Preview 1, build 37

- **Local automation** — 62 Swift tests and 351 debug checks passed. Tested the date preview with both sets of actions, including live changes, saved preferences and a compact shelf. The sharing preset keeps its saved value and limits the width of a copy without enlarging a small image.
- **Packaged app** — Downloaded the [release](https://github.com/Niklex21/still/releases/tag/v1.3.0-preview.1) and matched its DMG, checksum and manifest against the staged files. The mounted DMG and copied bundle matched all 184 entries in the build. All 353 optimized native checks, the visual search pipeline and the real model test passed on Apple silicon. The bundled Raycast extension passed typechecking, five tests, its production build and the dependency audit.
- **Compatibility** — [GitHub’s release checks](https://github.com/Niklex21/still/actions/runs/49394846187) built both architectures and ran the CI package on an Intel macOS 15 runner. [CodeQL](https://github.com/Niklex21/still/actions/runs/49394846241) passed.
- **Updates** — Verified the DMG against the Sparkle public key from build 31. A one-byte change failed verification. An isolated copy of the build 31 updater recognized build 37, the URL and file size. This checks discovery and signature verification. A complete in-app installation over the prior public preview still needs a manual run.
- **Installed development build** — Verified screen access and capture of Still’s own test window after updating in place. Confirmed the existing library IDs, login setting and custom shortcuts persisted. Toggled **Hide date** in the live Controls preview, checked both layouts and restored the original preference.
- **Remaining manual checks** — Clean first-install permission prompts, macOS 14, multi-display capture, a physical trackpad swipe and cross-app transfers from the final DMG.

### 2026-12-14 · Local candidate, build 36

- **Local automation** — 61 Swift tests, 342 native checks in debug and 344 in the optimized universal app passed on Apple silicon. The controlled visual search pipeline and real on-device model checks passed. The extension passed typechecking, five tests, a distribution build and a dependency audit with zero open advisories.
- **Setup and shortcuts** — Exercised both setup paths with isolated preferences. Checked the four standard corners and four Option corners, recording a single key, adding extra modifiers, handling conflicts, Escape, Delete, persistence after reload and hiding shortcut hints. Geometry tests cover 24 combinations of preview size, corner and growth direction. Swipe checks use simulated input.
- **Capture and markup** — Verified the installed app can capture its own titled window while excluding a floating panel covering it. The opt-in command below reads a 24-point synthetic patch. It needs existing screen permission, skips the real library and saves no screenshots. Checked editable background changes, crop and repeated saves against synthetic source pixels.
- **In-place update** — Verified the local signing identity, screen access, login preference, Library IDs and background process after closing the Library. Opened Settings with ⌘, and verified the Option recorder and cancellation there.
- **Still to verify on hardware** — A fresh download with a clean permission state, upgrading an earlier public preview, a physical trackpad swipe, Intel execution, macOS 14, multiple displays and cross-app transfers on the final download remain separate checks.

```sh
/Applications/Still.app/Contents/MacOS/Still --self-capture-test
```

### 2026-12-14 · Build 33 local candidate

- **Automated** — 58 Swift tests, 280 native checks, the controlled visual-search pipeline and the on-device model test passed on Apple silicon. Repeated the native and image-search suites against the optimized bundle. The sample chart, edited shape and app icon were searchable. The Raycast extension passed five tests, type-checking and a distribution build. The lockfile audit returned zero known vulnerabilities.
- **Interactive fixtures** — Exercised real SwiftUI controls inside isolated windows using sample data. Checked custom shortcut recording and cancellation, persistence, Back, Skip, access recovery, and the first saved screenshot with the shelf on and off. Login and permission services were simulated. Verified Library navigation, favorites and two-item selection. All 19 application lifecycle checks passed in an unlocked session, including real foreground focus, application-menu dispatch, the toolbar gear, status item, Settings link, reopen and background transitions.
- **Packaging** — Both arm64 and x86_64 target macOS 14. The locally signed universal bundle satisfied the previous installation’s signature requirement. The private test DMG passed checksum, read-only mount, Applications link, copy-out, code signature and full file comparison checks.
- **Installed app** — Reopened Library, opened Settings from the gear and ⌘, and verified existing screen access, launch at login and shortcut registration. Replayed Quick Start including Back, shortcut recording and cancellation, and the optional macOS shortcut sheet. Opened a private region selection and canceled it. Closing all windows left Still running. Verified library IDs and shortcut, shelf and login preferences after the in-place upgrade.
- **Transfer fixture** — A local browser file input received the test PNG with matching dimensions, byte length and SHA-256. This check used the test file directly.
- **Pending** — Verify an actual login, global shortcut conflicts, a completed first capture with fresh permissions, live cross-app drop, paste and chooser workflows, and a fresh download and update from the previous public build on the actual distribution artifact. This internal DMG is not a public release.

### 2026-11-07 local evidence

On Apple Silicon with macOS/Xcode 27: 38 Swift tests and 177 native checks passed; controlled visual-index lifecycle checks passed; real on-device chart, edited shape, and bundled icon inference passed. Raycast typecheck, five tests, isolated production build, and npm audit passed with zero advisories. The source installer built, verified, and installed into `.build/install-qa` without launching. The first new universal DMG mounted read-only, passed strict signature verification, exposed both architecture slices, and passed the same 177 native checks from its mounted bundle. These counts do not sign off the manual gate above. The final rebuilt artifact and remote CI are recorded in the PR. The expanded strict local suite now includes private walkthrough/cleanup protections, long PDF captions, and CPU OCR.

### Public 1.1 preview 1 transfer test, November 8

On Apple Silicon running macOS 27.0.1, a fresh Chrome profile downloaded the public DMG with quarantine intact. Its SHA-256 matched the published checksum. Gatekeeper blocked the first launch and the user approved Open Anyway. The downloaded app opened with an empty, isolated Still library on an existing macOS account.

A synthetic screenshot went through the public app’s shelf into an empty Finder folder and a Chrome drop target. Both recipients got the original PNG bytes. Hover-⌘C followed by ⌘V in Chrome delivered an 820 × 330 image with identical decoded pixels. Prepare for Upload followed by ⌘⇧G and ⌘V in Chrome’s native file chooser delivered the original PNG bytes to a loopback HTTP server. The successful drag and copy cleared their queue entries and preserved History.

Screen Recording remained denied on a translocated test copy after the user enabled Still and relaunched it. A Finder-installed copy was seen running at /Applications/Still.app, then disappeared twice. The cause was not established. The previous working local build was restored. A successful capture after granting permission to the public DMG on a clean account remains open. Intel, minimum macOS 14, and multi-display desktop QA also remain open.

### Updater and onboarding candidate

A disposable pair of updater-enabled Still apps with an isolated library, bundle ID, and signing key exercised the real Check for Updates action. Sparkle offered build 101 to build 100 from a loopback feed, installed the signed DMG, and relaunched at the same path with build 101. The release-feed verifier accepted the signed archive and rejected a one-byte modification. The production feed’s initial signature was checked against the embedded production public key and the downloaded public build 5 DMG. Build 5 users install the first updater-enabled release manually.

The first-run guide, consent defaults, event payload, lack of a persistent analytics ID, opt-out, and editable issue URL are covered by the packaged native checks. The build 10 US ingestion smoke test received HTTP 200 for a single synthetic copy after opt-in. The write-only token cannot verify the project dashboard or IP retention setting. A source-built candidate upgrade on the existing Mac preserved the set of screenshot IDs and the customized shortcut configuration.


The previously approved daily installation had an Apple Development designated requirement. The initial source candidate was ad-hoc signed and failed preflight even with Still’s System Settings switch enabled. Rebuilding with the original personal signing identity satisfied the previous designated requirement. That build replaced the app at the same path, then captured a 750 × 232 private region of the synthetic Chrome card without a new permission prompt. The test preview was consumed. The real history IDs and shortcut configuration were preserved, and one daily Still process remained. This recovery applies to the locally signed installation. Public ad-hoc builds have build-specific identities.
