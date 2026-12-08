import AppKit
import CryptoKit
import Foundation
import Observation

struct UpdateInfo: Identifiable, Equatable, Sendable {
    var id: String { version }
    var version: String
    var tag: String
    var notes: String
    var releaseURL: URL
    var dmgURL: URL
    var shaURL: URL?
}

enum UpdateError: LocalizedError {
    case badResponse
    case noRelease
    case noDownload
    case noChecksum
    case checksum
    case install(String)
    case wrongBundle
    case wrongVersion(String)

    var errorDescription: String? {
        switch self {
        case .badResponse: "GitHub did not answer the update check."
        case .noRelease: "This repository has no published release yet."
        case .noDownload: "The release has no LogLens DMG attached."
        case .noChecksum: "The release has no SHA256.txt file; install it manually from Releases."
        case .checksum: "The download did not match the release checksum, so it was discarded."
        case .install(let message): message
        case .wrongBundle: "The downloaded app is not LogLens."
        case .wrongVersion(let version): "The downloaded app is \(version), not the requested version."
        }
    }
}

/// Checks the public GitHub release feed, then downloads, verifies, and
/// installs the DMG. Network access is only used for this feature.
@Observable
@MainActor
final class UpdateController {
    enum Phase: Equatable {
        case idle
        case checking
        case upToDate
        case available(UpdateInfo)
        case downloading
        case verifying
        case installing
        case failed(String)
    }

    var phase: Phase = .idle
    var isPresented = false
    var autoCheckEnabled: Bool {
        didSet { UserDefaults.standard.set(autoCheckEnabled, forKey: "updates.auto") }
    }

    private(set) var didAutoCheck = false
    private let repository = "issacjohn/LogLens"
    private let session: URLSession

    init() {
        autoCheckEnabled = UserDefaults.standard.object(forKey: "updates.auto") as? Bool ?? true
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 60
        session = URLSession(configuration: configuration)
    }

    var currentVersion: String {
        ProcessInfo.processInfo.environment["APP_VERSION_OVERRIDE"]
            ?? Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
            ?? "0.0"
    }

    func checkAutomatically() async -> UpdateInfo? {
        guard autoCheckEnabled, !didAutoCheck else { return nil }
        didAutoCheck = true
        return await check(manual: false)
    }

    @discardableResult
    func check(manual: Bool) async -> UpdateInfo? {
        if manual { isPresented = true }
        phase = .checking
        do {
            let latest = try await fetchLatest()
            if Self.isNewer(latest.version, than: currentVersion) {
                phase = .available(latest)
                return latest
            }
            phase = .upToDate
            return nil
        } catch {
            phase = .failed(error.localizedDescription)
            return nil
        }
    }

    func install(_ info: UpdateInfo) async {
        phase = .downloading
        var work: URL?
        do {
            let (data, response) = try await session.data(from: info.dmgURL)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw UpdateError.badResponse
            }
            guard let shaURL = info.shaURL else { throw UpdateError.noChecksum }
            let (shaData, _) = try await session.data(from: shaURL)
            let expected = try Self.checksum(from: shaData)
            phase = .verifying
            let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard actual == expected else { throw UpdateError.checksum }

            let directory = FileManager.default.temporaryDirectory
                .appending(path: "LogLensUpdate-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            work = directory
            let dmg = directory.appending(path: "LogLens.dmg")
            try data.write(to: dmg, options: .atomic)

            phase = .installing
            try await UpdateInstaller.install(dmgURL: dmg, info: info, work: directory)
            try? await Task.sleep(for: .milliseconds(500))
            NSApp.terminate(nil)
        } catch {
            if let work { try? FileManager.default.removeItem(at: work) }
            phase = .failed(error.localizedDescription)
        }
    }

    // MARK: GitHub

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            var name: String
            var browserDownloadURL: String
            var size: Int?
            enum CodingKeys: String, CodingKey {
                case name
                case browserDownloadURL = "browser_download_url"
                case size
            }
        }
        var tagName: String
        var name: String?
        var body: String?
        var htmlURL: String
        var assets: [Asset]
        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case name
            case body
            case htmlURL = "html_url"
            case assets
        }
    }

    private func fetchLatest() async throws -> UpdateInfo {
        guard let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else {
            throw UpdateError.badResponse
        }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("LogLens/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw UpdateError.badResponse }
        if http.statusCode == 404 { throw UpdateError.noRelease }
        guard http.statusCode == 200 else { throw UpdateError.badResponse }

        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        guard let version = Self.version(from: release.tagName) else { throw UpdateError.noRelease }
        guard let dmgAsset = release.assets.first(where: { $0.name.lowercased().hasSuffix(".dmg") }),
              let dmgURL = URL(string: dmgAsset.browserDownloadURL) else {
            throw UpdateError.noDownload
        }
        let shaURL = release.assets
            .first(where: { $0.name.caseInsensitiveCompare("SHA256.txt") == .orderedSame })
            .flatMap { URL(string: $0.browserDownloadURL) }
        let releaseURL = URL(string: release.htmlURL)
            ?? URL(string: "https://github.com/\(repository)/releases")!

        return UpdateInfo(version: version, tag: release.tagName,
                          notes: release.body ?? "", releaseURL: releaseURL,
                          dmgURL: dmgURL, shaURL: shaURL)
    }

    // MARK: Version and checksum

    static func version(from tag: String) -> String? {
        var value = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("v") || value.hasPrefix("V") { value.removeFirst() }
        return value.isEmpty ? nil : value
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let left = numberParts(candidate)
        let right = numberParts(current)
        for index in 0..<max(left.count, right.count) {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b { return a > b }
        }
        return false
    }

    private static func numberParts(_ version: String) -> [Int] {
        version.split(separator: ".").map { part in
            Int(part.prefix(while: \.isNumber)) ?? 0
        }
    }

    static func checksum(from data: Data) throws -> String {
        let text = String(decoding: data, as: UTF8.self)
        guard let first = text.split(whereSeparator: \.isWhitespace).first,
              first.count == 64 else {
            throw UpdateError.noChecksum
        }
        return String(first).lowercased()
    }
}

/// Downloads the DMG, mounts it, copies and verifies the app, then hands off
/// to a small shell helper that waits for this app to quit, swaps the bundle,
/// and reopens it.
@MainActor
enum UpdateInstaller {
    static func install(dmgURL: URL, info: UpdateInfo, work: URL) async throws {
        let mount = work.appending(path: "mount")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)

        let attach = try await ProcessRunner.run(
            executable: "/usr/bin/hdiutil",
            arguments: ["attach", "-nobrowse", "-readonly", "-mountpoint", mount.path, dmgURL.path])
        guard attach.succeeded else {
            throw UpdateError.install(attach.error.trimmed.isEmpty ? "Could not open the update disk image." : attach.error.trimmed)
        }

        func detach() async {
            _ = try? await ProcessRunner.run(executable: "/usr/bin/hdiutil",
                                             arguments: ["detach", mount.path, "-force"])
        }

        do {
            let contents = try FileManager.default.contentsOfDirectory(at: mount, includingPropertiesForKeys: nil)
            guard let app = contents.first(where: { $0.pathExtension == "app" }) else {
                throw UpdateError.install("The update disk image has no LogLens app.")
            }
            let staged = work.appending(path: "LogLens.app")
            let copy = try await ProcessRunner.run(executable: "/usr/bin/ditto",
                                                   arguments: [app.path, staged.path])
            guard copy.succeeded else {
                throw UpdateError.install(copy.error.trimmed.isEmpty ? "Could not copy the new app." : copy.error.trimmed)
            }
            await detach()
            try await verify(staged, info: info)
            try launchHelper(target: Bundle.main.bundleURL, staged: staged, work: work)
        } catch {
            await detach()
            throw error
        }
    }

    private static func verify(_ staged: URL, info: UpdateInfo) async throws {
        let plistURL = staged.appending(path: "Contents/Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { throw UpdateError.wrongBundle }
        guard plist["CFBundleIdentifier"] as? String == "app.loglens.mac" else {
            throw UpdateError.wrongBundle
        }
        let version = plist["CFBundleShortVersionString"] as? String ?? ""
        guard version == info.version else { throw UpdateError.wrongVersion(version) }

        let signature = try await ProcessRunner.run(executable: "/usr/bin/codesign",
                                                    arguments: ["--verify", "--deep", "--strict", staged.path])
        guard signature.succeeded else {
            throw UpdateError.install("The downloaded app's signature could not be verified.")
        }
    }

    private static func launchHelper(target: URL, staged: URL, work: URL) throws {
        let script = helperScript(target: target, staged: staged, work: work)
        let scriptURL = work.appending(path: "install.sh")
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [scriptURL.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    private static func helperScript(target: URL, staged: URL, work: URL) -> String {
        let targetQ = shellQuote(target.path)
        let stagedQ = shellQuote(staged.path)
        let workQ = shellQuote(work.path)
        let targetAS = appleScriptString(target.path)
        let stagedAS = appleScriptString(staged.path)
        return """
        #!/bin/sh
        set -e
        TARGET=\(targetQ)
        STAGED=\(stagedQ)
        NEW="${TARGET}.new"
        while /usr/bin/pgrep -x LogLens >/dev/null 2>&1; do /bin/sleep 0.2; done
        if [ -w "$(/usr/bin/dirname "$TARGET")" ]; then
          /bin/rm -rf "$NEW"
          /usr/bin/ditto "$STAGED" "$NEW"
          /bin/rm -rf "$TARGET"
          /bin/mv "$NEW" "$TARGET"
          /usr/bin/xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true
        else
          /usr/bin/osascript <<'APPLESCRIPT' || true
        set targetPath to "\(targetAS)"
        set stagedPath to "\(stagedAS)"
        set newPath to targetPath & ".new"
        do shell script "/usr/bin/ditto " & quoted form of stagedPath & " " & quoted form of newPath & " && /bin/rm -rf " & quoted form of targetPath & " && /bin/mv " & quoted form of newPath & " " & quoted form of targetPath & " && /usr/bin/xattr -dr com.apple.quarantine " & quoted form of targetPath with administrator privileges
        APPLESCRIPT
          /usr/bin/xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true
        fi
        /usr/bin/open "$TARGET" || true
        /bin/rm -rf \(workQ)
        """
    }

    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func appleScriptString(_ value: String) -> String {
        "\"" + value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
