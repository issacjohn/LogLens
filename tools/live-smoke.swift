import Foundation

/// Development smoke test for the live stream class. It starts the real
/// `log stream` for a few seconds and prints how many events arrived.
///   tools/live-smoke.sh
@main
struct LiveSmoke {
    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func add(_ amount: Int) { lock.lock(); value += amount; lock.unlock() }
        var count: Int { lock.lock(); defer { lock.unlock() }; return value }
    }

    static func main() async {
        let counter = Counter()
        let streamer = LiveLogProcess(
            onEvents: { events in counter.add(events.count) },
            onExit: { message in
                if let message { fputs("stream exit: \(message)\n", stderr) }
            })

        do {
            try streamer.start(arguments: ["stream", "--style", "ndjson", "--timeout", "3s"])
        } catch {
            print("FAIL could not start the live stream: \(error.localizedDescription)")
            exit(1)
        }
        try? await Task.sleep(for: .seconds(3.5))
        streamer.stop()
        let total = counter.count
        print(total > 0 ? "PASS live stream received \(total) events" : "FAIL live stream received no events")
        exit(total > 0 ? 0 : 1)
    }
}
