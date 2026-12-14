import Foundation

/// Строго последовательная обработка: один файл за раз.
final class ProcessingQueue: @unchecked Sendable {
    private let continuation: AsyncStream<Job>.Continuation
    private let worker: Task<Void, Never>

    init(handler: @escaping @Sendable (Job) async -> Void) {
        let (stream, continuation) = AsyncStream.makeStream(of: Job.self)
        self.continuation = continuation
        self.worker = Task.detached(priority: .utility) {
            for await job in stream {
                await handler(job)
            }
        }
    }

    func enqueue(_ job: Job) {
        continuation.yield(job)
    }

    deinit {
        continuation.finish()
        worker.cancel()
    }
}
