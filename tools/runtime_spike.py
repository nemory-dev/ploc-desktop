"""Opt-in G0.5 fixture. Only the dedicated signed bundle/label and UUID root are mutated.

No model/CLI calls, shell initialization, launchctl bootstrap, BTM reset, or global settings.
Evidence contains synthetic PIDs, environment key names, and booleans, never environment values.
"""
import fcntl
import json
import os
from pathlib import Path
import plistlib
import re
import select
import shutil
import stat
import subprocess
import tempfile
import sys
import time
import uuid
from contextlib import contextmanager

PROJECT = Path(__file__).resolve().parents[1]
BUNDLE = PROJECT / ".build/PlocRuntimeSpike.app"
BUILD = PROJECT / ".build/runtime-spike-build"
LABEL = "dev.nemory.ploc-desktop.runtime-spike"
CLIENT = BUNDLE / "Contents/MacOS/PlocRuntimeSpike"
EVIDENCE = PROJECT / ".build/runtime-spike-evidence.json"
REPORT = []


@contextmanager
def finalizing(action):
    """Do not let a cleanup failure erase the operation that made cleanup necessary."""
    try:
        yield
    except BaseException as primary:
        try:
            action()
        except BaseException as secondary:
            raise BaseExceptionGroup(
                f"Operation failed ({type(primary).__name__}: {primary}); cleanup failed ({type(secondary).__name__}: {secondary})",
                [primary, secondary]) from None
        raise
    else:
        action()


def reap_controller(controller):
    try:
        if controller.poll() is None:
            try:
                controller.terminate()
            except ProcessLookupError:
                pass  # It exited between poll and signal; communicate must still reap it.
        try:
            controller.communicate(timeout=2)
        except (subprocess.TimeoutExpired, KeyboardInterrupt):
            if controller.poll() is None:
                try:
                    controller.kill()
                except ProcessLookupError:
                    pass
            controller.communicate(timeout=2)
    finally:
        for stream in (controller.stdout, controller.stderr):
            if stream is not None:
                stream.close()


@contextmanager
def owned_controller(arguments):
    controller = subprocess.Popen([str(arg) for arg in arguments], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    with finalizing(lambda: reap_controller(controller)):
        yield controller


def read_controller_ready(controller, timeout=6):
    deadline = time.monotonic() + timeout
    frame = bytearray()
    while len(frame) <= 65536:
        remaining = deadline - time.monotonic()
        if remaining <= 0 or not select.select([controller.stdout], [], [], remaining)[0]:
            raise RuntimeError("Controller ready frame timeout")
        byte = os.read(controller.stdout.fileno(), 1)
        if not byte:
            raise RuntimeError("Controller closed before ready frame")
        if byte == b"\n":
            response = json.loads(frame)
            validate_response("controller-ready", response)
            if response["pid"] != controller.pid:
                raise RuntimeError("Controller ready response PID mismatch")
            return response
        frame.extend(byte)
    raise RuntimeError("Controller ready frame is too large")


def command(args, *, check=True, timeout=20):
    result = subprocess.run([str(arg) for arg in args], capture_output=True, text=True, timeout=timeout)
    if check and result.returncode:
        raise RuntimeError(f"{Path(args[0]).name} exited {result.returncode}: {result.stderr.strip()}")
    return result


def read_report():
    if not EVIDENCE.exists() and not EVIDENCE.is_symlink():
        return []
    metadata = EVIDENCE.lstat()
    if (EVIDENCE.resolve() != EVIDENCE or not stat.S_ISREG(metadata.st_mode)
            or metadata.st_uid != os.getuid() or metadata.st_mode & 0o022):
        raise RuntimeError("Unsafe evidence file; original preserved")
    report = json.loads(EVIDENCE.read_text())
    if (not isinstance(report, list) or any(not isinstance(e, dict) or
            not isinstance(e.get("operation"), str) for e in report)):
        raise RuntimeError("Invalid evidence schema; original preserved")
    return report


def atomic_json(path, value):
    descriptor, temporary = tempfile.mkstemp(prefix=path.name + ".tmp-", dir=path.parent)
    with finalizing(lambda: Path(temporary).unlink(missing_ok=True)):
        with os.fdopen(descriptor, "w") as output:
            json.dump(value, output, indent=2)
            output.write("\n")
            output.flush()
            os.fsync(output.fileno())
        os.replace(temporary, path)


def record(operation, **values):
    event = {"operation": operation, **values}
    report = read_report()  # Refuse to replace corrupt originals, including in the error handler.
    report.append(event)
    atomic_json(EVIDENCE, report)
    REPORT[:] = report
    print(json.dumps(event), flush=True)


@contextmanager
def harness_lock():
    EVIDENCE.parent.mkdir(mode=0o700, exist_ok=True)
    directory_identity(EVIDENCE.parent)
    path = EVIDENCE.with_suffix(".lock")
    descriptor = os.open(path, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW | os.O_CLOEXEC, 0o600)
    try:
        metadata = os.fstat(descriptor)
        if not stat.S_ISREG(metadata.st_mode) or metadata.st_uid != os.getuid() or metadata.st_mode & 0o077:
            raise RuntimeError("Unsafe harness lock")
        try:
            fcntl.flock(descriptor, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise RuntimeError("Spike harness already running") from error
        yield
    finally:
        os.close(descriptor)  # Keep the lock inode so a contender cannot lock a replacement.


def error_details(error):
    details = {"type": type(error).__name__, "message": str(error)}
    if isinstance(error, BaseExceptionGroup):
        details["errors"] = [error_details(child) for child in error.exceptions]
    elif error.__cause__ is not None:
        details["cause"] = error_details(error.__cause__)
    return details


def report_failure(error):
    try:
        record("failed", reason=str(error), error=error_details(error))
    except (Exception, KeyboardInterrupt, BaseExceptionGroup) as storage_error:
        # A new private file preserves the corrupt original and both failure causes.
        details = {"operation": "failed", "error": error_details(error), "evidenceError": error_details(storage_error)}
        descriptor, path = tempfile.mkstemp(prefix=EVIDENCE.name + ".failure-", suffix=".json", dir=EVIDENCE.parent)
        with os.fdopen(descriptor, "w") as output:
            json.dump(details, output, indent=2)
            output.flush()
            os.fsync(output.fileno())
        print(f"Original evidence preserved; failure details: {path}", file=sys.stderr)


def execute():
    try:
        with harness_lock():
            try:
                return main()
            except (Exception, KeyboardInterrupt, BaseExceptionGroup) as error:
                print(f"{type(error).__name__}: {error}", file=sys.stderr)
                try:
                    report_failure(error)
                except (Exception, KeyboardInterrupt, BaseExceptionGroup) as storage_error:
                    print(f"Failure evidence could not be saved: {storage_error}", file=sys.stderr)
                print("Inspect evidence and run cleanup if registration remains.", file=sys.stderr)
                return 1
    except (Exception, KeyboardInterrupt) as error:
        print(f"Harness lock failed: {error}", file=sys.stderr)
        return 1


def valid_integer(value, minimum=0, maximum=2**32 - 1):
    return type(value) is int and minimum <= value <= maximum


def valid_lifetime(value):
    if not isinstance(value, str):
        return False
    try:
        uuid.UUID(value)
        return True
    except ValueError:
        return False


def validate_response(operation, response, allow_failure=False):
    def require(condition):
        if not condition:
            raise RuntimeError(f"Invalid {operation} response schema")
    require(isinstance(response, dict) and type(response.get("ok")) is bool)
    expected = "handshake" if operation == "probe" else operation
    if response["ok"] is False:
        require(allow_failure and response.get("operation") in (expected, "error")
                and isinstance(response.get("detail"), str) and bool(response["detail"]))
        return
    require(response.get("operation") == expected)
    if operation in ("status", "register", "unregister"):
        require(response.get("detail") in ("enabled", "notRegistered", "notFound", "requiresApproval"))
    elif operation in ("expect-rejected", "wrong-service-hash", "wrong-service-identifier", "wrong-service-uid"):
        require(response.get("detail") == "rejected")
    else:
        require(valid_lifetime(response.get("helperLifetime")))
        if operation == "probe":
            require(response.get("detail") == "bootstrapOnly-v1"
                    and valid_integer(response.get("pid"), 2, 2**31 - 1) and valid_integer(response.get("uid")))
        elif operation == "controller-ready":
            require(valid_integer(response.get("pid"), 2, 2**31 - 1))
        elif operation in ("environment", "environment-missing-rg"):
            require(response.get("detail") in ("toolsAvailable", "environmentNeedsAttention"))
            require(isinstance(response.get("tools"), dict) and all(type(response["tools"].get(tool)) is bool
                    for tool in ("git", "rg", "node", "ploc-missing-synthetic-tool")))
        elif operation in ("run-true", "hold-true"):
            require(valid_integer(response.get("childPID"), 2, 2**31 - 1))
            start = response.get("childStart")
            require(isinstance(start, dict) and valid_integer(start.get("startSeconds"), 1, 2**64 - 1)
                    and valid_integer(start.get("startMicroseconds"), 0, 999999))
        elif operation == "drain":
            require(response.get("detail") == "drained-no-owned-child")
        else:
            require(operation == "reject-next-uid")


def validate_controller_responses(responses, ready):
    if len(responses) != 2:
        raise RuntimeError("Controller response sequence must contain hold and drain")
    for operation, response in zip(("hold-true", "drain"), responses):
        validate_response(operation, response)
        if response["helperLifetime"] != ready["helperLifetime"]:
            raise RuntimeError("Controller response helper lifetime mismatch")


def call(operation, binary=CLIENT, check=True, record_errors=None):
    result = command([binary, operation], check=False)
    try:
        response = json.loads(result.stdout)
    except ValueError as error:
        raise RuntimeError(f"{operation}: no JSON response (exit {result.returncode})") from error
    def save():
        action = lambda: record(operation, binary=binary.name, result=response, exit=result.returncode)
        if record_errors is None:
            action()
        else:
            capture(record_errors, operation + " evidence", action)
    with finalizing(save):
        validate_response(operation, response, allow_failure=not check)
        if result.returncode and response["ok"]:
            raise RuntimeError(f"{operation} response contradicts exit {result.returncode}")
        if check and (result.returncode or response["ok"] is not True):
            raise RuntimeError(f"{operation} failed: {response}")
    return response


def root_path():
    config = json.loads((BUNDLE / "Contents/Resources/spike.json").read_text())
    root = validated_root_name(config["root"])
    if type(config["uid"]) is not int or config["uid"] != os.getuid():
        raise RuntimeError("Unexpected spike root owner")
    directory_identity(root, private=True)
    return root


def service_events():
    file = root_path() / "service.jsonl"
    return [json.loads(line) for line in file.read_text().splitlines()] if file.exists() else []


def accepted_count():
    return sum(event["operation"] == "accepted" for event in service_events())


def select_signing_identity(requested=None):
    """Select existing metadata only; never create/import/export identities or alter trust."""
    result = command(["/usr/bin/security", "find-identity", "-v", "-p", "codesigning"])
    identities = [fingerprint for fingerprint, name in
                  re.findall(r'\d+\) ([0-9A-F]{40}) "([^"]+)"', result.stdout)
                  if name.startswith(("Apple Development:", "Mac Developer:", "Developer ID Application:"))]
    identities = list(dict.fromkeys(identities))
    if requested is not None:
        if requested not in identities:
            raise RuntimeError("Requested Apple-issued code-signing identity is not available; no ad-hoc fallback")
        return requested
    if not identities:
        raise RuntimeError("An existing Apple-issued code-signing identity is required. "
                           "Set up Apple Development in Xcode before retrying; no registration was attempted")
    if len(identities) != 1:
        raise RuntimeError("Multiple signing identities: select one with PLOC_SPIKE_SIGNING_IDENTITY (SHA-1)")
    return identities[0]


def selected_tool_paths():
    override = os.environ.get("PLOC_SPIKE_RG_PATH")
    if override is None:
        return {}
    path = Path(override)
    if (not path.is_absolute() or path.name != "rg" or ":" in override or "\0" in override
            or any(part in (".", "..") for part in override.split("/"))
            or not path.is_file() or not os.access(path, os.X_OK)):
        raise RuntimeError("PLOC_SPIKE_RG_PATH must name an existing absolute rg executable; no PATH fallback")
    return {"rg": override}


def sign(path, identifier, identity):
    command(["/usr/bin/codesign", "--force", "--sign", identity, "--timestamp=none", "--identifier", identifier, path])
    command(["/usr/bin/codesign", "--verify", "--strict", path])


def signing_identity(path):
    result = command(["/usr/bin/codesign", "--display", "--verbose=4", path])
    fields = {}
    for line in result.stderr.splitlines():
        key, separator, value = line.partition("=")
        if separator and key in ("Identifier", "CDHash"):
            fields[key] = value
    if set(fields) != {"Identifier", "CDHash"}:
        raise RuntimeError("Missing signed identity")
    return fields


def verify_bundle_signing():
    teams = set()
    for path in [BUNDLE, BUNDLE / "Contents/Helpers/PlocRuntimeSpikeService", BUNDLE / "Contents/Helpers/PlocPTYLauncher"]:
        command(["/usr/bin/codesign", "--verify", "--strict", "-R=anchor apple generic", path])
        metadata = command(["/usr/bin/codesign", "--display", "--verbose=4", path])
        match = re.search(r"^TeamIdentifier=(.+)$", metadata.stderr, re.MULTILINE)
        if not match or match[1] == "not set":
            raise RuntimeError("Missing Apple signing team; registration blocked")
        teams.add(match[1])
    if len(teams) != 1:
        raise RuntimeError("App and helpers must use the same Apple signing team")


def prepare():
    require_no_pending_removal()
    if BUNDLE.exists() or BUNDLE.is_symlink():
        raise RuntimeError("Existing bundle must be inspected and cleaned first")
    identity = select_signing_identity(os.environ.get("PLOC_SPIKE_SIGNING_IDENTITY"))
    tool_paths = selected_tool_paths()
    if label_present():
        raise RuntimeError("A pre-existing label must not be replaced by the spike")
    root = Path("/private/tmp/ploc-runtime-spike-" + str(uuid.uuid4()).upper())
    root.mkdir(mode=0o700)
    for directory in ["MacOS", "Helpers", "Resources", "Library/LaunchAgents"]:
        (BUNDLE / "Contents" / directory).mkdir(parents=True, exist_ok=True)
    info = {"CFBundleIdentifier": LABEL + ".app", "CFBundleExecutable": "PlocRuntimeSpike",
            "CFBundleName": "Ploc Runtime Spike", "CFBundlePackageType": "APPL", "CFBundleVersion": "1",
            "LSMinimumSystemVersion": "14.0", "LSUIElement": True}
    (BUNDLE / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
    (BUNDLE / "Contents/Resources/spike.json").write_text(json.dumps({
        "root": str(root), "uid": os.getuid(), "toolPaths": tool_paths, "signingIdentity": identity}))
    plist = {"Label": LABEL, "BundleProgram": "Contents/Helpers/PlocRuntimeSpikeService",
             "ProgramArguments": ["PlocRuntimeSpikeService", "serve"], "MachServices": {LABEL: True},
             "EnvironmentVariables": {"PLOC_TEST_MODE": "1"}, "ProcessType": "Interactive"}
    (BUNDLE / "Contents/Library/LaunchAgents" / (LABEL + ".plist")).write_bytes(plistlib.dumps(plist))
    for name, source, identifier in [
        ("MacOS/PlocRuntimeSpike", "original", LABEL + ".app"),
        ("MacOS/WrongIdentifier", "original", LABEL + ".wrong"),
        ("MacOS/RebuiltClient", "rebuilt", LABEL + ".app"),
        ("Helpers/PlocRuntimeSpikeService", "original", LABEL + ".service"),
        ("Helpers/PlocPTYLauncher", "launcher", LABEL + ".launcher"),
    ]:
        target = BUNDLE / "Contents" / name
        shutil.copy2(BUILD / source, target)
        sign(target, identifier, identity)
    sign(BUNDLE, LABEL + ".app", identity)
    verify_bundle_signing()
    identities = {name: signing_identity(BUNDLE / "Contents/MacOS" / name)
                  for name in ("PlocRuntimeSpike", "RebuiltClient", "WrongIdentifier")}
    if (identities["PlocRuntimeSpike"]["Identifier"] != identities["RebuiltClient"]["Identifier"]
            or identities["PlocRuntimeSpike"]["CDHash"] == identities["RebuiltClient"]["CDHash"]
            or identities["PlocRuntimeSpike"]["Identifier"] == identities["WrongIdentifier"]["Identifier"]):
        raise RuntimeError("Signing comparison fixtures are not distinct")
    record("signing-identities", identities=identities)
    record("prepared", label=LABEL, root=str(root), bundle=str(BUNDLE), registered=False)
    call("status")


def label_present():
    result = command(["/bin/launchctl", "print", f"gui/{os.getuid()}/{LABEL}"], check=False)
    if result.returncode == 0:
        return True
    if "Could not find service" in result.stderr:
        return False
    raise RuntimeError("Cannot determine label state: " + result.stderr.strip())


def evidence_pids(events):
    pids = set()
    for event in events:
        for key in (["pid"] if event["operation"] == "service-start" else []) + (["childPID"] if "childPID" in event else []):
            pid = event.get(key)
            if type(pid) is not int or pid <= 1:
                raise RuntimeError("Invalid owned PID evidence")
            pids.add(pid)
    return sorted(pids)


def living_pids(pids):
    alive = []
    for pid in pids:
        try:
            os.kill(pid, 0)
            alive.append(pid)
        except ProcessLookupError:
            pass
    return alive


def owned_pids_absent():
    return living_pids(evidence_pids(service_events()))


def validated_root_name(value):
    prefix = "/private/tmp/ploc-runtime-spike-"
    if not isinstance(value, str) or not value.startswith(prefix):
        raise RuntimeError("Unexpected spike root")
    uuid.UUID(value[len(prefix):])
    return Path(value)


def directory_identity(path, private=False):
    metadata = path.lstat()
    if (path.resolve() != path or not stat.S_ISDIR(metadata.st_mode) or metadata.st_uid != os.getuid()
            or metadata.st_mode & (0o077 if private else 0o022)):
        raise RuntimeError("Unsafe spike directory: " + str(path))
    return {"device": metadata.st_dev, "inode": metadata.st_ino}


def validate_cleanup_owner(root):
    directory_identity(BUNDLE)
    for path in [BUNDLE / "Contents/Resources/spike.json", BUNDLE / "Contents/Info.plist",
                 BUNDLE / "Contents/Library/LaunchAgents" / (LABEL + ".plist")]:
        metadata = path.lstat()
        if (path.resolve() != path or not stat.S_ISREG(metadata.st_mode)
                or metadata.st_uid != os.getuid() or metadata.st_mode & 0o022):
            raise RuntimeError("Unsafe spike configuration")
    info = plistlib.loads((BUNDLE / "Contents/Info.plist").read_bytes())
    agent = plistlib.loads((BUNDLE / "Contents/Library/LaunchAgents" / (LABEL + ".plist")).read_bytes())
    if (info.get("CFBundleIdentifier") != LABEL + ".app" or agent.get("Label") != LABEL
            or agent.get("BundleProgram") != "Contents/Helpers/PlocRuntimeSpikeService"
            or agent.get("MachServices") != {LABEL: True}):
        raise RuntimeError("Unexpected spike bundle or label")
    directory_identity(root, private=True)


def cleanup_manifest_path():
    return EVIDENCE.with_name("runtime-spike-cleanup.json")


def require_no_pending_removal():
    path = cleanup_manifest_path()
    if path.exists() or path.is_symlink():
        raise RuntimeError("Pending artifact removal; inspect and resume cleanup before a new trial")


def read_removal_manifest():
    path = cleanup_manifest_path()
    if not path.exists() and not path.is_symlink():
        return None
    metadata = path.lstat()
    if (path.resolve() != path or not stat.S_ISREG(metadata.st_mode)
            or metadata.st_uid != os.getuid() or metadata.st_mode & 0o077):
        raise RuntimeError("Unsafe removal manifest")
    manifest = json.loads(path.read_text())
    if (not isinstance(manifest, dict) or manifest.get("version") != 1 or manifest.get("label") != LABEL
            or type(manifest.get("uid")) is not int or manifest["uid"] != os.getuid()
            or manifest.get("status") not in ("notRegistered", "notFound")):
        raise RuntimeError("Invalid removal manifest")
    root = validated_root_name(manifest.get("root"))
    if manifest.get("bundle") != str(BUNDLE) or manifest.get("build") != str(BUILD):
        raise RuntimeError("Removal manifest paths mismatch")
    identities = manifest.get("identities")
    if not isinstance(identities, dict) or set(identities) != {str(root), str(BUNDLE), str(BUILD)}:
        raise RuntimeError("Invalid removal identities")
    for identity in identities.values():
        if identity is not None and (not isinstance(identity, dict) or set(identity) != {"device", "inode"}
                or any(type(value) is not int or value < 0 for value in identity.values())):
            raise RuntimeError("Invalid removal identity")
    pids = manifest.get("pids")
    if not isinstance(pids, list) or any(type(pid) is not int or pid <= 1 for pid in pids):
        raise RuntimeError("Invalid removal PID evidence")
    return manifest


def artifact_identities(root):
    identities = {}
    for path in [root, BUNDLE, BUILD]:
        identities[str(path)] = directory_identity(path, private=path == root) if path.exists() or path.is_symlink() else None
    return identities


def persist_removal_manifest(root, status, errors, identities):
    if artifact_identities(root) != identities:
        raise RuntimeError("Artifact identity changed before removal checkpoint")
    manifest = {"version": 1, "label": LABEL, "uid": os.getuid(), "root": str(root),
                "bundle": str(BUNDLE), "build": str(BUILD), "status": status, "identities": identities,
                "pids": evidence_pids(service_events()), "priorErrors": [error_details(error) for error in errors]}
    atomic_json(cleanup_manifest_path(), manifest)
    return manifest


def remove_artifacts(manifest):
    root = validated_root_name(manifest["root"])
    paths = [root, BUNDLE, BUILD]
    # Validate every remaining directory before deleting any; missing artifacts are resumable.
    for path in paths:
        if path.exists() or path.is_symlink():
            if directory_identity(path, private=path == root) != manifest["identities"][str(path)]:
                raise RuntimeError("Artifact identity changed; removal refused: " + str(path))
    verify_absence(pids=manifest["pids"])  # Read-only checks; never re-register/unregister on file retry.
    errors = []
    for path in paths:
        if path.exists() or path.is_symlink():
            def remove(path=path):
                if directory_identity(path, private=path == root) != manifest["identities"][str(path)]:
                    raise RuntimeError("Artifact identity changed immediately before removal: " + str(path))
                shutil.rmtree(path)
            capture(errors, "remove " + path.name, remove)
    if not errors:
        record("artifacts-removed", rootExists=root.exists(), bundleExists=BUNDLE.exists(), buildExists=BUILD.exists(),
               priorErrors=manifest.get("priorErrors", []))
        cleanup_manifest_path().unlink()
    raise_cleanup_errors(errors)


def capture(errors, stage, action):
    """Continue independent cleanup stages while preserving cancellation and its cause."""
    try:
        return action()
    except (Exception, KeyboardInterrupt, BaseExceptionGroup) as error:
        errors.append(BaseExceptionGroup(f"{stage}: {type(error).__name__}: {error}", [error]))
        return None


def raise_cleanup_errors(errors):
    if errors:
        raise BaseExceptionGroup("Cleanup errors: " + "; ".join(str(e) for e in errors), errors)


def verify_absence(pids=None):
    for _ in range(100):
        alive = owned_pids_absent() if pids is None else living_pids(pids)
        present = label_present()
        if not alive and not present:
            break
        time.sleep(0.05)
    else:
        raise RuntimeError(f"Cleanup incomplete: label={present}, live owned PIDs={alive}")
    processes = command(["/bin/ps", "-axo", "pid=,command="]).stdout.splitlines()
    if any(str(BUNDLE) + "/Contents/" in line for line in processes):
        raise RuntimeError("Bundle process remains after unregister")
    return True


def cleanup():
    manifest = read_removal_manifest()
    if manifest is not None:
        remove_artifacts(manifest)
        return
    root = root_path()  # Ownership errors must stop before ANY service mutation.
    validate_cleanup_owner(root)
    errors = []
    identities = capture(errors, "artifact identities", lambda: artifact_identities(root))
    state = capture(errors, "status", lambda: call("status", record_errors=errors)["detail"])
    if state == "requiresApproval":
        capture(errors, "pending evidence", lambda: record("blocked", reason="requiresApproval; preserved for user"))
        raise_cleanup_errors(errors)
        return 3
    events = capture(errors, "service evidence", service_events)
    lifetime = capture(errors, "helper lifetime", lambda: current_lifetime(events)) if events else None
    if state == "enabled" and events:
        def drain():
            if lifetime is None:
                raise RuntimeError("Missing current helper lifetime; cannot confirm drain ACK")
            if paired_drain_ack(root, events, lifetime):
                return True
            capture(errors, "drain attempt evidence", lambda: record("drain-attempt", root=str(root), helperLifetime=lifetime))
            response = call("drain", record_errors=errors)
            require_drain_ack(response, lifetime)
            if current_lifetime(service_events()) != lifetime:
                raise RuntimeError("Helper lifetime changed while receiving drain ACK")
            record("drain-ack", root=str(root), helperLifetime=lifetime)
            return True
        if capture(errors, "graceful drain", drain) is None:
            capture(errors, "drain failure evidence", lambda: record(
                "drain-failed", root=str(root), helperLifetime=lifetime, reason=str(errors[-1])))
    # Even observation/recording/cancellation failures cannot skip this exact registration.
    status = capture(errors, "unregister", lambda: call("unregister", record_errors=errors)["detail"])
    if status not in ("notRegistered", "notFound"):
        errors.append(RuntimeError("Registration removal was not confirmed"))
    absent = capture(errors, "residual verification", verify_absence)
    if status in ("notRegistered", "notFound") and absent and events is not None:
        def preserve_evidence():
            record("service-evidence", events=service_events())
            record("cleanup-verified", status=status, labelPresent=False, ownedPIDsAlive=[], bundleProcesses=0)
            return True
        if capture(errors, "cleanup evidence", preserve_evidence) and identities is not None:
            manifest = capture(errors, "removal checkpoint", lambda: persist_removal_manifest(root, status, errors, identities))
            if manifest is not None:
                capture(errors, "artifact removal", lambda: remove_artifacts(manifest))
    raise_cleanup_errors(errors)


def current_lifetime(events):
    starts = [event for event in events if event.get("operation") == "service-start"]
    lifetime = starts[-1].get("helperLifetime") if starts else None
    if not isinstance(lifetime, str):
        raise RuntimeError("Missing current helper lifetime")
    try:
        uuid.UUID(lifetime)
    except ValueError as error:
        raise RuntimeError("Invalid helper lifetime") from error
    return lifetime


def paired_drain_ack(root, events, lifetime):
    start = max(i for i, event in enumerate(events) if event.get("operation") == "service-start")
    drained = any(event.get("operation") == "drain" and event.get("ok") is True
                  and event.get("helperLifetime") == lifetime for event in events[start + 1:])
    receipts = [event for event in REPORT if event.get("root") == str(root)
                and event.get("helperLifetime") == lifetime
                and event.get("operation") in ("drain-ack", "drain-attempt", "drain-failed")]
    return drained and bool(receipts) and receipts[-1]["operation"] == "drain-ack"


def require_drain_ack(response, lifetime=None):
    if (not isinstance(response, dict) or response.get("operation") != "drain" or response.get("ok") is not True
            or response.get("detail") != "drained-no-owned-child"):
        raise RuntimeError("Missing successful client drain ACK")
    if lifetime is not None and response.get("helperLifetime") != lifetime:
        raise RuntimeError("Drain ACK helper lifetime mismatch")


def run():
    require_no_pending_removal()
    root_path()
    config = json.loads((BUNDLE / "Contents/Resources/spike.json").read_text())
    identity = select_signing_identity(config.get("signingIdentity"))
    verify_bundle_signing()
    cleanup_needed = False
    preserve_pending = False
    registration_unknown = False

    def finish():
        nonlocal preserve_pending
        if not cleanup_needed or preserve_pending:
            return
        if registration_unknown:
            # A lost reply may still have installed a user-approval-pending job.
            # Preserve that state when it can be observed; never auto-approve it.
            observation_error = None
            try:
                preserve_pending = call("status")["detail"] == "requiresApproval"
            except (Exception, KeyboardInterrupt) as error:
                observation_error = error
            if preserve_pending:
                record("blocked", reason="requiresApproval after lost registration reply; preserved for user")
                return
            if observation_error is not None:
                with finalizing(cleanup):
                    raise RuntimeError(f"Registration status verification failed: {observation_error}") from observation_error
        if cleanup() == 3:
            preserve_pending = True

    with finalizing(finish):
        state = call("status")["detail"]
        if state in ("notRegistered", "notFound"):
            if label_present():
                raise RuntimeError("A pre-existing label must not be replaced by the spike")
            cleanup_needed = True
            registration_unknown = True  # Set BEFORE the request, including timeout/cancellation.
            response = call("register", check=False)
            state = call("status")["detail"]
            registration_unknown = False
            if state == "requiresApproval":
                preserve_pending = True
            if response.get("ok") is not True and not preserve_pending:
                raise RuntimeError("Registration failed")
        if state == "requiresApproval":
            preserve_pending = True
            record("blocked", reason="requiresApproval; user must choose in System Settings; no bypass")
            return 3
        if state != "enabled":
            raise RuntimeError("Unexpected registration status: " + state)
        cleanup_needed = True
        run_checks(identity)
    return 3 if preserve_pending else 0


def run_checks(identity):
    probe = call("probe")
    if probe.get("pid") == os.getpid() or probe.get("uid") != os.getuid():
        raise RuntimeError("Expected a separate same-UID helper")
    environment = call("environment")
    if (environment.get("detail") != "toolsAvailable"
            or not all(environment["tools"][tool] for tool in ("git", "rg", "node"))
            or environment["tools"]["ploc-missing-synthetic-tool"]):
        raise RuntimeError("Tool discovery boundary failed")
    missing = call("environment-missing-rg")
    if missing.get("detail") != "environmentNeedsAttention" or missing["tools"]["rg"]:
        raise RuntimeError("Missing explicit rg must not silently fall back to PATH")
    call("run-true")
    for name in ["WrongIdentifier", "RebuiltClient"]:
        before = accepted_count()
        call("expect-rejected", BUNDLE / "Contents/MacOS" / name)
        if accepted_count() != before:
            raise RuntimeError("An invalid client reached the listener delegate")
        call("probe")  # A failed negative probe is meaningful only while the real helper still answers.
    for mismatch in ["hash", "identifier", "uid"]:
        call("wrong-service-" + mismatch)
        call("probe")
    call("reject-next-uid")
    before = accepted_count()
    call("expect-rejected")
    if accepted_count() != before:
        raise RuntimeError("Wrong expected UID was admitted")
    call("probe")
    # Preserve a live old-generation client, not a self-referential copy inside the signed app.
    with owned_controller([CLIENT, "rebuild-controller"]) as controller:
        ready = read_controller_ready(controller)
        record("rebuild-controller", result=ready)
        replacement = CLIENT.with_name("ReplacementClient")
        shutil.copy2(BUNDLE / "Contents/MacOS/RebuiltClient", replacement)
        os.replace(replacement, CLIENT)
        sign(BUNDLE, LABEL + ".app", identity)
        record("rebuilt-installed", identity=signing_identity(CLIENT))
        call("status")
        before = accepted_count()
        call("expect-rejected")
        if accepted_count() != before:
            raise RuntimeError("Rebuilt app unexpectedly matched the old pin")
        # Only a ready controller with completed negative checks may enter hold/drain.
        record("drain-attempt", root=str(root_path()), helperLifetime=ready["helperLifetime"])
        (root_path() / "controller-go").touch(mode=0o600)
        output, errors = controller.communicate(timeout=15)
        responses = []
        for line in output.splitlines():
            response = json.loads(line)
            responses.append(response)
            record("rebuild-controller", result=response)
        if controller.returncode:
            raise RuntimeError(f"Rebuild controller failed: exit {controller.returncode}; {errors!r}")
        validate_controller_responses(responses, ready)
        lifetime = ready["helperLifetime"]
        require_drain_ack(responses[-1] if responses else {}, lifetime)
        if current_lifetime(service_events()) != lifetime:
            raise RuntimeError("Helper lifetime changed while receiving controller drain ACK")
        record("drain-ack", root=str(root_path()), helperLifetime=lifetime)
    held = next(e for e in reversed(service_events()) if e["operation"] == "hold-true")
    try:
        os.kill(held["childPID"], 0)
        raise RuntimeError("Held child survived drain")
    except ProcessLookupError:
        pass
    call("expect-rejected")
    record("checks-passed", modelCalls=0)

def main():
    action = sys.argv[1] if len(sys.argv) == 2 else "help"
    try:
        REPORT[:] = read_report()
    except (Exception, KeyboardInterrupt) as error:
        REPORT.clear()  # Never reuse cached ACKs when the durable report cannot be read.
        if action == "cleanup":
            with finalizing(cleanup):
                raise error
        raise
    if action == "preflight":
        select_signing_identity(os.environ.get("PLOC_SPIKE_SIGNING_IDENTITY"))
        selected_tool_paths()
        record("preflight-passed", appleIdentityAvailable=True, registered=False)
    elif action == "prepare":
        prepare()
    elif action == "run":
        return run()
    elif action == "cleanup":
        return cleanup() or 0
    elif action == "status":
        call("status")
        record("launchd-status", labelPresent=label_present())
    else:
        raise RuntimeError("Expected preflight, prepare, run, cleanup, or status")
    return 0


if __name__ == "__main__":
    sys.exit(execute())
