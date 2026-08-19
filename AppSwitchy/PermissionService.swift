@preconcurrency import ApplicationServices
import Observation
import ServiceManagement

@MainActor
@Observable
final class PermissionService {
    private(set) var accessibilityTrusted = false
    private(set) var eventTapHealthy = false
    private(set) var launchAtLoginEnabled = false
    var lastError: String?

    init() {
        refresh()
    }

    func refresh() {
        accessibilityTrusted = AXIsProcessTrusted()
        launchAtLoginEnabled = SMAppService.mainApp.status == .enabled
    }

    func setEventTapHealthy(_ healthy: Bool) {
        eventTapHealthy = healthy
        refresh()
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        scheduleRefresh()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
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
