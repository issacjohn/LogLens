import SwiftUI

/// Windows event details with General / Details / Raw tabs, like the event
/// properties dialog people know from Event Viewer.
struct WindowsEventDetailView: View {
    @Environment(AppModel.self) private var model
    let event: LogEvent
    @StateObject private var tabs = TabState()

    enum Tab: String, CaseIterable, Identifiable {
        case general, details, raw
        var id: String { rawValue }
        var title: String {
            switch self {
            case .general: "General"
            case .details: "Details"
            case .raw: "Raw"
            }
        }
    }

    final class TabState: ObservableObject {
        @Published var tab: Tab = .general
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Picker("", selection: Binding(
                get: { tabs.tab },
                set: { tabs.tab = $0 })) {
                ForEach(Tab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, Space.lg)
            .padding(.bottom, Space.sm)

            Divider()

            ScrollView {
                Group {
                    switch tabs.tab {
                    case .general: general
                    case .details: details
                    case .raw: raw
                    }
                }
                .padding(Space.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()
            actions
        }
        .background(.background)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                LevelBadge(level: event.level, origin: .windows)
                Spacer()
                Text(event.fullTime)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Text(event.displayProcess)
                .font(.title3.weight(.semibold))
                .textSelection(.enabled)
            Text("Event \(event.eventID.map(String.init) ?? "?") · \(event.channel)")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(Space.lg)
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            Text(event.message.isEmpty ? "No message text." : event.message)
                .font(.body)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let explanation = PlainLanguage.explain(event) {
                ExplanationCard(explanation: explanation)
            }

            VStack(alignment: .leading, spacing: Space.sm) {
                SectionLabel(text: "Event")
                Grid(alignment: .leading, horizontalSpacing: Space.lg, verticalSpacing: Space.sm) {
                    row("Event ID", event.eventID.map(String.init) ?? "—")
                    row("Level", event.level.windowsTitle)
                    row("Source", event.provider)
                    row("Log Name", event.channel)
                    row("Computer", event.computer)
                    if !event.user.isEmpty { row("User", event.user) }
                    if let task = event.task { row("Task", String(task)) }
                    if let opcode = event.opcode { row("Opcode", String(opcode)) }
                    if !event.keywords.isEmpty { row("Keywords", event.keywords) }
                    if let record = event.recordID { row("Record ID", String(record)) }
                    if event.processID != 0 { row("Process ID", String(event.processID)) }
                }
            }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            if event.eventData.isEmpty {
                ContentUnavailableView(
                    "No Event Data",
                    systemImage: "list.bullet.rectangle",
                    description: Text("This record has no named EventData fields."))
                    .frame(maxWidth: .infinity, minHeight: 220)
            } else {
                HStack {
                    SectionLabel(text: "Event data")
                    Spacer()
                    Text("\(event.eventData.count.formatted()) fields")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Grid(alignment: .leading, horizontalSpacing: Space.lg, verticalSpacing: Space.sm) {
                    ForEach(event.eventData) { field in
                        GridRow(alignment: .firstTextBaseline) {
                            Text(field.name)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 112, alignment: .leading)
                            Text(field.value.isEmpty ? "—" : field.value)
                                .font(.callout)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
    }

    private var raw: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            SectionLabel(text: "Raw event")
            Text(prettyRaw)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.md)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private var actions: some View {
        HStack(spacing: Space.sm) {
            CopyButton(help: "Copy the event as plain text") { model.copy(event) }
            Button {
                model.copyEventData(event)
            } label: {
                Label("Copy Data", systemImage: "list.bullet.rectangle")
            }
            .disabled(event.eventData.isEmpty)
            .help("Copy the EventData fields")
            Button {
                model.focus(on: event)
            } label: {
                Label("Show Source", systemImage: "line.3.horizontal.decrease")
            }
            .help("Filter this import to the same source")
            Spacer()
        }
        .padding(Space.md)
    }

    private var prettyRaw: String {
        guard !event.raw.isEmpty else { return "No raw record is available." }
        guard let data = event.raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: object,
                                                       options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: pretty, encoding: .utf8) else {
            return event.raw
        }
        return text
    }

    private func row(_ name: String, _ value: String) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(name)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 88, alignment: .leading)
            Text(value.isEmpty ? "—" : value)
                .font(.callout)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
