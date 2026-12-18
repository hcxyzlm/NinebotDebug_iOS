import Foundation

/// Single-in-flight diagnostic poller with linear error backoff (1s/2s/3s) and epoch cancellation,
/// mirroring `PowerDiagnosticPoller.java`.
public final class PowerDiagnosticPoller<Sample: Sendable> {
    private var task: Task<Void, Never>?
    private var epoch: UInt64 = 0
    private var running = false
    private let successIntervalNs: UInt64
    private let failureStepNs: UInt64
    private let maxFailureBackoffNs: UInt64

    public init(
        successIntervalMs: UInt64 = 500,
        failureStepMs: UInt64 = 1000,
        maxFailureBackoffMs: UInt64 = 3000
    ) {
        self.successIntervalNs = successIntervalMs * 1_000_000
        self.failureStepNs = failureStepMs * 1_000_000
        self.maxFailureBackoffNs = maxFailureBackoffMs * 1_000_000
    }

    public var isRunning: Bool { running }

    public func start(
        read: @escaping @Sendable () async throws -> Sample,
        onSample: @escaping @Sendable (Sample) -> Void,
        onError: @escaping @Sendable (Error) -> Void
    ) {
        guard !running else { return }
        running = true
        epoch &+= 1
        let activeEpoch = epoch
        let successDelay = successIntervalNs
        let failStep = failureStepNs
        let maxFail = maxFailureBackoffNs

        task = Task {
            var failures: UInt64 = 0
            while !Task.isCancelled {
                do {
                    let sample = try await read()
                    if Task.isCancelled { break }
                    failures = 0
                    if self.epoch == activeEpoch && self.running {
                        onSample(sample)
                    }
                    try? await Task.sleep(nanoseconds: successDelay)
                } catch {
                    if Task.isCancelled { break }
                    failures += 1
                    if self.epoch == activeEpoch && self.running {
                        onError(error)
                    }
                    let delay = min(maxFail, failures * failStep)
                    try? await Task.sleep(nanoseconds: delay)
                }
            }
        }
    }

    public func pause() {
        running = false
        epoch &+= 1
        task?.cancel()
        task = nil
    }

    public func pauseAndDrain() async {
        let active = task
        pause()
        await active?.value
    }
}
