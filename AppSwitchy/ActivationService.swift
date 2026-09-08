import AppKit

@MainActor
final class ActivationService: ApplicationActivating {
    private let activateProcess: @MainActor (pid_t) -> Bool

    init(activateProcess: @escaping @MainActor (pid_t) -> Bool = { processIdentifier in
        guard let application = NSRunningApplication(processIdentifier: processIdentifier),
              !application.isTerminated else { return false }
        return application.activate()
    }) {
        self.activateProcess = activateProcess
    }

    func activate(_ candidate: AppCandidate) -> Bool {
        activateProcess(candidate.pid)
    }
}
