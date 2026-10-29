#!/usr/bin/env python3
"""Opt-in UI regression on a ploc_pair* emulator. Never targets a physical phone."""
import argparse
import json
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[3]
APP = "dev.nemory.ploc.android.synthetic"
OUTPUT = ROOT / "mobile/android/app/build/uiux-validation"
IMAGES = ("workspace-list.png", "workspace-reconnect.png", "workspace-new-request.png", "workspace-final-navigation.png")
PROFILES = {
    "390": ("390-font1", 1170, 2400, "1.0", "no"),
    "320": ("320-font1.3", 960, 1920, "1.3", "no"),
    "large": ("320-font2-dark", 960, 1920, "2.0", "yes"),
}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--serial", required=True)
    parser.add_argument("--profile", choices=["all", *PROFILES], default="all")
    parser.add_argument("--adb", default=str(Path.home() / "Library/Android/sdk/platform-tools/adb"))
    args = parser.parse_args()
    if not re.fullmatch(r"emulator-\d+", args.serial):
        parser.error("Only an explicitly selected emulator is allowed")
    adb = [args.adb, "-s", args.serial]

    def run(*parts, timeout=20):
        return subprocess.run(adb + list(parts), check=True, capture_output=True, timeout=timeout)

    def text(*parts):
        return run(*parts).stdout.decode().strip()

    avd = text("emu", "avd", "name").splitlines()[0]
    if not avd.startswith("ploc_pair"):
        raise RuntimeError("Refusing an unrelated AVD")
    # Preserve the selected test AVD's settings, including existing overrides.
    size = re.search(r"Override size: (\d+x\d+)", text("shell", "wm", "size"))
    density = re.search(r"Override density: (\d+)", text("shell", "wm", "density"))
    font = text("shell", "settings", "get", "system", "font_scale")
    night = re.search(r"Night mode: (\w+)", text("shell", "cmd", "uimode", "night"))
    if night is None:
        raise RuntimeError("Cannot preserve test AVD night mode")
    OUTPUT.mkdir(parents=True, exist_ok=True)
    results = []
    try:
        for apk in ("apk/debug/app-debug.apk", "apk/androidTest/debug/app-debug-androidTest.apk"):
            run("install", "-r", str(ROOT / "mobile/android/app/build/outputs" / apk), timeout=40)
        for name, width, height, scale, mode in (PROFILES.values() if args.profile == "all" else [PROFILES[args.profile]]):
            run("shell", "wm", "size", f"{width}x{height}")
            run("shell", "wm", "density", "480")
            run("shell", "settings", "put", "system", "font_scale", scale)
            run("shell", "cmd", "uimode", "night", mode)
            run("shell", "am", "force-stop", APP)
            run("shell", "run-as", APP, "rm", "-f", *("files/" + image for image in IMAGES))
            result = run("shell", "am", "instrument", "-w", "-e", "plocSyntheticUi", "true", "-e", "class",
                         "dev.nemory.ploc.android.WorkspaceUiTest", APP + ".test/androidx.test.runner.AndroidJUnitRunner", timeout=120)
            output = (result.stdout + result.stderr).decode()
            (OUTPUT / (name + ".log")).write_text(output)
            passed = "OK (3 tests)" in output
            results.append({"profile": name, "tests": 3, "passed": passed, "avd": avd})
            for image in IMAGES:
                data = subprocess.run(adb + ["exec-out", "run-as", APP, "cat", "files/" + image], capture_output=True, timeout=10)
                if data.returncode == 0 and data.stdout.startswith(b"\x89PNG"):
                    (OUTPUT / (name + "-" + image)).write_bytes(data.stdout)
            print(name + (" PASS" if passed else " FAIL"), flush=True)
            if not passed:
                raise RuntimeError("Inspect " + str(OUTPUT / (name + ".log")))
    finally:
        (OUTPUT / "ui-summary.json").write_text(json.dumps(results, indent=2) + "\n")
        run("shell", "am", "force-stop", APP)
        run("shell", "wm", "size", size.group(1) if size else "reset")
        run("shell", "wm", "density", density.group(1) if density else "reset")
        if font == "null":
            run("shell", "settings", "delete", "system", "font_scale")
        else:
            run("shell", "settings", "put", "system", "font_scale", font)
        run("shell", "cmd", "uimode", "night", night.group(1))


if __name__ == "__main__":
    main()
