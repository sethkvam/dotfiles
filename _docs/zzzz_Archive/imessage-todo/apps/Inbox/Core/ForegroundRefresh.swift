import Foundation

/// One loop for all active scenes. The final departing scene cancels the request;
/// a reattaching scene waits for that request to settle before starting another.
@MainActor public final class ForegroundRefresh {
    private let operation: @MainActor () async -> Void
    private let pause: @MainActor () async throws -> Void
    private var callers: [UUID: CheckedContinuation<Void, Never>] = [:]
    private var worker: Task<Void, Never>?

    public init(operation: @escaping @MainActor () async -> Void,
                pause: @escaping @MainActor () async throws -> Void = { try await Task.sleep(for: .seconds(5)) }) {
        self.operation = operation
        self.pause = pause
    }

    public func run() async {
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else { continuation.resume(); return }
                callers[id] = continuation
                startIfNeeded()
            }
        } onCancel: {
            Task { @MainActor in self.remove(id) }
        }
    }

    private func remove(_ id: UUID) {
        callers.removeValue(forKey: id)?.resume()
        if callers.isEmpty { worker?.cancel() }
    }

    private func startIfNeeded() {
        guard worker == nil, !callers.isEmpty else { return }
        worker = Task {
            while !Task.isCancelled {
                await operation()
                do { try Task.checkCancellation(); try await pause() }
                catch { break }
            }
            worker = nil
            startIfNeeded()
        }
    }
}
