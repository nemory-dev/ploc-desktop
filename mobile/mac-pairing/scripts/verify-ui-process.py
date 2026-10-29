#!/usr/bin/env python3
"""Verify native UI entry starts TLS and drains on SIGTERM; does not assert visual layout."""
import base64
import http.client
import json
from pathlib import Path
import shutil
import ssl
import subprocess
import tempfile
import time

package = Path(__file__).resolve().parents[1]
root = Path(tempfile.mkdtemp(prefix="ploc-pair-ui-smoke-", dir="/private/tmp"))
process = None
try:
    process = subprocess.Popen([str(package / ".build/PlocPairing.app/Contents/MacOS/PairingHost"),
        "--storage-directory", str(root), "--bind", "127.0.0.1", "--advertise", "127.0.0.1", "--ui"],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    deadline = time.monotonic() + 15
    qr = root / "pairing-qr.txt"
    while not qr.exists() and process.poll() is None and time.monotonic() < deadline:
        time.sleep(0.05)
    if not qr.exists():
        raise RuntimeError("UI entry did not start its listener")
    text = qr.read_text().removeprefix("ploc-pair:v1:")
    offer = json.loads(base64.urlsafe_b64decode(text + "=" * (-len(text) % 4)))
    port = int(offer["endpoint"].rsplit(":", 1)[1])
    context = ssl.create_default_context(cafile=str(root / "tls-cert.pem"))
    connection = http.client.HTTPSConnection("127.0.0.1", port, timeout=5, context=context)
    connection.request("POST", "/v1/challenge", body=b"{}", headers={"Content-Type": "application/json"})
    reply = connection.getresponse()
    assert reply.status == 200 and len(base64.b64decode(json.loads(reply.read())["nonce"])) == 32
    connection.close()
    process.terminate()
    assert process.wait(timeout=5) == 0, "UI process did not drain normally"
    print(json.dumps({"nativeUIEntryListenerReady": True, "normalSIGTERMDrain": True, "visualLayoutVerified": False}))
finally:
    if process is not None and process.poll() is None:
        process.kill(); process.wait(timeout=5)
    shutil.rmtree(root)
