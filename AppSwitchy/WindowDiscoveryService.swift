import AppKit
import CoreGraphics

enum WindowFilter {
    static func qualifies(
        _ window: WindowSnapshot,
        ownPID: pid_t,
        displayBounds: [CGRect],
        ownerIsRegularApplication: Bool
    ) -> Bool {
        guard window.ownerPID != ownPID,
              ownerIsRegularApplication,
              window.isOnScreen,
              window.layer == 0,
              window.alpha > 0,
              window.bounds.width >= 100,
              window.bounds.height >= 80 else {
            return false
        }

        return displayBounds.contains { $0.intersects(window.bounds) }
    }
}

@MainActor
final class WindowDiscoveryService {
    private let recentStore: RecentApplicationStore

    init(recentStore: RecentApplicationStore) {
        self.recentStore = recentStore
    }

    func candidates(scope: DisplayScope, switcherScreen: NSScreen?) -> [AppCandidate] {
        let displayBounds = boundsForEligibleDisplays(scope: scope, switcherScreen: switcherScreen)
        guard !displayBounds.isEmpty else { return [] }

        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let rawWindows = CGWindowListCopyWindowInfo(options, kCGNullWindowID)
                as? [[String: Any]] else {
            return []
        }

        let snapshots = rawWindows.enumerated().compactMap(Self.parseWindow)
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var grouped: [String: AppCandidate] = [:]

        for window in snapshots {
            guard let app = NSRunningApplication(processIdentifier: window.ownerPID),
                  !app.isTerminated else { continue }

            let isRegular = app.activationPolicy == .regular
            guard WindowFilter.qualifies(
                window,
                ownPID: ownPID,
                displayBounds: displayBounds,
                ownerIsRegularApplication: isRegular
            ) else { continue }

            let identity = RecentApplicationStore.identity(for: app)
            guard grouped[identity] == nil else { continue }

            let fallbackIcon = NSImage(systemSymbolName: "app", accessibilityDescription: "Application")
                ?? NSImage(size: NSSize(width: 64, height: 64))
            grouped[identity] = AppCandidate(
                id: identity,
                bundleIdentifier: app.bundleIdentifier,
                pid: window.ownerPID,
                name: app.localizedName ?? window.ownerName ?? app.bundleIdentifier ?? "Application",
                icon: app.icon ?? fallbackIcon,
                frontmostWindowRank: window.rank
            )
        }

        return grouped.values.sorted { left, right in
            let leftMRU = recentStore.rank(for: left.id)
            let rightMRU = recentStore.rank(for: right.id)
            if leftMRU != rightMRU { return leftMRU < rightMRU }
            if left.frontmostWindowRank != right.frontmostWindowRank {
                return left.frontmostWindowRank < right.frontmostWindowRank
            }
            return left.name.localizedCaseInsensitiveCompare(right.name) == .orderedAscending
        }
    }

    private func boundsForEligibleDisplays(scope: DisplayScope, switcherScreen: NSScreen?) -> [CGRect] {
        let screens: [NSScreen]
        switch scope {
        case .allVisible:
            screens = NSScreen.screens
        case .switcherDisplay:
            screens = [switcherScreen ?? NSScreen.main].compactMap { $0 }
        }

        return screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                    as? NSNumber else { return nil }
            return CGDisplayBounds(CGDirectDisplayID(number.uint32Value))
        }
    }

    private static func parseWindow(rank: Int, dictionary: [String: Any]) -> WindowSnapshot? {
        guard let pidNumber = dictionary[kCGWindowOwnerPID as String] as? NSNumber,
              let layerNumber = dictionary[kCGWindowLayer as String] as? NSNumber,
              let boundsDictionary = dictionary[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDictionary) else {
            return nil
        }

        return WindowSnapshot(
            ownerPID: pidNumber.int32Value,
            ownerName: dictionary[kCGWindowOwnerName as String] as? String,
            layer: layerNumber.intValue,
            alpha: (dictionary[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1,
            bounds: bounds,
            isOnScreen: (dictionary[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue ?? false,
            rank: rank
        )
    }
}
