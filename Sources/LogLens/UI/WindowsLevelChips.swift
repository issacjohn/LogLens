import SwiftUI

/// Level chips, like Event Viewer's filter, with live counts. Multi-select:
/// keep errors and warnings, then turn Information back on when needed.
struct WindowsLevelChips: View {
    @Environment(AppModel.self) private var model

    private var allSelected: Bool {
        model.windowsLevels == Set(LogLevel.allCases)
    }

    var body: some View {
        HStack(spacing: Space.xs) {
            chip(title: "All",
                 symbol: "square.grid.2x2",
                 tint: Palette.accent,
                 count: model.windowsEvents.count,
                 selected: allSelected) {
                model.windowsLevels = Set(LogLevel.allCases)
            }

            ForEach(LogLevel.allCases) { level in
                if let count = model.windowsLevelCounts[level], count > 0 {
                    chip(title: level.windowsTitle,
                         symbol: level.symbol,
                         tint: level.color,
                         count: count,
                         selected: model.windowsLevels.contains(level)) {
                        toggle(level)
                    }
                }
            }

            Spacer(minLength: Space.sm)

            Button("Only problems") {
                model.windowsLevels = [.fault, .error]
            }
            .buttonStyle(.link)
            .font(.caption)
            .help("Show only Critical and Error events")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func toggle(_ level: LogLevel) {
        var levels = model.windowsLevels
        if levels.contains(level) {
            levels.remove(level)
        } else {
            levels.insert(level)
        }
        model.windowsLevels = levels
    }

    private func chip(title: String, symbol: String, tint: Color, count: Int,
                      selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.xs) {
                Image(systemName: symbol)
                    .foregroundStyle(selected ? tint : Color.secondary)
                Text(title)
                    .lineLimit(1)
                Text(count.formatted())
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(selected ? .secondary : .tertiary)
            }
            .font(.caption)
            .padding(.horizontal, Space.sm)
            .padding(.vertical, Space.xs)
            .background(selected ? tint.opacity(0.13) : Color.clear, in: Capsule())
            .overlay {
                Capsule().strokeBorder(selected ? AnyShapeStyle(tint.opacity(0.32)) : AnyShapeStyle(.separator))
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(selected ? "Hide \(title) events" : "Show \(title) events")
        .accessibilityLabel("\(title), \(count) events")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
