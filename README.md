# App Switchy

App Switchy is a macOS 15+ menu-bar utility that provides a desktop-aware application switcher. It lists regular applications only when they own a normal window that Core Graphics reports as visible in the current set of Spaces.

## Current behavior

- Command-Tab opens App Switchy, Command-Shift-Tab moves backward, Escape cancels, and releasing the shortcut activates the selection.
- Option-Tab opens the native macOS application switcher, preserving the familiar system behavior on the inverted shortcut.
- The candidate list is captured before the panel appears and stays stable during a switching gesture.
- Candidates are grouped by application and sorted using a persisted most-recently-used history.
- Windows must be on screen, layer zero, nontransparent, at least 100 by 80 points, and owned by a regular GUI application.
- The switcher uses a non-activating AppKit panel with a SwiftUI icon strip that scales down to fit the display.
- The switcher considers all visible displays by default and appears on the display containing the pointer.
- Command-Tab is the default shortcut. Holding both keys continuously cycles through apps; releasing only one key stops on the current selection, and releasing both activates it. The shortcut can be changed to Control-Tab or Control-Space.
- Moving the pointer over an icon selects it, and clicking the icon immediately activates that application.
- When the event tap is unavailable, holding the configured global hotkey keeps cycling through apps and releasing it activates the selection.

Minimized, hidden, and off-Space windows are intentionally excluded. Apps assigned to every desktop can appear on every Space.

## Build and run

Open `AppSwitchy.xcodeproj`, select the `AppSwitchy` scheme, choose a development team if signing is desired, and run the app. The project uses Swift 6, has a macOS 15 deployment target, enables the hardened runtime, and disables App Sandbox because it installs a session event tap.

To build a Release copy, sign it with the configured Developer ID identity, back up the currently installed app, replace it in `/Applications`, and launch the new version:

```sh
./install.sh
```

Every replaced version is preserved in `~/Library/Application Support/App Switchy/Backups/`. If installation fails after replacement starts, the script automatically restores the previous copy.

The Apple-issued signing identity keeps the app's designated requirement stable across local rebuilds so the Accessibility grant remains attached.

For a local unsigned compiler check:

```sh
xcodebuild \
  -project AppSwitchy.xcodeproj \
  -scheme AppSwitchy \
  -configuration Debug \
  -derivedDataPath /tmp/app-switchy-derived \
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
  CODE_SIGNING_ALLOWED=NO \
  -destination 'platform=macOS'
```

The unit suite covers filtering, multi-display intersection, MRU ordering, forward and reverse selection, cancellation, commit/reset, app termination, configured shortcut events, key-up suppression, and modifier-release commit.

## Direct distribution

Before archiving, select the Developer ID team in Xcode and keep the bundle identifier `com.elyager.AppSwitchy` stable so macOS privacy grants remain associated with the installed app.

Create and export a Developer ID archive, then notarize the exported app or ZIP with a Keychain profile:

```sh
xcrun notarytool submit AppSwitchy.zip --keychain-profile APP_SWITCHY_NOTARY --wait
xcrun stapler staple "App Switchy.app"
xcrun stapler validate "App Switchy.app"
codesign --verify --deep --strict --verbose=2 "App Switchy.app"
spctl --assess --type execute --verbose=2 "App Switchy.app"
```

Notarization requires an Apple Developer account, a Developer ID Application certificate, and locally configured notary credentials; those are intentionally not stored in the repository.
