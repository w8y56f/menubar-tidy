#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
build_dir="${TMPDIR:-/tmp}/menubar-tidy-dev-build"
built_app="$build_dir/Build/Products/Debug/Menu Bar Tidy.app"
destination="/Applications/Menu Bar Tidy Dev.app"
bundle_id="com.stone.menubartidy.dev"

xcodebuild -quiet -project "$project_dir/MenuBarTidy.xcodeproj" \
    -scheme MenuBarTidy -configuration Debug -destination 'platform=macOS' \
    -derivedDataPath "$build_dir" \
    TIDY_UPDATE_FEED_URL="${TIDY_UPDATE_FEED_URL:-}" \
    TIDY_UPDATE_PUBLIC_KEY="${TIDY_UPDATE_PUBLIC_KEY:-}" build

if [[ -e "$destination" || -L "$destination" ]]; then
    existing_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' \
        "$destination/Contents/Info.plist" 2>/dev/null || true)"
    if [[ -L "$destination" || "$existing_id" != "$bundle_id" ]]; then
        printf 'Refusing to replace an unrelated app at %s\n' "$destination" >&2
        exit 1
    fi
fi

stage="$(mktemp -d /Applications/.menubar-tidy-dev.XXXXXXXX)"
cleanup() {
    if [[ -d "$stage/previous.app" && ! -e "$destination" ]]; then
        mv "$stage/previous.app" "$destination" || return
    fi
    rm -rf "$stage"
}
trap cleanup EXIT

ditto "$built_app" "$stage/new.app"
codesign --verify --deep --strict "$stage/new.app"
if [[ -d "$destination" ]]; then
    mv "$destination" "$stage/previous.app"
fi
mv "$stage/new.app" "$destination"
printf 'Installed %s\n' "$destination"
