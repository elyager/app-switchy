import AppKit
import ApplicationServices

@MainActor
protocol AppWindowListing {
    func windows(for candidate: AppCandidate) -> [AppWindowInfo]
}

@MainActor
protocol AppWindowRaising {
    @discardableResult
    func raiseWindow(_ window: AppWindowInfo) -> Bool
}

/// Lists and raises individual application windows using Accessibility (`AXUIElement`)
/// without requiring Screen Recording permission.
@MainActor
final class WindowMenuService: AppWindowListing, AppWindowRaising {
    func windows(for candidate: AppCandidate) -> [AppWindowInfo] {
        guard AXIsProcessTrusted() else { return [] }
        let appElement = AXUIElementCreateApplication(candidate.pid)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let axWindows = windowsRef as? [AXUIElement] else {
            return []
        }

        var result: [AppWindowInfo] = []
        for (index, element) in axWindows.enumerated() {
            var subroleRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef) == .success,
               let subrole = subroleRef as? String,
               subrole != (kAXStandardWindowSubrole as String),
               subrole != (kAXDialogSubrole as String) {
                continue
            }

            var titleRef: CFTypeRef?
            let rawTitle: String? = AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleRef) == .success
                ? (titleRef as? String)
                : nil
            let trimmedTitle = rawTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            var minimizedRef: CFTypeRef?
            let isMinimized = AXUIElementCopyAttributeValue(element, kAXMinimizedAttribute as CFString, &minimizedRef) == .success
                && ((minimizedRef as? NSNumber)?.boolValue ?? false)

            let displayTitle = trimmedTitle.isEmpty ? "\(candidate.name) Window \(result.count + 1)" : trimmedTitle
            result.append(
                AppWindowInfo(
                    id: "\(candidate.pid):\(index)",
                    pid: candidate.pid,
                    index: index,
                    title: displayTitle,
                    isMinimized: isMinimized
                )
            )
        }
        return result
    }

    @discardableResult
    func raiseWindow(_ window: AppWindowInfo) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let appElement = AXUIElementCreateApplication(window.pid)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let axWindows = windowsRef as? [AXUIElement],
              axWindows.indices.contains(window.index) else {
            return false
        }

        let target = axWindows[window.index]
        if window.isMinimized {
            AXUIElementSetAttributeValue(target, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        AXUIElementSetAttributeValue(target, kAXMainAttribute as CFString, kCFBooleanTrue)
        let raised = AXUIElementPerformAction(target, kAXRaiseAction as CFString) == .success
        if let app = NSRunningApplication(processIdentifier: window.pid), !app.isTerminated {
            _ = app.activate()
        }
        return raised
    }
}
