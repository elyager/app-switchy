import AppKit
import CoreGraphics
import os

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
final class WindowDiscoveryService: WindowDiscovering {
    private let recentStore: RecentApplicationStore
    private let badgeProvider: (any DockBadgeProviding)?
    private let resolveCandidate: @MainActor (WindowSnapshot) -> AppCandidate?
    private let hiddenOrMinimizedAppsProvider: @MainActor (Set<String>, pid_t) -> [AppCandidate]
    private let signposter = OSSignposter(subsystem: "com.elyager.AppSwitchy", category: "Switching")

    init(
        recentStore: RecentApplicationStore,
        badgeProvider: (any DockBadgeProviding)? = nil,
        resolveCandidate: @escaping @MainActor (WindowSnapshot) -> AppCandidate? = WindowDiscoveryService.resolveCandidate,
        hiddenOrMinimizedAppsProvider: @escaping @MainActor (Set<String>, pid_t) -> [AppCandidate] = WindowDiscoveryService.defaultHiddenOrMinimizedApps
    ) {
        self.recentStore = recentStore
        self.badgeProvider = badgeProvider
        self.resolveCandidate = resolveCandidate
        self.hiddenOrMinimizedAppsProvider = hiddenOrMinimizedAppsProvider
    }

    func candidates(scope: DisplayScope, switcherScreen: NSScreen?) -> [AppCandidate] {
        candidates(
            scope: scope,
            switcherScreen: switcherScreen,
            includeMinimizedAndHidden: false,
            includeNotificationBadges: false,
            ignoredBundleIdentifiers: []
        )
    }

    func candidates(
        scope: DisplayScope,
        switcherScreen: NSScreen?,
        includeMinimizedAndHidden: Bool,
        includeNotificationBadges: Bool
    ) -> [AppCandidate] {
        candidates(
            scope: scope,
            switcherScreen: switcherScreen,
            includeMinimizedAndHidden: includeMinimizedAndHidden,
            includeNotificationBadges: includeNotificationBadges,
            ignoredBundleIdentifiers: []
        )
    }

    func candidates(
        scope: DisplayScope,
        switcherScreen: NSScreen?,
        includeMinimizedAndHidden: Bool,
        includeNotificationBadges: Bool,
        ignoredBundleIdentifiers: Set<String>
    ) -> [AppCandidate] {
        let interval = signposter.beginInterval("DiscoverWindows")
        defer { signposter.endInterval("DiscoverWindows", interval) }
        let displayBounds = boundsForEligibleDisplays(scope: scope, switcherScreen: switcherScreen)
        guard !displayBounds.isEmpty else { return [] }

        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let rawWindows = CGWindowListCopyWindowInfo(options, kCGNullWindowID)
                as? [[String: Any]] else {
            return []
        }

        let badges = includeNotificationBadges ? (badgeProvider?.badgeLabelsByBundleIDAndName() ?? [:]) : [:]
        return candidates(
            from: rawWindows.enumerated().compactMap(Self.parseWindow),
            ownPID: ProcessInfo.processInfo.processIdentifier,
            displayBounds: displayBounds,
            badges: badges,
            includeMinimizedAndHidden: includeMinimizedAndHidden,
            ignoredBundleIdentifiers: ignoredBundleIdentifiers
        )
    }

    func candidates(
        from snapshots: [WindowSnapshot],
        ownPID: pid_t,
        displayBounds: [CGRect],
        badges: [String: String] = [:],
        includeMinimizedAndHidden: Bool = false,
        ignoredBundleIdentifiers: Set<String> = []
    ) -> [AppCandidate] {
        var grouped: [String: AppCandidate] = [:]
        var windowCounts: [String: Int] = [:]
        var resolvedOwners: Set<pid_t> = []
        var pidToCandidateID: [pid_t: String] = [:]

        for window in snapshots {
            // Geometry filtering is cheap. Resolve process metadata/icons only once
            // for each owner with a qualifying window in this fresh snapshot.
            guard WindowFilter.qualifies(window, ownPID: ownPID, displayBounds: displayBounds,
                                         ownerIsRegularApplication: true) else { continue }
            if resolvedOwners.insert(window.ownerPID).inserted {
                if let candidate = resolveCandidate(window),
                   !Self.isCandidateIgnored(candidate, ignoredBundleIdentifiers: ignoredBundleIdentifiers) {
                    pidToCandidateID[window.ownerPID] = candidate.id
                    if grouped[candidate.id] == nil {
                        grouped[candidate.id] = candidate
                    }
                }
            }
            if let candidateID = pidToCandidateID[window.ownerPID] {
                windowCounts[candidateID, default: 0] += 1
            }
        }

        let visibleSorted = grouped.values.map { candidate in
            let badge = Self.badge(for: candidate, in: badges)
            return AppCandidate(
                id: candidate.id,
                bundleIdentifier: candidate.bundleIdentifier,
                pid: candidate.pid,
                name: candidate.name,
                icon: candidate.icon,
                frontmostWindowRank: candidate.frontmostWindowRank,
                windowCount: max(windowCounts[candidate.id] ?? 1, 1),
                badgeLabel: badge ?? candidate.badgeLabel,
                isMinimizedOrHidden: false
            )
        }.sorted(by: compareCandidates)

        guard includeMinimizedAndHidden else { return visibleSorted }

        let visibleIDs = Set(visibleSorted.map(\.id))
        let excludedIDs = visibleIDs.union(ignoredBundleIdentifiers)
        let dimmedCandidates = hiddenOrMinimizedAppsProvider(excludedIDs, ownPID)
            .filter { candidate in
                !visibleIDs.contains(candidate.id)
                    && !Self.isCandidateIgnored(candidate, ignoredBundleIdentifiers: ignoredBundleIdentifiers)
            }
            .map { candidate in
                let badge = Self.badge(for: candidate, in: badges)
                return AppCandidate(
                    id: candidate.id,
                    bundleIdentifier: candidate.bundleIdentifier,
                    pid: candidate.pid,
                    name: candidate.name,
                    icon: candidate.icon,
                    frontmostWindowRank: candidate.frontmostWindowRank,
                    windowCount: candidate.windowCount,
                    badgeLabel: badge ?? candidate.badgeLabel,
                    isMinimizedOrHidden: true
                )
            }
            .sorted(by: compareCandidates)

        return visibleSorted + dimmedCandidates
    }

    private func compareCandidates(_ left: AppCandidate, _ right: AppCandidate) -> Bool {
        let leftMRU = recentStore.rank(for: left.id)
        let rightMRU = recentStore.rank(for: right.id)
        if leftMRU != rightMRU { return leftMRU < rightMRU }
        if left.frontmostWindowRank != right.frontmostWindowRank {
            return left.frontmostWindowRank < right.frontmostWindowRank
        }
        return left.name.localizedCaseInsensitiveCompare(right.name) == .orderedAscending
    }

    private static func isCandidateIgnored(
        _ candidate: AppCandidate,
        ignoredBundleIdentifiers: Set<String>
    ) -> Bool {
        guard !ignoredBundleIdentifiers.isEmpty,
              let bundleID = candidate.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
              !bundleID.isEmpty else {
            return false
        }
        return ignoredBundleIdentifiers.contains(bundleID)
    }

    private static func badge(for candidate: AppCandidate, in badges: [String: String]) -> String? {
        if let bundleID = candidate.bundleIdentifier, let label = badges[bundleID] {
            return label
        }
        return badges[candidate.name]
    }

    private static func defaultHiddenOrMinimizedApps(excluding visibleIDs: Set<String>, ownPID: pid_t) -> [AppCandidate] {
        var seen: Set<String> = visibleIDs
        var result: [AppCandidate] = []
        for app in NSWorkspace.shared.runningApplications {
            guard app.processIdentifier != ownPID,
                  !app.isTerminated,
                  app.activationPolicy == .regular else { continue }
            let id = RecentApplicationStore.identity(for: app)
            guard seen.insert(id).inserted else { continue }
            result.append(
                AppCandidate(
                    id: id,
                    bundleIdentifier: app.bundleIdentifier,
                    pid: app.processIdentifier,
                    name: app.localizedName ?? app.bundleIdentifier ?? "Application",
                    icon: icon(for: app),
                    frontmostWindowRank: Int.max,
                    windowCount: 0,
                    badgeLabel: nil,
                    isMinimizedOrHidden: true
                )
            )
        }
        return result
    }

    private static func resolveCandidate(_ window: WindowSnapshot) -> AppCandidate? {
        guard let app = NSRunningApplication(processIdentifier: window.ownerPID),
              !app.isTerminated, app.activationPolicy == .regular else { return nil }
        return AppCandidate(
            id: RecentApplicationStore.identity(for: app),
            bundleIdentifier: app.bundleIdentifier,
            pid: window.ownerPID,
            name: app.localizedName ?? window.ownerName ?? app.bundleIdentifier ?? "Application",
            icon: icon(for: app),
            frontmostWindowRank: window.rank
        )
    }

    private static var iconCache: [String: NSImage] = [:]
    private static let maxCachedIcons = 128

    private static func icon(for app: NSRunningApplication) -> NSImage {
        if let bundleURL = app.bundleURL, bundleURL.isFileURL,
           bundleURL.pathExtension.lowercased() == "app" {
            let path = bundleURL.path
            if let cached = iconCache[path] {
                return cached
            }
            if FileManager.default.fileExists(atPath: path) {
                // Ask macOS for the bundle's file icon so Finder customizations are included.
                let icon = NSWorkspace.shared.icon(forFile: path)
                if iconCache.count >= maxCachedIcons {
                    iconCache.removeAll(keepingCapacity: true)
                }
                iconCache[path] = icon
                return icon
            }
        }

        return app.icon
            ?? NSImage(systemSymbolName: "app", accessibilityDescription: "Application")
            ?? NSImage(size: NSSize(width: 64, height: 64))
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
