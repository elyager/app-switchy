import Foundation

/// Both keyboard backends use one cadence and update direction without an extra tick.
@MainActor
final class ShortcutRepeatScheduler {
    private var task: Task<Void, Never>?
    private var direction = CycleDirection.forward
    private var action: ((CycleDirection) -> Void)?

    func start(_ direction: CycleDirection, perform action: @escaping (CycleDirection) -> Void) {
        self.direction = direction
        guard task == nil else { return }
        self.action = action
        task = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: HoldRepeatTiming.initialDelay)
                while !Task.isCancelled {
                    guard let action = self?.action, let direction = self?.direction else { return }
                    action(direction)
                    try await Task.sleep(for: HoldRepeatTiming.interval)
                }
            } catch {
                // Key release, cancellation, and backend changes end repetition.
            }
        }
        action(direction)
    }

    func stop() {
        task?.cancel()
        task = nil
        action = nil
    }
}
