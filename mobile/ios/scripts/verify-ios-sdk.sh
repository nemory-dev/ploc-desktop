#!/bin/bash
set -euo pipefail

package_root="$(cd "$(dirname "$0")/.." && pwd)"
build_root="${1:-$(mktemp -d "${TMPDIR:-/private/tmp}/ploc-ios-sdk.XXXXXX")}"
sdk_path="$(xcrun --sdk iphonesimulator --show-sdk-path)"
mkdir -p "$build_root"
export CLANG_MODULE_CACHE_PATH="$build_root/clang-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$build_root/swift-cache"

# This generator reads the shared symlink. No generated fixture is checked in.
swift "$package_root/Tools/SyntheticFixtureCompiler/main.swift" \
    "$package_root/Sources/PlocMobileClient/Fixtures/client-state.json" \
    "$build_root/SyntheticFixtureData.swift"

compiler_options=(-swift-version 6 -parse-as-library -target arm64-apple-ios17.0-simulator \
    -sdk "$sdk_path" -module-cache-path "$build_root/module-cache" -I "$build_root")

swiftc "${compiler_options[@]}" -emit-module -module-name PlocRuntimeWire \
    -emit-module-path "$build_root/PlocRuntimeWire.swiftmodule" \
    "$package_root"/Sources/PlocRuntimeWire/*.swift
swiftc "${compiler_options[@]}" -emit-module -module-name PlocMobileClient \
    -emit-module-path "$build_root/PlocMobileClient.swiftmodule" \
    "$package_root"/Sources/PlocMobileClient/*.swift "$build_root/SyntheticFixtureData.swift"
swiftc "${compiler_options[@]}" -emit-module -module-name PlocMobileUI \
    -emit-module-path "$build_root/PlocMobileUI.swiftmodule" \
    "$package_root"/Sources/PlocMobileUI/*.swift
swiftc "${compiler_options[@]}" -typecheck -module-name PlocSyntheticApp \
    "$package_root/Examples/PlocSyntheticApp.swift"

printf 'iOS 17 Simulator SDK 컴파일 통과: %s\n산출물: %s\n' "$sdk_path" "$build_root"
