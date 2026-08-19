import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let preferences = AppPreferences()
    let permissions = PermissionService()

    lazy var settingsModel = SettingsViewModel(preferences: preferences, permissions: permissions)

    private lazy var recentStore = RecentApplicationStore()
    private lazy var discoveryService = WindowDiscoveryService(recentStore: recentStore)
    private let stateMachine = SwitcherStateMachine()
    private let activationService = ActivationService()
    private let panelController = SwitcherPanelController()
    private let eventTapService = EventTapService()
    private let globalHotKeyService = GlobalHotKeyService()

    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var terminationObserver: NSObjectProtocol?

    override init() {
        super.init()
        preferences.onChange = { [weak self] in
            self?.preferencesDidChange()
        }
        settingsModel.retryEventTap = { [weak self] in
            self?.eventTapService.start()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        configureStatusItem()
        panelController.setInteractionHandlers(
            onHover: { [weak self] candidateID in
                self?.hoverCandidate(candidateID)
            },
            onActivate: { [weak self] candidateID in
                self?.activateCandidate(candidateID)
            }
        )

        recentStore.start()
        eventTapService.delegate = self
        eventTapService.fallbackShortcut = preferences.fallbackShortcut
        globalHotKeyService.delegate = self
        eventTapService.start()
        observeApplicationTermination()

        if !eventTapService.isHealthy {
            openSettings()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        eventTapService.stop()
        globalHotKeyService.unregister()
        recentStore.stop()
        if let terminationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(terminationObserver)
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        permissions.refresh()
        if !eventTapService.isHealthy {
            eventTapService.start()
        }
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(
            systemSymbolName: "rectangle.2.swap",
            accessibilityDescription: "App Switchy"
        )

        let menu = NSMenu()
        menu.addItem(withTitle: "App Switchy Settings…", action: #selector(openSettingsAction), keyEquivalent: ",")
        menu.addItem(withTitle: "Retry Keyboard Shortcut", action: #selector(retryEventTap), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit App Switchy", action: #selector(quit), keyEquivalent: "q")
        menu.items.forEach { $0.target = self }
        item.menu = menu
        statusItem = item
    }

    private func observeApplicationTermination() {
        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication else { return }
            MainActor.assumeIsolated {
                self?.applicationTerminated(application.processIdentifier)
            }
        }
    }

    private func triggerCycle(_ direction: CycleDirection) {
        if stateMachine.phase == .tracking {
            stateMachine.cycle(direction)
            panelController.update(
                candidates: stateMachine.candidates,
                selectedIndex: stateMachine.selectedIndex
            )
            return
        }

        guard stateMachine.phase == .idle else { return }
        let screen = screenContainingPointer()
        let candidates = discoveryService.candidates(
            scope: preferences.displayScope,
            switcherScreen: screen
        )
        let currentID = NSWorkspace.shared.frontmostApplication.map(RecentApplicationStore.identity)

        if candidates.count == 1, candidates.first?.id == currentID {
            return
        }

        guard stateMachine.begin(
            candidates: candidates,
            currentApplicationID: currentID,
            direction: direction
        ) else { return }

        panelController.show(
            candidates: stateMachine.candidates,
            selectedIndex: stateMachine.selectedIndex,
            on: screen
        )
    }

    private func commitSelection() {
        let candidate = stateMachine.prepareCommit()
        panelController.hide()
        if let candidate, activationService.activate(candidate) {
            recentStore.record(candidate: candidate)
        }
        stateMachine.reset()
    }

    private func hoverCandidate(_ candidateID: String) {
        stateMachine.select(candidateID: candidateID)
        panelController.update(
            candidates: stateMachine.candidates,
            selectedIndex: stateMachine.selectedIndex
        )
    }

    private func activateCandidate(_ candidateID: String) {
        stateMachine.select(candidateID: candidateID)
        eventTapService.cancelActiveGesture()
        globalHotKeyService.cancelActiveGesture()
        commitSelection()
    }

    private func cancelSelection() {
        stateMachine.cancel()
        panelController.hide()
        stateMachine.reset()
    }

    private func applicationTerminated(_ processIdentifier: pid_t) {
        stateMachine.removeCandidate(processIdentifier: processIdentifier)
        if stateMachine.phase == .cancelled {
            panelController.hide()
            stateMachine.reset()
        } else if stateMachine.phase == .tracking {
            panelController.update(
                candidates: stateMachine.candidates,
                selectedIndex: stateMachine.selectedIndex
            )
        }
    }

    private func preferencesDidChange() {
        eventTapService.fallbackShortcut = preferences.fallbackShortcut
        if !eventTapService.isHealthy {
            globalHotKeyService.register(preferences.fallbackShortcut)
        }
    }

    private func screenContainingPointer() -> NSScreen {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens[0]
    }

    private func openSettings() {
        if settingsWindow == nil {
            let controller = NSHostingController(rootView: SettingsView(model: settingsModel))
            let window = NSWindow(contentViewController: controller)
            window.title = "App Switchy Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func openSettingsAction() {
        openSettings()
    }

    @objc private func retryEventTap() {
        eventTapService.start()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

extension AppDelegate: EventTapServiceDelegate {
    func eventTapDidTriggerCycle(_ direction: CycleDirection) {
        triggerCycle(direction)
    }

    func eventTapDidRequestCommit() {
        commitSelection()
    }

    func eventTapDidRequestCancel() {
        cancelSelection()
    }

    func eventTapHealthDidChange(_ healthy: Bool) {
        permissions.setEventTapHealthy(healthy)
        if healthy {
            globalHotKeyService.unregister()
        } else {
            globalHotKeyService.register(preferences.fallbackShortcut)
        }
    }
}

extension AppDelegate: GlobalHotKeyServiceDelegate {
    func globalHotKeyWasPressed(_ direction: CycleDirection) {
        triggerCycle(direction)
    }

    func globalHotKeyWasReleased() {
        commitSelection()
    }
}
