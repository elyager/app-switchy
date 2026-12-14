#!/bin/zsh

set -euo pipefail

SCRIPT_DIR="${0:A:h}"
PROJECT_ROOT="${SCRIPT_DIR:h}"
source "$SCRIPT_DIR/signing-common.sh"

if (( $# > 0 )); then
    if [[ "$1" == --help ]] && (( $# == 1 )); then
        print "Usage: ./scripts/release.sh"
        print "Tests, builds, signs, notarizes, and verifies a universal macOS DMG."
        print "Requires a Developer ID identity and existing asc or notarytool credentials."
        print "Optional environment: APP_SWITCHY_SIGNING_IDENTITY, APP_SWITCHY_NOTARY_BACKEND (auto/asc/notarytool), APP_SWITCHY_ASC_PROFILE, APP_SWITCHY_NOTARY_PROFILE, APP_SWITCHY_RELEASE_DIR."
        exit 0
    fi
    print -u2 "Unexpected arguments. Use --help for usage."
    exit 2
fi

SIGNING_IDENTITY="${APP_SWITCHY_SIGNING_IDENTITY:-Developer ID Application: ERIK ELYAGER (5B5828RKLU)}"
NOTARY_PROFILE="${APP_SWITCHY_NOTARY_PROFILE:-APP_SWITCHY_NOTARY}"
NOTARY_BACKEND="${APP_SWITCHY_NOTARY_BACKEND:-auto}"
ASC_COMMAND=(asc)
if [[ -n "${APP_SWITCHY_ASC_PROFILE:-}" ]]; then
    ASC_COMMAND+=(--profile "$APP_SWITCHY_ASC_PROFILE")
fi
case "$NOTARY_BACKEND" in
    auto|asc|notarytool) ;;
    *) print -u2 "APP_SWITCHY_NOTARY_BACKEND must be auto, asc, or notarytool."; exit 2 ;;
esac
OUTPUT_DIR="${APP_SWITCHY_RELEASE_DIR:-$PROJECT_ROOT/dist}"
APP_NAME="App Switchy.app"
PROJECT="$PROJECT_ROOT/AppSwitchy.xcodeproj"
BUNDLE_ID="com.elyager.AppSwitchy"

require_signing_identity "$SIGNING_IDENTITY"
mkdir -p "$OUTPUT_DIR"
OUTPUT_DIR="${OUTPUT_DIR:A}"
REPORT_DIR="$(mktemp -d "$OUTPUT_DIR/release-report.XXXXXX")"
WORK_ROOT="$(mktemp -d /tmp/app-switchy-release.XXXXXX)"
# The candidate must be on the same filesystem as the final DMG for atomic rename.
STAGING_DIR="$(mktemp -d "$OUTPUT_DIR/.release-stage.XXXXXX")"
MOUNT_POINT="$WORK_ROOT/mounted"
DMG_MOUNTED=false

cleanup() {
    local exit_status=$?
    trap - EXIT
    if [[ "$DMG_MOUNTED" == true ]]; then
        if ! /usr/bin/hdiutil detach "$MOUNT_POINT"; then
            print -u2 "Could not unmount $MOUNT_POINT. Temporary release files remain at $WORK_ROOT and $STAGING_DIR."
            exit 1
        fi
    fi
    rm -rf "$WORK_ROOT" "$STAGING_DIR"
    print "Release evidence: $REPORT_DIR"
    exit "$exit_status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

notarize() {
    local artifact="$1"
    local label="$2"
    local result_file="$REPORT_DIR/$label-notarization.json"
    local submission_id notarization_status attempt

    print "Submitting $label for notarization…"
    if [[ "$NOTARY_BACKEND" == asc ]]; then
        # Submit once and persist the ID before waiting, so an interrupted wait
        # can be checked without creating another Apple submission.
        "${ASC_COMMAND[@]}" notarization submit --file "$artifact" --output json \
            > "$REPORT_DIR/$label-submission.json" || return
        submission_id="$(/usr/bin/plutil -extract data.id raw -o - "$REPORT_DIR/$label-submission.json")" || return
        print -r -- "$submission_id" > "$REPORT_DIR/$label-submission-id.txt"
        print "$label submission: $submission_id"
        for attempt in {1..120}; do
            "${ASC_COMMAND[@]}" notarization status --id "$submission_id" --output json \
                > "$result_file.next" || return
            mv "$result_file.next" "$result_file"
            notarization_status="$(/usr/bin/plutil -extract data.attributes.status raw -o - "$result_file")" || return
            case "$notarization_status" in
                Accepted|Invalid|Rejected) break ;;
                'In Progress'|InProgress) sleep 15 ;;
                *) print -u2 "Unexpected notarization status: $notarization_status"; return 1 ;;
            esac
        done
    else
        if ! xcrun notarytool submit "$artifact" \
            --keychain-profile "$NOTARY_PROFILE" \
            --wait --output-format json > "$result_file"; then
            print -u2 "Notarization failed; inspect $result_file and the error above."
            return 1
        fi
        submission_id="$(/usr/bin/plutil -extract id raw -o - "$result_file")" || return
        print -r -- "$submission_id" > "$REPORT_DIR/$label-submission-id.txt"
        print "$label submission: $submission_id"
        notarization_status="$(/usr/bin/plutil -extract status raw -o - "$result_file")" || return
    fi
    if [[ "$notarization_status" != Accepted ]]; then
        if [[ "$NOTARY_BACKEND" == asc ]]; then
            "${ASC_COMMAND[@]}" notarization log --id "$submission_id" --output json \
                > "$REPORT_DIR/$label-notarization-log-location.json" || true
        else
            xcrun notarytool log "$submission_id" \
                --keychain-profile "$NOTARY_PROFILE" \
                "$REPORT_DIR/$label-notarization-log.json" || true
        fi
        print -u2 "Notarization status: $notarization_status. The existing DMG has not been replaced."
        return 1
    fi
    print "$label notarization accepted."
}

print "Checking notary credentials…"
# These checks validate existing credentials without uploading an artifact.
if [[ "$NOTARY_BACKEND" == auto ]]; then
    if xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" --output-format json \
        > "$REPORT_DIR/notarytool-preflight.json" 2> "$REPORT_DIR/notarytool-preflight.log"; then
        NOTARY_BACKEND=notarytool
    elif command -v asc >/dev/null \
        && "${ASC_COMMAND[@]}" notarization list --limit 1 --output json \
            > "$REPORT_DIR/asc-preflight.json" 2> "$REPORT_DIR/asc-preflight.log"; then
        NOTARY_BACKEND=asc
    else
        print -u2 "No working notarization credentials. Configure asc auth login or run: xcrun notarytool store-credentials $NOTARY_PROFILE"
        exit 1
    fi
elif [[ "$NOTARY_BACKEND" == asc ]]; then
    "${ASC_COMMAND[@]}" notarization list --limit 1 --output json > "$REPORT_DIR/asc-preflight.json"
else
    xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" --output-format json > "$REPORT_DIR/notarytool-preflight.json"
fi
print "Notarization backend: $NOTARY_BACKEND"

print "Running isolated unit tests…"
xcodebuild test \
    -project "$PROJECT" \
    -scheme AppSwitchy \
    -configuration Debug \
    -derivedDataPath "$WORK_ROOT/Tests" \
    -resultBundlePath "$REPORT_DIR/Tests.xcresult" \
    -jobs 1 \
    CODE_SIGNING_ALLOWED=NO \
    -destination 'platform=macOS' \
    2>&1 | tee "$REPORT_DIR/tests.log"

print "Building a universal Release app…"
xcodebuild build \
    -project "$PROJECT" \
    -scheme AppSwitchy \
    -configuration Release \
    -derivedDataPath "$WORK_ROOT/Release" \
    -destination 'generic/platform=macOS' \
    -jobs 1 \
    CODE_SIGNING_ALLOWED=NO \
    ONLY_ACTIVE_ARCH=NO \
    'ARCHS=arm64 x86_64' \
    2>&1 | tee "$REPORT_DIR/build.log"

BUILT_APP="$WORK_ROOT/Release/Build/Products/Release/$APP_NAME"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$BUILT_APP/Contents/Info.plist")"
if [[ ! "$VERSION" =~ '^[0-9][0-9A-Za-z._-]*$' ]]; then
    print -u2 "The app version cannot be used in a release filename."
    exit 1
fi
FINAL_DMG="$OUTPUT_DIR/App-Switchy-$VERSION.dmg"
if [[ -d "$FINAL_DMG" ]]; then
    print -u2 "The release destination is a directory: $FINAL_DMG"
    exit 1
fi
/usr/bin/lipo "$BUILT_APP/Contents/MacOS/App Switchy" -verify_arch arm64
/usr/bin/lipo "$BUILT_APP/Contents/MacOS/App Switchy" -verify_arch x86_64
/usr/bin/codesign --force --options runtime --timestamp \
    --sign "$SIGNING_IDENTITY" --identifier "$BUNDLE_ID" "$BUILT_APP"
verify_developer_id_app "$BUILT_APP"

/usr/bin/ditto -c -k --keepParent "$BUILT_APP" "$WORK_ROOT/AppSwitchy.zip"
notarize "$WORK_ROOT/AppSwitchy.zip" app
xcrun stapler staple "$BUILT_APP"
xcrun stapler validate "$BUILT_APP"
verify_developer_id_app "$BUILT_APP"
/usr/sbin/spctl --assess --type execute --verbose=2 "$BUILT_APP"

mkdir "$WORK_ROOT/image"
/usr/bin/ditto "$BUILT_APP" "$WORK_ROOT/image/$APP_NAME"
ln -s /Applications "$WORK_ROOT/image/Applications"
CANDIDATE_DMG="$STAGING_DIR/App-Switchy-$VERSION.dmg"
/usr/bin/hdiutil create -volname "App Switchy" \
    -srcfolder "$WORK_ROOT/image" -format UDZO "$CANDIDATE_DMG"
/usr/bin/codesign --sign "$SIGNING_IDENTITY" --timestamp "$CANDIDATE_DMG"
notarize "$CANDIDATE_DMG" dmg
xcrun stapler staple "$CANDIDATE_DMG"
xcrun stapler validate "$CANDIDATE_DMG"
/usr/bin/codesign --verify --strict --verbose=2 "$CANDIDATE_DMG"
/usr/sbin/spctl --assess --type open --context context:primary-signature --verbose=2 "$CANDIDATE_DMG"
/usr/bin/hdiutil verify "$CANDIDATE_DMG"

/usr/bin/hdiutil attach -readonly -nobrowse -noautoopen \
    -mountpoint "$MOUNT_POINT" "$CANDIDATE_DMG"
DMG_MOUNTED=true
verify_developer_id_app "$MOUNT_POINT/$APP_NAME"
/usr/bin/lipo "$MOUNT_POINT/$APP_NAME/Contents/MacOS/App Switchy" -verify_arch arm64
/usr/bin/lipo "$MOUNT_POINT/$APP_NAME/Contents/MacOS/App Switchy" -verify_arch x86_64
xcrun stapler validate "$MOUNT_POINT/$APP_NAME"
/usr/sbin/spctl --assess --type execute --verbose=2 "$MOUNT_POINT/$APP_NAME"
/usr/bin/hdiutil detach "$MOUNT_POINT"
DMG_MOUNTED=false

# Record the checksum before replacement so a failed read leaves the old DMG intact.
DMG_CHECKSUM="$(/usr/bin/shasum -a 256 "$CANDIDATE_DMG")"
SHA256_HEX="${DMG_CHECKSUM%% *}"
FINAL_SHA256="$FINAL_DMG.sha256"
print -r -- "$SHA256_HEX  $FINAL_DMG" > "$REPORT_DIR/SHA256.txt"
print -r -- "$SHA256_HEX  ${FINAL_DMG:t}" > "$FINAL_SHA256.tmp"
# All verification is complete before this atomic replacement of the old artifact.
mv -f "$FINAL_SHA256.tmp" "$FINAL_SHA256"
mv -f "$CANDIDATE_DMG" "$FINAL_DMG"
print "Verified release: $FINAL_DMG"
print "Verified SHA-256 sidecar: $FINAL_SHA256"
