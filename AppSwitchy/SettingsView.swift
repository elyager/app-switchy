import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct IgnoredAppDisplayInfo: Identifiable, Hashable {
    let id: String
    let name: String
    let icon: NSImage?
}

@MainActor
@Observable
final class SettingsViewModel {
    let preferences: AppPreferences
    let permissions: PermissionService
    let updates: UpdateService
    var retryEventTap: () -> Void = {}
    var showOnboarding: () -> Void = {}
    var isVisible = false
    @ObservationIgnored private let runningApplicationsProvider: @MainActor () -> [IgnoredAppDisplayInfo]
    @ObservationIgnored private let resolveApplicationInfo: @MainActor (String) -> IgnoredAppDisplayInfo

    init(
        preferences: AppPreferences,
        permissions: PermissionService,
        updates: UpdateService = UpdateService(),
        runningApplicationsProvider: @escaping @MainActor () -> [IgnoredAppDisplayInfo] = SettingsViewModel.defaultRunningApplications,
        resolveApplicationInfo: @escaping @MainActor (String) -> IgnoredAppDisplayInfo = SettingsViewModel.defaultApplicationInfo
    ) {
        self.preferences = preferences
        self.permissions = permissions
        self.updates = updates
        self.runningApplicationsProvider = runningApplicationsProvider
        self.resolveApplicationInfo = resolveApplicationInfo
    }

    var availableRunningAppsToIgnore: [IgnoredAppDisplayInfo] {
        let ignored = preferences.ignoredBundleIdentifiers
        return runningApplicationsProvider()
            .filter { !ignored.contains($0.id) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var ignoredAppItems: [IgnoredAppDisplayInfo] {
        preferences.sortedIgnoredBundleIdentifiers.map(resolveApplicationInfo)
    }

    func chooseApplicationFromDisk() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.prompt = "Exclude"

        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let bundleIdentifier = Bundle(url: url)?.bundleIdentifier {
                preferences.addIgnoredBundleIdentifier(bundleIdentifier)
            }
        }
    }

    private static func defaultRunningApplications() -> [IgnoredAppDisplayInfo] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownBundleID = Bundle.main.bundleIdentifier
        var seen = Set<String>()
        var items: [IgnoredAppDisplayInfo] = []

        for app in NSWorkspace.shared.runningApplications {
            guard app.processIdentifier != ownPID,
                  !app.isTerminated,
                  app.activationPolicy == .regular,
                  let bundleID = app.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !bundleID.isEmpty,
                  bundleID != ownBundleID,
                  seen.insert(bundleID).inserted else {
                continue
            }
            let icon = app.bundleURL.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? app.icon
            items.append(
                IgnoredAppDisplayInfo(
                    id: bundleID,
                    name: app.localizedName ?? bundleID,
                    icon: icon
                )
            )
        }
        return items
    }

    private static func defaultApplicationInfo(for bundleIdentifier: String) -> IgnoredAppDisplayInfo {
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            let bundle = Bundle(url: appURL)
            let displayName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (bundle?.object(forInfoDictionaryKey: kCFBundleNameKey as String) as? String)
                ?? appURL.deletingPathExtension().lastPathComponent
            let icon = NSWorkspace.shared.icon(forFile: appURL.path)
            return IgnoredAppDisplayInfo(id: bundleIdentifier, name: displayName, icon: icon)
        }
        if let runningApp = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleIdentifier }) {
            return IgnoredAppDisplayInfo(
                id: bundleIdentifier,
                name: runningApp.localizedName ?? bundleIdentifier,
                icon: runningApp.icon
            )
        }
        return IgnoredAppDisplayInfo(
            id: bundleIdentifier,
            name: bundleIdentifier,
            icon: NSImage(systemSymbolName: "app", accessibilityDescription: "Application")
        )
    }

    var keyboardStatusTitle: String {
        switch permissions.keyboardStatus {
        case .ready: "Ready"
        case .basic: "Basic shortcut available"
        case .requiresAccessibility: "Accessibility access required"
        case .unavailable: "Keyboard shortcut unavailable"
        }
    }

    var shortcutInstructions: String {
        let shortcut = preferences.fallbackShortcut.title
        if permissions.eventTapHealthy {
            return "\(shortcut) opens App Switchy. Add Shift to move backward, type to filter, or press ↓ for windows. Option-Tab opens the macOS switcher."
        }
        if permissions.fallbackRegistered {
            let recovery = permissions.accessibilityTrusted ? "Retry to restore" : "Enable Accessibility for"
            return "\(shortcut) opens App Switchy in basic mode. \(recovery) full keyboard switching and Option-Tab access to the macOS switcher."
        }
        return permissions.accessibilityTrusted
            ? "Retry keyboard switching or choose another shortcut if it is already in use."
            : "Enable Accessibility to start full keyboard switching."
    }
}

struct SettingsView: View {
    @Bindable var model: SettingsViewModel
    @State private var manualBundleIdentifier = ""

    var body: some View {
        TabView {
            generalTab
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }

            appearanceTab
                .tabItem {
                    Label("Appearance", systemImage: "paintbrush")
                }

            ignoredTab
                .tabItem {
                    Label("Ignored", systemImage: "eye.slash")
                }

            updatesTab
                .tabItem {
                    Label("Updates", systemImage: "arrow.down.circle")
                }
        }
        .frame(width: 520, height: 540)
        .onAppear {
            model.isVisible = true
            model.permissions.refresh()
        }
        .onDisappear {
            model.isVisible = false
        }
        .onChange(of: model.permissions.accessibilityTrusted) { wasTrusted, isTrusted in
            if !wasTrusted, isTrusted {
                model.retryEventTap()
            }
        }
        .task(id: shouldPollPermissions) {
            guard shouldPollPermissions else { return }
            while !Task.isCancelled, shouldPollPermissions {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, shouldPollPermissions else { return }
                model.permissions.refresh()
            }
        }
    }

    private var generalTab: some View {
        @Bindable var preferences = model.preferences

        return Form {
            Section("Keyboard switching") {
                HStack {
                    Circle()
                        .fill(model.permissions.eventTapHealthy ? Color.green : Color.orange)
                        .frame(width: 9, height: 9)
                        .accessibilityHidden(true)
                    Text(model.keyboardStatusTitle)
                    Spacer()
                    if !model.permissions.accessibilityTrusted {
                        Button("Enable Accessibility", action: model.permissions.requestAccessibility)
                    } else if !model.permissions.eventTapHealthy {
                        Button("Retry", action: model.retryEventTap)
                    }
                }

                LabeledContent("Accessibility", value: model.permissions.accessibilityTrusted ? "Allowed" : "Not allowed")

                Picker("Shortcut", selection: $preferences.fallbackShortcut) {
                    ForEach(FallbackShortcut.allCases) { shortcut in
                        Text(shortcut.title).tag(shortcut)
                    }
                }

                Text(model.shortcutInstructions)
                    .foregroundStyle(.secondary)

                if let error = model.permissions.fallbackError, !model.permissions.eventTapHealthy {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            }

            Section("Behavior") {
                Picker("Window scope", selection: $preferences.displayScope) {
                    ForEach(DisplayScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }

                Toggle("Include minimized & hidden apps (dimmed)", isOn: $preferences.includeMinimizedAndHidden)

                Toggle("Window-title submenu on ↓", isOn: $preferences.enableWindowSubmenu)

                Toggle(
                    "Launch at login",
                    isOn: Binding(
                        get: { model.permissions.launchAtLoginRequested },
                        set: { model.permissions.setLaunchAtLogin($0) }
                    )
                )

                if model.permissions.launchAtLoginNeedsApproval {
                    Text("Launch at login is waiting for approval in System Settings.")
                        .foregroundStyle(.secondary)
                    Button("Open Login Items", action: model.permissions.openLoginItems)
                } else if model.permissions.launchAtLoginStatus == .notFound {
                    Text("The login item could not be found. Run the installed copy of App Switchy and try again.")
                        .foregroundStyle(.secondary)
                }
            }

            Section("Hold-to-repeat timing") {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Initial delay")
                        Spacer()
                        Text("\(Int(preferences.holdRepeatInitialDelayMs.rounded())) ms")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: $preferences.holdRepeatInitialDelayMs,
                        in: HoldRepeatTiming.initialDelayRange,
                        step: 10
                    )
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Repeat interval")
                        Spacer()
                        Text("\(Int(preferences.holdRepeatIntervalMs.rounded())) ms")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: $preferences.holdRepeatIntervalMs,
                        in: HoldRepeatTiming.intervalRange,
                        step: 5
                    )
                }

                HStack {
                    Button("Show Welcome Guide") {
                        model.showOnboarding()
                    }
                    Spacer()
                    Button("Reset Defaults") {
                        preferences.resetHoldRepeatTiming()
                    }
                    .disabled(
                        preferences.holdRepeatInitialDelayMs == HoldRepeatTiming.defaultInitialDelayMs
                            && preferences.holdRepeatIntervalMs == HoldRepeatTiming.defaultIntervalMs
                    )
                }
            }

            if let error = model.permissions.lastError {
                Section {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var appearanceTab: some View {
        @Bindable var preferences = model.preferences

        return Form {
            Section("Switcher layout") {
                Picker("Icon size", selection: $preferences.iconSizePreset) {
                    ForEach(IconSizePreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .pickerStyle(.segmented)

                Picker("App labels", selection: $preferences.labelDisplayMode) {
                    ForEach(LabelDisplayMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                Picker("Panel position", selection: $preferences.panelPosition) {
                    ForEach(PanelPosition.allCases) { position in
                        Text(position.title).tag(position)
                    }
                }
            }

            Section("Badges") {
                Toggle("Show multi-window count badges", isOn: $preferences.showWindowCountBadges)
                Toggle("Show Dock notification badges", isOn: $preferences.showNotificationBadges)
                Text("Notification badges and window submenus use your existing Accessibility permission — Screen Recording is never required.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var ignoredTab: some View {
        let runningApps = model.availableRunningAppsToIgnore
        let ignoredApps = model.ignoredAppItems

        return Form {
            Section("Add ignored application") {
                HStack(spacing: 8) {
                    Menu {
                        if runningApps.isEmpty {
                            Text("No other running applications")
                        } else {
                            ForEach(runningApps) { app in
                                Button(app.name) {
                                    model.preferences.addIgnoredBundleIdentifier(app.id)
                                }
                            }
                        }
                    } label: {
                        Label("Add Running App…", systemImage: "macwindow.badge.plus")
                    }

                    Button("Choose App…") {
                        model.chooseApplicationFromDisk()
                    }
                }

                HStack(spacing: 8) {
                    TextField("Bundle identifier (e.g. com.example.Overlay)", text: $manualBundleIdentifier)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addManualBundleIdentifier)
                    Button("Add", action: addManualBundleIdentifier)
                        .disabled(manualBundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Text("Excluded apps are omitted from the switcher strip while keeping MRU history intact.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Excluded applications (\(ignoredApps.count))") {
                if ignoredApps.isEmpty {
                    Text("No ignored applications yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(ignoredApps) { app in
                        HStack(spacing: 10) {
                            if let icon = app.icon {
                                Image(nsImage: icon)
                                    .resizable()
                                    .frame(width: 24, height: 24)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(app.name)
                                    .font(.body)
                                if app.name != app.id {
                                    Text(app.id)
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button(role: .destructive) {
                                model.preferences.removeIgnoredBundleIdentifier(app.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(app.name)")
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func addManualBundleIdentifier() {
        if model.preferences.addIgnoredBundleIdentifier(manualBundleIdentifier) {
            manualBundleIdentifier = ""
        }
    }

    private var updatesTab: some View {
        @Bindable var preferences = model.preferences

        return Form {
            Section("Software updates") {
                LabeledContent("Current version", value: model.updates.currentVersionString)

                Toggle("Automatically check for updates", isOn: $preferences.automaticallyCheckForUpdates)

                HStack {
                    updateStatusView
                    Spacer()
                    Button("Check Now") {
                        Task {
                            await model.updates.checkForUpdates(userInitiated: true)
                        }
                    }
                    .disabled(model.updates.state == .checking)
                }
            }

            Section("Homebrew") {
                Text("Install or upgrade App Switchy via Homebrew Cask:")
                    .foregroundStyle(.secondary)
                Text("brew install --cask elyager/tap/app-switchy")
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var updateStatusView: some View {
        switch model.updates.state {
        case .idle:
            if let lastChecked = model.updates.lastCheckedAt {
                Text("Last checked \(lastChecked.formatted(date: .abbreviated, time: .shortened))")
                    .foregroundStyle(.secondary)
            } else {
                Text("Not checked yet")
                    .foregroundStyle(.secondary)
            }
        case .checking:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("Checking for updates…")
                    .foregroundStyle(.secondary)
            }
        case .upToDate(let version):
            Label("App Switchy \(version) is up to date", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .available(let update):
            VStack(alignment: .leading, spacing: 4) {
                Label("Version \(update.version) is available", systemImage: "arrow.down.circle.fill")
                    .foregroundStyle(.blue)
                HStack(spacing: 8) {
                    Button("Download") {
                        model.updates.openDownload(for: update)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    if update.releaseNotesURL != nil {
                        Button("Release Notes") {
                            model.updates.openReleaseNotes(for: update)
                        }
                        .controlSize(.small)
                    }
                }
            }
        case .failed(let message):
            Text(message)
                .font(.caption)
                .foregroundStyle(.red)
        }
    }

    private var shouldPollPermissions: Bool {
        model.isVisible && (!model.permissions.accessibilityTrusted || model.permissions.launchAtLoginNeedsApproval)
    }
}
