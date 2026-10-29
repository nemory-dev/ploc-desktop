#!/bin/bash
set -euo pipefail
PLOC_PAIR_PACKAGE=$(cd "$(dirname "$0")/.." && pwd)
swift build --package-path "$PLOC_PAIR_PACKAGE" "$@"
PLOC_PAIR_APP="$PLOC_PAIR_PACKAGE/.build/PlocPairing.app"
mkdir -p "$PLOC_PAIR_APP/Contents/MacOS"
cp "$PLOC_PAIR_PACKAGE/.build/debug/PairingHost" "$PLOC_PAIR_APP/Contents/MacOS/PairingHost"
cp "$PLOC_PAIR_PACKAGE/.build/debug/PlocPTYLauncher" "$PLOC_PAIR_APP/Contents/MacOS/PlocPTYLauncher"
cat > "$PLOC_PAIR_APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.nemory.ploc.pairing</string>
<key>CFBundleName</key><string>Ploc Pairing</string>
<key>CFBundleDisplayName</key><string>Ploc Pairing</string>
<key>CFBundleExecutable</key><string>PairingHost</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.2.0</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>승인한 Android 기기와 같은 네트워크에서 합성 작업을 연결합니다.</string>
</dict></plist>
PLIST
printf '%s\n' "$PLOC_PAIR_APP"
