#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK_DIR="$(mktemp -d)"
cleanup() {
    rm -rf "$WORK_DIR"
}
trap cleanup EXIT

APPCAST_COPY="$WORK_DIR/appcast.xml"
CASK_COPY="$WORK_DIR/app-switchy.rb"
DUMMY_DMG="$WORK_DIR/App-Switchy-1.0.0.dmg"

cp "$ROOT_DIR/docs/appcast.xml" "$APPCAST_COPY"
cp "$ROOT_DIR/Casks/app-switchy.rb" "$CASK_COPY"
/usr/bin/printf 'fixture-dmg-payload\n' > "$DUMMY_DMG"

EXPECTED_SHA="$(/usr/bin/shasum -a 256 "$DUMMY_DMG")"
EXPECTED_SHA="${EXPECTED_SHA%% *}"
EXPECTED_LENGTH="$(/usr/bin/stat -f%z "$DUMMY_DMG")"

"$ROOT_DIR/scripts/update-release-metadata.sh" \
    --version "1.0.0" \
    --build "1" \
    --dmg "$DUMMY_DMG" \
    --appcast "$APPCAST_COPY" \
    --cask "$CASK_COPY" \
    --pub-date "Mon, 14 Dec 2026 12:00:00 +0000" >/dev/null

# Prepend a newer version and ensure XML parses and newest-first order is preserved.
"$ROOT_DIR/scripts/update-release-metadata.sh" \
    --version "1.1.0" \
    --build "2" \
    --sha256 "$EXPECTED_SHA" \
    --length "$EXPECTED_LENGTH" \
    --appcast "$APPCAST_COPY" \
    --cask "$CASK_COPY" \
    --pub-date "Tue, 15 Dec 2026 12:00:00 +0000" >/dev/null

export CHECK_APPCAST="$APPCAST_COPY"
export CHECK_CASK="$CASK_COPY"
export CHECK_SHA="$EXPECTED_SHA"
export CHECK_LEN="$EXPECTED_LENGTH"

/usr/bin/python3 - <<'PY'
import os
import re
import xml.etree.ElementTree as ET

SPARKLE_NS = "http://www.andymatuschak.org/xml-namespaces/sparkle"
tree = ET.parse(os.environ["CHECK_APPCAST"])
items = tree.getroot().find("channel").findall("item")
assert len(items) == 2, f"Expected 2 items, got {len(items)}"
first_ver = items[0].find(f"{{{SPARKLE_NS}}}shortVersionString").text
second_ver = items[1].find(f"{{{SPARKLE_NS}}}shortVersionString").text
assert first_ver == "1.1.0" and second_ver == "1.0.0", (first_ver, second_ver)
first_len = items[0].find("enclosure").attrib.get("length")
assert first_len == os.environ["CHECK_LEN"], first_len
pub_date = items[0].find("pubDate").text
assert pub_date == "Tue, 15 Dec 2026 12:00:00 +0000", pub_date

cask = open(os.environ["CHECK_CASK"], encoding="utf-8").read()
assert 'version "1.1.0"' in cask, cask
assert f'sha256 "{os.environ["CHECK_SHA"]}"' in cask, cask
assert ":no_check" not in cask, cask
PY

print "Passed release metadata update fixtures."
