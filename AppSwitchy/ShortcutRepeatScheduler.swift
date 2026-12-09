import Foundation

/// Both keyboard backends use one cadence and update direction without an extra tick.
@MainActor
final class ShortcutRepeatScheduler {
    private let timing: () -> (initialDelay: Duration, interval: Duration)
    private var task: Task<Void, Never>?
    private var generation: UInt64 = 0
    private var direction = CycleDirection.forward
    private var action: ((CycleDirection) -> Void)?

    init(
        timing: @escaping () -> (initialDelay: Duration, interval: Duration) = {
            (HoldRepeatTiming.initialDelay, HoldRepeatTiming.interval)
        }
    ) {
        self.timing = timing
    }

    func start(
        _ direction: CycleDirection,
        shouldContinue: @escaping () -> Bool = { true },
        perform action: @escaping (CycleDirection) -> Void
    ) {
        self.direction = direction
        guard task == nil else { return }
        generation &+= 1
        let token = generation
        self.action = action
        task = Task { @MainActor [weak self] in
            do {
                guard let self else { return }
                try await Task.sleep(for: self.timing().initialDelay)
                while !Task.isCancelled, self.generation == token {
                    guard shouldContinue(), let action = self.action else {
                        if self.generation == token {
                            self.stop()
                        }
                        return
                    }
                    action(self.direction)
                    try await Task.sleep(for: self.timing().interval)
                }
            } catch {
                // Key release, cancellation, and backend changes end repetition.
            }
        }
        action(direction)
    }

    func updateDirection(_ direction: CycleDirection) {
        self.direction = direction
    }

    func stop() {
        generation &+= 1
        task?.cancel()
        task = nil
        action = nil
    }
}
