#!/bin/zsh

# Shared by the local installer and the distribution script. Sourcing this file
# only defines functions; it never signs, installs, or contacts Apple.

require_signing_identity() {
    local identity="$1"
    local identities
    identities="$(/usr/bin/security find-identity -v -p codesigning)" || return
    if [[ "$identity" != "Developer ID Application: "* ]] \
        || [[ "$identities" != *"\"$identity\""* ]]; then
        print -u2 "A valid Developer ID Application identity is required: $identity"
        return 1
    fi
    return 0
}

verify_developer_id_app() {
    local app_bundle="$1"
    local signature_details runtime_flags
    /usr/bin/codesign --verify --deep --strict --verbose=2 "$app_bundle" || return
    signature_details="$(/usr/bin/codesign --display --verbose=4 "$app_bundle" 2>&1)" || return

    if [[ "$signature_details" != *"Authority=Developer ID Application:"* ]] \
        || [[ "$signature_details" != *"Timestamp="* ]]; then
        print -u2 "The app must have a Developer ID signature with a secure timestamp."
        return 1
    fi

    if [[ "$signature_details" =~ 'flags=0x([[:xdigit:]]+)' ]]; then
        runtime_flags=$(( 16#${match[1]} ))
    else
        print -u2 "Could not read the code-signing flags."
        return 1
    fi
    if (( (runtime_flags & 0x10000) == 0 )); then
        print -u2 "The app signature does not enable hardened runtime."
        return 1
    fi
    return 0
}
