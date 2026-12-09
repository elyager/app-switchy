import AppKit

@MainActor
final class RecentApplicationStore {
    private let defaults: UserDefaults
    private let key: String
    private var identities: [String]
    private var rankByIdentity: [String: Int] = [:]
    private var activationObserver: NSObjectProtocol?

    init(defaults: UserDefaults = .standard, key: String = "recentApplications") {
        self.defaults = defaults
        self.key = key
        identities = defaults.stringArray(forKey: key) ?? []
        rebuildRankIndex()
    }

    func start() {
        guard activationObserver == nil else { return }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication,
                  app.activationPolicy == .regular else { return }
            MainActor.assumeIsolated {
                self?.record(identity: Self.identity(for: app))
            }
        }

        if let frontmost = NSWorkspace.shared.frontmostApplication,
           frontmost.activationPolicy == .regular {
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
        if identities.first == identity {
            return
        }
        identities.removeAll { $0 == identity }
        identities.insert(identity, at: 0)
        if identities.count > 50 {
            identities.removeLast(identities.count - 50)
        }
        rebuildRankIndex()
        defaults.set(identities, forKey: key)
    }

    func rank(for identity: String) -> Int {
        rankByIdentity[identity] ?? Int.max
    }

    private func rebuildRankIndex() {
        rankByIdentity.removeAll(keepingCapacity: true)
        for (index, id) in identities.enumerated() where rankByIdentity[id] == nil {
            rankByIdentity[id] = index
        }
    }

    static func identity(for application: NSRunningApplication) -> String {
        application.bundleIdentifier ?? "pid:\(application.processIdentifier)"
    }
}

