#!/bin/bash
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_root"
swift_scratch="${PLOC_SWIFT_SCRATCH_PATH:-$project_root/.build}"
for product in PlocDesktop PlocRuntimeService PlocPTYLauncher; do
    swift build --scratch-path "$swift_scratch" -c release --product "$product"
done
binary_directory="$(swift build --scratch-path "$swift_scratch" -c release --show-bin-path)"
bundle="$swift_scratch/PlocDesktop.app"
mkdir -p "$bundle/Contents/MacOS"
mkdir -p "$bundle/Contents/Resources"
mkdir -p "$bundle/Contents/Helpers"
cp "$binary_directory/PlocDesktop" "$bundle/Contents/MacOS/PlocDesktop"
cp "$project_root/Resources/Info.plist" "$bundle/Contents/Info.plist"
ditto "$binary_directory/SwiftTerm_SwiftTerm.bundle" "$bundle/Contents/Resources/SwiftTerm_SwiftTerm.bundle"
install -m 644 "$swift_scratch/checkouts/SwiftTerm/LICENSE" "$bundle/Contents/Resources/SwiftTerm-LICENSE.txt"
for helper in PlocRuntimeService PlocPTYLauncher; do
    install -m 755 "$binary_directory/$helper" "$bundle/Contents/Helpers/$helper"
    codesign --force --sign - "$bundle/Contents/Helpers/$helper"
    codesign --verify --strict "$bundle/Contents/Helpers/$helper"
done
# G0 bundles binaries only. Building never registers a LaunchAgent or starts a service.
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
printf 'Built: %s\n' "$bundle"
