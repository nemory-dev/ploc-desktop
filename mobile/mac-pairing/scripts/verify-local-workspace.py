#!/usr/bin/env python3
"""Loopback TLS + signed-device regression for --connected-synthetic only.

No Android, installed model CLI, personal repository, or network service is used.
Build PairingHost separately, then pass its absolute path with --host.
"""
import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import queue
import shutil
import socket
import ssl
import subprocess
import tempfile
import threading
import time
import uuid


def run(*args, input_bytes=None):
    return subprocess.run(args, input=input_bytes, check=True, capture_output=True, timeout=15).stdout


class Host:
    def __init__(self, executable, root, port=0):
        self.process = subprocess.Popen(
            [str(executable), "--connected-synthetic", "--storage-directory", str(root),
             "--bind", "127.0.0.1", "--advertise", "127.0.0.1", "--port", str(port)],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1)
        try:
            self.lines = queue.Queue()
            def reader():
                for line in self.process.stdout:
                    self.lines.put(line.rstrip())
            threading.Thread(target=reader, daemon=True).start()
            self.until("READY_OFF")
            if port:
                try:
                    with socket.create_connection(("127.0.0.1", port), timeout=1):
                        raise AssertionError("Restart unexpectedly opened the listener")
                except OSError:
                    pass
            ready = self.command("listener-on", "READY ")
            endpoint = ready.split()[1]
            if not endpoint.startswith("https://127.0.0.1:"):
                raise RuntimeError("Refusing non-loopback endpoint")
            self.port = int(endpoint.rsplit(":", 1)[1])
            payload = (root / "gateway" / "pairing-qr.txt").read_text()
            if not payload.startswith("ploc-pair:v1:"):
                raise RuntimeError("Invalid synthetic QR")
            encoded = payload.split(":", 2)[2]
            self.offer = json.loads(base64.urlsafe_b64decode(encoded + "=" * (-len(encoded) % 4)))
            self.pin = base64.b64decode(self.offer["certificate"])
            self.host_id = hashlib.sha256(self.pin).hexdigest()
        except BaseException:
            self.close()
            raise

    def until(self, prefix, timeout=25):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            try:
                line = self.lines.get(timeout=max(0.01, deadline - time.monotonic()))
            except queue.Empty as error:
                raise RuntimeError("Synthetic host response timed out: " + prefix) from error
            if line.startswith(prefix):
                return line
            if line.startswith("FAILED") or line.startswith("Pairing host failed"):
                raise RuntimeError(line)
        raise RuntimeError("Synthetic host response timed out")

    def command(self, value, expected):
        self.process.stdin.write(value + "\n")
        self.process.stdin.flush()
        return self.until(expected)

    def post(self, path, body, lose_response=False, pin=None):
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        context.check_hostname = False
        context.verify_mode = ssl.CERT_NONE
        context.minimum_version = ssl.TLSVersion.TLSv1_2
        with socket.create_connection(("127.0.0.1", self.port), timeout=10) as raw:
            with context.wrap_socket(raw, server_hostname="127.0.0.1") as stream:
                if stream.getpeercert(binary_form=True) != (pin if pin is not None else self.pin):
                    raise ValueError("TLS certificate pin mismatch")
                headers = (f"POST {path} HTTP/1.1\r\nHost: 127.0.0.1\r\n"
                           f"Content-Type: application/json\r\nContent-Length: {len(body)}\r\nConnection: close\r\n\r\n").encode()
                stream.sendall(headers + body)
                if lose_response:
                    # Receive only a transport prefix; the application never decodes the receipt.
                    # This makes the lost-body boundary deterministic without resending execute.
                    if not stream.recv(1):
                        raise RuntimeError("Synthetic response ended before its transport prefix")
                    return None
                data = bytearray()
                while True:
                    chunk = stream.recv(16384)
                    if not chunk:
                        break
                    data.extend(chunk)
                    if len(data) > 1_100_000:
                        raise RuntimeError("Oversized loopback response")
        header, payload = bytes(data).split(b"\r\n\r\n", 1)
        status = int(header.split(b" ", 2)[1])
        return status, json.loads(payload)

    def request(self, key, public_key, value, lose_response=False):
        _, challenge = self.post("/v1/challenge", b"{}")
        body = json.dumps(value, separators=(",", ":")).encode()
        message = ("ploc-device-v1\n" + self.host_id + "\n" + challenge["nonce"] + "\n" + hashlib.sha256(body).hexdigest()).encode()
        signature = run("/usr/bin/openssl", "dgst", "-sha256", "-sign", str(key), input_bytes=message)
        proof = {"publicKey": base64.b64encode(public_key).decode(), "nonce": challenge["nonce"],
                 "body": base64.b64encode(body).decode(), "signature": base64.b64encode(signature).decode()}
        return self.post("/v1/request", json.dumps(proof, separators=(",", ":")).encode(), lose_response)

    def close(self, strict=False):
        forced = False
        if self.process.poll() is None:
            try:
                self.process.stdin.write("quit\n")
                self.process.stdin.flush()
                self.process.wait(timeout=20)
            except (OSError, subprocess.TimeoutExpired):
                forced = True
                self.process.terminate()
                try:
                    self.process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    self.process.kill()
                    self.process.wait(timeout=5)
        if strict and (forced or self.process.returncode != 0):
            raise RuntimeError("Synthetic host required forced cleanup or exited with failure")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", required=True, type=Path)
    args = parser.parse_args()
    executable = args.host.resolve(strict=True)
    helper = executable.parent / "PlocPTYLauncher"
    def dedicated_binary(path):
        return (str(path.resolve()).startswith("/private/tmp/ploc-connected.") and path.is_file()
                and path.stat().st_uid == os.getuid() and not path.stat().st_mode & 0o022
                and os.access(path, os.X_OK))
    if (not args.host.is_absolute() or executable.name != "PairingHost"
            or not dedicated_binary(executable) or not dedicated_binary(helper)):
        parser.error("--host must be PairingHost with its adjacent PlocPTYLauncher in the dedicated /private/tmp/ploc-connected.* scratch directory")
    root = Path(tempfile.mkdtemp(prefix="ploc-connected-e2e-", dir="/private/tmp"))
    os.chmod(root, 0o700)
    hosts = []
    try:
        key = root / "device-key.pem"
        run("/usr/bin/openssl", "ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", str(key))
        os.chmod(key, 0o600)
        public_key = run("/usr/bin/openssl", "ec", "-in", str(key), "-pubout", "-outform", "DER")
        device_id = hashlib.sha256(public_key).hexdigest()
        host = Host(executable, root); hosts.append(host)
        try:
            host.post("/v1/challenge", b"{}", pin=b"unrelated synthetic certificate")
            raise AssertionError("Wrong pin accepted")
        except ValueError:
            pass
        request = lambda value, **kwargs: host.request(key, public_key, value, **kwargs)
        assert request({"operation": "state"})[0] == 403
        assert request({"operation": "pair", "token": host.offer["token"], "name": "Connected loopback synthetic"})[1]["status"] == "pending"
        host.command("approve " + device_id, "APPROVED ")
        status, denied = request({"operation": "state"})
        assert status == 200 and denied["error"]["acceptance"] == "uncertain"
        host.command("share " + device_id, "SHARED ")
        host.command("sharing-on", "SHARING_ON")
        host.command("start", "STARTED ")
        deadline = time.monotonic() + 25
        frame = None
        while time.monotonic() < deadline:
            status, frame = request({"operation": "state"})
            if status == 200 and frame.get("approvals"):
                break
            time.sleep(0.05)
        assert frame and frame["approvals"] and frame["access"]["mode"] == "sharedWorkspace"
        assert frame["snapshot"]["runs"][0]["goal"] == "합성 연결 목표"
        assert "PRIVATE_PROMPT_SENTINEL" not in json.dumps(frame)
        assert "syntheticExecution" not in frame["handshake"]["capabilities"]
        approval = frame["approvals"][0]
        command_id = str(uuid.uuid4())
        command = {"commandID": command_id, "kind": "answerApproval", "storageID": frame["snapshot"]["storageID"],
                   "workspaceID": frame["snapshot"]["workspaceID"], "serviceEpoch": frame["handshake"]["serviceEpoch"],
                   "expectedRevision": frame["snapshot"]["revision"], "runID": approval["scope"]["runID"],
                   "approvalAnswer": {"approvalID": approval["id"], "scope": approval["scope"], "allow": True, "answers": {}}}
        request({"operation": "execute", "accessGeneration": frame["access"]["generation"], "command": command}, lose_response=True)
        receipt = None
        deadline = time.monotonic() + 25
        while time.monotonic() < deadline:
            status, value = request({"operation": "receipt", "commandID": command_id})
            if "error" not in value:
                receipt = value
                if value["delivery"] in ("written", "observed"):
                    break
            time.sleep(0.05)
        assert receipt and receipt["commandID"].lower() == command_id
        assert receipt["payloadHashScheme"] == "sha256" and receipt["commandKind"] == "answerApproval"
        effects = root / "repository" / "synthetic-effects.jsonl"
        deadline = time.monotonic() + 10
        while not effects.exists() and time.monotonic() < deadline:
            time.sleep(0.05)
        effect_lines = effects.read_text().splitlines()
        assert len(effect_lines) == 1 and json.loads(effect_lines[0]) == {"id": 0, "result": {"decision": "accept"}}
        port, old_pin = host.port, host.pin
        host.close(strict=True)
        host = Host(executable, root, port); hosts.append(host)
        assert host.pin == old_pin
        status, off = request({"operation": "state"})
        assert status == 200 and off["error"]["code"] == "accessChanged"
        host.command("sharing-on", "SHARING_ON")
        status, restarted_frame = request({"operation": "state"})
        assert status == 200
        assert restarted_frame["snapshot"]["storageID"] == frame["snapshot"]["storageID"]
        assert restarted_frame["snapshot"]["workspaceID"] == frame["snapshot"]["workspaceID"]
        status, recovered = request({"operation": "receipt", "commandID": command_id})
        assert status == 200 and recovered["commandID"] == receipt["commandID"]
        assert recovered["acceptedServiceEpoch"] == receipt["acceptedServiceEpoch"]
        assert len(effects.read_text().splitlines()) == 1
        host.command("revoke " + device_id, "REVOKED ")
        assert request({"operation": "state"})[0] == 403
        summary = {"tlsLoopback": True, "signedDevice": True, "sameFreshLocalEngine": True,
                   "lostResponseReceiptRecovery": True, "restartListenerOff": True, "restartSharingOff": True,
                   "revoked": True, "syntheticEffects": 1, "realModelsCalled": False}
    finally:
        cleanup_errors = []
        for host in hosts:
            try:
                host.close(strict=True)
            except BaseException as error:
                cleanup_errors.append(error)
        if cleanup_errors:
            raise RuntimeError("Synthetic host cleanup failed; temporary root retained: " + str(root)) from cleanup_errors[0]
        shutil.rmtree(root)
    print(json.dumps(summary))


if __name__ == "__main__":
    main()
