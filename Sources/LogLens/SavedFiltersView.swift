import SwiftUI

struct SavedFiltersView: View {
    @Environment(AppModel.self) private var model
    @StateObject private var state = DraftState()

    var body: some View {
        VStack(spacing: 0) {
            controls
            Divider()
            HSplitView {
                list
                    .frame(minWidth: 260, idealWidth: 300, maxHeight: .infinity)
                detail
                    .frame(minWidth: 340, idealWidth: 440, maxWidth: 520, maxHeight: .infinity)
            }
        }
        .task { syncDraft() }
        .onChange(of: model.selectedSavedID) { _, _ in syncDraft() }
        .navigationTitle("Saved Filters")
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var controls: some View {
        HStack(spacing: Space.sm) {
            Button {
                var filter = SavedFilter(name: "New Filter", text: model.searchText,
                                         process: model.processFilter, subsystem: model.subsystemFilter,
                                         scope: model.scope, range: model.range)
                filter.name = "New Filter"
                model.savedFilters.add(filter)
                model.selectedSavedID = filter.id
                state.draft = filter
            } label: {
                Label("New Filter", systemImage: "plus")
            }
            .help("Create a filter from the current search")
            Spacer()
            Text("\(model.savedFilters.filters.count.formatted()) saved")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(Space.md)
    }

    private var list: some View {
        List(model.savedFilters.filters, selection: Binding(
            get: { model.selectedSavedID },
            set: { model.selectedSavedID = $0 })) { filter in
            HStack(alignment: .top, spacing: Space.sm) {
                Image(systemName: "bookmark.fill")
                    .foregroundStyle(Palette.accentText)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(filter.name)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    Text(filter.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Text(filter.range.title)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .tag(filter.id)
            .listRowInsets(EdgeInsets(top: 6, leading: Space.sm, bottom: 6, trailing: Space.sm))
            .contextMenu {
                Button("Run Filter") { model.applySavedFilter(filter) }
                Button("Delete", role: .destructive) { model.deleteSavedFilter(filter) }
            }
            .accessibilityElement(children: .combine)
        }
        .listStyle(.inset)
        .overlay {
            if model.savedFilters.filters.isEmpty {
                ContentUnavailableView {
                    Label("No Saved Filters", systemImage: "bookmark")
                } description: {
                    Text("Save a search from Live Logs or History to reuse it here.")
                } actions: {
                    Button("Browse History") { model.sidebar = .history }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let draft = state.draft {
            SavedFilterEditor(filter: draft,
                              onChange: { state.draft = $0 },
                              onSave: {
                                  model.savedFilters.update($0)
                                  state.draft = $0
                                  model.banner = Banner(message: "Saved “\($0.name)”.", kind: .info)
                              },
                              onApply: {
                                  model.savedFilters.update($0)
                                  model.applySavedFilter($0)
                              },
                              onDelete: {
                                  model.savedFilters.remove(id: $0.id)
                                  model.selectedSavedID = model.savedFilters.filters.first?.id
                                  state.draft = model.selectedSavedFilter
                              })
        } else {
            ContentUnavailableView(
                "Select a filter",
                systemImage: "bookmark",
                description: Text("Choose a saved filter to edit or run it."))
        }
    }

    private func syncDraft() {
        if let selected = model.selectedSavedFilter {
            state.draft = selected
        } else if state.draft == nil {
            state.draft = model.savedFilters.filters.first
            model.selectedSavedID = state.draft?.id
        }
    }

    final class DraftState: ObservableObject {
        @Published var draft: SavedFilter?
    }
}

private struct SavedFilterEditor: View {
    let filter: SavedFilter
    let onChange: (SavedFilter) -> Void
    let onSave: (SavedFilter) -> Void
    let onApply: (SavedFilter) -> Void
    let onDelete: (SavedFilter) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                HStack {
                    Text(filter.name.isEmpty ? "Untitled Filter" : filter.name)
                        .font(.title2.weight(.semibold))
                    Spacer()
                    Text(filter.createdAt, format: .dateTime.month(.abbreviated).day().year())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Form {
                    TextField("Name", text: Binding(
                        get: { filter.name },
                        set: { var copy = filter; copy.name = $0; onChange(copy) }))
                    TextField("Search text", text: Binding(
                        get: { filter.text },
                        set: { var copy = filter; copy.text = $0; onChange(copy) }))
                    TextField("Process", text: Binding(
                        get: { filter.process },
                        set: { var copy = filter; copy.process = $0; onChange(copy) }))
                    TextField("Subsystem", text: Binding(
                        get: { filter.subsystem },
                        set: { var copy = filter; copy.subsystem = $0; onChange(copy) }))
                    Picker("Detail", selection: Binding(
                        get: { filter.scope },
                        set: { var copy = filter; copy.scope = $0; onChange(copy) })) {
                        ForEach(LogScope.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("History", selection: Binding(
                        get: { filter.range },
                        set: { var copy = filter; copy.range = $0; onChange(copy) })) {
                        ForEach(DateRangePreset.allCases) { Text($0.title).tag($0) }
                    }
                }
                .formStyle(.grouped)

                HStack {
                    Button(role: .destructive) {
                        onDelete(filter)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    Spacer()
                    Button("Save") { onSave(filter) }
                    Button("Run Filter") { onApply(filter) }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(Space.lg)
        }
    }
}
