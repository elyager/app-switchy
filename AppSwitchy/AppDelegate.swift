import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let preferences: AppPreferences
    private let isTestHost: Bool
    let permissions = PermissionService()
    let updates = UpdateService()

    lazy var settingsModel = SettingsViewModel(preferences: preferences, permissions: permissions, updates: updates)

    private lazy var recentStore = RecentApplicationStore()
    private let dockBadgeService = DockBadgeService()
    private let windowMenuService = WindowMenuService()
    private lazy var discoveryService = WindowDiscoveryService(
        recentStore: recentStore,
        badgeProvider: dockBadgeService
    )
    private let activationService = ActivationService()
    private lazy var panelController = SwitcherPanelController(preferences: preferences)
    private lazy var eventTapService = EventTapService(repeatTiming: { [weak self] in
        self?.preferences.holdRepeatTiming ?? (HoldRepeatTiming.initialDelay, HoldRepeatTiming.interval)
    })
    private lazy var globalHotKeyService = GlobalHotKeyService(repeatTiming: { [weak self] in
        self?.preferences.holdRepeatTiming ?? (HoldRepeatTiming.initialDelay, HoldRepeatTiming.interval)
    })

    private lazy var coordinator = SwitcherCoordinator(
        discovery: discoveryService,
        activation: activationService,
        presentation: panelController,
        windowListing: windowMenuService,
        windowRaising: windowMenuService,
        currentApplicationID: {
            NSWorkspace.shared.frontmostApplication.map { RecentApplicationStore.identity(for: $0) }
        },
        cancelInput: { [weak self] in
            self?.eventTapService.cancelActiveGesture()
            self?.globalHotKeyService.cancelActiveGesture()
        },
        activationFailed: { NSSound.beep() }
    )

    private(set) var servicesStarted = false
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var terminationObserver: NSObjectProtocol?

    override init() {
        isTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
        let defaults = isTestHost
            ? UserDefaults(suiteName: "AppSwitchyTests.Host.\(UUID().uuidString)")!
            : .standard
        preferences = AppPreferences(defaults: defaults)
        super.init()
        preferences.onChange = { [weak self] in
            self?.preferencesDidChange()
        }
        settingsModel.retryEventTap = { [weak self] in
            self?.retryKeyboardServices()
        }
        settingsModel.showOnboarding = { [weak self] in
            self?.openOnboarding()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Unit tests load this executable. Do not observe/persist desktop activity,
        // register global shortcuts, or present windows inside the test host.
        guard !isTestHost else { return }
        servicesStarted = true
        NSApp.setActivationPolicy(.accessory)
        configureStatusItem()
        panelController.setInteractionHandlers(
            onHover: { [weak self] candidateID in
                self?.coordinator.select(candidateID)
            },
            onActivate: { [weak self] candidateID in
                self?.coordinator.activate(candidateID)
            },
            onActivateWindow: { [weak self] windowID in
                self?.coordinator.activateWindow(windowID)
            },
            onCancel: { [weak self] in
                self?.coordinator.cancel()
            }
        )

        recentStore.start()
        eventTapService.delegate = self
        eventTapService.fallbackShortcut = preferences.fallbackShortcut
        globalHotKeyService.delegate = self
        eventTapService.start()
        observeApplicationTermination()

        if !preferences.hasCompletedOnboarding {
            openOnboarding()
        } else if !eventTapService.isHealthy {
            openSettings()
        }

        if preferences.automaticallyCheckForUpdates {
            Task { [weak self] in
                await self?.updates.checkForUpdates(userInitiated: false)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard servicesStarted else { return }
        servicesStarted = false
        coordinator.cancel()
        eventTapService.stop()
        globalHotKeyService.unregister()
        recentStore.stop()
        if let terminationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(terminationObserver)
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard servicesStarted else { return }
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
        menu.addItem(withTitle: "Welcome Guide…", action: #selector(openOnboardingAction), keyEquivalent: "")
        menu.addItem(withTitle: "Check for Updates…", action: #selector(checkForUpdatesAction), keyEquivalent: "")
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
                self?.coordinator.applicationTerminated(application.processIdentifier)
            }
        }
    }

    private func preferencesDidChange() {
        guard servicesStarted else { return }
        coordinator.cancel()
        eventTapService.fallbackShortcut = preferences.fallbackShortcut
        if !eventTapService.isHealthy {
            registerFallback()
        }
    }

    private func registerFallback() {
        let error = globalHotKeyService.register(preferences.fallbackShortcut)
        permissions.setFallbackStatus(isRegistered: error == nil, error: error)
    }

    private func retryKeyboardServices() {
        guard servicesStarted else { return }
        coordinator.cancel()
        eventTapService.start()
    }

    private func screenContainingPointer() -> NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private func openSettings() {
        if settingsWindow == nil {
            let controller = NSHostingController(rootView: SettingsView(model: settingsModel))
            let window = NSWindow(contentViewController: controller)
            window.title = "App Switchy Settings"
            window.delegate = self
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        settingsModel.isVisible = true
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func openOnboarding() {
        if onboardingWindow == nil {
            let rootView = OnboardingView(
                permissions: permissions,
                shortcutTitle: preferences.fallbackShortcut.title,
                onRetryEventTap: { [weak self] in
                    self?.retryKeyboardServices()
                },
                onComplete: { [weak self] in
                    self?.preferences.hasCompletedOnboarding = true
                    self?.onboardingWindow?.close()
                }
            )
            let controller = NSHostingController(rootView: rootView)
            let window = NSWindow(contentViewController: controller)
            window.title = "Welcome to App Switchy"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            onboardingWindow = window
        }
        NSApp.activate()
        onboardingWindow?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === settingsWindow {
            settingsModel.isVisible = false
        }
    }

    @objc private func openSettingsAction() {
        openSettings()
    }

    @objc private func openOnboardingAction() {
        openOnboarding()
    }

    @objc private func checkForUpdatesAction() {
        openSettings()
        Task { [weak self] in
            await self?.updates.checkForUpdates(userInitiated: true)
        }
    }

    @objc private func retryEventTap() {
        retryKeyboardServices()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

extension AppDelegate: EventTapServiceDelegate {
    func eventTapDidTriggerCycle(_ direction: CycleDirection) {
        coordinator.cycle(
            direction,
            scope: preferences.displayScope,
            screen: screenContainingPointer(),
            includeMinimizedAndHidden: preferences.includeMinimizedAndHidden,
            includeNotificationBadges: preferences.showNotificationBadges,
            ignoredBundleIdentifiers: preferences.ignoredBundleIdentifiers
        )
    }

    func eventTapDidTypeFilterCharacter(_ character: Character) {
        coordinator.appendFilterCharacter(character)
    }

    func eventTapDidBackspaceFilter() {
        coordinator.backspaceFilter()
    }

    func eventTapDidNavigateSubmenu(_ direction: CycleDirection) {
        coordinator.navigateSubmenu(direction, enabled: preferences.enableWindowSubmenu)
    }

    func eventTapDidRequestCommit() {
        coordinator.commit()
    }

    func eventTapDidRequestCancel() {
        coordinator.cancel()
    }

    func eventTapHealthDidChange(_ healthy: Bool) {
        guard servicesStarted else { return }
        coordinator.cancel()
        permissions.setEventTapHealthy(healthy)
        if healthy {
            globalHotKeyService.unregister()
            permissions.setFallbackStatus(isRegistered: false, error: nil)
        } else {
            registerFallback()
        }
    }
}

extension AppDelegate: GlobalHotKeyServiceDelegate {
    func globalHotKeyWasPressed(_ direction: CycleDirection) {
        coordinator.cycle(
            direction,
            scope: preferences.displayScope,
            screen: screenContainingPointer(),
            includeMinimizedAndHidden: preferences.includeMinimizedAndHidden,
            includeNotificationBadges: preferences.showNotificationBadges,
            ignoredBundleIdentifiers: preferences.ignoredBundleIdentifiers
        )
    }

    func globalHotKeyWasReleased() {
        coordinator.commit()
    }
}
