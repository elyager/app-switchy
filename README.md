# App Switchy

App Switchy is a macOS 15+ menu-bar utility that provides a desktop-aware application switcher. It lists regular applications only when they own a normal window that Core Graphics reports as visible in the current set of Spaces.

## Current behavior

- Command-Tab opens App Switchy, Command-Shift-Tab moves backward, Escape cancels, and releasing the shortcut activates the selection.
- Option-Tab opens the native macOS application switcher, preserving the familiar system behavior on the inverted shortcut.
- Type letters while the switcher is open to filter apps in place (prefix, substring, and fuzzy matching; Backspace edits the query).
- Press `↓` on a highlighted app to open an Accessibility-powered window-title submenu (`↑`/`↓` or click to switch directly to a specific window without Screen Recording).
- Tiles can display multi-window count badges and Dock notification badges (read via Accessibility, zero Screen Recording).
- Settings includes tabbed **General**, **Appearance** (Small/Medium/Large icons, Automatic/Always/Selected-only labels, Center/Near-pointer positioning, badge toggles, and opt-in dimmed minimized/hidden apps), **Ignored** (exclude specific bundle IDs via running-app picker, `.app` chooser, or manual ID without losing MRU history of other apps), and **Updates** (Sparkle-compatible `appcast.xml` update checks + Homebrew Cask info).
- A 2-step first-run onboarding guide highlights the zero-Screen-Recording privacy model and walks through enabling Accessibility.
- The candidate list is captured before the panel appears and stays stable during a switching gesture.
- Candidates are grouped by application and sorted using a persisted most-recently-used history.
- Windows must be on screen, layer zero, nontransparent, at least 100 by 80 points, and owned by a regular GUI application.
- The switcher uses a non-activating AppKit panel with a SwiftUI icon strip that scales down to fit the display. When inline names would fall below 10 points, it replaces them with the selected app's name at an unscaled 13 points below the icons.
- The switcher considers all visible displays by default and appears on the display containing the pointer.
- Command-Tab is the default shortcut. Holding both keys continuously cycles through apps; releasing only one key stops on the current selection, and releasing both activates it. Settings includes a shortcut picker for Command-Tab, Control-Tab, or Control-Space, with instructions that reflect the chosen shortcut.
- Moving the pointer over an icon selects it, and clicking the icon immediately activates that application.
- When keyboard interception is unavailable and the configured global shortcut registers successfully, basic mode keeps cycling while both keys are held and activates the selection after release. Settings distinguishes full operation, basic mode, missing Accessibility permission, and unavailable shortcuts, including registration errors.
- Launch-at-login settings preserve the requested state while approval is pending and offer a button to open Login Items in System Settings.

Minimized, hidden, and off-Space windows are intentionally excluded. Apps assigned to every desktop can appear on every Space.

## Build and run

Open `AppSwitchy.xcodeproj` in Xcode 26 or later, select the `AppSwitchy` scheme, choose a development team if signing is desired, and run the app. The project uses Swift 6, has a macOS 15 deployment target, enables the hardened runtime, and disables App Sandbox because it installs a session event tap. The macOS 26 SDK compiles the availability-guarded glass view; older macOS versions use the fallback appearance.

To build a local Release copy, sign it with Developer ID, hardened runtime, and a secure timestamp, back up the currently installed app, replace it in `/Applications`, and launch the new version:

```sh
./install.sh
```

Every replaced version is preserved in `~/Library/Application Support/App Switchy/Backups/`. If installation fails after replacement starts, the script automatically restores the previous copy.

The installer verifies the signature and hardened-runtime flag before replacement and again after installation. It uses `Developer ID Application: ERIK ELYAGER (5B5828RKLU)` by default; set `APP_SWITCHY_SIGNING_IDENTITY` to use another Developer ID Application identity. Secure timestamping needs network access. The local installer does not notarize; use the distribution workflow below for an app you intend to share.

Keep the signing identity and bundle identifier stable across local rebuilds to preserve the app's designated requirement and its association with Accessibility permission.

For a local unsigned compiler check:

```sh
xcodebuild \
  -project AppSwitchy.xcodeproj \
  -scheme AppSwitchy \
  -configuration Debug \
  -derivedDataPath /tmp/app-switchy-derived \
  -jobs 1 \
  CODE_SIGNING_ALLOWED=NO \
  build
```

## Permissions

The settings window opens when shortcut interception is unavailable. Enable **Accessibility**, then return to App Switchy; it retries automatically. Accessibility is the only keyboard permission required. Input Monitoring and Screen Recording are not requested. Event-tap health is the final source of truth because macOS can report privacy permission while still refusing tap creation for a changed or unsigned build.

Screen Recording is not requested because v1 does not capture window previews.

## Tests

```sh
xcodebuild test \
  -project AppSwitchy.xcodeproj \
  -scheme AppSwitchy \
  -configuration Debug \
  -derivedDataPath /tmp/app-switchy-derived \
  -jobs 1 \
  CODE_SIGNING_ALLOWED=NO \
  -destination 'platform=macOS'
```

The regression suite covers window filtering and grouping, resolving each eligible window owner once, MRU ordering, stable gesture snapshots, activation failures, cancellation and late events, app termination, native shortcut remapping, both key-release orders, repeat timing, event-delivery order, crowded labels, shortcut migration, permission states, and pending login approval.

The Xcode test host uses a separate randomly named `UserDefaults` suite and skips startup services, so tests do not alter normal shortcut preferences, register global shortcuts, open Settings, or record desktop application history. App/permission dependencies used by individual tests are injected or isolated; these checks do not change macOS privacy grants or login-item registration.

Run the signing-validation fixtures independently:

```sh
./scripts/test-signing.sh
```

These fixtures replace `codesign` with a process-local stub and check acceptance and rejection of signatures, authority, runtime flags, and timestamps. They never sign, install, or upload an app. CI runs them before the Swift tests.

GitHub Actions runs these tests on macOS 15 with Xcode 26.3 and retains the `.xcresult` bundle and build log for 14 days. The workflow selects Xcode explicitly because the [macOS 15 runner](https://github.com/actions/runner-images/blob/main/images/macos/macos-15-Readme.md) also includes older Xcode versions. A passing unit suite does not establish that native Spaces, accessibility, pointer interaction, or keyboard interception work correctly; use the live checklist below.

## Live verification

Run this checklist against the newly built app, recording the macOS version, display arrangement, chosen shortcut, and observed result. Do not mark a behavior verified from unit tests alone.

- **Keyboard and recovery:** Try forward/reverse cycling, holding both keys, each key-release order, Escape, pointer selection, and click activation. Verify Option-Tab still opens the native switcher. Repeat with each configured shortcut, then test recovery after Accessibility permission changes or keyboard interception becomes unavailable.
- **Spaces:** Put normal windows on two Spaces and confirm only apps with visible windows on the current Space appear. Include minimized and hidden windows, an app assigned to all desktops, and a fullscreen Space.
- **Multiple displays:** Test both scope settings with displays arranged side by side and vertically. Move the pointer between displays before opening the panel; disconnect a secondary display while the panel is open.
- **Crowding and accessibility:** Open enough eligible apps to exceed the panel width on a small display. Ensure every candidate remains reachable and the selection is visible. Check long names, VoiceOver announcements, keyboard-only use, Increase Contrast, and Reduce Motion.
- **Lifecycle:** Close or quit the selected app during switching, retry interception after a failure, and verify launch-at-login behavior including the state that requires approval in System Settings.

## Measuring switching performance

Open Instruments with a Points of Interest recording and filter to subsystem `com.elyager.AppSwitchy`, category `Switching`. `OpenSwitcher` measures discovery through showing the panel; nested `DiscoverWindows` measures window enumeration and grouping. Record repeated gestures under the same window count, display arrangement, and Spaces configuration. Compare the median and slowest samples, and retain the trace with the build revision. The interval ends after requesting the panel be shown; it does not measure the first rendered frame.

Read diagnostic messages while reproducing a problem:

```sh
log stream --level debug --predicate 'subsystem == "com.elyager.AppSwitchy"'
```

A command-line benchmark of `DiscoverWindows` can establish enumeration cost, but it does not verify perceived opening speed. Verify the actual gesture in the live UI before claiming that switching is faster.

## Direct distribution

The release script requires Xcode, a Developer ID Application certificate with its private key, network access, and existing `asc` or `notarytool` credentials. By default it checks the named `notarytool` profile first, then uses the active `asc` credentials if available. An existing working `asc` profile does not require creating `APP_SWITCHY_NOTARY`. To use the `notarytool` route, configure its Keychain profile interactively once; credentials are not stored in this repository:

```sh
xcrun notarytool store-credentials APP_SWITCHY_NOTARY
```

Create a verified release:

```sh
./scripts/release.sh
```

The script validates the selected credentials with Apple, runs the unit tests, builds both `arm64` and `x86_64`, and signs with hardened runtime and a secure timestamp. It notarizes and staples the app, packages it with an Applications shortcut, then signs, notarizes, and staples the DMG. It verifies the DMG checksum, Gatekeeper acceptance, and the signature, ticket, and architectures of the app mounted read-only from the final package.

Only after every check succeeds does it atomically replace `dist/App-Switchy-<version>.dmg` and emit a matching `dist/App-Switchy-<version>.dmg.sha256` sidecar. A failed or rejected notarization leaves the existing DMG untouched. Test results, build logs, notarization responses, and the final SHA-256 are retained in an ignored `dist/release-report.*` directory. Temporary build and packaging files are removed after the run.

### Publishing `v1.0.0`, Sparkle appcast & Homebrew Cask

1. Cut the signed, notarized universal DMG locally:
   ```sh
   ./scripts/release.sh
   ```
2. Update `docs/appcast.xml` (adds RFC-2822 `<pubDate>` and byte `length`) and `Casks/app-switchy.rb` (replaces `:no_check` with the real notarized DMG SHA-256):
   ```sh
   ./scripts/update-release-metadata.sh \
     --version 1.0.0 \
     --build 1 \
     --dmg dist/App-Switchy-1.0.0.dmg
   ```
3. Enable **Settings → Pages → Build and deployment → Deploy from a branch** (`main` / `/docs`) so GitHub Pages serves `docs/appcast.xml` at `https://elyager.github.io/app-switchy/appcast.xml`. Verify release scripts locally with `./scripts/test-release-metadata.sh` (a maintainer with `workflow` scope can also wire it into `.github/workflows/test.yml`). Commit the updated `docs/appcast.xml` and `Casks/app-switchy.rb`, push `main`, then tag and upload the DMG + `.sha256` to GitHub Releases:
   ```sh
   git tag v1.0.0 && git push origin v1.0.0
   gh release create v1.0.0 dist/App-Switchy-1.0.0.dmg dist/App-Switchy-1.0.0.dmg.sha256 --title "v1.0.0" --generate-notes
   ```
4. Copy `Casks/app-switchy.rb` to the `elyager/homebrew-tap` repository (`Casks/app-switchy.rb`) and test installation via `brew install --cask elyager/tap/app-switchy`.

Optional environment settings:

| Variable | Default |
| --- | --- |
| `APP_SWITCHY_SIGNING_IDENTITY` | `Developer ID Application: ERIK ELYAGER (5B5828RKLU)` |
| `APP_SWITCHY_NOTARY_BACKEND` | `auto` (`asc` and `notarytool` can be selected explicitly) |
| `APP_SWITCHY_ASC_PROFILE` | Active `asc` credentials/profile |
| `APP_SWITCHY_NOTARY_PROFILE` | `APP_SWITCHY_NOTARY` |
| `APP_SWITCHY_RELEASE_DIR` | `dist` inside this checkout |

The release command uploads artifacts to Apple's notarization service. It does not install or launch the app, and it does not publish the DMG to a download host. Keep `com.elyager.AppSwitchy` stable; increment the marketing/build version in Xcode before a new public release. An older DMG already in `dist` is not validated by the presence of this script: only a completed release run establishes that its output passed these checks.
