import SwiftUI

/// A native table: arrow keys move the selection, column dividers resize, and
/// the whole row is readable without a custom row renderer.
struct WindowsEventTable: View {
    @Environment(AppModel.self) private var model
    let events: [LogEvent]
    @Binding var selection: UUID?
    var isLoading = false
    var emptyMessage = "Adjust the filters."
    var emptyActionTitle: String?
    var emptyAction: (() -> Void)?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            Table(events, selection: $selection) {
                TableColumn("Level") { event in
                    HStack(spacing: Space.xs) {
                        Image(systemName: event.level.symbol)
                            .foregroundStyle(event.level.color)
                        Text(event.level.windowsTitle)
                            .font(.caption)
                            .lineLimit(1)
                    }
                }
                .width(min: 84, ideal: 104)

                TableColumn("Time") { event in
                    Text(event.shortTime)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .width(min: 84, ideal: 100)

                TableColumn("Source") { event in
                    Text(event.tableProcess)
                        .lineLimit(1)
                }
                .width(min: 120, ideal: 300)

                TableColumn("Event") { event in
                    Text(event.eventID.map(String.init) ?? "")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .width(min: 48, ideal: 60)

            }
            .tableStyle(InsetTableStyle(alternatesRowBackgrounds: false))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .focused($focused)
            .focusEffectDisabled()
            .onAppear {
                if !events.isEmpty { focused = true }
            }
            .onChange(of: selection) { _, new in
                if new != nil { focused = true }
            }
            .contextMenu(forSelectionType: UUID.self) { ids in
                if let id = ids.first, let event = events.first(where: { $0.id == id }) {
                    Button("Copy Event") { model.copy(event) }
                    Button("Show This Source") { model.focus(on: event) }
                }
            }
            .overlay {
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
}
