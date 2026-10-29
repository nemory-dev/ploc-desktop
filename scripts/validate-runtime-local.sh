#!/bin/bash
set -euo pipefail
project_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_root"
mode="${1:-help}"
case "$mode" in
    environment)
        swift build --product PlocRuntimeSpike
        binary_directory="$(swift build --show-bin-path)"
        "$binary_directory/PlocRuntimeSpike" check-environment
        ;;
    prepare)
        if [[ -e .build/PlocRuntimeSpike.app || -L .build/PlocRuntimeSpike.app ||
              -e .build/runtime-spike-cleanup.json || -L .build/runtime-spike-cleanup.json ]]; then
            echo 'Existing spike bundle or pending artifact removal: inspect and clean up before preparing again.' >&2
            exit 1
        fi
        python3 tools/runtime_spike.py preflight
        mkdir -p .build/runtime-spike-build
        swift build --product PlocRuntimeSpike
        swift build --product PlocPTYLauncher
        binary_directory="$(swift build --show-bin-path)"
        install -m 755 "$binary_directory/PlocRuntimeSpike" .build/runtime-spike-build/original
        install -m 755 "$binary_directory/PlocPTYLauncher" .build/runtime-spike-build/launcher
        swift build --product PlocRuntimeSpike -Xswiftc -DSPIKE_REBUILD
        install -m 755 "$binary_directory/PlocRuntimeSpike" .build/runtime-spike-build/rebuilt
        python3 tools/runtime_spike.py prepare
        ;;
    preflight|run|cleanup|status)
        python3 tools/runtime_spike.py "$mode"
        ;;
    *)
        echo 'Usage: bash scripts/validate-runtime-local.sh environment|preflight|prepare|run|status|cleanup'
        echo 'environment checks tool discovery only, without signing, registration, or tool execution.'
        echo 'Requires an existing Apple Development / Developer ID Application identity; never falls back to ad-hoc.'
        echo 'Optional: PLOC_SPIKE_SIGNING_IDENTITY (SHA-1), PLOC_SPIKE_RG_PATH (absolute rg executable).'
        echo 'prepare builds/signs only. run registers the dedicated synthetic LaunchAgent and cleans it up.'
        echo 'requiresApproval preserves pending registration for the user; automatic cleanup does not remove it.'
        ;;
esac
