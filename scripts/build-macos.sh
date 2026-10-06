#!/bin/bash
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_root"
swift build -c release
binary_directory="$(swift build -c release --show-bin-path)"
bundle="$project_root/.build/PlocDesktop.app"
mkdir -p "$bundle/Contents/MacOS"
cp "$binary_directory/PlocDesktop" "$bundle/Contents/MacOS/PlocDesktop"
cp "$project_root/Resources/Info.plist" "$bundle/Contents/Info.plist"
codesign --force --sign - "$bundle"
printf 'Built: %s\n' "$bundle"
