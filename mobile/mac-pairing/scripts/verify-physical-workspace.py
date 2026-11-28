#!/usr/bin/env python3
"""Opt-in physical Android + same-LAN synthetic workspace verification.

No adb reverse, screen/logcat collection, saved-host writes, data clear, uninstall,
network setting changes, installed CLI or model calls. Requires a named device.
"""
import argparse
import importlib.util
import ipaddress
import json
import os
from pathlib import Path
import queue
import re
import shutil
import socket
import subprocess
import tempfile
import threading
import time
import uuid

REPO = Path(__file__).resolve().parents[3]
PACKAGE = "dev.nemory.ploc.android.synthetic"
SPEC = importlib.util.spec_from_file_location("local_workspace_driver", Path(__file__).with_name("verify-local-workspace.py"))
LOCAL = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(LOCAL)


def private_lan(value):
    address = ipaddress.IPv4Address(value)
    return any(address in ipaddress.ip_network(network) for network in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"))


class PhysicalHost(LOCAL.Host):
    def __init__(self, executable, root, address, port=0, enable=True):
        self.process = subprocess.Popen([str(executable), "--physical-device-synthetic", "--storage-directory", str(root),
            "--bind", address, "--advertise", address, "--port", str(port)],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1)
        self.lines = queue.Queue()
        def reader():
            for line in self.process.stdout:
                self.lines.put(line.rstrip())
        threading.Thread(target=reader, daemon=True).start()
        try:
            self.until("READY_OFF")
            if port:
                try:
                    with socket.create_connection((address, port), timeout=1):
                        raise AssertionError("Restart opened listener without explicit action")
                except OSError:
                    pass
            self.port = port
            if enable:
                self.listen()
        except BaseException:
            self.close()
            raise

    def listen(self):
        self.port = int(self.command("listener-on", "READY ").rsplit(":", 1)[1])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", required=True)
    parser.add_argument("--lan-ip", required=True)
    parser.add_argument("--host", required=True, type=Path)
    parser.add_argument("--adb", default=str(Path.home() / "Library/Android/sdk/platform-tools/adb"))
    parser.add_argument("--allow-physical-synthetic", action="store_true")
    parser.add_argument("--approval-scenario", choices=("foreground", "scan-result-before-start", "background", "permissions-after", "cancel"),
                        help="Only exercise the real ViewModel pairing lifecycle; starts no task")
    args = parser.parse_args()
    if not args.allow_physical_synthetic or not re.fullmatch(r"[A-Za-z0-9._:-]+", args.serial) or args.serial.startswith("emulator-"):
        parser.error("Explicit physical serial and --allow-physical-synthetic required")
    if not private_lan(args.lan_ip):
        parser.error("Explicit RFC1918 LAN IP required")
    executable = args.host.resolve(strict=True)
    for path in (executable, executable.parent / "PlocPTYLauncher"):
        if not (str(path).startswith("/private/tmp/ploc-connected.") and path.is_file() and path.stat().st_uid == os.getuid()
                and not path.stat().st_mode & 0o022 and os.access(path, os.X_OK)):
            parser.error("Dedicated owner-only scratch binaries required")
    if executable.name != "PairingHost":
        parser.error("Expected PairingHost")
    adb = [args.adb, "-s", args.serial]
    def android(*parts, timeout=30, check=True):
        return subprocess.run(adb + list(parts), check=check, capture_output=True, text=True, timeout=timeout)
    if android("get-state").stdout.strip() != "device" or android("shell", "getprop", "ro.kernel.qemu").stdout.strip() == "1":
        raise RuntimeError("Selected authorized physical device required")
    root = Path(tempfile.mkdtemp(prefix="ploc-physical-g6-", dir="/private/tmp"))
    os.chmod(root, 0o700)
    session = str(uuid.uuid4())
    phone_root = "/data/local/tmp/ploc-g6-" + session
    app_root = "no_backup/ploc-g6-" + session
    hosts = []
    instrument = None
    logs = []
    def read_app(name):
        return android("shell", "run-as", PACKAGE, "cat", app_root + "/" + name, check=False).stdout.strip()
    def saved_hashes():
        return {path: android("shell", "run-as", PACKAGE, "sha256sum", path, check=False).stdout.strip()
                for path in ("shared_prefs/paired-host-v1.xml", "no_backup/runtime-pending-v1.json")}
    def run_test(method):
        log_path = root / (method + ".log")
        logs.append(log_path)
        log = log_path.open("w")
        arguments = adb + ["shell", "am", "instrument", "-w", "-e", "class",
            "dev.nemory.ploc.android.PhysicalDeviceWorkspaceTest#" + method,
            "-e", "physicalSynthetic", "true", "-e", "session", session,
            "-e", "qrFile", phone_root + "/offer.txt"]
        if args.approval_scenario:
            arguments += ["-e", "approvalScenario", args.approval_scenario]
        process = subprocess.Popen(arguments + [PACKAGE + ".test/androidx.test.runner.AndroidJUnitRunner"], stdout=log, stderr=subprocess.STDOUT)
        log.close()
        return process
    def check_test(process, path):
        process.wait(timeout=10)
        output = path.read_text()
        if process.returncode != 0 or "OK (1 test)" not in output:
            raise RuntimeError("Physical instrumentation failed; inspect " + str(path))
    try:
        original = saved_hashes()
        android("install", "-r", str(REPO / "mobile/android/app/build/outputs/apk/debug/app-debug.apk"))
        android("install", "-r", str(REPO / "mobile/android/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk"))
        if original != saved_hashes():
            raise RuntimeError("APK update changed an existing saved host or pending record")
        android("shell", "mkdir", phone_root)
        host = PhysicalHost(executable, root, args.lan_ip); hosts.append(host)
        android("push", str(root / "gateway/pairing-qr.txt"), phone_root + "/offer.txt")
        if args.approval_scenario:
            instrument = run_test("approvalLifecycle")
            deadline = time.monotonic() + 90
            handled = set()
            while instrument.poll() is None and time.monotonic() < deadline:
                stage = read_app("stage")
                if stage and stage not in handled:
                    if stage == "approval-waiting":
                        device = read_app("device")
                        if not re.fullmatch(r"[0-9a-f]{64}", device):
                            raise RuntimeError("Invalid test device fingerprint")
                        if host.command("pending", "PENDING ").split()[1] != device:
                            raise RuntimeError("Host and ViewModel full device fingerprints differ")
                        host.command("approve " + device, "APPROVED ")
                        if args.approval_scenario != "permissions-after":
                            host.command("permissions " + device + " read", "PERMISSIONS_SAVED")
                            host.command("sharing-on", "SHARING_ON")
                        android("shell", "run-as", PACKAGE, "touch", app_root + "/approval-released")
                    elif stage == "identity-only-blocked":
                        host.command("permissions " + device + " read", "PERMISSIONS_SAVED")
                        host.command("sharing-on", "SHARING_ON")
                        android("shell", "run-as", PACKAGE, "touch", app_root + "/permission-released")
                    elif stage == "cancel-confirmed":
                        host.command("qr", "QR_RENEWED")
                        android("push", str(root / "gateway/pairing-qr.txt"), phone_root + "/offer.txt")
                        android("shell", "run-as", PACKAGE, "touch", app_root + "/rescan-ready")
                    handled.add(stage)
                    print("Approval lifecycle: " + stage, flush=True)
                time.sleep(0.2)
            check_test(instrument, logs[-1])
            if read_app("stage") != "approval-complete":
                raise RuntimeError("Approval completion checkpoint missing")
            if (root / "repository/synthetic-effects.jsonl").exists():
                raise RuntimeError("Pairing-only test unexpectedly created a task effect")
            if original != saved_hashes():
                raise RuntimeError("Existing paired host or pending record changed")
            summary = {"approvalScenario": args.approval_scenario, "physicalAndroidTests": 1,
                "realViewModel": True, "sameLAN": True, "fullDeviceFingerprintMatched": True,
                "syntheticEffects": 0, "realModelsCalled": False,
                "existingSavedConnectionAndPendingUnchanged": True, "cameraScanTested": False}
            (root / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
            print(json.dumps(summary), flush=True)
            return
        instrument = run_test("pairReadOnlyAndLoseReply")
        deadline = time.monotonic() + 150
        device = None
        handled = set()
        while instrument.poll() is None and time.monotonic() < deadline:
            stage = read_app("stage")
            if stage and stage not in handled:
                if stage == "paired":
                    device = read_app("device")
                    if not re.fullmatch(r"[0-9a-f]{64}", device):
                        raise RuntimeError("Invalid test device fingerprint")
                    pending = host.command("pending", "PENDING ").split()[1]
                    if pending != device:
                        raise RuntimeError("Host and Keystore device fingerprints differ")
                    host.command("approve " + device, "APPROVED ")
                elif stage == "identity-only-confirmed":
                    host.command("permissions " + device + " read", "PERMISSIONS_SAVED")
                    host.command("sharing-on", "SHARING_ON")
                    host.command("start", "STARTED ")
                elif stage == "read-only-confirmed":
                    host.command("permissions " + device + " read,respond", "PERMISSIONS_SAVED")
                handled.add(stage)
                print("Physical LAN: " + stage, flush=True)
            time.sleep(0.2)
        check_test(instrument, logs[-1])
        if read_app("stage") != "lost-response-persisted":
            raise RuntimeError("Persistent lost response checkpoint missing")
        instrument = run_test("newProcessRecoversReceiptAndChecksInterruptRestartRevoke")
        deadline = time.monotonic() + 180
        while instrument.poll() is None and time.monotonic() < deadline:
            stage = read_app("stage")
            if stage and stage not in handled:
                if stage == "receipt-recovered":
                    host.command("start", "STARTED ")
                elif stage == "respond-only-confirmed":
                    host.command("permissions " + device + " read,interrupt", "PERMISSIONS_SAVED")
                elif stage == "ready-for-off":
                    host.command("sharing-off", "SHARING_OFF")
                elif stage == "off-observed":
                    port = host.port
                    host.close(strict=True)
                    host = PhysicalHost(executable, root, args.lan_ip, port); hosts.append(host)
                    android("shell", "run-as", PACKAGE, "touch", app_root + "/host-restarted")
                elif stage == "restart-off-confirmed":
                    host.command("sharing-on", "SHARING_ON")
                elif stage == "ready-to-revoke":
                    host.command("revoke " + device, "REVOKED ")
                handled.add(stage)
                print("Physical LAN: " + stage, flush=True)
            time.sleep(0.2)
        check_test(instrument, logs[-1])
        if read_app("stage") != "complete":
            raise RuntimeError("Physical completion checkpoint missing")
        effects = (root / "repository/synthetic-effects.jsonl").read_text().splitlines()
        if len(effects) != 1 or json.loads(effects[0]) != {"id": 0, "result": {"decision": "accept"}}:
            raise RuntimeError("Expected exactly one accepted synthetic effect")
        if original != saved_hashes():
            raise RuntimeError("Existing paired host or pending record changed")
        summary = {"physicalAndroidTests": 2, "sameLAN": True, "adbReverse": False,
            "keystoreSurvivedNewProcess": True, "readOnlyAndSeparateControls": True,
            "responseLossReceiptOnlyRecovery": True, "restartListenerAndSharingOff": True,
            "revoked": True, "syntheticEffects": 1, "realModelsCalled": False,
            "existingSavedConnectionAndPendingUnchanged": True, "cameraScanTested": False}
        (root / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
        print(json.dumps(summary), flush=True)
    finally:
        if instrument is not None and instrument.poll() is None:
            # Stop only the instrumentation process owned by this test, never other apps.
            android("shell", "am", "force-stop", PACKAGE)
            instrument.wait(timeout=10)
        for host in hosts:
            host.close(strict=True)
        android("shell", "run-as", PACKAGE, "rm", "-r", app_root, check=False)
        android("shell", "rm", "-r", phone_root, check=False)
        # Keep only bounded synthetic results; dispose of this run's private gateway keys/offer.
        for name in ("gateway", "repository", "workspace", "locks"):
            path = root / name
            if path.exists():
                shutil.rmtree(path)
        print("Physical verification results: " + str(root), flush=True)


if __name__ == "__main__":
    main()
