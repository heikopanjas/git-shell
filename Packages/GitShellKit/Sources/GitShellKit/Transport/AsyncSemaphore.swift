/// A counting semaphore for async code. Waiters are served in FIFO order; a cancelled waiter leaves the queue.
public actor AsyncSemaphore {
    private struct Waiter {
        let id: UInt64
        let continuation: CheckedContinuation<Void, any Error>
    }

    private var available: Int
    private var waiters: [Waiter] = []
    private var nextWaiterID: UInt64 = 0

    public init(value: Int) {
        self.available = value
    }

    /// Waits for a free slot. Throws `CancellationError` if the task is cancelled while waiting.
    public func acquire() async throws -> Void {
        if self.available > 0 {
            self.available -= 1
            return
        }
        let id = self.nextWaiterID
        self.nextWaiterID += 1
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled == true {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                self.waiters.append(Waiter(id: id, continuation: continuation))
            }
        } onCancel: {
            Task {
                await self.cancelWaiter(id: id)
            }
        }
    }

    /// Frees a slot, handing it straight to the oldest waiter if there is one.
    public func release() -> Void {
        if self.waiters.isEmpty == false {
            let waiter = self.waiters.removeFirst()
            waiter.continuation.resume()
            return
        }
        self.available += 1
    }

    private func cancelWaiter(id: UInt64) -> Void {
        guard let index = self.waiters.firstIndex(where: { $0.id == id }) else {
            return
        }
        let waiter = self.waiters.remove(at: index)
        waiter.continuation.resume(throwing: CancellationError())
    }
}
