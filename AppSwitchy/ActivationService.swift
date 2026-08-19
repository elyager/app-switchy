import AppKit

@MainActor
final class ActivationService {
    func activate(_ candidate: AppCandidate) -> Bool {
        guard let application = NSRunningApplication(processIdentifier: candidate.pid),
              !application.isTerminated else {
            return false
        }
        application.activate()
        return true
    }
}

