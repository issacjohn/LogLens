import SwiftUI

/// Windows logs read best as two lines: time/source/event ID on top, the
/// message underneath. A LazyVStack keeps large trace logs fast and avoids
/// the AppKit table's reentrant-reload warning.
struct WindowsEventTable: View {
    let events: [LogEvent]
    @Binding var selection: UUID?
    var isLoading = false
    var emptyMessage = "Adjust the filters."
    var emptyActionTitle: String?
    var emptyAction: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ZStack {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(events) { event in
                            Button {
                                selection = event.id
                            } label: {
                                WindowsEventRow(event: event, selected: selection == event.id)
                            }
                            .buttonStyle(.plain)
                            .id(event.id)
                            Divider()
                                .padding(.leading, 44)
                                .opacity(0.55)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if isLoading {
                    VStack(spacing: Space.sm) {
                        ProgressView()
                        Text("Loading Windows events…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                } else if events.isEmpty {
                    ContentUnavailableView {
                        Label("No Events", systemImage: "desktopcomputer")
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

    private var header: some View {
        HStack(spacing: Space.sm) {
            Color.clear.frame(width: 16, height: 1)
            Text("Time").frame(width: 84, alignment: .leading)
            Text("Source").frame(maxWidth: .infinity, alignment: .leading)
            Text("Event").frame(width: 56, alignment: .trailing)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.xs)
    }
}

private struct WindowsEventRow: View {
    @Environment(AppModel.self) private var model
    let event: LogEvent
    let selected: Bool
    @StateObject private var hover = HoverState()

    var body: some View {
        HStack(alignment: .top, spacing: Space.sm) {
            Image(systemName: event.level.symbol)
                .foregroundStyle(event.level.color)
                .frame(width: 16)
                .padding(.top, 2)
                .help(event.level.windowsTitle)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.sm) {
                    Text(event.shortTime)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 84, alignment: .leading)
                    Text(event.tableProcess)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    Spacer(minLength: Space.sm)
                    Text(event.eventID.map(String.init) ?? "")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 56, alignment: .trailing)
                        .help("Event ID")
                }

                Text(event.headline)
                    .font(.callout)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: Space.xs) {
                    if !event.channel.isEmpty {
                        Text(event.channel)
                    }
                    if !event.computer.isEmpty {
                        Text("·")
                        Text(event.computer)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
            }
        }
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.sm)
        .background(background)
        .contentShape(Rectangle())
        .onHover { hover.isHovering = $0 }
        .contextMenu {
            Button("Copy Event") { model.copy(event) }
            Button("Show This Source") { model.focus(on: event) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(event.level.windowsTitle), \(event.shortTime), \(event.displayProcess), \(event.headline)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var background: Color {
        if selected { return Palette.accent.opacity(0.13) }
        if hover.isHovering { return Color.primary.opacity(0.035) }
        return .clear
    }
}
