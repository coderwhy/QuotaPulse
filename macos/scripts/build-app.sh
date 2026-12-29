#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
app="$root/build/AgentQuotaWidget.app"
if [[ $# -ne 0 ]]; then
    if [[ $# -ne 2 || "$1" != --output || "$2" != *.app ]]; then
        echo "Usage: $0 [--output path/to/Name.app]" >&2
        exit 64
    fi
    # Resolve explicit paths from the caller before switching to the package.
    case "$2" in
        /*) app="$2" ;;
        *) app="$PWD/$2" ;;
    esac
fi

cd "$root"
if [[ -e "$app" || -L "$app" ]]; then
    id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist" 2>/dev/null || true)
    if [[ -L "$app" || "$id" != "local.coderwhy.AgentQuotaWidget" ]]; then
        echo "Refusing to overwrite an unrelated bundle: $app" >&2
        exit 1
    fi
fi

swift build -c release --product AgentQuotaWidget
bin="$(swift build -c release --show-bin-path)"
swift scripts/Icon.swift
iconutil -c icns .build/Widget.iconset -o .build/Widget.icns
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin/AgentQuotaWidget" "$app/Contents/MacOS/AgentQuotaWidget"
install -m 644 scripts/Info.plist "$app/Contents/Info.plist"
install -m 644 .build/Widget.icns "$app/Contents/Resources/Widget.icns"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict --verbose=2 "$app"
printf '%s\n' "$app"
