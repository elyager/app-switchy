import AppKit
import CoreGraphics

enum DisplayScope: String, CaseIterable, Identifiable {
    case allVisible
    case switcherDisplay

    var id: String { rawValue }

    var title: String {
        switch self {
        case .allVisible: "All visible displays"
        case .switcherDisplay: "Switcher display only"
        }
    }
}

enum IconSizePreset: String, CaseIterable, Identifiable {
    case small
    case medium
    case large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        }
    }

    var maxIconSize: CGFloat {
        switch self {
        case .small: 76
        case .medium: 120
        case .large: 148
        }
    }
}

enum LabelDisplayMode: String, CaseIterable, Identifiable {
    case automatic
    case always
    case selectedOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .always: "Always show"
        case .selectedOnly: "Selected app only"
        }
    }
}

enum PanelPosition: String, CaseIterable, Identifiable {
    case center
    case nearPointer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .center: "Center of display"
        case .nearPointer: "Near pointer"
        }
    }
}

enum FallbackShortcut: String, CaseIterable, Identifiable {
    case commandTab
    case controlTab
    case controlSpace

    var id: String { rawValue }

    var title: String {
        switch self {
        case .commandTab: "Command-Tab"
        case .controlTab: "Control-Tab"
        case .controlSpace: "Control-Space"
        }
    }

    var symbol: String {
        switch self {
        case .commandTab: "⌘⇥"
        case .controlTab: "⌃⇥"
        case .controlSpace: "⌃Space"
        }
    }

    var keyCode: CGKeyCode {
        switch self {
        case .commandTab, .controlTab: 48
        case .controlSpace: 49
        }
    }

    var eventFlags: CGEventFlags {
        switch self {
        case .commandTab: .maskCommand
        case .controlTab, .controlSpace: .maskControl
        }
    }
}

struct WindowSnapshot: Equatable {
    let ownerPID: pid_t
    let ownerName: String?
    let layer: Int
    let alpha: Double
    let bounds: CGRect
    let isOnScreen: Bool
    let rank: Int
}

struct AppCandidate: Identifiable {
    let id: String
    let bundleIdentifier: String?
    let pid: pid_t
    let name: String
    let icon: NSImage
    let frontmostWindowRank: Int
    let windowCount: Int
    let badgeLabel: String?
    let isMinimizedOrHidden: Bool

    init(
        id: String,
        bundleIdentifier: String?,
        pid: pid_t,
        name: String,
        icon: NSImage,
        frontmostWindowRank: Int,
        windowCount: Int = 1,
        badgeLabel: String? = nil,
        isMinimizedOrHidden: Bool = false
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.pid = pid
        self.name = name
        self.icon = icon
        self.frontmostWindowRank = frontmostWindowRank
        self.windowCount = windowCount
        self.badgeLabel = badgeLabel
        self.isMinimizedOrHidden = isMinimizedOrHidden
    }
}

struct AppWindowInfo: Identifiable, Equatable {
    let id: String
    let pid: pid_t
    let index: Int
    let title: String
    let isMinimized: Bool
}

enum CycleDirection: Equatable {
    case forward
    case backward
}

enum HoldRepeatTiming {
    static let defaultInitialDelayMs: Double = 160
    static let defaultIntervalMs: Double = 100
    static let initialDelayRange: ClosedRange<Double> = 50...500
    static let intervalRange: ClosedRange<Double> = 30...300

    static let initialDelay = Duration.milliseconds(Int(defaultInitialDelayMs))
    static let interval = Duration.milliseconds(Int(defaultIntervalMs))
}
