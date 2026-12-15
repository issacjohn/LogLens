# LogLens

**An Event Viewer for your Mac.** LogLens makes the macOS unified log readable, shows crash reports in plain language, and opens Windows Event Viewer logs on the same desk.

![LogLens](docs/icon.png)

## Why

macOS keeps a detailed record of what every app and service does, but Console.app is aimed at developers: dense columns, predicates, and raw JSON. Windows Event Viewer is familiar to anyone who has supported a PC, but it does not run on a Mac.

LogLens is the calm middle:

- Start with **problems** (errors and faults), not a firehose.
- Read a sentence explaining **what the message usually means**.
- Search by text, app, subsystem, or a raw predicate when you need it.
- Open **crash reports** with the faulting stack and a plain explanation.
- Import **Windows Event Viewer logs** (`.evtx`, XML, CSV, JSON) and read them with familiar Level / Event ID / Provider columns.
- Everything stays on the Mac. There are no accounts and no log uploads. The only network request is the optional update check against the public GitHub release feed.

## Features

### Overview
Last 15 minutes of errors and faults grouped into top issues, recent crash reports, and one-click actions: start a live stream, open a Windows log, browse history, save a log archive, or collect a diagnostic report. On a wide window the issues and actions sit side by side, so the whole desk fits on one screen.

### Live Logs
Stream the system log as it happens. Pause, search, filter by app or subsystem, choose how much detail to include, and save the filter for later.

- **Problems only** — errors and faults (the default)
- **Standard** — normal events, errors, and faults
- **Include details** — adds info-level messages
- **Everything** — adds debug-level messages

### History
Query an earlier time range (5 minutes by default) with a progress count and a Stop button. The range loads once; typing in the search field filters it instantly on the Mac instead of re-running `log show` for every pause. Wide ranges are capped at the most recent 50,000 events so memory stays bounded.

Open a `.logarchive` saved by Console, `log collect`, or LogLens to read it the same way.

### Crashes
Reads `~/Library/Logs/DiagnosticReports` and `/Library/Logs/DiagnosticReports`:

- crashes, user faults, hangs, spins, memory pressure, watchdog, and kernel panics
- exception type, termination reason, bundle, version, OS
- the faulting thread’s top frames
- a plain-language explanation and the raw report
- Reveal in Finder and Copy

### Windows Events
Open a Windows Event Viewer export on the Mac:

| Format | How |
| --- | --- |
| `.evtx` | Native Windows event log, parsed locally by the bundled `evtx_dump` |
| `.xml` | Event Viewer’s *Save All Events As XML* |
| `.csv` | Event Viewer’s *Save All Events As CSV* |
| `.json` | `evtx_dump` JSONL, Winlogbeat, or a generic JSON export |

Drag a file onto the page, use **File > Open Windows Log…**, or right-click a supported file in Finder and choose **Open With > LogLens** (or double-click if LogLens is the default).

The page is built for the way people actually troubleshoot Windows logs:

- **Level chips** with live counts: All, Critical, Error, Warning, Information, Verbose. Large trace logs open with errors and warnings selected; the import banner offers **Show All**, or turn Information back on when you need the full story.
- **Channel picker** when a file contains more than one log.
- **General / Details / Raw** tabs in the detail pane, like the event properties dialog: the message and a plain explanation, the named EventData fields, or the raw record.
- **Native table** with **resizable columns**; **↑ / ↓** moves through events, and dragging the divider resizes the event details pane.
- Very large logs render the first **2,000 rows** with a **Show More** button, so switching between Error, Warning, and Information stays instant.
- A **status bar** with the shown/total counts and the source file.
- **Provider-aware hints** for common Windows and Cisco Zero Trust Access failures, including the HTTP 400 / blocked-destination case.

> Live collection from a remote Windows PC over WinRM/SMB is not part of this version. Export the log from Windows, then open it here.

### Text, XML & JSON
Open **Text, XML & JSON** from the sidebar, **File > Open Text, XML or JSON…** (⌥⌘O), by dragging a file in, or by right-clicking a file in Finder and choosing **Open With > LogLens**.

- Text and log files (`.log`, `.txt`, `.out`, `.err`, `.trace`, `.console`, `.audit`, `.conf`, `.cfg`, `.ini`, `.yaml`, `.md`, …) shown line for line
- UTF-8, UTF-16, and UTF-32 text is decoded; Windows CRLF line endings are normalized in the formatted view
- JSON, JSON Lines (`.jsonl` / `.ndjson`), XML, and `.plist` (including binary plists) pretty-printed automatically on open
- Syntax colors, line wrapping, and a **Formatted / Raw** switch
- Native find with **⌘F**, copy, and save a copy
- Windows event XML/JSON is recognized and sent to **Windows Events** instead of the generic viewer
- Large files show a clear truncated preview rather than freezing the app

### Open With from Finder
Right-click a file in Finder and choose **Open With > LogLens**. Each file opens in the page that fits it:

| File | Opens in |
| --- | --- |
| `.evtx`, Event Viewer `.xml` / `.json` / `.jsonl`, `.csv` | **Windows Events** |
| `.har`, or a JSON file that is a HAR capture | **HAR** |
| `.logarchive` | **History** |
| `.log`, `.txt`, and other text files | **Text, XML & JSON** (plain text) |
| `.json`, `.jsonl`, `.ndjson`, `.xml`, `.plist` | **Text, XML & JSON** (formatted) |

A generic JSON log with an `event` field stays in the viewer; only real Event Viewer exports go to Windows Events.

### HAR
Open a browser HAR export from the **HAR** page, **File > Open HAR…** (⌥⌘H), by dragging it in, or from Finder (right-click > **Open With > LogLens**).

- Request table with **status, method, URL, type, size, time, and start**
- Search plus status / resource-type filters and sorting
- **Overview / Headers / Payload / Response / Timings** tabs
- **Waterfall** for blocked, DNS, connect, TLS, send, wait, and receive
- Copy as **cURL**, copy headers, copy response body, or open the URL
- Status summary for 2xx / 3xx / 4xx / 5xx / errors
- HAR files can contain cookies and tokens; everything stays local, and the page warns you

### Advanced mode
Turn it on from the toolbar, the View > Logs menu, or Settings > Advanced. It adds:

- subsystem, category, process and thread IDs, library paths
- the original JSON or Windows event fields
- a free-form NSPredicate field for the `log` tool
- raw crash report text

### Export and diagnostics
- Export the current page as **CSV**, **JSON**, or **plain text**
- Copy a readable report for one event or crash
- Save a `.logarchive` of the chosen History range
- Collect a **sysdiagnose** bundle (macOS asks for an administrator password; the bundle appears on the Desktop)
- Open Console, or reveal the DiagnosticReports folder

## Install

Download `dist/LogLens-0.1.4.dmg` from this repository, open it, and drag **LogLens** to **Applications**.

The build is ad-hoc signed, not notarized. If macOS says it cannot verify the app, Control-click LogLens in Applications and choose **Open** once. Everything runs locally; the only network request is the optional update check.

To rebuild the DMG yourself: `tools/package.sh`.

## Build

Requirements:

- macOS 15 or later (developed on macOS 27)
- Xcode Command Line Tools (`xcode-select --install`)
- No Xcode project is needed. The installed Command Line Tools on this Mac have a broken SwiftPM manifest library, so `build.sh` compiles the Swift sources directly with `swiftc`.

```sh
cd LogLens
./build.sh --open
```

The app is installed to `~/Applications/LogLens.app` and signed ad hoc. To use your Apple Development certificate, set `SIGN_IDENTITY` or install one in Xcode.

### Checks

```sh
tools/selftest.sh        # 116 in-app checks: parsers, routing, real EVTX, log show, crash reports
tools/grid-lint.sh       # spacing stays on the 4 pt grid
tools/live-smoke.sh      # starts the real log stream for 3 seconds
tools/history-smoke.sh   # runs a real log show query
tools/snap.sh            # light and dark PNGs of every page and Settings tab
```

`tools/snap.sh` uses sample data. To capture real data, run the binary with `APP_SNAPSHOT` and no `APP_SEED`:

```sh
APP_SNAPSHOT=/tmp/real-shots ~/Applications/LogLens.app/Contents/MacOS/LogLens
```

Screen capture needs Screen Recording permission for the terminal or agent that starts the app. Without it, LogLens falls back to drawing the view hierarchy, which leaves the sidebar blank but keeps the content readable.

### Development without SwiftPM

All Swift files under `Sources/LogLens` are compiled as one module. SwiftUI’s `@State` and `@Bindable` macros are unavailable in the Command Line Tools (the `SwiftUIMacros` plugin ships with Xcode), so the app uses `@StateObject`, `ObservableObject`, `@Observable`, and explicit `Binding(get:set:)` instead.

## Keyboard shortcuts

| Action | Shortcut |
| --- | --- |
| Start / stop live log | ⌘R |
| Reload history | ⇧⌘R |
| Clear live log | ⌘K |
| Save current filter | ⌘D |
| Open Windows log | ⌘O |
| Open log archive | ⇧⌘O |
| Open text, XML, or JSON | ⌥⌘O |
| Open HAR | ⌥⌘H |
| Export events | ⇧⌘E |
| Save log archive | ⌥⌘S |
| Advanced mode | ⌥⌘A |
| Settings | ⌘, |

## Where the data lives

- Saved filters: `~/Library/Application Support/LogLens/filters.json`
- Crash reports: `~/Library/Logs/DiagnosticReports` and `/Library/Logs/DiagnosticReports`
- Unified log: read through `/usr/bin/log`; LogLens does not copy or index it
- Imported Windows logs: read from the file you choose; only the parsed events stay in memory while the app is open

## Limitations

- Wide history ranges are slow because macOS writes a lot of log data. Start with Problems and a short range, then widen.
- macOS redacts some values in the unified log; those appear as `<private>`. LogLens says so instead of pretending the message is empty.
- LogLens keeps the most recent 50,000 history events and 10,000 live events in memory. It tells you when it truncates.
- `.etl` (Event Tracing for Windows) is not supported. Convert or export it to `.evtx`/XML first.
- Sysdiagnose needs administrator approval; other features do not.
- The app is not sandboxed and is not notarized, because it needs to run `/usr/bin/log`, `evtx_dump`, and `sysdiagnose`.

## Third-party notices

- [`evtx_dump`](https://github.com/omerbenamram/evtx) 0.16.1 — Apache-2.0. Bundled as `Contents/Resources/evtx_dump` and used to parse `.evtx` files.
- `fixtures/sample-security.evtx` comes from the evtx project’s test corpus (MIT/Apache-2.0). It is used only by the self-test.
- Apple frameworks: SwiftUI, AppKit, Foundation, UniformTypeIdentifiers.

See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## License

MIT. See [LICENSE](LICENSE).
