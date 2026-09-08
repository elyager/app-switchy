@preconcurrency import ApplicationServices
import Observation
import ServiceManagement

@MainActor
@Observable
final class PermissionService {
    enum KeyboardStatus {
        case ready
        case basic
        case requiresAccessibility
        case unavailable
    }

    @ObservationIgnored private let readAccessibilityTrust: () -> Bool
    @ObservationIgnored private let readLoginItemStatus: () -> SMAppService.Status
    @ObservationIgnored private let registerLoginItem: () throws -> Void
    @ObservationIgnored private let unregisterLoginItem: () throws -> Void
    @ObservationIgnored private let openLoginItemsSettings: () -> Void

    private(set) var accessibilityTrusted = false
    private(set) var eventTapHealthy = false
    private(set) var fallbackRegistered = false
    private(set) var fallbackError: String?
    private(set) var launchAtLoginStatus: SMAppService.Status = .notRegistered
    var lastError: String?

    var keyboardStatus: KeyboardStatus {
        if eventTapHealthy { return .ready }
        if fallbackRegistered { return .basic }
        return accessibilityTrusted ? .unavailable : .requiresAccessibility
    }

    var launchAtLoginEnabled: Bool { launchAtLoginStatus == .enabled }
    var launchAtLoginNeedsApproval: Bool { launchAtLoginStatus == .requiresApproval }
    var launchAtLoginRequested: Bool { launchAtLoginEnabled || launchAtLoginNeedsApproval }

    init(
        readAccessibilityTrust: @escaping () -> Bool = { AXIsProcessTrusted() },
        readLoginItemStatus: @escaping () -> SMAppService.Status = { SMAppService.mainApp.status },
        registerLoginItem: @escaping () throws -> Void = { try SMAppService.mainApp.register() },
        unregisterLoginItem: @escaping () throws -> Void = { try SMAppService.mainApp.unregister() },
        openLoginItemsSettings: @escaping () -> Void = { SMAppService.openSystemSettingsLoginItems() }
    ) {
        self.readAccessibilityTrust = readAccessibilityTrust
        self.readLoginItemStatus = readLoginItemStatus
        self.registerLoginItem = registerLoginItem
        self.unregisterLoginItem = unregisterLoginItem
        self.openLoginItemsSettings = openLoginItemsSettings
        refresh()
    }

    func refresh() {
        accessibilityTrusted = readAccessibilityTrust()
        launchAtLoginStatus = readLoginItemStatus()
    }

    func setEventTapHealthy(_ healthy: Bool) {
        eventTapHealthy = healthy
        refresh()
    }

    func setFallbackStatus(isRegistered: Bool, error: String?) {
        fallbackRegistered = isRegistered
        fallbackError = error
    }

    func openLoginItems() {
        openLoginItemsSettings()
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        scheduleRefresh()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try registerLoginItem()
            } else {
                try unregisterLoginItem()
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        refresh()
    }

    private func scheduleRefresh() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.refresh()
        }
    }
}
