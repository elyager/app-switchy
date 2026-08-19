import SwiftUI

@MainActor
@Observable
final class SettingsViewModel {
    let preferences: AppPreferences
    let permissions: PermissionService
    var retryEventTap: () -> Void = {}

    init(preferences: AppPreferences, permissions: PermissionService) {
        self.preferences = preferences
        self.permissions = permissions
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
                    Text(model.permissions.eventTapHealthy ? "Ready" : "Accessibility access required")
                    Spacer()
                    if !model.permissions.accessibilityTrusted {
                        Button("Enable Accessibility", action: model.permissions.requestAccessibility)
                    } else if !model.permissions.eventTapHealthy {
                        Button("Retry", action: model.retryEventTap)
                    }
                }

                if model.permissions.eventTapHealthy {
                    Text("Command-Tab opens App Switchy. Option-Tab opens the macOS switcher.")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Accessibility is the only keyboard permission App Switchy needs. Input Monitoring and Screen Recording are not required.")
                        .foregroundStyle(.secondary)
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
                        get: { model.permissions.launchAtLoginEnabled },
                        set: { model.permissions.setLaunchAtLogin($0) }
                    )
                )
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
        .frame(width: 480, height: 310)
        .onAppear {
            model.permissions.refresh()
        }
        .onChange(of: model.permissions.accessibilityTrusted) { wasTrusted, isTrusted in
            if !wasTrusted, isTrusted {
                model.retryEventTap()
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                model.permissions.refresh()
            }
        }
    }
}
