# App Icons Investigation: Static Bundle Icons vs. macOS Default Switcher

**Date:** 2026-12-09  
**Environment:** macOS 27.2.1 (Build 26B131)  
**Relevant Code:** `AppSwitchy/WindowDiscoveryService.swift` (`WindowDiscoveryService.icon(for:)`)

## Current Behavior in App Switchy

`WindowDiscoveryService.icon(for:)` currently resolves each candidate's icon as follows:

1. If `app.bundleURL` is an existing `.app` bundle on disk, it calls `NSWorkspace.shared.icon(forFile: bundleURL.path)` (which includes Finder *Get Info* / `Icon\r` customizations).
2. Otherwise, it falls back to `NSRunningApplication.icon`, then SF Symbol `"app"`, then an empty 64×64 `NSImage`.

## Root Cause: Why macOS Default Cmd+Tab Shows Different Icons

macOS's built-in Cmd+Tab switcher is rendered directly by **`Dock.app`**, which owns each running app's live Dock tile.

Apps customize their Dock icon in two ways that do **not** update the static bundle icon on disk:

1. **Runtime `NSApplication.shared.applicationIconImage` / `NSDockTile`**  
   Used by apps like Wine (e.g., `MetalSharp Wine`), Electron apps calling `app.dock.setIcon(...)`, etc. AppKit pushes the bitmap directly to `Dock.app` via `CoreDockSetProcessImage`.
2. **`NSDockTilePlugIn` extensions**  
   Hosted by Apple's `com.apple.dock.extra` process so the Dock can render custom/dynamic tiles even when the app isn't running. Examples observed on this machine:
   - **Ardia** (`com.ardia.browser`): `ArdiaDockTile.plugin` (reads `ACAppIcon`, e.g. `plum`)
   - **Warp** (`dev.warp.Warp-Stable`): `WarpDockTilePlugin.docktileplugin`
   - **Calendar** (`com.apple.iCal`): `CalendarDockTile.docktileplugin` (renders the live date)

## Verified Platform Limitations

Tested directly on macOS 27.2.1:

- **Neither `NSWorkspace.shared.icon(forFile:)` nor `NSRunningApplication.icon`** reflects runtime `applicationIconImage` overrides or `NSDockTilePlugIn` tiles. Both return the exact same static bundle icon from LaunchServices/IconServices.
- **No public macOS API** exists for a third-party app to read another running process's live Dock tile image from `Dock.app`:
  - `HIServices` / `CoreDock` exposes `CoreDockSetProcessImage`, `CoreDockCompositeProcessImage`, and `CoreDockRestoreProcessImage`, but no getter/copy function.
  - Accessibility (`AXDockItem` on `Dock.app`) does not expose an image/icon attribute.
  - Loading third-party `.docktileplugin` bundles in-process is blocked by Hardened Runtime library validation and would not cover runtime `applicationIconImage` overrides.

This is a known macOS platform limitation shared by other third-party switchers (such as AltTab).

## Possible Workarounds

1. **Finder custom icons (works today):** Setting a custom icon on an `.app` bundle via Finder's *Get Info* (or `NSWorkspace.shared.setIcon(_:forFile:)`) is already picked up by `NSWorkspace.shared.icon(forFile:)`.
2. **User-configured icon overrides in App Switchy Settings:** Allow choosing a custom icon per bundle identifier inside App Switchy.
3. **Targeted per-app resolvers:** For specific apps whose selected icon is stored in their user defaults and bundled inside their `.app` (e.g., Ardia's `ACAppIcon` preference or Calendar's live date), add opt-in resolvers. (Does not cover arbitrary runtime-only bitmaps such as Wine `.exe` icons.)
