#!/bin/zsh

set -euo pipefail

SCRIPT_DIR="${0:A:h}"
PROJECT="$SCRIPT_DIR/AppSwitchy.xcodeproj"
SCHEME="AppSwitchy"
APP_NAME="App Switchy.app"
BUNDLE_ID="com.elyager.AppSwitchy"
SIGNING_IDENTITY="Developer ID Application: ERIK ELYAGER (5B5828RKLU)"
INSTALLED_APP="/Applications/$APP_NAME"
BACKUP_DIR="$HOME/Library/Application Support/App Switchy/Backups"

BUILD_ROOT="$(mktemp -d /tmp/app-switchy-install-build.XXXXXX)"
STAGING_ROOT=""
PREVIOUS_APP=""
MOVED_PREVIOUS=false

cleanup() {
    local exit_status=$?
    trap - EXIT

    if (( exit_status != 0 )) && [[ "$MOVED_PREVIOUS" == true ]] && [[ -e "$PREVIOUS_APP" ]]; then
        print -u2 "Installation failed. Restoring the previously installed app…"
        if [[ -e "$INSTALLED_APP" ]]; then
            mv "$INSTALLED_APP" "$STAGING_ROOT/failed-$APP_NAME"
        fi
        mv "$PREVIOUS_APP" "$INSTALLED_APP"
    fi

    [[ -z "$STAGING_ROOT" || ! -d "$STAGING_ROOT" ]] || rm -rf "$STAGING_ROOT"
    [[ ! -d "$BUILD_ROOT" ]] || rm -rf "$BUILD_ROOT"
    exit "$exit_status"
}
trap cleanup EXIT

if [[ ! -w /Applications ]]; then
    print -u2 "Cannot write to /Applications. Run this script from an administrator account."
    exit 1
fi

print "Building App Switchy…"
xcodebuild \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration Release \
    -derivedDataPath "$BUILD_ROOT" \
    CODE_SIGNING_ALLOWED=NO \
    build

BUILT_APP="$BUILD_ROOT/Build/Products/Release/$APP_NAME"
if [[ ! -d "$BUILT_APP" ]]; then
    print -u2 "Build succeeded, but $BUILT_APP was not found."
    exit 1
fi

if security find-identity -v -p codesigning \
    | grep -Fq "\"$SIGNING_IDENTITY\""; then
    print "Signing with the Apple-issued Developer ID identity…"
    /usr/bin/codesign \
        --force \
        --deep \
        --sign "$SIGNING_IDENTITY" \
        --identifier "$BUNDLE_ID" \
        "$BUILT_APP"
else
    print -u2 "The required Developer ID signing identity is missing:"
    print -u2 "  $SIGNING_IDENTITY"
    exit 1
fi
/usr/bin/codesign --verify --deep --strict "$BUILT_APP"

STAGING_ROOT="$(mktemp -d /Applications/.app-switchy-install.XXXXXX)"
STAGED_APP="$STAGING_ROOT/$APP_NAME"
PREVIOUS_APP="$STAGING_ROOT/previous-$APP_NAME"
/usr/bin/ditto "$BUILT_APP" "$STAGED_APP"

if [[ -e "$INSTALLED_APP" ]]; then
    mkdir -p "$BACKUP_DIR"
    BACKUP_TIMESTAMP="$(date '+%Y-%m-%d_%H-%M-%S')"
    BACKUP_APP="$BACKUP_DIR/App Switchy-$BACKUP_TIMESTAMP.app"
    if [[ -e "$BACKUP_APP" ]]; then
        BACKUP_APP="$BACKUP_DIR/App Switchy-$BACKUP_TIMESTAMP-$$.app"
    fi

    print "Backing up the installed app to:"
    print "  $BACKUP_APP"
    /usr/bin/ditto "$INSTALLED_APP" "$BACKUP_APP"

    if [[ ! -x "$BACKUP_APP/Contents/MacOS/App Switchy" ]]; then
        print -u2 "Backup verification failed. The installed app will not be replaced."
        exit 1
    fi
fi

print "Stopping the currently running app…"
/usr/bin/osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
for _ in {1..20}; do
    pgrep -x "App Switchy" >/dev/null || break
    sleep 0.1
done
if pgrep -x "App Switchy" >/dev/null; then
    pkill -TERM -x "App Switchy" || true
fi

if [[ -e "$INSTALLED_APP" ]]; then
    mv "$INSTALLED_APP" "$PREVIOUS_APP"
    MOVED_PREVIOUS=true
fi

print "Installing $INSTALLED_APP…"
mv "$STAGED_APP" "$INSTALLED_APP"

if [[ ! -x "$INSTALLED_APP/Contents/MacOS/App Switchy" ]]; then
    print -u2 "Installed app verification failed."
    exit 1
fi

open "$INSTALLED_APP"
print "Installed and launched App Switchy."
