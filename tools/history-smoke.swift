import Foundation

/// Development smoke test for HistoryLoader. It runs a real `log show`
/// query and prints how many events arrived and how long it took.
///   tools/history-smoke.sh
@main
struct HistorySmoke {
    final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var events: [LogEvent] = []
        private var duration: TimeInterval = 0
        private var truncated = false
        private var error: String?
        private var finished = false
        private let done = DispatchSemaphore(value: 0)

        func finish(_ events: [LogEvent], _ duration: TimeInterval, _ truncated: Bool) {
            lock.lock()
            self.events = events
            self.duration = duration
            self.truncated = truncated
            self.finished = true
            lock.unlock()
            done.signal()
        }

        func fail(_ message: String) {
            lock.lock()
            error = message
            lock.unlock()
            done.signal()
        }

        func wait() -> Bool { done.wait(timeout: .now() + 120) == .success }
        var count: Int { lock.lock(); defer { lock.unlock() }; return events.count }
        var result: [LogEvent] { lock.lock(); defer { lock.unlock() }; return events }
        var elapsed: TimeInterval { lock.lock(); defer { lock.unlock() }; return duration }
        var failure: String? { lock.lock(); defer { lock.unlock() }; return error }
    }

    static func main() async {
        let box = Box()
        let loader = HistoryLoader(
            maxEvents: 50_000,
            onProgress: { _ in },
            onFinish: { events, duration, truncated in box.finish(events, duration, truncated) },
            onError: { message in box.fail(message) })

        do {
            try loader.start(arguments: [
                "show", "--style", "ndjson", "--no-pager", "--last", "2m",
                "--predicate", #"(messageType == "Error" OR messageType == "Fault")"#,
            ])
        } catch {
            print("FAIL could not run log show: \(error.localizedDescription)")
            exit(1)
        }

        guard box.wait() else {
            loader.cancel()
            print("FAIL log show timed out")
            exit(1)
        }
        if let failure = box.failure {
            print("FAIL log show: \(failure)")
            exit(1)
        }
        let events = box.result
        let newest = events.first.map { "\($0.shortTime) \($0.process) \($0.level.title)" } ?? "none"
        print(events.isEmpty
              ? "FAIL history returned no events"
              : "PASS history returned \(box.count) events in \(String(format: "%.1f", box.elapsed)) s (newest: \(newest))")
        exit(events.isEmpty ? 1 : 0)
    }
}
