import SwiftUI

@MainActor
@Observable
final class SettingsViewModel {
    let preferences: AppPreferences
    let permissions: PermissionService
    var retryEventTap: () -> Void = {}
    var isVisible = false

    init(preferences: AppPreferences, permissions: PermissionService) {
        self.preferences = preferences
        self.permissions = permissions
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
            return "\(shortcut) opens App Switchy. Add Shift to move backward. Option-Tab opens the macOS switcher."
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

    var body: some View {
        @Bindable var preferences = model.preferences

        Form {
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
        .frame(width: 500, height: 610)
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

    private var shouldPollPermissions: Bool {
        model.isVisible && (!model.permissions.accessibilityTrusted || model.permissions.launchAtLoginNeedsApproval)
    }
}
