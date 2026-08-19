import AppKit

@MainActor
final class RecentApplicationStore {
    private let defaults: UserDefaults
    private let key: String
    private var identities: [String]
    private var activationObserver: NSObjectProtocol?

    init(defaults: UserDefaults = .standard, key: String = "recentApplications") {
        self.defaults = defaults
        self.key = key
        identities = defaults.stringArray(forKey: key) ?? []
    }

    func start() {
        guard activationObserver == nil else { return }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication else { return }
            MainActor.assumeIsolated {
                self?.record(identity: Self.identity(for: app))
            }
        }

        if let frontmost = NSWorkspace.shared.frontmostApplication {
            record(identity: Self.identity(for: frontmost))
        }
    }

    func stop() {
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
            self.activationObserver = nil
        }
    }

    func record(candidate: AppCandidate) {
        record(identity: candidate.id)
    }

    func record(identity: String) {
        identities.removeAll { $0 == identity }
        identities.insert(identity, at: 0)
        if identities.count > 50 {
            identities.removeLast(identities.count - 50)
        }
        defaults.set(identities, forKey: key)
    }

    func rank(for identity: String) -> Int {
        identities.firstIndex(of: identity) ?? Int.max
    }

    static func identity(for application: NSRunningApplication) -> String {
        application.bundleIdentifier ?? "pid:\(application.processIdentifier)"
    }
}

