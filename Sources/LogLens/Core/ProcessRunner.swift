import Foundation

struct ProcessResult: Sendable {
    var output: String
    var error: String
    var status: Int32

    var succeeded: Bool { status == 0 }
}

enum ProcessRunnerError: LocalizedError {
    case launchFailed(String)
    case missingTool(String)

    var errorDescription: String? {
        switch self {
        case .launchFailed(let message): message
        case .missingTool(let name): "\(name) is missing from this Mac."
        }
    }
}

/// Runs a short-lived command off the main actor and returns everything it
/// printed. Used for `log show`, `log collect`, `evtx_dump`, and sysdiagnose.
enum ProcessRunner {
    static func run(executable: String, arguments: [String]) async throws -> ProcessResult {
        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            let output = Pipe()
            let error = Pipe()
            process.standardOutput = output
            process.standardError = error

            do {
                try process.run()
            } catch {
                throw ProcessRunnerError.launchFailed(error.localizedDescription)
            }

            // Drain both pipes while the process runs, so a chatty stderr
            // cannot fill and deadlock the command.
            let outTask = Task.detached { output.fileHandleForReading.readDataToEndOfFile() }
            let errTask = Task.detached { error.fileHandleForReading.readDataToEndOfFile() }
            process.waitUntilExit()
            let outData = await outTask.value
            let errData = await errTask.value
            return ProcessResult(
                output: String(decoding: outData, as: UTF8.self),
                error: String(decoding: errData, as: UTF8.self),
                status: process.terminationStatus
            )
        }.value
    }
}
