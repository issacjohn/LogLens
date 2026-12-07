import SwiftUI

/// The right-hand pane: full message, a plain-language explanation, metadata,
/// and the raw event when Advanced is on.
struct EventDetailView: View {
    @Environment(AppModel.self) private var model
    let event: LogEvent

    private var explanation: Explanation? { PlainLanguage.explain(event) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                header
                if event.origin == .windows {
                    Text(event.message.isEmpty ? "No message text." : event.message)
                        .font(.body)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if !event.bodyText.isEmpty {
                    Text(event.bodyText)
                        .font(.body)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if event.message.contains("<private>") {
                    Label("macOS hides private values in some log messages. That is normal.",
                          systemImage: "eye.slash")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let explanation {
                    ExplanationCard(explanation: explanation)
                }

                metadata
                eventData
                if model.advanced { rawSection }

                HStack(spacing: Space.sm) {
                    CopyButton(help: "Copy this event as plain text") { model.copy(event) }
                    Button {
                        model.focus(on: event)
                    } label: {
                        Label(event.origin == .windows ? "Show Source" : "Show Process",
                              systemImage: "line.3.horizontal.decrease")
                    }
                    .help(event.origin == .windows
                          ? "Filter this import to the same source"
                          : "Open History filtered to this app")
                    Spacer()
                    Text(event.origin.title)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .gridArea("event-detail")
        }
        .background(.background)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                LevelBadge(level: event.level, origin: event.origin)
                Spacer()
                Text(event.fullTime)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if event.origin == .windows {
                Text(event.displayProcess)
                    .font(.title3.weight(.semibold))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Event \(event.eventID.map(String.init) ?? "?") · \(event.channel)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Text(event.titleText)
                    .font(.title3.weight(.semibold))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(event.displayProcess)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var metadata: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            SectionLabel(text: "Details")
            Grid(alignment: .leading, horizontalSpacing: Space.lg, verticalSpacing: Space.sm) {
                row("Process", event.displayProcess)
                if let eventID = event.eventID {
                    row("Event ID", String(eventID))
                }
                if !event.subsystem.isEmpty {
                    row("Subsystem", event.subsystem)
                }
                if model.advanced {
                    if !event.category.isEmpty { row("Category", event.category) }
                    if event.processID != 0 { row("Process ID", String(event.processID)) }
                    if event.threadID != 0 { row("Thread ID", String(event.threadID)) }
                    if !event.senderImage.isEmpty { row("Library", event.senderImage) }
                }
                if !event.provider.isEmpty, event.provider != event.displayProcess {
                    row("Provider", event.provider)
                }
                if !event.channel.isEmpty { row("Channel", event.channel) }
                if !event.computer.isEmpty { row("Computer", event.computer) }
                if let task = event.task { row("Task", String(task)) }
                if let opcode = event.opcode, model.advanced { row("Opcode", String(opcode)) }
                if !event.keywords.isEmpty, model.advanced { row("Keywords", event.keywords) }
                if let record = event.recordID, model.advanced { row("Record", String(record)) }
                if !event.user.isEmpty { row("User", event.user) }
            }
        }
    }

    private var showsEventData: Bool {
        if event.eventData.count == 1, let only = event.eventData.first,
           only.name == "Data", only.value == event.message {
            return false
        }
        return !event.eventData.isEmpty
    }

    @ViewBuilder
    private var eventData: some View {
        if showsEventData {
            VStack(alignment: .leading, spacing: Space.sm) {
                SectionLabel(text: "Event data")
                Grid(alignment: .leading, horizontalSpacing: Space.lg, verticalSpacing: Space.sm) {
                    ForEach(event.eventData) { field in
                        row(field.name, field.value)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var rawSection: some View {
        if !event.raw.isEmpty {
            VStack(alignment: .leading, spacing: Space.sm) {
                SectionLabel(text: "Raw event")
                Text(event.raw)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Space.md)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }

    private func row(_ name: String, _ value: String) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(name)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 88, alignment: .leading)
            Text(value)
                .font(.callout)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The tinted "what this means" card used by events and crashes.
struct ExplanationCard: View {
    let explanation: Explanation

    var body: some View {
        HStack(alignment: .top, spacing: Space.md) {
            Image(systemName: explanation.symbol)
                .font(.title3)
                .foregroundStyle(Palette.accentText)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(explanation.title)
                    .font(.headline)
                Text(explanation.body)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(Space.md)
        .background(Palette.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Palette.accent.opacity(0.2))
        }
    }
}
