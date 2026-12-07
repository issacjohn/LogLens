import Foundation

/// A long-running `/usr/bin/log stream` process. Reading happens on a serial
/// queue; events arrive in batches on the main actor through the callbacks.
final class LiveLogProcess: @unchecked Sendable {
    private let onEvents: @Sendable ([LogEvent]) -> Void
    private let onExit: @Sendable (String?) -> Void

    private let queue = DispatchQueue(label: "app.loglens.live-log")
    private var process: Process?
    private var buffer = Data()
    private var errorOutput = ""

    init(onEvents: @escaping @Sendable ([LogEvent]) -> Void,
         onExit: @escaping @Sendable (String?) -> Void) {
        self.onEvents = onEvents
        self.onExit = onExit
    }

    func start(arguments: [String]) throws {
        stop()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        process.arguments = arguments
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        queue.async { [weak self] in
            self?.buffer.removeAll(keepingCapacity: true)
            self?.errorOutput = ""
        }

        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            guard let self else { return }
            self.queue.async { self.consume(data) }
        }

        stderr.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            guard let self else { return }
            self.queue.async {
                if self.errorOutput.count < 8_000 {
                    self.errorOutput += String(decoding: data, as: UTF8.self)
                }
            }
        }

        process.terminationHandler = { [weak self] process in
            guard let self else { return }
            self.queue.async {
                let message = self.errorOutput.trimmed
                self.onExit(message.isEmpty ? nil : message)
                self.process = nil
            }
        }

        do {
            try process.run()
        } catch {
            stdout.fileHandleForReading.readabilityHandler = nil
            stderr.fileHandleForReading.readabilityHandler = nil
            process.terminationHandler = nil
            throw ProcessRunnerError.launchFailed(error.localizedDescription)
        }
        self.process = process
    }

    func stop() {
        guard let process else { return }
        process.terminationHandler = nil
        (process.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        (process.standardError as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        process.standardOutput = nil
        process.standardError = nil
        process.terminate()
        self.process = nil
    }

    var isRunning: Bool { process?.isRunning == true }

    /// Splits the byte stream on newlines; a JSON object never spans lines.
    private func consume(_ data: Data) {
        buffer.append(data)
        var batch: [LogEvent] = []
        while let newline = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard !lineData.isEmpty else { continue }
            let line = String(decoding: lineData, as: UTF8.self)
            if let event = LogParser.event(fromJSONLine: line) {
                batch.append(event)
            }
        }
        if !batch.isEmpty { onEvents(batch) }
        // A malformed stream must not grow the buffer forever.
        if buffer.count > 4_000_000 { buffer.removeAll(keepingCapacity: true) }
    }
}
