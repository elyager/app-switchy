import AppKit
import ApplicationServices
import CoreGraphics
import os

enum WindowFilter {
    /// Maximum top inset (menu bar / camera notch) allowed when matching a
    /// native full-screen window against its display's full bounds.
    private static let maxFullScreenTopInset: CGFloat = 64

    static func qualifies(
        _ window: WindowSnapshot,
        ownPID: pid_t,
        displayBounds: [CGRect],
        ownerIsRegularApplication: Bool,
        requireOnScreen: Bool = true
    ) -> Bool {
        guard window.ownerPID != ownPID,
              ownerIsRegularApplication,
              (!requireOnScreen || window.isOnScreen),
              window.layer == 0,
              window.alpha > 0,
              window.bounds.width >= 100,
              window.bounds.height >= 80 else {
            return false
        }

        return displayBounds.contains { $0.intersects(window.bounds) }
    }

    static func isFullScreen(
        _ window: WindowSnapshot,
        ownPID: pid_t,
        displayBounds: [CGRect]
    ) -> Bool {
        guard window.ownerPID != ownPID,
              window.isOnScreen,
              window.layer >= 0,
              window.alpha > 0 else {
            return false
        }

        return displayBounds.contains { display in
            display.intersects(window.bounds)
                && window.bounds.width >= display.width - 1
                && window.bounds.height >= display.height - maxFullScreenTopInset
        }
    }

    /// True when the window covers the full display bounds including the menu
    /// bar area, distinguishing true full-screen windows from normal maximized
    /// desktop windows when Accessibility metadata is unavailable.
    static func coversEntireDisplay(
        _ window: WindowSnapshot,
        displayBounds: [CGRect]
    ) -> Bool {
        displayBounds.contains { display in
            display.intersects(window.bounds)
                && window.bounds.minY <= display.minY + 1
                && window.bounds.width >= display.width - 1
                && window.bounds.height >= display.height - 1
        }
    }

    /// AppKit creates unshown 500x500 off-screen helper windows anchored at
    /// Cocoa origin (0, 0) (CG origin `(0, display.maxY - 500)`). Skip them
    /// when falling back to off-Space window discovery.
    static func isPhantomOffScreenWindow(
        _ window: WindowSnapshot,
        displayBounds: [CGRect]
    ) -> Bool {
        guard !window.isOnScreen,
              abs(window.bounds.width - 500) < 0.5,
              abs(window.bounds.height - 500) < 0.5 else {
            return false
        }
        return displayBounds.contains { display in
            abs(window.bounds.minX - display.minX) < 0.5
                && abs(window.bounds.maxY - display.maxY) < 0.5
        }
    }
}

@MainActor
final class WindowDiscoveryService: WindowDiscovering {
    private let recentStore: RecentApplicationStore
    private let badgeProvider: (any DockBadgeProviding)?
    private let resolveCandidate: @MainActor (WindowSnapshot) -> AppCandidate?
    private let hiddenOrMinimizedAppsProvider: @MainActor (Set<String>, pid_t) -> [AppCandidate]
    private let standardWindowCountProvider: @MainActor (pid_t) -> Int?
    private let isFullScreenWindowProvider: @MainActor (WindowSnapshot) -> Bool?
    private let signposter = OSSignposter(subsystem: "com.elyager.AppSwitchy", category: "Switching")

    init(
        recentStore: RecentApplicationStore,
        badgeProvider: (any DockBadgeProviding)? = nil,
        resolveCandidate: @escaping @MainActor (WindowSnapshot) -> AppCandidate? = WindowDiscoveryService.resolveCandidate,
        hiddenOrMinimizedAppsProvider: @escaping @MainActor (Set<String>, pid_t) -> [AppCandidate] = WindowDiscoveryService.defaultHiddenOrMinimizedApps,
        standardWindowCountProvider: @escaping @MainActor (pid_t) -> Int? = WindowDiscoveryService.defaultStandardWindowCount,
        isFullScreenWindowProvider: @escaping @MainActor (WindowSnapshot) -> Bool? = WindowDiscoveryService.defaultIsFullScreenWindow
    ) {
        self.recentStore = recentStore
        self.badgeProvider = badgeProvider
        self.resolveCandidate = resolveCandidate
        self.hiddenOrMinimizedAppsProvider = hiddenOrMinimizedAppsProvider
        self.standardWindowCountProvider = standardWindowCountProvider
        self.isFullScreenWindowProvider = isFullScreenWindowProvider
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
            ignoredBundleIdentifiers: ignoredBundleIdentifiers,
            allSpaceSnapshots: Self.defaultAllSpaceSnapshots
        )
    }

    func candidates(
        from snapshots: [WindowSnapshot],
        ownPID: pid_t,
        displayBounds: [CGRect],
        badges: [String: String] = [:],
        includeMinimizedAndHidden: Bool = false,
        ignoredBundleIdentifiers: Set<String> = [],
        allSpaceSnapshots: () -> [WindowSnapshot] = { [] }
    ) -> [AppCandidate] {
        var grouped: [String: AppCandidate] = [:]
        var windowCounts: [String: Int] = [:]
        var resolvedOwners: Set<pid_t> = []
        var regularOwnerPIDs: Set<pid_t> = []
        var pidToCandidateID: [pid_t: String] = [:]

        for window in snapshots {
            // Geometry filtering is cheap. Resolve process metadata/icons only once
            // for each owner with a qualifying window in this fresh snapshot.
            guard WindowFilter.qualifies(window, ownPID: ownPID, displayBounds: displayBounds,
                                         ownerIsRegularApplication: true) else { continue }
            if resolvedOwners.insert(window.ownerPID).inserted {
                if let candidate = resolveCandidate(window) {
                    regularOwnerPIDs.insert(window.ownerPID)
                    if !Self.isCandidateIgnored(candidate, ignoredBundleIdentifiers: ignoredBundleIdentifiers) {
                        pidToCandidateID[window.ownerPID] = candidate.id
                        if grouped[candidate.id] == nil {
                            grouped[candidate.id] = candidate
                        }
                    }
                }
            }
            if let candidateID = pidToCandidateID[window.ownerPID] {
                windowCounts[candidateID, default: 0] += 1
            }
        }

        var visibleSorted = grouped.values.map { candidate in
            let badge = Self.badge(for: candidate, in: badges)
            let cgCount = max(windowCounts[candidate.id] ?? 1, 1)
            let refinedCount: Int
            if cgCount > 1, let standardCount = standardWindowCountProvider(candidate.pid) {
                refinedCount = max(min(cgCount, standardCount), 1)
            } else {
                refinedCount = cgCount
            }
            return AppCandidate(
                id: candidate.id,
                bundleIdentifier: candidate.bundleIdentifier,
                pid: candidate.pid,
                name: candidate.name,
                icon: candidate.icon,
                frontmostWindowRank: candidate.frontmostWindowRank,
                windowCount: refinedCount,
                badgeLabel: badge ?? candidate.badgeLabel,
                isMinimizedOrHidden: false
            )
        }.sorted(by: compareCandidates)

        // In a native full-screen Space (or when a full-screen video covers the
        // display), only the full-screen app is on screen. Fall back to normal
        // windows on other Spaces so the switcher still appears and lets the
        // user switch out of the full-screen video.
        if visibleSorted.count <= 1,
           hasFullScreenRegularApplication(
               in: snapshots,
               ownPID: ownPID,
               displayBounds: displayBounds,
               resolvedOwners: &resolvedOwners,
               regularOwnerPIDs: &regularOwnerPIDs
           ) {
            let visibleIDs = Set(visibleSorted.map(\.id))
            let offSpaceCandidates = discoverOffSpaceCandidates(
                from: allSpaceSnapshots(),
                ownPID: ownPID,
                displayBounds: displayBounds,
                excluding: visibleIDs,
                badges: badges,
                ignoredBundleIdentifiers: ignoredBundleIdentifiers
            )
            visibleSorted += offSpaceCandidates
        }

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

    private func hasFullScreenRegularApplication(
        in snapshots: [WindowSnapshot],
        ownPID: pid_t,
        displayBounds: [CGRect],
        resolvedOwners: inout Set<pid_t>,
        regularOwnerPIDs: inout Set<pid_t>
    ) -> Bool {
        for window in snapshots {
            guard WindowFilter.isFullScreen(window, ownPID: ownPID, displayBounds: displayBounds) else {
                continue
            }
            let isRegular: Bool
            if regularOwnerPIDs.contains(window.ownerPID) {
                isRegular = true
            } else if resolvedOwners.insert(window.ownerPID).inserted, resolveCandidate(window) != nil {
                regularOwnerPIDs.insert(window.ownerPID)
                isRegular = true
            } else {
                isRegular = false
            }
            guard isRegular else { continue }

            // Elevated-layer full-screen overlays (e.g. full-screen video players)
            // are never ordinary maximized desktop windows.
            if window.layer > 0 {
                return true
            }

            // A normal maximized window on a regular desktop Space can fill the
            // display below the menu bar (or all of it with auto-hidden menu bar).
            // Confirm native full-screen via Accessibility before pulling in
            // off-Space windows; fall back to strict full-display coverage only
            // when Accessibility metadata is unavailable.
            if let confirmedFullScreen = isFullScreenWindowProvider(window) {
                if confirmedFullScreen {
                    return true
                }
            } else if WindowFilter.coversEntireDisplay(window, displayBounds: displayBounds) {
                return true
            }
        }
        return false
    }

    private func discoverOffSpaceCandidates(
        from snapshots: [WindowSnapshot],
        ownPID: pid_t,
        displayBounds: [CGRect],
        excluding visibleIDs: Set<String>,
        badges: [String: String],
        ignoredBundleIdentifiers: Set<String>
    ) -> [AppCandidate] {
        var grouped: [String: AppCandidate] = [:]
        var resolvedOwners: Set<pid_t> = []

        for window in snapshots {
            guard WindowFilter.qualifies(
                window,
                ownPID: ownPID,
                displayBounds: displayBounds,
                ownerIsRegularApplication: true,
                requireOnScreen: false
            ),
            !WindowFilter.isPhantomOffScreenWindow(window, displayBounds: displayBounds) else { continue }
            if resolvedOwners.insert(window.ownerPID).inserted {
                if let candidate = resolveCandidate(window),
                   !visibleIDs.contains(candidate.id),
                   !Self.isCandidateIgnored(candidate, ignoredBundleIdentifiers: ignoredBundleIdentifiers) {
                    if grouped[candidate.id] == nil {
                        grouped[candidate.id] = candidate
                    }
                }
            }
        }

        // Core Graphics off-screen window lists include unshown AppKit helper
        // windows, so off-Space fallback candidates report a single window
        // rather than an inflated window-count badge.
        return grouped.values.map { candidate in
            let badge = Self.badge(for: candidate, in: badges)
            return AppCandidate(
                id: candidate.id,
                bundleIdentifier: candidate.bundleIdentifier,
                pid: candidate.pid,
                name: candidate.name,
                icon: candidate.icon,
                frontmostWindowRank: candidate.frontmostWindowRank,
                windowCount: 1,
                badgeLabel: badge ?? candidate.badgeLabel,
                isMinimizedOrHidden: false
            )
        }.sorted(by: compareCandidates)
    }

    private static func defaultStandardWindowCount(for pid: pid_t) -> Int? {
        guard AXIsProcessTrusted() else { return nil }
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.05)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let axWindows = windowsRef as? [AXUIElement] else {
            return nil
        }

        var count = 0
        for element in axWindows {
            // Only count standard windows; exclude dialogs, modals, sheets,
            // floating palettes, and popups.
            var subroleRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef) == .success,
                  let subrole = subroleRef as? String,
                  subrole == (kAXStandardWindowSubrole as String) else {
                continue
            }

            var modalRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXModalAttribute as CFString, &modalRef) == .success,
               (modalRef as? NSNumber)?.boolValue == true {
                continue
            }

            var minimizedRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXMinimizedAttribute as CFString, &minimizedRef) == .success,
               (minimizedRef as? NSNumber)?.boolValue == true {
                continue
            }

            count += 1
        }
        return count
    }

    private static func defaultIsFullScreenWindow(for window: WindowSnapshot) -> Bool? {
        guard AXIsProcessTrusted() else { return nil }
        let appElement = AXUIElementCreateApplication(window.ownerPID)
        AXUIElementSetMessagingTimeout(appElement, 0.05)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let axWindows = windowsRef as? [AXUIElement],
              !axWindows.isEmpty else {
            return nil
        }

        if let matched = axWindows.first(where: { element in
            guard let frame = axWindowFrame(for: element) else { return false }
            return framesMatch(frame, window.bounds)
        }) {
            var fullScreenRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(matched, "AXFullScreen" as CFString, &fullScreenRef) == .success,
               let isFullScreen = (fullScreenRef as? NSNumber)?.boolValue {
                return isFullScreen
            }
            return false
        }

        for element in axWindows {
            var fullScreenRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, "AXFullScreen" as CFString, &fullScreenRef) == .success,
               (fullScreenRef as? NSNumber)?.boolValue == true {
                return true
            }
        }
        return false
    }

    private static func axWindowFrame(for element: AXUIElement) -> CGRect? {
        var positionRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posValue = positionRef,
              let sizeValue = sizeRef,
              CFGetTypeID(posValue) == AXValueGetTypeID(),
              CFGetTypeID(sizeValue) == AXValueGetTypeID() else {
            return nil
        }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posValue as! AXValue, .cgPoint, &origin),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: origin, size: size)
    }

    private static func framesMatch(_ lhs: CGRect, _ rhs: CGRect, tolerance: CGFloat = 2) -> Bool {
        abs(lhs.minX - rhs.minX) <= tolerance
            && abs(lhs.minY - rhs.minY) <= tolerance
            && abs(lhs.width - rhs.width) <= tolerance
            && abs(lhs.height - rhs.height) <= tolerance
    }

    private static func defaultAllSpaceSnapshots() -> [WindowSnapshot] {
        let options: CGWindowListOption = [.excludeDesktopElements]
        guard let rawWindows = CGWindowListCopyWindowInfo(options, kCGNullWindowID)
                as? [[String: Any]] else {
            return []
        }
        return rawWindows.enumerated().compactMap(Self.parseWindow)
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
