import SwiftUI

struct OnboardingView: View {
    @Bindable var permissions: PermissionService
    let shortcutTitle: String
    let onRetryEventTap: () -> Void
    let onComplete: () -> Void

    @State private var step = 0

    var body: some View {
        VStack(spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 28)
                .padding(.top, 28)
                .padding(.bottom, 20)

            Divider()

            HStack {
                HStack(spacing: 6) {
                    ForEach(0..<2, id: \.self) { index in
                        Circle()
                            .fill(index == step ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: 7, height: 7)
                    }
                }
                Spacer()

                if step == 0 {
                    Button("Skip") {
                        onComplete()
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)

                    Button("Continue") {
                        withAnimation(.snappy(duration: 0.2)) {
                            step = 1
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("Back") {
                        withAnimation(.snappy(duration: 0.2)) {
                            step = 0
                        }
                    }

                    if permissions.eventTapHealthy {
                        Button("Start Using App Switchy") {
                            onComplete()
                        }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                    } else {
                        Button("Continue in Basic Mode") {
                            onComplete()
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
        }
        .frame(width: 500, height: 420)
        .onAppear {
            permissions.refresh()
        }
        .onChange(of: permissions.accessibilityTrusted) { wasTrusted, isTrusted in
            if !wasTrusted, isTrusted {
                onRetryEventTap()
            }
        }
        .task(id: shouldPollPermissions) {
            guard shouldPollPermissions else { return }
            while !Task.isCancelled, shouldPollPermissions {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, shouldPollPermissions else { return }
                permissions.refresh()
            }
        }
    }

    private var shouldPollPermissions: Bool {
        step == 1 && !permissions.eventTapHealthy
    }

    @ViewBuilder
    private var content: some View {
        if step == 0 {
            welcomeStep
        } else {
            permissionStep
        }
    }

    private var welcomeStep: some View {
        VStack(spacing: 16) {
            Image(systemName: "rectangle.2.swap")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.accentColor.opacity(0.12))
                )

            VStack(spacing: 6) {
                Text("Welcome to App Switchy")
                    .font(.title2.bold())
                Text("A fast, Space-aware \(shortcutTitle) switcher built natively for macOS.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            VStack(alignment: .leading, spacing: 10) {
                featureRow(
                    icon: "lock.shield.fill",
                    tint: .green,
                    title: "No Screen Recording Required",
                    detail: "Only Accessibility is needed. App Switchy never captures your screen or records your keystrokes."
                )
                featureRow(
                    icon: "macwindow.on.rectangle",
                    tint: .blue,
                    title: "Current Space Only + ⌥-Tab Passthrough",
                    detail: "See only apps on your active Space, while Option-Tab keeps the native macOS switcher one key away."
                )
                featureRow(
                    icon: "command",
                    tint: .purple,
                    title: "Type-to-Filter & Window Submenu",
                    detail: "Type to filter apps in place, or press ↓ on an app to pick an individual window."
                )
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.quaternary.opacity(0.5))
            )
        }
    }

    private var permissionStep: some View {
        VStack(spacing: 18) {
            Image(systemName: permissions.eventTapHealthy ? "checkmark.circle.fill" : "hand.raised.circle.fill")
                .font(.system(size: 42))
                .foregroundStyle(permissions.eventTapHealthy ? Color.green : Color.accentColor)

            VStack(spacing: 6) {
                Text(permissions.eventTapHealthy ? "You're All Set!" : "Enable Accessibility Access")
                    .font(.title2.bold())

                Text(
                    permissions.eventTapHealthy
                        ? "Full keyboard switching is active. Try pressing \(shortcutTitle) now to switch between apps on this Space."
                        : "Grant Accessibility permission so App Switchy can intercept \(shortcutTitle) and remap Option-Tab to the native switcher."
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            }

            HStack(spacing: 10) {
                Image(systemName: "eye.slash.fill")
                    .foregroundStyle(.green)
                Text("Screen Recording and Input Monitoring are never requested.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.green.opacity(0.12))
            )

            if !permissions.accessibilityTrusted {
                Button("Open Accessibility Settings") {
                    permissions.requestAccessibility()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else if !permissions.eventTapHealthy {
                Button("Retry Keyboard Interception") {
                    onRetryEventTap()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
    }

    private func featureRow(icon: String, tint: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 22)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
