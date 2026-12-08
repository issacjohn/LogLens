import AppKit
import SwiftUI

struct UpdateSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let updates: UpdateController

    private var releasesURL: URL {
        URL(string: "https://github.com/issacjohn/LogLens/releases")!
    }

    private var isBusy: Bool {
        switch updates.phase {
        case .downloading, .verifying, .installing: true
        default: false
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                content
                    .padding(Space.xl)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            footer
        }
        .frame(width: 600, height: 560)
        .background(.background)
        .noInitialFocus()
        .interactiveDismissDisabled(isBusy)
        .task {
            if case .idle = updates.phase {
                _ = await updates.check(manual: true)
            }
        }
    }

    private var header: some View {
        HStack(spacing: Space.md) {
            AppLogo(size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text("Software Update")
                    .font(.title2.weight(.semibold))
                Text("LogLens \(updates.currentVersion)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(Space.lg)
    }

    @ViewBuilder
    private var content: some View {
        switch updates.phase {
        case .idle, .checking:
            statusView(symbol: "arrow.triangle.2.circlepath",
                       title: "Checking for updates…",
                       detail: "Looking at the public GitHub release feed.",
                       busy: true)
        case .upToDate:
            statusView(symbol: "checkmark.seal.fill",
                       title: "You're up to date",
                       detail: "LogLens \(updates.currentVersion) is the newest release.",
                       tint: .green)
        case .available(let info):
            availableView(info)
        case .downloading:
            statusView(symbol: "arrow.down.circle",
                       title: "Downloading the update…",
                       detail: "The update is about 4 MB.",
                       busy: true)
        case .verifying:
            statusView(symbol: "checkmark.shield",
                       title: "Verifying the download…",
                       detail: "Checking the SHA-256 checksum before installing.",
                       busy: true)
        case .installing:
            statusView(symbol: "gearshape.2",
                       title: "Installing…",
                       detail: "LogLens will quit, replace itself, and reopen.",
                       busy: true)
        case .failed(let message):
            statusView(symbol: "exclamationmark.triangle.fill",
                       title: "Could not update",
                       detail: message,
                       tint: .orange)
            Text("You can also download the DMG from Releases and replace the app manually.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, Space.sm)
        }
    }

    private func availableView(_ info: UpdateInfo) -> some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            HStack(spacing: Space.sm) {
                Image(systemName: "sparkles")
                    .font(.title2)
                    .foregroundStyle(Palette.accentText)
                VStack(alignment: .leading, spacing: 2) {
                    Text("LogLens \(info.version) is available")
                        .font(.title3.weight(.semibold))
                    Text("You have \(updates.currentVersion).")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            if !info.notes.isEmpty {
                VStack(alignment: .leading, spacing: Space.sm) {
                    SectionLabel(text: "What's new")
                    Text(info.notes)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(Space.md)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            Label("The download is checked against the release's SHA-256 before it is installed.",
                  systemImage: "lock.shield")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func statusView(symbol: String, title: String, detail: String,
                            tint: Color = .secondary, busy: Bool = false) -> some View {
        VStack(spacing: Space.md) {
            if busy {
                ProgressView()
                    .controlSize(.large)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 40, weight: .regular))
                    .foregroundStyle(tint)
            }
            Text(title)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.xl)
    }

    private var footer: some View {
        HStack(spacing: Space.sm) {
            switch updates.phase {
            case .available(let info):
                Button("Release Notes") { NSWorkspace.shared.open(info.releaseURL) }
                Spacer()
                Button("Later") { close() }
                    .keyboardShortcut(.cancelAction)
                Button("Download & Install") {
                    Task { await updates.install(info) }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)

            case .upToDate:
                Spacer()
                Button("Check Again") {
                    Task { _ = await updates.check(manual: true) }
                }
                Button("Done") { close() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)

            case .failed:
                Button("Open Releases") { NSWorkspace.shared.open(releasesURL) }
                Spacer()
                Button("Close") { close() }
                Button("Try Again") {
                    Task { _ = await updates.check(manual: true) }
                }
                .buttonStyle(.borderedProminent)

            case .checking:
                Spacer()
                Button("Cancel") { close() }
                    .keyboardShortcut(.cancelAction)

            case .downloading, .verifying, .installing:
                Spacer()
                Text("This can take a moment.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

            case .idle:
                Spacer()
                Button("Close") { close() }
            }
        }
        .padding(Space.lg)
    }

    private func close() {
        updates.isPresented = false
        dismiss()
    }
}
