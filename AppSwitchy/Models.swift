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
