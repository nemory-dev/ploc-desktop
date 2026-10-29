#!/usr/bin/env python3
"""Explicit synthetic-only E2E. Approves only its own fresh host + named test device.
Requires an already running dedicated ploc_pair* emulator; never starts a personal AVD.
"""
import argparse
import base64
import json
import os
from pathlib import Path
import queue
import re
import shutil
import subprocess
import tempfile
import threading
import time

REPO = Path(__file__).resolve().parents[3]
HOST = REPO / "mobile/mac-pairing/.build/debug/PairingHost"
OUTPUT = REPO / "mobile/android/app/build/pairing-validation"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--serial", required=True)
    parser.add_argument("--adb", default=str(Path.home() / "Library/Android/sdk/platform-tools/adb"))
    args = parser.parse_args()
    if not re.fullmatch(r"emulator-\d+", args.serial):
        parser.error("Only an explicitly selected emulator is allowed")
    adb = [args.adb, "-s", args.serial]

    def android(*parts, timeout=30):
        return subprocess.run(adb + list(parts), check=True, capture_output=True, text=True, timeout=timeout).stdout

    avd = android("emu", "avd", "name").splitlines()[0].strip()
    if not avd.startswith("ploc_pair"):
        raise RuntimeError("Refusing an unrelated AVD: " + avd)
    OUTPUT.mkdir(parents=True, exist_ok=True)
    root = Path(tempfile.mkdtemp(prefix="ploc-pair-e2e-", dir="/private/tmp"))
    processes = []
    instrument = None

    def start_host(port=0):
        proc = subprocess.Popen([str(HOST), "--storage-directory", str(root), "--bind", "127.0.0.1",
                                 "--advertise", "10.0.2.2", "--port", str(port)],
                                stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                text=True, bufsize=1)
        processes.append(proc)
        lines = queue.Queue()
        def read():
            for line in proc.stdout:
                lines.put(line.rstrip())
        threading.Thread(target=read, daemon=True).start()
        ready = lines.get(timeout=20)
        if not ready.startswith("READY "):
            raise RuntimeError("Host did not become ready: " + ready)
        endpoint = ready.split()[1]
        return proc, lines, int(endpoint.rsplit(":", 1)[1])

    def command(proc, text):
        proc.stdin.write(text + "\n")
        proc.stdin.flush()

    try:
        android("shell", "rm", "-f", "/data/local/tmp/ploc-pair-restarted")
        android("install", "-r", str(REPO / "mobile/android/app/build/outputs/apk/debug/app-debug.apk"))
        android("install", "-r", str(REPO / "mobile/android/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk"))
        android("shell", "run-as", "dev.nemory.ploc.android.synthetic", "rm", "-f", "files/pair-e2e-state")
        proc, lines, port = start_host()
        print("Fresh synthetic Mac TLS host ready", flush=True)
        # A second unrelated but valid certificate verifies that the exact Mac pin matters.
        wrong_key, wrong_pem = root / "wrong-key.pem", root / "wrong-cert.pem"
        subprocess.run(["/usr/bin/openssl", "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256", "-pkeyopt", "ec_param_enc:named_curve",
                        "-nodes", "-days", "1", "-subj", "/CN=Unrelated synthetic host", "-keyout", str(wrong_key),
                        "-out", str(wrong_pem), "-addext", "subjectAltName=IP:10.0.2.2"],
                       check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10)
        os.chmod(wrong_key, 0o600)
        der = subprocess.run(["/usr/bin/openssl", "x509", "-in", str(wrong_pem), "-outform", "DER"],
                             check=True, capture_output=True, timeout=10).stdout
        (root / "wrong-cert-base64").write_text(base64.b64encode(der).decode())
        android("push", str(root / "pairing-qr.png"), "/data/local/tmp/ploc-pair-qr.png")
        android("push", str(root / "wrong-cert-base64"), "/data/local/tmp/ploc-pair-wrong-cert")
        log = open(OUTPUT / "instrumentation.log", "w")
        instrument = subprocess.Popen(adb + ["shell", "am", "instrument", "-w", "-e", "class",
            "dev.nemory.ploc.android.PairingNetworkTest", "-e", "qrFile", "/data/local/tmp/ploc-pair-qr.png",
            "-e", "wrongCert", "/data/local/tmp/ploc-pair-wrong-cert",
            "dev.nemory.ploc.android.synthetic.test/androidx.test.runner.AndroidJUnitRunner"], stdout=log, stderr=subprocess.STDOUT)
        deadline = time.monotonic() + 100
        device = None
        restarted = False
        revoked = False
        while instrument.poll() is None and time.monotonic() < deadline:
            if device is None:
                command(proc, "pending")
                try:
                    while True:
                        line = lines.get_nowait()
                        match = re.fullmatch(r"PENDING ([0-9a-f]{64}) Ploc instrumentation synthetic", line)
                        if match:
                            device = match[1]
                            command(proc, "approve " + device)
                            print("Approved the expected synthetic test device locally", flush=True)
                except queue.Empty:
                    pass
            else:
                state = subprocess.run(adb + ["shell", "run-as", "dev.nemory.ploc.android.synthetic", "cat", "files/pair-e2e-state"], capture_output=True, text=True, timeout=10).stdout.strip() if (root / "synthetic-effects.jsonl").exists() else ""
                if state == "ready-to-restart" and not restarted:
                    command(proc, "quit"); proc.wait(timeout=10)
                    proc, lines, _ = start_host(port)
                    restarted = True
                    android("shell", "touch", "/data/local/tmp/ploc-pair-restarted")
                    print("Restarted Mac host with the same identity, grant and journal", flush=True)
                if state == "ready-to-revoke" and not revoked:
                    command(proc, "revoke " + device); revoked = True
                    print("Revoked the test device locally", flush=True)
            time.sleep(0.3)
        if instrument.poll() is None:
            instrument.terminate()
            raise RuntimeError("Instrumentation timed out")
        log.close()
        output = (OUTPUT / "instrumentation.log").read_text()
        screenshot = subprocess.run(adb + ["exec-out", "run-as", "dev.nemory.ploc.android.synthetic", "cat", "files/pairing-first-screen.png"], capture_output=True, timeout=10)
        if screenshot.returncode == 0 and screenshot.stdout.startswith(b"\x89PNG"):
            (OUTPUT / "first-screen.png").write_bytes(screenshot.stdout)
        if "OK (2 tests)" not in output:
            raise RuntimeError("Instrumentation failed; inspect " + str(OUTPUT / "instrumentation.log"))
        effects = (root / "synthetic-effects.jsonl").read_text().splitlines()
        if len(effects) != 1 or json.loads(effects[0]) != {"id": 0, "result": {"decision": "accept"}}:
            raise RuntimeError("Expected exactly one synthetic child effect")
        summary = {"androidInstrumentationTests": 2, "effects": len(effects), "macRestart": restarted,
                   "deviceRevoked": revoked, "realModelsCalled": False, "avd": avd}
        (OUTPUT / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
        print(json.dumps(summary), flush=True)
    finally:
        if instrument is not None and instrument.poll() is None:
            instrument.terminate(); instrument.wait(timeout=10)
        for proc in processes:
            if proc.poll() is None:
                try:
                    command(proc, "quit"); proc.wait(timeout=10)
                except (OSError, subprocess.TimeoutExpired):
                    proc.terminate(); proc.wait(timeout=10)
        for path in ["/data/local/tmp/ploc-pair-qr.png", "/data/local/tmp/ploc-pair-wrong-cert", "/data/local/tmp/ploc-pair-restarted"]:
            android("shell", "rm", "-f", path)
        shutil.rmtree(root)


if __name__ == "__main__":
    main()
