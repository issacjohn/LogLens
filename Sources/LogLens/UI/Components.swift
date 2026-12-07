import AppKit
import SwiftUI

extension LogLevel {
    /// System colors only, so light and dark mode stay correct.
    var color: Color {
        switch self {
        case .fault: .red
        case .error: .orange
        case .warning: .yellow
        case .info: .secondary
        case .debug: .secondary.opacity(0.8)
        }
    }
}

/// A small severity chip: symbol plus word, so color is never the only cue.
struct LevelBadge: View {
    let level: LogLevel
    var origin: EventOrigin = .macOS

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: level.symbol)
            Text(origin == .windows ? level.windowsTitle : level.title)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(level.color)
        .padding(.horizontal, Space.sm)
        .padding(.vertical, 2)
        .background(level.color.opacity(0.12), in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

/// One line in a log table.
struct EventRow: View {
    @Environment(AppModel.self) private var model
    let event: LogEvent
    var showEventID = false
    var processWidth: CGFloat = 176

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: event.level.symbol)
                .foregroundStyle(event.level.color)
                .frame(width: 16)
                .help(event.level.title)
            Text(event.shortTime)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 84, alignment: .leading)
            Text(event.tableProcess)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: processWidth, alignment: .leading)
            Text(event.headline)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if showEventID {
                Text(event.eventID.map(String.init) ?? "")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .trailing)
                    .help("Event ID")
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(event.level.title), \(event.displayProcess), \(event.headline)")
        .contextMenu {
            Button("Copy Event") { model.copy(event) }
            Button(event.origin == .windows ? "Show Source" : "Show Process") { model.focus(on: event) }
        }
    }
}

/// The sticky column labels above a List, matching EventRow's widths.
struct EventTableHeader: View {
    var showEventID = false
    var processWidth: CGFloat = 176
    var processHeader = "Process"

    var body: some View {
        HStack(spacing: Space.sm) {
            Color.clear.frame(width: 16, height: 1)
            Text("Time").frame(width: 84, alignment: .leading)
            Text(processHeader).frame(width: processWidth, alignment: .leading)
            Text("Message").frame(maxWidth: .infinity, alignment: .leading)
            if showEventID { Text("Event").frame(width: 52, alignment: .trailing) }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.xs)
    }
}

/// A scrollable table of events with one selection.
struct EventTable: View {
    let events: [LogEvent]
    @Binding var selection: UUID?
    var showEventID = false
    var processWidth: CGFloat = 176
    var processHeader = "Process"
    var isLoading = false
    var emptyMessage = "Adjust the filters."
    var emptyActionTitle: String?
    var emptyAction: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            EventTableHeader(showEventID: showEventID, processWidth: processWidth, processHeader: processHeader)
            Divider()
            List(events, selection: $selection) { event in
                EventRow(event: event, showEventID: showEventID, processWidth: processWidth)
                    .tag(event.id)
                    .listRowInsets(EdgeInsets(top: 2, leading: Space.sm, bottom: 2, trailing: Space.sm))
            }
            .listStyle(.inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if isLoading {
                    VStack(spacing: Space.sm) {
                        ProgressView()
                        Text("Loading events…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                } else if events.isEmpty {
                    ContentUnavailableView {
                        Label("No Events", systemImage: "text.magnifyingglass")
                    } description: {
                        Text(emptyMessage)
                    } actions: {
                        if let emptyActionTitle, let emptyAction {
                            Button(emptyActionTitle, action: emptyAction)
                                .buttonStyle(.borderedProminent)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// A page-level message that can be dismissed.
struct BannerView: View {
    let banner: Banner
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: banner.kind == .error ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(banner.kind == .error ? .orange : .green)
            Text(banner.message)
                .font(.callout)
                .textSelection(.enabled)
            Spacer(minLength: Space.sm)
            if let title = banner.actionTitle, let action = banner.action {
                Button(title, action: action)
                    .buttonStyle(.borderless)
                    .font(.callout.weight(.medium))
            }
            Button(action: dismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .help("Dismiss")
            .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }
}

/// A number with a label, used on the Overview page.
struct StatCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let value: String
    let caption: String
    let symbol: String
    var tint: Color = .secondary
    var action: (() -> Void)?

    var body: some View {
        Group {
            if let action {
                Button(action: action) { card }.buttonStyle(.plain)
                    .help("\(title): \(caption)")
            } else {
                card
            }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack {
                Label(title, systemImage: symbol)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if action != nil {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            Text(value)
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .foregroundStyle(tint)
                .contentTransition(reduceMotion ? .identity : .numericText())
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(Space.lg)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator))
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(value). \(caption)")
    }
}

/// A quiet caption above a group.
struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
    }
}

/// A small copy button that shows a check for a moment.
struct CopyButton: View {
    let help: String
    let action: () -> Void
    @StateObject private var state = CopyState()

    var body: some View {
        Button {
            action()
            state.copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                state.copied = false
            }
        } label: {
            Label(state.copied ? "Copied" : "Copy", systemImage: state.copied ? "checkmark" : "doc.on.doc")
        }
        .help(help)
    }

    final class CopyState: ObservableObject {
        @Published var copied = false
    }
}

/// A button that opens a small filter popover.
struct FilterPopover: View {
    @Environment(AppModel.self) private var model
    var processLabel = "Process"
    var processPrompt = "Safari"
    var showSubsystem = true
    var showPredicate = true
    var apply: () -> Void
    @StateObject private var state = PopoverState()

    var body: some View {
        Button {
            state.showing.toggle()
        } label: {
            Label("Filters", systemImage: "line.3.horizontal.decrease")
        }
        .help("Filter by process, subsystem, or a raw predicate")
        .popover(isPresented: Binding(get: { state.showing }, set: { state.showing = $0 }), arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: Space.lg) {
                Text("Filters").font(.headline)
                Form {
                    TextField(processLabel, text: Binding(get: { model.processFilter },
                                                          set: { model.processFilter = $0 }),
                              prompt: Text(processPrompt))
                    if showSubsystem {
                        TextField("Subsystem", text: Binding(get: { model.subsystemFilter },
                                                             set: { model.subsystemFilter = $0 }),
                                  prompt: Text("com.apple.network"))
                    }
                    if showPredicate && model.advanced {
                        TextField("Predicate", text: Binding(get: { model.customPredicate },
                                                             set: { model.customPredicate = $0 }),
                                  prompt: Text(#"category == "network""#),
                                  axis: .vertical)
                            .lineLimit(2...4)
                    }
                }
                .formStyle(.grouped)
                .frame(width: 360)
                HStack {
                    Button("Reset") {
                        model.processFilter = ""
                        model.subsystemFilter = ""
                        model.customPredicate = ""
                        apply()
                    }
                    Spacer()
                    Button("Apply") {
                        state.showing = false
                        apply()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(Space.lg)
        }
    }

    final class PopoverState: ObservableObject {
        @Published var showing = false
    }
}

/// The real app icon, so the in-app brand matches the Dock.
struct AppLogo: View {
    var size: CGFloat

    var body: some View {
        Group {
            if let icon = NSImage(named: NSImage.applicationIconName) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                        .fill(Palette.accent.gradient)
                    Image(systemName: "text.magnifyingglass")
                        .font(.system(size: size * 0.42, weight: .semibold))
                        .foregroundStyle(Palette.onAccent)
                }
            }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.18), radius: size * 0.08, y: size * 0.04)
        .accessibilityHidden(true)
    }
}

/// Hover state for custom rows and tiles, since @State is unavailable in this
/// toolchain.
final class HoverState: ObservableObject {
    @Published var isHovering = false
}

/// A large, friendly action card. One primary tile per page at most.
struct ActionTile: View {
    let title: String
    let subtitle: String
    let symbol: String
    var isPrimary = false
    var isBusy = false
    let action: () -> Void
    @StateObject private var hover = HoverState()

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.md) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isPrimary ? Palette.onAccent.opacity(0.18) : Palette.accent.opacity(0.12))
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(isPrimary ? Palette.onAccent : Palette.accentText)
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(isPrimary ? Palette.onAccent : .primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(isPrimary ? Palette.onAccent.opacity(0.82) : .secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: Space.xs)

                if isBusy {
                    ProgressView()
                        .controlSize(.small)
                        .tint(isPrimary ? Palette.onAccent : Palette.accent)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(isPrimary ? AnyShapeStyle(Palette.onAccent.opacity(0.7)) : AnyShapeStyle(.tertiary))
                }
            }
            .padding(Space.md)
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
            .background(isPrimary ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(.background.secondary),
                        in: shape)
            .overlay {
                if !isPrimary && hover.isHovering {
                    shape.fill(Color.primary.opacity(0.04))
                }
            }
            .overlay {
                if !isPrimary { shape.strokeBorder(.separator) }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
        .disabled(isBusy)
        .help(subtitle)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title). \(subtitle)")
    }
}


/// Removable chips for the filters that are easy to forget because they live
/// in the popover.
struct ActiveFilterChips: View {
    @Environment(AppModel.self) private var model
    var processLabel = "Process"
    var showPredicate = true
    var onChange: () -> Void

    private var hasFilters: Bool {
        !model.processFilter.trimmed.isEmpty
            || !model.subsystemFilter.trimmed.isEmpty
            || (showPredicate && !model.customPredicate.trimmed.isEmpty)
    }

    var body: some View {
        if hasFilters {
            HStack(spacing: Space.xs) {
                if !model.processFilter.trimmed.isEmpty {
                    chip("\(processLabel) · \(model.processFilter.trimmed)", label: "Remove \(processLabel.lowercased()) filter") {
                        model.processFilter = ""
                        onChange()
                    }
                }
                if !model.subsystemFilter.trimmed.isEmpty {
                    chip("Subsystem · \(model.subsystemFilter.trimmed)", label: "Remove subsystem filter") {
                        model.subsystemFilter = ""
                        onChange()
                    }
                }
                if showPredicate, !model.customPredicate.trimmed.isEmpty {
                    chip("Predicate", label: "Remove custom predicate") {
                        model.customPredicate = ""
                        onChange()
                    }
                }
                Spacer(minLength: Space.sm)
                Button("Clear All") {
                    model.processFilter = ""
                    model.subsystemFilter = ""
                    if showPredicate { model.customPredicate = "" }
                    onChange()
                }
                .buttonStyle(.link)
                .font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func chip(_ text: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.xs) {
                Text(text)
                    .lineLimit(1)
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
            }
            .font(.caption)
            .padding(.horizontal, Space.sm)
            .padding(.vertical, Space.xs)
            .background(.quaternary, in: Capsule())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}
