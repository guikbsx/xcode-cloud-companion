import os

/// `Synchronization.Mutex` exists from macOS 15; the tests run on 14 too, and shadow it with the same two calls.
nonisolated struct Mutex<Value>: Sendable {
    private let lock: OSAllocatedUnfairLock<Value>

    init(_ value: Value) {
        lock = OSAllocatedUnfairLock(uncheckedState: value)
    }

    func withLock<Result>(_ body: (inout Value) throws -> Result) rethrows -> Result {
        try lock.withLockUnchecked(body)
    }
}
