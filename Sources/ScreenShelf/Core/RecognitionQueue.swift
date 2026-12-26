import Foundation

/// All text recognition goes through here, two pictures at a time.
///
/// Vision blocks the thread that calls it and needs free Swift Concurrency threads for its own work.
/// Eight calls on such threads take all of them, and then nothing ever finishes. So the calls run
/// on ordinary threads, and those who wait only suspend.
final class RecognitionQueue: @unchecked Sendable {
    struct TimedOut: Error {}

    static let shared = RecognitionQueue(limit: 2)

    private let lock = NSLock()
    private var free: Int
    private var waiting: [@Sendable () -> Void] = []

    init(limit: Int) { free = limit }

    /// The time limit starts together with the work, not while it waits for its turn.
    /// Work that takes longer gives its place to the next one.
    func run<T: Sendable>(timeout: TimeInterval, qos: DispatchQoS.QoSClass = .userInitiated,
                          _ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            enqueue {
                let once = ResumeOnce()
                let finish: @Sendable (Result<T, Error>) -> Void = { result in
                    once {
                        self.leave()
                        continuation.resume(with: result)
                    }
                }
                DispatchQueue.global(qos: qos).async {
                    // Temporary recognition objects are released right after the picture.
                    finish(Result { try autoreleasepool(invoking: work) })
                }
                DispatchQueue.global(qos: qos).asyncAfter(deadline: .now() + timeout) {
                    finish(.failure(TimedOut()))
                }
            }
        }
    }

    private func enqueue(_ start: @escaping @Sendable () -> Void) {
        lock.lock()
        let canStart = free > 0
        if canStart { free -= 1 } else { waiting.append(start) }
        lock.unlock()
        if canStart { start() }
    }

    /// The place goes straight to the next one in line.
    private func leave() {
        lock.lock()
        let next = waiting.isEmpty ? nil : waiting.removeFirst()
        if next == nil { free += 1 }
        lock.unlock()
        next?()
    }
}

private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func callAsFunction(_ body: () -> Void) {
        lock.lock()
        let isFirst = !done
        done = true
        lock.unlock()
        if isFirst { body() }
    }
}
