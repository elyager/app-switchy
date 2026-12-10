import AppKit
import ApplicationServices

@MainActor
protocol DockBadgeProviding {
    func badgeLabelsByBundleIDAndName() -> [String: String]
}

/// Reads Dock unread badge labels (e.g., "3", "•") via the existing Accessibility
/// permission without requesting Screen Recording.
@MainActor
final class DockBadgeService: DockBadgeProviding {
    func badgeLabelsByBundleIDAndName() -> [String: String] {
        guard AXIsProcessTrusted() else { return [:] }
        guard let dockApp = NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.apple.dock")
            .first else { return [:] }

        let dockElement = AXUIElementCreateApplication(dockApp.processIdentifier)
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(dockElement, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return [:]
        }

        var badges: [String: String] = [:]
        for child in children {
            var listChildrenRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(child, kAXChildrenAttribute as CFString, &listChildrenRef) == .success,
                  let items = listChildrenRef as? [AXUIElement] else { continue }

            for item in items {
                var statusRef: CFTypeRef?
                guard AXUIElementCopyAttributeValue(item, "AXStatusLabel" as CFString, &statusRef) == .success,
                      let status = statusRef as? String,
                      !status.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    continue
                }

                var titleRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &titleRef) == .success,
                   let title = titleRef as? String, !title.isEmpty {
                    badges[title] = status
                }

                var urlRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(item, kAXURLAttribute as CFString, &urlRef) == .success,
                   let url = urlRef as? URL,
                   let bundle = Bundle(url: url),
                   let bundleID = bundle.bundleIdentifier {
                    badges[bundleID] = status
                }
            }
        }
        return badges
    }
}
