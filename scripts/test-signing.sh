#!/bin/zsh

set -euo pipefail

SCRIPT_DIR="${0:A:h}"
fixture_verify_status=0
fixture_display_status=0
fixture_signature=""
passed=0

# zsh resolves this function before the absolute executable. Every call stays
# inside this process; these fixtures never invoke codesign or touch an app.
function /usr/bin/codesign {
    case "$1" in
        --verify) return "$fixture_verify_status" ;;
        --display)
            print -u2 -r -- "$fixture_signature"
            return "$fixture_display_status"
            ;;
        *)
            print -u2 "Unexpected codesign operation in fixture: $1"
            return 99
            ;;
    esac
}

source "$SCRIPT_DIR/signing-common.sh"

expect_acceptance() {
    if ! verify_developer_id_app /fixture/App.app; then
        print -u2 "FAIL: $1"
        exit 1
    fi
    passed=$((passed + 1))
}

expect_rejection() {
    if verify_developer_id_app /fixture/App.app 2>/dev/null; then
        print -u2 "FAIL: $1"
        exit 1
    fi
    passed=$((passed + 1))
}

valid_signature=$'Authority=Developer ID Application: Fixture (TEAM)\nTimestamp=fixture\nCodeDirectory flags=0x10000(runtime)'
fixture_signature="$valid_signature"
expect_acceptance "Developer ID, timestamp, and runtime are accepted"

fixture_signature=$'Authority=Developer ID Application: Fixture (TEAM)\nTimestamp=fixture\nCodeDirectory flags=0x10001(host,runtime)'
expect_acceptance "Additional signing flags preserve the runtime bit"

fixture_signature=$'Authority=Developer ID Application: Fixture (TEAM)\nTimestamp=fixture\nCodeDirectory flags=0x0(none)'
expect_rejection "Missing hardened runtime is rejected"

fixture_signature=$'Authority=Developer ID Application: Fixture (TEAM)\nTimestamp=fixture'
expect_rejection "Missing signing flags are rejected"

fixture_signature=$'Signature=adhoc\nTimestamp=fixture\nCodeDirectory flags=0x10000(runtime)'
expect_rejection "Missing Developer ID authority is rejected"

fixture_signature=$'Authority=Apple Development: Fixture (TEAM)\nTimestamp=fixture\nCodeDirectory flags=0x10000(runtime)'
expect_rejection "A development identity cannot pass the distribution gate"

fixture_signature=$'Authority=Developer ID Application: Fixture (TEAM)\nCodeDirectory flags=0x10000(runtime)'
expect_rejection "Missing secure timestamp is rejected"

fixture_signature="$valid_signature"
fixture_verify_status=1
expect_rejection "Failed signature verification is rejected"

fixture_verify_status=0
fixture_display_status=1
expect_rejection "Unreadable signature metadata is rejected"

print "Passed $passed signing-gate fixtures; no real signing commands were executed."
