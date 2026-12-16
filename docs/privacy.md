# Privacy and data handling

Still has no account, analytics SDK, cloud sync, or application server. The app uses Sparkle for user-initiated software updates. OCR uses Apple Vision; semantic text retrieval uses NaturalLanguage; optional image descriptions use the on-device Apple Foundation Models framework on supported Macs. macOS may separately download its system models. Availability and description quality vary. Pause image analysis in Settings; existing descriptions remain local.

## Website visits

The website at [still.nikanov.me](https://still.nikanov.me/) uses the Still project on PostHog US to count page views and clicks on **Download for Mac**. A click indicates interest. It cannot tell us whether someone finished downloading, installed Still or used the app.

The site sends the public page path, event time and a random visit ID. The ID stays in that browser tab’s session storage. It changes after 30 minutes without an event, after 24 hours at most or when a new session starts. Blocking storage can make a visit count more than once. There are no analytics cookies, persistent visitor IDs, session recordings or person profiles. Screenshots, demo annotations, search text, URL parameters and referring pages are excluded. The request asks PostHog to skip geolocation. The project discards client IP addresses, although the network still sees the connection IP.

Enable **Global Privacy Control** or **Do Not Track** in your browser to skip these events. The Mac app has its own opt-in setting. The website does not link these visits to the app.

## Local files

By default, Still stores its library in `~/Library/Application Support/Still/`. This includes PNG images, immutable originals, editable annotation bases, OCR text, image descriptions, capture timestamps, source application/window names, notes/tags, walkthrough projects, and upload exports. Preferences use macOS UserDefaults. `STILL_DATA_DIR` can select another library for development.

Smart Search saves a local `SearchVectors/` cache in the library. Each entry contains numeric representations of saved screenshots and their metadata and integrity checks. It contains no image files, raw text or search queries. Treat the cache as sensitive like your library. Still skips private captures, removes obsolete entries during indexing and rebuilds the cache if it is missing. Turning off Smart Search clears it.

Files are not encrypted by Still. macOS account permissions and FileVault govern access. Any backup or sync software you run may copy them. Still's Raycast extension reads the same local public library. Sharing, dragging, copying, and explicitly exporting send data to the app or location you choose. Still cannot control destination apps, clipboard history tools, backups, or uploaded copies.

## Private Region

Private captures skip History, persisted metadata, background OCR, and image analysis. They remain usable in the current queue, editor, export dialog, or floating pin. Temporary files are necessary for drag and drop; they live in Still's `Private` directory, rather than its searchable library. After handling and closing the final editor/export/pin, the queue entry is removed from memory and its files are deleted after a short 60-second lease for drag destinations. Quitting or the next startup clears leftover private files. A crash can leave files until the next launch. This is not secure erasure or a promise that pixels only ever exist in RAM.

Dragging a screenshot creates a separate PNG in your user temporary directory. Still deletes canceled drag copies immediately and successful ones after 60 seconds so the receiving app can finish reading. Still also removes its copies when it quits and clears expired leftovers on launch.

An explicitly selected Save As location, an image copied to a clipboard, or an upload destination can retain a copy. A private capture cannot become a saved walkthrough. Explicit OCR selection in the editor can recognize text transiently without adding it to searchable History.

## Dismiss, delete, and retention

- **Dismiss / successful use:** remove from the pending queue; ordinary captures remain in History.
- **Close preview:** dismiss the entire pending queue, including the older stack. History and separate pins remain.
- **Delete in History:** move the rendered image, original, and editable annotation bases to macOS Trash and remove their index entry. Trash is recoverable until emptied.
- **Retention:** off by default. Optional 7/30/90-day cleanup moves expired ordinary history captures to Trash. Queued captures, favorites, pins, and saved walkthrough sources are protected. Malformed walkthrough files pause cleanup rather than guessing which sources are safe to remove. Separately exported files are not automatically removed.

## Redaction

Redaction writes opaque pixels into the rendered/exported image. Originals and editable annotation bases are deliberately retained locally for undo and later editing, and can still contain sensitive information. Share the rendered export, not your library or project files. Review OCR/redaction suggestions yourself; detection can miss sensitive content.

## Permissions

Screen recording enables screenshots; it is not continuously recorded. Accessibility enables automatic scrolling only; manual scroll stitching can be used without it. Launch at login is configurable and visible in macOS Login Items. Closing windows leaves menu-bar capture running; use **Quit Still** to stop it.


## Updates and optional usage counts

**Check for Updates…** contacts GitHub for the Still release feed. Sparkle verifies the downloaded update with Still’s public signing key. Background update checks and system profiling default to off.

Starting with build 10, official DMGs offer **Share usage counts** for the dedicated US Still PostHog project in Quick Start and Settings → Privacy. The switch defaults to off. When enabled, Still sends a named event after adding, copying, dragging, or exporting an ordinary screenshot. The request contains a fresh random identifier for that event. The client requests no person profile or geolocation. A network recipient can see the connection IP. Disable IP capture in the Still project before distributing a configured build.

Private captures, image contents, OCR, descriptions, filenames, source apps, search queries, clipboard contents, and device identifiers are excluded. Turning the switch off stops future events. Offline events are discarded. Builds without a project token and region omit the switch.

**Report a Bug…** opens a GitHub form with Still’s version, build, and macOS version. You can edit those fields and choose what to submit. No logs or images are attached automatically.
