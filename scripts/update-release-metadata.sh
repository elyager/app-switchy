#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APPCAST_PATH="$ROOT_DIR/docs/appcast.xml"
CASK_PATH="$ROOT_DIR/Casks/app-switchy.rb"
GITHUB_REPO="elyager/app-switchy"
VERSION=""
BUILD=""
DMG_PATH=""
SHA256=""
LENGTH=""
PUB_DATE=""
MIN_OS="15.0"

usage() {
    cat <<'EOF'
Usage: update-release-metadata.sh --version <ver> --build <num> (--dmg <path> | --sha256 <hex> --length <bytes>) [options]

Options:
  --version <ver>     Marketing version (e.g. 1.0.0)
  --build <num>       CFBundleVersion build number (e.g. 1)
  --dmg <path>        Path to final notarized DMG (computes sha256 and byte length)
  --sha256 <hex>      64-char SHA-256 hex digest (if --dmg omitted)
  --length <bytes>    DMG byte length (if --dmg omitted)
  --appcast <path>    Path to appcast.xml (default: docs/appcast.xml)
  --cask <path>       Path to Homebrew Cask (default: Casks/app-switchy.rb)
  --repo <owner/name> GitHub repository (default: elyager/app-switchy)
  --pub-date <rfc>    RFC-2822 publication timestamp (default: current UTC time)
  --min-os <ver>      Minimum macOS version (default: 15.0)
EOF
}

while (( $# > 0 )); do
    case "$1" in
        --version) VERSION="$2"; shift 2 ;;
        --build) BUILD="$2"; shift 2 ;;
        --dmg) DMG_PATH="$2"; shift 2 ;;
        --sha256) SHA256="$2"; shift 2 ;;
        --length) LENGTH="$2"; shift 2 ;;
        --appcast) APPCAST_PATH="$2"; shift 2 ;;
        --cask) CASK_PATH="$2"; shift 2 ;;
        --repo) GITHUB_REPO="$2"; shift 2 ;;
        --pub-date) PUB_DATE="$2"; shift 2 ;;
        --min-os) MIN_OS="$2"; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) print -u2 "Unknown option: $1"; usage; exit 2 ;;
    esac
done

if [[ -z "$VERSION" || -z "$BUILD" ]]; then
    print -u2 "--version and --build are required."
    usage
    exit 2
fi

if [[ -n "$DMG_PATH" ]]; then
    if [[ ! -f "$DMG_PATH" ]]; then
        print -u2 "DMG file not found: $DMG_PATH"
        exit 1
    fi
    CHECKSUM_LINE="$(/usr/bin/shasum -a 256 "$DMG_PATH")"
    SHA256="${CHECKSUM_LINE%% *}"
    LENGTH="$(/usr/bin/stat -f%z "$DMG_PATH")"
fi

if [[ ! "$SHA256" =~ '^[0-9a-fA-F]{64}$' ]]; then
    print -u2 "A valid 64-character --sha256 (or --dmg) is required."
    exit 2
fi
SHA256="${SHA256:l}"

if [[ ! "$LENGTH" =~ '^[0-9]+$' ]]; then
    print -u2 "A numeric byte --length (or --dmg) is required."
    exit 2
fi

if [[ -z "$PUB_DATE" ]]; then
    PUB_DATE="$(LC_ALL=C TZ=UTC date '+%a, %d %b %Y %H:%M:%S +0000')"
fi

export META_APPCAST="$APPCAST_PATH"
export META_CASK="$CASK_PATH"
export META_REPO="$GITHUB_REPO"
export META_VERSION="$VERSION"
export META_BUILD="$BUILD"
export META_SHA256="$SHA256"
export META_LENGTH="$LENGTH"
export META_PUB_DATE="$PUB_DATE"
export META_MIN_OS="$MIN_OS"

/usr/bin/python3 - <<'PY'
import os
import re
import xml.etree.ElementTree as ET
from xml.sax.saxutils import escape

appcast_path = os.environ["META_APPCAST"]
cask_path = os.environ["META_CASK"]
repo = os.environ["META_REPO"]
version = os.environ["META_VERSION"]
build = os.environ["META_BUILD"]
sha256 = os.environ["META_SHA256"]
length = os.environ["META_LENGTH"]
pub_date = os.environ["META_PUB_DATE"]
min_os = os.environ["META_MIN_OS"]

download_url = f"https://github.com/{repo}/releases/download/v{version}/App-Switchy-{version}.dmg"
notes_url = f"https://github.com/{repo}/releases/tag/v{version}"

SPARKLE_NS = "http://www.andymatuschak.org/xml-namespaces/sparkle"
tree = ET.parse(appcast_path)
root = tree.getroot()
channel = root.find("channel")
if channel is None:
    raise SystemExit("Invalid appcast.xml: missing <channel>")

existing_items = list(channel.findall("item"))

def extract_field(item, tag):
    node = item.find(tag)
    return (node.text or "").strip() if node is not None else ""

filtered_items = []
for item in existing_items:
    sv = extract_field(item, f"{{{SPARKLE_NS}}}shortVersionString")
    bv = extract_field(item, f"{{{SPARKLE_NS}}}version")
    enc = item.find("enclosure")
    if not sv and enc is not None:
        sv = enc.attrib.get(f"{{{SPARKLE_NS}}}shortVersionString", "")
    if not bv and enc is not None:
        bv = enc.attrib.get(f"{{{SPARKLE_NS}}}version", "")
    if sv == version and bv == build:
        continue
    enc_url = enc.attrib.get("url", "") if enc is not None else ""
    enc_len = enc.attrib.get("length", "") if enc is not None else ""
    enc_sig = enc.attrib.get(f"{{{SPARKLE_NS}}}edSignature", "") if enc is not None else ""
    filtered_items.append({
        "title": extract_field(item, "title") or f"Version {sv}",
        "pubDate": extract_field(item, "pubDate"),
        "version": bv,
        "shortVersionString": sv,
        "minOS": extract_field(item, f"{{{SPARKLE_NS}}}minimumSystemVersion") or min_os,
        "notesLink": extract_field(item, f"{{{SPARKLE_NS}}}releaseNotesLink") or extract_field(item, "link"),
        "url": enc_url,
        "length": enc_len,
        "edSignature": enc_sig,
    })

new_item = {
    "title": f"Version {version}",
    "pubDate": pub_date,
    "version": build,
    "shortVersionString": version,
    "minOS": min_os,
    "notesLink": notes_url,
    "url": download_url,
    "length": length,
    "edSignature": "",
}
items_to_write = [new_item] + filtered_items

def render_item(entry):
    lines = ["    <item>"]
    lines.append(f"      <title>{escape(entry['title'])}</title>")
    if entry["pubDate"]:
        lines.append(f"      <pubDate>{escape(entry['pubDate'])}</pubDate>")
    lines.append(f"      <sparkle:version>{escape(entry['version'])}</sparkle:version>")
    lines.append(f"      <sparkle:shortVersionString>{escape(entry['shortVersionString'])}</sparkle:shortVersionString>")
    lines.append(f"      <sparkle:minimumSystemVersion>{escape(entry['minOS'])}</sparkle:minimumSystemVersion>")
    if entry["notesLink"]:
        lines.append(f"      <sparkle:releaseNotesLink>{escape(entry['notesLink'])}</sparkle:releaseNotesLink>")
    attrs = [f'        url="{escape(entry["url"])}"']
    if entry["length"]:
        attrs.append(f'        length="{escape(entry["length"])}"')
    if entry["edSignature"]:
        attrs.append(f'        sparkle:edSignature="{escape(entry["edSignature"])}"')
    attrs.append('        type="application/octet-stream"')
    lines.append("      <enclosure\n" + "\n".join(attrs) + " />")
    lines.append("    </item>")
    return "\n".join(lines)

title = extract_field(channel, "title") or "App Switchy"
link = extract_field(channel, "link") or f"https://github.com/{repo}"
desc = extract_field(channel, "description") or "Most recent releases of App Switchy."
lang = extract_field(channel, "language") or "en"

appcast_xml = (
    '<?xml version="1.0" standalone="yes"?>\n'
    f'<rss xmlns:sparkle="{SPARKLE_NS}" version="2.0">\n'
    '  <channel>\n'
    f'    <title>{escape(title)}</title>\n'
    f'    <link>{escape(link)}</link>\n'
    f'    <description>{escape(desc)}</description>\n'
    f'    <language>{escape(lang)}</language>\n'
    + "\n".join(render_item(entry) for entry in items_to_write)
    + '\n  </channel>\n</rss>\n'
)

with open(appcast_path, "w", encoding="utf-8") as fh:
    fh.write(appcast_xml)

with open(cask_path, "r", encoding="utf-8") as fh:
    cask_text = fh.read()

cask_text, ver_count = re.subn(
    r'(?m)^(\s*version\s+)"[^"]+"',
    f'\\1"{version}"',
    cask_text,
    count=1,
)
if ver_count != 1:
    raise SystemExit("Could not update cask version field")

cask_text, sha_count = re.subn(
    r'(?m)^(\s*sha256\s+)(?::no_check|"[^"]+")(?:\s*#.*)?$',
    f'\\1"{sha256}"',
    cask_text,
    count=1,
)
if sha_count != 1:
    raise SystemExit("Could not update cask sha256 field")

with open(cask_path, "w", encoding="utf-8") as fh:
    fh.write(cask_text)
PY

print "Updated $APPCAST_PATH and $CASK_PATH for v$VERSION (build $BUILD, sha256 $SHA256, length $LENGTH bytes)."
