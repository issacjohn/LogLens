import Foundation

/// Runs one `log show` and parses its output as it arrives. It keeps only the
/// most recent `maxEvents`, so a wide time range cannot exhaust memory.
final class HistoryLoader: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.loglens.history")
    private var process: Process?
    private var buffer = Data()
    private var events: [LogEvent] = []
    private var errorOutput = ""
    private var cancelled = false
    private var finished = false
    private var parsedTotal = 0
    private var lastReport = 0
    private let started = Date()

    private let maxEvents: Int
    private let onProgress: @Sendable (Int) -> Void
    private let onFinish: @Sendable ([LogEvent], TimeInterval, Bool) -> Void
    private let onError: @Sendable (String) -> Void

    init(maxEvents: Int,
         onProgress: @escaping @Sendable (Int) -> Void,
         onFinish: @escaping @Sendable ([LogEvent], TimeInterval, Bool) -> Void,
         onError: @escaping @Sendable (String) -> Void) {
        self.maxEvents = maxEvents
        self.onProgress = onProgress
        self.onFinish = onFinish
        self.onError = onError
    }

    func start(arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        process.arguments = arguments
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        queue.sync {
            cancelled = false
            finished = false
            buffer.removeAll(keepingCapacity: true)
            events.removeAll(keepingCapacity: true)
            errorOutput = ""
            parsedTotal = 0
            lastReport = 0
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
            self.queue.async { self.finish(status: process.terminationStatus) }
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

    func cancel() {
        queue.sync { cancelled = true }
        guard let process else { return }
        process.terminationHandler = nil
        (process.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        (process.standardError as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        process.standardOutput = nil
        process.standardError = nil
        process.terminate()
        self.process = nil
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        var parsed = 0
        while let newline = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard !lineData.isEmpty else { continue }
            if let event = LogParser.event(fromJSONLine: String(decoding: lineData, as: UTF8.self)) {
                events.append(event)
                parsed += 1
            }
        }
        if events.count > maxEvents + 5_000 {
            events.removeFirst(events.count - maxEvents)
        }
        parsedTotal += parsed
        if parsedTotal - lastReport >= 2_000 {
            lastReport = parsedTotal
            onProgress(events.count)
        }
        if buffer.count > 8_000_000 { buffer.removeAll(keepingCapacity: true) }
    }

    private func finish(status: Int32) {
        guard !finished else { return }
        finished = true
        guard !cancelled else { return }
        let error = errorOutput.trimmed
        guard !events.isEmpty else {
            onError(error.isEmpty ? "No events matched this query." : error)
            return
        }
        var result = events
        let truncated = result.count > maxEvents
        if truncated { result = Array(result.suffix(maxEvents)) }
        onFinish(result.sorted { $0.date > $1.date }, Date().timeIntervalSince(started), truncated)
    }
}
