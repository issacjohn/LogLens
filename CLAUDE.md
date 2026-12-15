# LogLens

A native macOS app in SwiftUI that reads the macOS unified log, crash
reports, and Windows Event Viewer exports. It runs on this Mac only, has no
server, and sends no logs. The only network request is the optional GitHub
release check in `UpdateController`; keep it out of snapshot and self-test runs.

## Layout

- `Sources/LogLens/` — the app, compiled as one module.
  - `App.swift` — window, menus, Settings, app delegate, file opening.
  - `AppModel.swift` — observable state and actions (live, history, crashes, import).
  - `Models.swift` — `LogEvent`, levels, scopes, saved filters, sidebar pages.
  - `ContentView.swift` — sidebar, page routing, global toolbar.
  - `OverviewView.swift`, `LiveHistoryViews.swift`, `CrashesView.swift`,
    `WindowsEventsView.swift`, `SavedFiltersView.swift` — the pages.
  - `Core/` — parsers and system commands with no SwiftUI:
    `LogParsing`, `LiveLogProcess`, `HistoryLoader`, `CrashReports`,
    `WindowsEvents`, `PlainLanguage`, `Storage`, `ProcessRunner`,
    `DataFormatter`, `DataViewerModel`, `FileRouter`, `HAR`, `HARViewerModel`,
    `UpdateController`.
  - `UI/` — theme, 4 pt grid, window behavior, shared components, event detail.
  - `Snapshot.swift`, `SelfTest.swift`, `DemoData.swift` — agent-facing checks.
- `Vendor/bin/evtx_dump` — bundled Apache-2.0 Windows EVTX parser.
- `fixtures/sample-security.evtx` — real EVTX used by the self-test.
- `build.sh` — `swiftc` → `.app` bundle → codesign → `~/Applications`.
- `Icon/AppIcon.icon` — Icon Composer source for Xcode/actool.
- `tools/make_icon.swift` — draws the flat `.icns` when actool is unavailable.
- `tools/` — self-test, snapshots, grid checks, live/history smoke tests.

There is no Xcode project and no SwiftPM package. The Command Line Tools on
this Mac ship a SwiftPM manifest library that cannot link (`PackageDescription`
symbols are missing), so all sources are compiled with `swiftc` directly.

## Build and check

- Build and install: `./build.sh`. Add `--open` to restart the app with the new build.
- Self-test (parsers, predicates, real `log show`, real `.evtx`, real crash reports):
  `tools/selftest.sh` — exit 0 when every check passes.
- Real live stream: `tools/live-smoke.sh`.
- Real history query: `tools/history-smoke.sh`.
- After every UI change, take snapshots and look at them: `tools/snap.sh`.
  It writes `/tmp/LogLens-shots/<page>-light.png` and `-dark.png` for every
  sidebar page and Settings tab, then quits. `APP_SEED=1` is set by the script.
- Grid: `tools/grid-lint.sh` and `swift tools/check-layout.swift /tmp/LogLens-shots/*-layout.json`.
- A change is done when the build has no errors, the grid checks pass, and
  the light and dark snapshots look right.

## SwiftUI macro constraint

The Command Line Tools do **not** ship `SwiftUIMacros`, so `@State` and
`@Bindable` do not compile. Use:

- `@StateObject` + `ObservableObject` for local view state
- `@Observable` (Observation macro, which is available) for `AppModel` and `ThemeStore`
- explicit `Binding(get:set:)` instead of `$model.property`
- `@Environment(AppModel.self)` for the model
- `@StateObject private var holder = ModelHolder()` in `App.swift`

Do not introduce `@State`, `@Bindable`, or `@Query`. `@AppStorage` and
`@EnvironmentObject` are ordinary property wrappers and still work if needed.

## Performance rules

- Default scope is **Problems only** and default range is **5 minutes** (the Overview scans 15 minutes).
  One hour of all macOS logs on this Mac is ~3.6 million lines; never load
  that eagerly.
- `HistoryLoader` parses `log show` output incrementally and keeps only the
  most recent 50,000 events (ring buffer). `LiveLogProcess` batches events and
  the model keeps 10,000.
- History text search is **local** (`includingText: false` when building the
  `log show` arguments). Do not reintroduce a query on every keystroke; it made
  the page flash and lag. The Show button and range/scope changes reload the
  range.
- `WindowsLogImporter` streams `evtx_dump` output and caps at 100,000 events.
- `filteredWindows` is cached by levels/channel/text/process/subsystem/count/import date.
  `windowsVisibleEvents` is a 2,000-row page; **Show More** adds 5,000. Never hand the
  whole filtered array to the Table.
- History and Live filters are cached too; clear the cache when their arrays change
  (history load/archive close, live append/clear). `LogQuery.matchesLocally` checks
  fields in order instead of joining a haystack.
- Parse off the main actor; update observable state on the main actor.
- The `log` tool is slow. Always give the user a progress count and a cancel path.

## File opening and viewers

- Finder Open With routing lives in `FileRouter.destination(for:)`: `.logarchive` →
  History, `.evtx`/Event Viewer exports/CSV → Windows Events, `.har` (or a JSON HAR)
  → HAR, everything else (text, logs, XML, JSON, plist) → the `SidebarItem.data`
  page, shown in the sidebar as **Text, XML & JSON**.
- `Info.plist.in` claims `public.plain-text`, `public.log`, `public.yaml`,
  `public.json`, `public.xml`, and imported UTType declarations for
  `.out`/`.err`/`.trace`/`.console`/`.audit` and `.conf`/`.cfg`/`.ini`. List
  extensions through `LSItemContentTypes`; macOS ignores `CFBundleTypeExtensions`
  when both are present. Keep `LSHandlerRank` Alternate so LogLens does not steal
  the default editor. After changing document types, re-register the installed
  app (`lsregister -f ~/Applications/LogLens.app`) and check `urlsForApplications`.
- `DataFormatter` treats known text/log extensions as plain text even when the
  first line starts with `[` or `<`. It decodes UTF-8/16/32 and normalizes CRLF
  in the formatted text view. `WindowsLogDetector` must stay strict: generic JSON
  with an `event` key or lowercase `<events><event>` XML is a normal document,
  not an Event Viewer export.
- `DataViewerView` is the Text, XML & JSON page: text/log files show as plain
  text without a Formatted/Raw switch; JSON/XML get pretty-printing and colors.
  `HARView` is the HAR page. Both accept drops through `model.openFile`, so a
  drop lands in the right page no matter which viewer is in front.

## Data

- No SwiftData. Saved filters are JSON at
  `~/Library/Application Support/LogLens/filters.json`.
- Imported Windows events and live/history events live in memory only.
- The app is not sandboxed: it runs `/usr/bin/log`, bundles `evtx_dump`, reads
  `~/Library/Logs/DiagnosticReports`, and may call `osascript` for sysdiagnose.

## Design rules

- Use Apple's controls and system styles. The only custom color is the accent
  in `UI/Theme.swift`; people can change it in Settings > Appearance.
- Views use `.tint`, `Palette.accent`, `Palette.accentText`,
  `Palette.onAccent`. Never hard-code an accent hex in a view.
- Spacing comes from `Space` in `UI/Grid.swift` (4 pt grid). Mark custom
  pages/cards with `.gridArea` and `.gridProbe`.
- Windows open calm: `.noInitialFocus()`; Settings and sheets use `.fitsContent()`.
- Use `.primary`, `.secondary`, and system colors — never fixed grays/whites.
- Every action has a menu item and a keyboard shortcut where it makes sense.
- `Label` for icon + text, SF Symbols for icons.
- `ContentUnavailableView` for empty states.
- Keep the window chrome native. No custom title bars, sidebars, or toolbars.

## Windows support

- `WindowsLogImporter` handles `.evtx`, Event Viewer XML, CSV, `evtx_dump` JSONL,
  Winlogbeat JSON, and generic JSON.
- `WindowsEventsView` is the Event Viewer-style workspace:
  `WindowsLevelChips` (counts + multi-select), a channel picker for multi-channel
  files, `WindowsEventTable` (a native `Table` with resizable columns and native
  ↑/↓ selection), and `WindowsEventDetailView` with General / Details / Raw tabs.
  The detail pane has no max width, so the HSplitView divider can resize it.
- `windowsLevels`, `windowsLevelCounts`, and `windowsChannel` are separate from
  the macOS `scope`; do not filter Windows events with `LogScope`.
- The import banner has a `Show All` action when levels are narrowed, and the
  Overview uses a width-aware two-column dashboard (`WidthState`) with a
  responsive hero. Keep both paths working at the 980 pt minimum.
- Large imports default to errors + warnings; Information stays one chip away.
- `.etl` is deliberately unsupported; show the user a clear error.
- Remote/live Windows collection is out of scope; import exports instead.
- The bundled parser is Apache-2.0. Keep `THIRD_PARTY_NOTICES.md` and
  `Vendor/evtx_dump-LICENSE.txt` when updating it.
- Never commit diagnostic logs from users. Test files stay outside the repo.

## Releases and updates

- `UpdateController` reads `version.json` from the `main` branch (raw GitHub),
  not the rate-limited API. The feed holds `version`, `tag`, `dmg`, `sha256`,
  `release`, and `notes`.
- For every release: bump `CFBundleShortVersionString`, update `version.json`,
  run `tools/package.sh`, commit and push the code and DMG, create the GitHub
  release with the DMG and `SHA256.txt`, then verify `releases/latest`.
- The updater downloads the DMG, verifies SHA-256, checks the bundle id and
  version, verifies the signature, and hands off to `install.sh` in
  `UpdateController` (which waits for the app to quit and reopens it).
- Snapshot and self-test runs skip the update check. `APP_NO_UPDATE_CHECK=1`,
  `APP_VERSION_OVERRIDE=0.1.0`, and `APP_UPDATE_AUTO_INSTALL=1` are development
  hooks only.
- The only network request is this update check. Do not add log uploads.

## Git

- Commit after each working change, with a message that says what the user
  can now do.
