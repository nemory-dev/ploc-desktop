import json
import plistlib
import shutil
import subprocess
import uuid
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from unittest.mock import MagicMock
from contextlib import ExitStack
import os
import sys
from contextlib import contextmanager

import process_guard  # Keep even filtered runs from starting real tools/services accidentally.
from tools import runtime_spike as spike


class RuntimeSpikeSigningTests(unittest.TestCase):
    def identities(self, lines):
        return patch.object(spike, "command", return_value=subprocess.CompletedProcess([], 0, lines, ""))

    def test_no_identity_or_adhoc_never_reaches_signing(self):
        with self.identities("0 valid identities found"), self.assertRaisesRegex(RuntimeError, "Apple-issued"):
            spike.select_signing_identity()
        with self.identities("0 valid identities found"), self.assertRaisesRegex(RuntimeError, "Apple-issued"):
            spike.select_signing_identity("-")

    def test_selects_existing_apple_identity_without_exposing_or_importing_keys(self):
        fingerprint = "A" * 40
        with self.identities(f'1) {fingerprint} "Apple Development: Synthetic (TEST)"') as command:
            self.assertEqual(spike.select_signing_identity(), fingerprint)
            self.assertEqual(spike.select_signing_identity(fingerprint), fingerprint)
        self.assertEqual(command.call_args.args[0], ["/usr/bin/security", "find-identity", "-v", "-p", "codesigning"])

    def test_ambiguous_and_unavailable_identity_fail_closed(self):
        one, two = "A" * 40, "B" * 40
        with self.identities(f'1) {one} "Apple Development: Synthetic"\n2) {two} "Developer ID Application: Synthetic"'):
            with self.assertRaisesRegex(RuntimeError, "PLOC_SPIKE_SIGNING_IDENTITY"):
                spike.select_signing_identity()
            self.assertEqual(spike.select_signing_identity(two), two)
            with self.assertRaisesRegex(RuntimeError, "Apple-issued"):
                spike.select_signing_identity("C" * 40)
        with self.identities(f'1) {one} "Self-signed Synthetic"'), self.assertRaisesRegex(RuntimeError, "Apple-issued"):
            spike.select_signing_identity()

    def test_prepare_checks_identity_before_creating_artifacts(self):
        with patch.object(spike, "select_signing_identity", side_effect=RuntimeError("Apple-issued identity required")), \
             patch.object(spike.Path, "mkdir") as mkdir:
            with self.assertRaisesRegex(RuntimeError, "Apple-issued"):
                spike.prepare()
            mkdir.assert_not_called()

    def test_internal_drain_or_empty_response_does_not_count_as_ack(self):
        for response in [{}, {"operation": "hold-true", "ok": True},
                         {"operation": "drain", "ok": False, "detail": "drained-no-owned-child"}]:
            with self.assertRaisesRegex(RuntimeError, "drain ACK"):
                spike.require_drain_ack(response)
        spike.require_drain_ack({"operation": "drain", "ok": True, "detail": "drained-no-owned-child"})

    def test_explicit_rg_is_validated_without_execution_or_ambient_path(self):
        with patch.dict(spike.os.environ, {"PATH": "/ambient"}, clear=True):
            self.assertEqual(spike.selected_tool_paths(), {})
        with tempfile.TemporaryDirectory() as directory:
            rg = Path(directory) / "rg"
            rg.write_text("synthetic; never executed")
            rg.chmod(0o700)
            with patch.dict(spike.os.environ, {"PLOC_SPIKE_RG_PATH": str(rg)}, clear=True):
                self.assertEqual(spike.selected_tool_paths(), {"rg": str(rg)})
                rg.chmod(0o600)
                with self.assertRaisesRegex(RuntimeError, "no PATH fallback"):
                    spike.selected_tool_paths()
            for invalid in ["rg", "", "/usr/bin/true", "/missing/rg", str(rg.parent / ".." / "rg")]:
                with patch.dict(spike.os.environ, {"PLOC_SPIKE_RG_PATH": invalid}, clear=True), \
                     self.assertRaisesRegex(RuntimeError, "no PATH fallback"):
                    spike.selected_tool_paths()

    def test_registration_preflight_rejects_invalid_chain_or_mixed_teams(self):
        with patch.object(spike, "command", side_effect=RuntimeError("invalid chain")), \
             self.assertRaisesRegex(RuntimeError, "invalid chain"):
            spike.verify_bundle_signing()
        def metadata(args, **kwargs):
            team = "OTHER" if str(args[-1]).endswith("PlocPTYLauncher") else "SYNTHETIC"
            return subprocess.CompletedProcess(args, 0, "", f"TeamIdentifier={team}\n")
        with patch.object(spike, "command", side_effect=metadata), \
             self.assertRaisesRegex(RuntimeError, "same Apple signing team"):
            spike.verify_bundle_signing()


class RuntimeSpikeLifecycleTests(unittest.TestCase):
    @contextmanager
    def mocked_run(self, states, register_error=None, cleanup_error=None):
        statuses = iter(states)
        calls = []
        def call(operation, **kwargs):
            calls.append(operation)
            if operation == "status":
                state = next(statuses)
                if isinstance(state, BaseException):
                    raise state
                return {"ok": True, "operation": "status", "detail": state}
            if operation == "register":
                if register_error:
                    raise register_error
                return {"ok": True, "operation": "register"}
            raise RuntimeError("primary-probe-failure")
        with ExitStack() as stack:
            for name, value in [("root_path", Path("/private/tmp/synthetic")),
                                ("select_signing_identity", "A" * 40), ("verify_bundle_signing", None),
                                ("label_present", False), ("record", None)]:
                stack.enter_context(patch.object(spike, name, return_value=value))
            stack.enter_context(patch.object(Path, "read_text", return_value='{"signingIdentity":"synthetic"}'))
            stack.enter_context(patch.object(spike, "call", side_effect=call))
            cleanup = stack.enter_context(patch.object(spike, "cleanup", side_effect=cleanup_error))
            yield calls, cleanup

    def test_registration_response_failure_always_enters_cleanup(self):
        for failure in [RuntimeError("malformed JSON"), KeyError("ok"),
                        subprocess.TimeoutExpired("synthetic-register", 1), KeyboardInterrupt()]:
            with self.subTest(failure=type(failure).__name__), self.mocked_run(
                    ["notRegistered", "enabled"], register_error=failure) as (calls, cleanup):
                with self.assertRaises(type(failure)):
                    spike.run()
                cleanup.assert_called_once()
                self.assertIn("register", calls)

    def test_status_loss_after_register_and_unknown_status_are_cleaned(self):
        for states in [["notRegistered", RuntimeError("lost status"), "enabled"],
                       ["notRegistered", "unknown"]]:
            with self.mocked_run(states) as (_, cleanup), self.assertRaises(RuntimeError):
                try:
                    spike.run()
                finally:
                    cleanup.assert_called_once()

    def test_lost_register_and_status_reply_still_attempt_cleanup_and_preserve_both(self):
        with self.mocked_run(["notRegistered", RuntimeError("status unavailable")],
                             register_error=RuntimeError("register reply lost")) as (_, cleanup):
            with self.assertRaises(BaseExceptionGroup) as errors:
                spike.run()
            cleanup.assert_called_once()
            self.assertIn("register reply lost", str(errors.exception))
            self.assertIn("status unavailable", str(errors.exception))

    def test_approval_pending_is_preserved_even_after_lost_register_reply(self):
        with self.mocked_run(["notRegistered", "requiresApproval"]) as (calls, cleanup):
            self.assertEqual(spike.run(), 3)
            cleanup.assert_not_called()
            self.assertNotIn("probe", calls)
        with self.mocked_run(["notRegistered", "requiresApproval"], register_error=RuntimeError("lost reply")) as (_, cleanup):
            with self.assertRaisesRegex(RuntimeError, "lost reply"):
                spike.run()
            cleanup.assert_not_called()
        with self.mocked_run(["enabled"]) as (_, cleanup), patch.object(spike, "run_checks"):
            cleanup.return_value = 3
            self.assertEqual(spike.run(), 3)

    def test_run_failure_and_cleanup_failure_are_both_preserved(self):
        with self.mocked_run(["enabled"], cleanup_error=RuntimeError("cleanup-failure")) as (_, cleanup):
            with self.assertRaises(BaseExceptionGroup) as errors:
                spike.run()
            self.assertEqual([str(e) for e in errors.exception.exceptions], ["primary-probe-failure", "cleanup-failure"])
            self.assertIn("primary-probe-failure", str(errors.exception))
            self.assertIn("cleanup-failure", str(errors.exception))
            cleanup.assert_called_once()

    def test_preflight_existing_label_and_normal_run_keep_cleanup_scoped(self):
        for stage in ["select_signing_identity", "verify_bundle_signing"]:
            with self.mocked_run([]) as (calls, cleanup), patch.object(spike, stage, side_effect=RuntimeError("preflight")):
                with self.assertRaisesRegex(RuntimeError, "preflight"):
                    spike.run()
                cleanup.assert_not_called()
                self.assertEqual(calls, [])
        with self.mocked_run(["notRegistered"]) as (calls, cleanup), patch.object(spike, "label_present", return_value=True):
            with self.assertRaisesRegex(RuntimeError, "pre-existing label"):
                spike.run()
            cleanup.assert_not_called()
            self.assertNotIn("register", calls)
        for _ in range(2):
            with self.mocked_run(["notRegistered", "enabled"]) as (_, cleanup), patch.object(spike, "run_checks") as checks:
                self.assertEqual(spike.run(), 0)
                checks.assert_called_once_with("A" * 40)
                cleanup.assert_called_once()

    def test_controller_is_reaped_on_timeout_interrupt_and_bad_output(self):
        for failure in [subprocess.TimeoutExpired("synthetic-controller", 1), KeyboardInterrupt(), ValueError("bad output")]:
            child = MagicMock()
            child.poll.return_value = None
            child.communicate.return_value = (b"", b"")
            with patch.object(spike.subprocess, "Popen", return_value=child):
                with self.assertRaises(type(failure)):
                    with spike.owned_controller(["synthetic-controller"]):
                        raise failure
            child.terminate.assert_called_once()
            child.communicate.assert_called_once_with(timeout=2)
            child.stdout.close.assert_called_once()
            child.stderr.close.assert_called_once()

    def test_controller_escalates_and_preserves_failed_reaping(self):
        child = MagicMock()
        child.poll.return_value = None
        child.communicate.side_effect = [subprocess.TimeoutExpired("synthetic", 2), (b"", b"")]
        with patch.object(spike.subprocess, "Popen", return_value=child):
            with spike.owned_controller(["synthetic"]):
                pass
        child.kill.assert_called_once()
        self.assertEqual(child.communicate.call_count, 2)
        child.communicate.side_effect = RuntimeError("reaping-failed")
        with patch.object(spike.subprocess, "Popen", return_value=child):
            with self.assertRaises(BaseExceptionGroup) as errors:
                with spike.owned_controller(["synthetic"]):
                    raise RuntimeError("original-failure")
        self.assertEqual([str(e) for e in errors.exception.exceptions], ["original-failure", "reaping-failed"])

    def test_real_synthetic_partial_ready_times_out_and_leaves_no_child_or_fds(self):
        args = [sys.executable, "-u", "-c", "import sys,time;sys.stdout.write('partial');sys.stdout.flush();time.sleep(60)"]
        with process_guard.allow_command(args):
            with self.assertRaisesRegex(RuntimeError, "ready.*timeout"):
                with spike.owned_controller(args) as child:
                    spike.read_controller_ready(child, timeout=0.1)
        self.assertIsNotNone(child.returncode)
        self.assertTrue(child.stdout.closed)
        self.assertTrue(child.stderr.closed)
        with self.assertRaises(ProcessLookupError):
            os.kill(child.pid, 0)
        spike.reap_controller(child)  # Repeated owner cleanup must not signal a reused PID.

    def test_ready_frame_eof_corruption_and_go_file_error_reap_controller(self):
        for payload in ["", "broken\n", '{"operation":"controller-ready","ok":false}\n']:
            args = [sys.executable, "-u", "-c", f"import sys;sys.stdout.write({payload!r})"]
            with process_guard.allow_command(args):
                with self.assertRaises((RuntimeError, ValueError)):
                    with spike.owned_controller(args) as child:
                        spike.read_controller_ready(child, timeout=0.3)
                self.assertIsNotNone(child.returncode)
                self.assertTrue(child.stdout.closed and child.stderr.closed)
        args = [sys.executable, "-u", "-c", "import time;time.sleep(60)"]
        with process_guard.allow_command(args):
            with self.assertRaises(PermissionError):
                with spike.owned_controller(args) as child:
                    with patch.object(Path, "touch", side_effect=PermissionError("GO denied")):
                        Path("/private/tmp/not-created").touch()
            self.assertIsNotNone(child.returncode)
            self.assertTrue(child.stdout.closed and child.stderr.closed)


class RuntimeSpikeCleanupTests(unittest.TestCase):
    @contextmanager
    def cleanup_fixture(self, events=None, status="enabled", failure=None, record_failure=None, lifetime=None):
        calls = []
        root = Path("/private/tmp/ploc-runtime-spike-" + str(uuid.uuid4()).upper())
        lifetime = lifetime or str(uuid.uuid4())
        events = events if events is not None else [{"operation": "service-start", "pid": 12345, "helperLifetime": lifetime}]
        def call(operation, **kwargs):
            calls.append(operation)
            if failure and operation == failure[0]:
                raise failure[1]
            return {"operation": operation, "ok": True, "helperLifetime": lifetime,
                    "detail": {"status": status, "unregister": "notRegistered", "drain": "drained-no-owned-child"}[operation]}
        def record(operation, **values):
            if operation == record_failure:
                raise OSError("record unavailable")
            spike.REPORT.append({"operation": operation, **values})
        with ExitStack() as stack:
            for name, value in [("root_path", root), ("service_events", events),
                                ("owned_pids_absent", []), ("label_present", False),
                                ("validate_cleanup_owner", None), ("read_removal_manifest", None),
                                ("artifact_identities", {}), ("persist_removal_manifest", {})]:
                stack.enter_context(patch.object(spike, name, return_value=value))
            stack.enter_context(patch.object(spike, "REPORT", []))
            stack.enter_context(patch.object(spike, "call", side_effect=call))
            stack.enter_context(patch.object(spike, "record", side_effect=record))
            stack.enter_context(patch.object(spike, "command", return_value=subprocess.CompletedProcess([], 0, "", "")))
            removal = stack.enter_context(patch.object(spike, "remove_artifacts"))
            yield calls, removal, root

    def test_observation_or_drain_cancellation_cannot_skip_unregister(self):
        for operation, failure in [("status", ValueError("bad status")),
                                   ("status", KeyboardInterrupt()), ("drain", KeyboardInterrupt())]:
            with self.subTest(operation=operation, failure=type(failure).__name__), \
                 self.cleanup_fixture(failure=(operation, failure)) as (calls, _, _):
                with self.assertRaises(BaseException):
                    spike.cleanup()
                self.assertIn("unregister", calls)

    def test_corrupt_service_evidence_attempts_unregister_but_preserves_artifacts(self):
        with self.cleanup_fixture() as (calls, removal, _), \
             patch.object(spike, "service_events", side_effect=ValueError("bad service evidence")):
            with self.assertRaises(BaseException):
                spike.cleanup()
            self.assertIn("unregister", calls)
            removal.assert_not_called()

    def test_drain_and_record_errors_are_preserved_after_unregister(self):
        with self.cleanup_fixture(failure=("drain", RuntimeError("drain unavailable")),
                                  record_failure="drain-failed") as (calls, _, _):
            with self.assertRaises(BaseException) as failure:
                spike.cleanup()
            self.assertIn("unregister", calls)
            self.assertIn("drain unavailable", str(failure.exception))
            self.assertIn("record unavailable", str(failure.exception))

    def test_unverified_ownership_never_reaches_service_or_removal(self):
        with self.cleanup_fixture() as (calls, removal, _), \
             patch.object(spike, "root_path", side_effect=RuntimeError("Unsafe spike root")):
            with self.assertRaisesRegex(RuntimeError, "Unsafe spike root"):
                spike.cleanup()
            self.assertEqual(calls, [])
            removal.assert_not_called()

    def test_pending_approval_is_preserved(self):
        with self.cleanup_fixture(status="requiresApproval") as (calls, removal, _):
            self.assertEqual(spike.cleanup(), 3)
            self.assertEqual(calls, ["status"])
            removal.assert_not_called()
        with patch.object(sys, "argv", ["spike", "cleanup"]), patch.object(spike, "read_report", return_value=[]), \
             patch.object(spike, "cleanup", return_value=3):
            self.assertEqual(spike.main(), 3)


    def test_record_failure_keeps_observed_pending_state_and_unregister_result(self):
        real_call = spike.call
        for state in ["requiresApproval", "notRegistered"]:
            with self.subTest(state=state), self.cleanup_fixture(events=[]) as (calls, removal, _):
                commands = []
                def command(args, **kwargs):
                    commands.append(args[1])
                    return subprocess.CompletedProcess(args, 0, json.dumps({"operation": args[1], "ok": True,
                        "detail": state if args[1] == "status" else "notRegistered"}), "")
                with patch.object(spike, "call", side_effect=real_call), patch.object(spike, "command", side_effect=command), \
                     patch.object(spike, "record", side_effect=OSError("disk unavailable")), \
                     self.assertRaises(BaseExceptionGroup):
                    spike.cleanup()
                self.assertEqual(commands, ["status"] if state == "requiresApproval" else ["status", "unregister", "-axo"])
                removal.assert_not_called()

    def test_unregister_or_residual_verification_errors_never_remove_files(self):
        for operation in ["unregister", "owned_pids_absent", "label_present"]:
            with self.subTest(operation=operation), self.cleanup_fixture(events=[],
                    failure=("unregister", RuntimeError("unregister unavailable")) if operation == "unregister" else None) as (calls, removal, _):
                with ExitStack() as stack:
                    if operation != "unregister":
                        stack.enter_context(patch.object(spike, operation, side_effect=PermissionError("unverified")))
                    with self.assertRaises(BaseExceptionGroup):
                        spike.cleanup()
                self.assertIn("unregister", calls)
                removal.assert_not_called()

    def test_helper_restarts_while_ack_is_received_never_records_success(self):
        first, second = str(uuid.uuid4()), str(uuid.uuid4())
        with self.cleanup_fixture(lifetime=first) as (calls, _, _):
            with patch.object(spike, "service_events", side_effect=[
                    [{"operation": "service-start", "helperLifetime": first}],
                    [{"operation": "service-start", "helperLifetime": second}], []]), \
                 self.assertRaisesRegex(BaseExceptionGroup, "lifetime changed"):
                spike.cleanup()
            self.assertIn("unregister", calls)
            self.assertFalse(any(e["operation"] == "drain-ack" for e in spike.REPORT))

    def test_previous_helper_ack_in_same_root_cannot_skip_current_drain(self):
        old, current = str(uuid.uuid4()), str(uuid.uuid4())
        events = [{"operation": "service-start", "helperLifetime": old},
                  {"operation": "drain", "ok": True, "helperLifetime": old},
                  {"operation": "service-start", "helperLifetime": current}]
        with self.cleanup_fixture(events=events, lifetime=current) as (calls, _, root):
            spike.REPORT.append({"operation": "drain-ack", "root": str(root), "helperLifetime": old})
            spike.cleanup()
            self.assertIn("drain", calls)
            self.assertEqual([e for e in spike.REPORT if e["operation"] == "drain-ack"][-1]["helperLifetime"], current)

    def test_only_current_paired_ack_can_skip_drain_and_failed_retry_invalidates_it(self):
        lifetime = str(uuid.uuid4())
        events = [{"operation": "service-start", "helperLifetime": lifetime},
                  {"operation": "drain", "ok": True, "helperLifetime": lifetime}]
        for mode in ["paired", "duplicate", "other-root", "failed", "attempt", "missing"]:
            with self.subTest(mode=mode), self.cleanup_fixture(events=events, lifetime=lifetime) as (calls, _, root):
                ack = {"operation": "drain-ack", "root": str(root), "helperLifetime": lifetime}
                if mode == "other-root":
                    ack["root"] += "-other"
                if mode != "missing":
                    spike.REPORT.append(ack)
                if mode == "duplicate":
                    spike.REPORT.append(dict(ack))
                if mode in ("failed", "attempt"):
                    spike.REPORT.append({**ack, "operation": "drain-" + mode})
                spike.cleanup()
                self.assertEqual("drain" in calls, mode not in ("paired", "duplicate"))

    def test_late_ack_for_previous_lifetime_is_rejected(self):
        current, old = str(uuid.uuid4()), str(uuid.uuid4())
        with self.cleanup_fixture(events=[{"operation": "service-start", "helperLifetime": current}],
                                  lifetime=old) as (calls, _, _):
            with self.assertRaisesRegex(BaseExceptionGroup, "lifetime"):
                spike.cleanup()
            self.assertIn("unregister", calls)
            self.assertFalse(any(e["operation"] == "drain-ack" for e in spike.REPORT))


class RuntimeSpikeEvidenceTests(unittest.TestCase):
    @contextmanager
    def evidence_fixture(self):
        with tempfile.TemporaryDirectory(prefix="ploc-evidence-" + str(uuid.uuid4()) + "-", dir="/private/tmp") as directory:
            evidence = Path(directory) / "evidence.json"
            with patch.object(spike, "EVIDENCE", evidence), patch.object(spike, "REPORT", []), \
                 patch("builtins.print"):
                yield evidence

    def test_corrupt_or_wrong_shape_evidence_is_never_overwritten(self):
        for raw in ["[{broken", '{}', '[1]', '[{"operation":1}]']:
            with self.subTest(raw=raw), self.evidence_fixture() as evidence:
                evidence.write_text(raw)
                with self.assertRaises((RuntimeError, ValueError)):
                    spike.record("failed", reason="synthetic")
                self.assertEqual(evidence.read_text(), raw)

    def test_failed_atomic_replace_keeps_previous_evidence_and_removes_temp(self):
        with self.evidence_fixture() as evidence:
            evidence.write_text('[{"operation":"previous"}]')
            before = evidence.read_bytes()
            with patch.object(spike.os, "replace", side_effect=OSError("rename denied")), \
                 self.assertRaisesRegex(OSError, "rename denied"):
                spike.record("next")
            self.assertEqual(evidence.read_bytes(), before)
            self.assertEqual(list(evidence.parent.iterdir()), [evidence])

    def test_serialization_and_fsync_failures_preserve_previous_file(self):
        for stage in ["serialization", "fsync"]:
            with self.subTest(stage=stage), self.evidence_fixture() as evidence:
                evidence.write_text('[{"operation":"previous"}]')
                before = evidence.read_bytes()
                with ExitStack() as stack:
                    if stage == "fsync":
                        stack.enter_context(patch.object(spike.os, "fsync", side_effect=OSError("disk full")))
                    with self.assertRaises((OSError, TypeError)):
                        spike.record("next", value=object() if stage == "serialization" else 1)
                self.assertEqual(evidence.read_bytes(), before)
                self.assertEqual(list(evidence.parent.iterdir()), [evidence])

    def test_atomic_write_and_temp_cleanup_failures_keep_both_causes(self):
        with self.evidence_fixture() as evidence:
            evidence.write_text('[{"operation":"previous"}]')
            with patch.object(spike.os, "fsync", side_effect=OSError("write failed")), \
                 patch.object(Path, "unlink", side_effect=PermissionError("temp cleanup failed")), \
                 self.assertRaises(BaseExceptionGroup) as failure:
                spike.record("next")
            self.assertIn("write failed", str(failure.exception))
            self.assertIn("temp cleanup failed", str(failure.exception))
            self.assertEqual(json.loads(evidence.read_text()), [{"operation": "previous"}])

    def test_evidence_symlink_is_refused_without_reading_or_replacing_it(self):
        with self.evidence_fixture() as evidence:
            target = evidence.with_name("target.json")
            target.write_text('[]')
            evidence.symlink_to(target)
            with self.assertRaisesRegex(RuntimeError, "Unsafe evidence"):
                spike.record("next")
            self.assertTrue(evidence.is_symlink())
            self.assertEqual(target.read_text(), '[]')

    def test_successful_record_retains_history_and_private_mode(self):
        with self.evidence_fixture() as evidence:
            evidence.write_text('[{"operation":"previous"}]')
            spike.record("next")
            self.assertEqual([e["operation"] for e in json.loads(evidence.read_text())], ["previous", "next"])
            self.assertEqual(evidence.stat().st_mode & 0o777, 0o600)

    def test_cleanup_with_corrupt_report_preserves_raw_and_attempts_scoped_cleanup(self):
        with self.evidence_fixture() as evidence:
            evidence.write_text("{broken")
            with patch.object(sys, "argv", ["spike", "cleanup"]), patch.object(spike, "cleanup") as cleanup:
                self.assertEqual(spike.execute(), 1)
                cleanup.assert_called_once()
            self.assertEqual(evidence.read_text(), "{broken")
            failures = list(evidence.parent.glob("evidence.json.failure-*.json"))
            self.assertEqual(len(failures), 1)
            self.assertIn("JSONDecodeError", failures[0].read_text())

    def test_structured_failure_keeps_nested_primary_and_cleanup_causes(self):
        with self.evidence_fixture() as evidence:
            failure = BaseExceptionGroup("both", [ValueError("primary"), KeyboardInterrupt("cancel")])
            with patch.object(spike, "main", side_effect=failure):
                self.assertEqual(spike.execute(), 1)
            event = json.loads(evidence.read_text())[-1]
            self.assertEqual([e["message"] for e in event["error"]["errors"]], ["primary", "cancel"])

    def test_second_harness_is_rejected_before_loading_or_mutation(self):
        with self.evidence_fixture():
            with spike.harness_lock():
                with self.assertRaisesRegex(RuntimeError, "already running"):
                    with spike.harness_lock():
                        self.fail("Concurrent harness entered")

    def test_preflight_without_build_directory_reaches_identity_check(self):
        with self.evidence_fixture() as evidence:
            evidence = evidence.parent / ".build/runtime-spike-evidence.json"
            with patch.object(spike, "EVIDENCE", evidence), patch.object(sys, "argv", ["spike", "preflight"]), \
                 patch.object(spike, "select_signing_identity", return_value="A" * 40) as identity, \
                 patch.object(spike, "selected_tool_paths", return_value={}):
                self.assertEqual(spike.execute(), 0)
                identity.assert_called_once()
                self.assertEqual(json.loads(evidence.read_text())[-1]["operation"], "preflight-passed")
                self.assertEqual(evidence.with_suffix(".lock").stat().st_mode & 0o777, 0o600)

    def test_unsafe_lock_parent_is_rejected_before_preflight_or_lock_creation(self):
        for mode in ["symlink", "writable"]:
            with self.subTest(mode=mode), self.evidence_fixture() as evidence:
                parent = evidence.parent / ".build"
                target = evidence.parent / "target"
                target.mkdir()
                if mode == "symlink":
                    parent.symlink_to(target, target_is_directory=True)
                else:
                    parent.mkdir(mode=0o777)
                    parent.chmod(0o777)
                with patch.object(spike, "EVIDENCE", parent / "evidence.json"), \
                     patch.object(spike, "main") as main:
                    self.assertEqual(spike.execute(), 1)
                    main.assert_not_called()
                self.assertFalse((parent / "evidence.lock").exists())


class RuntimeSpikeRemovalTests(unittest.TestCase):
    @contextmanager
    def artifacts(self):
        root = Path("/private/tmp/ploc-runtime-spike-" + str(uuid.uuid4()).upper())
        root.mkdir(mode=0o700)
        try:
            with tempfile.TemporaryDirectory(prefix="ploc-artifacts-" + str(uuid.uuid4()) + "-", dir="/private/tmp") as directory:
                base = Path(directory).resolve()
                bundle = base / "PlocRuntimeSpike.app"
                build = base / "runtime-spike-build"
                build.mkdir()
                resources = bundle / "Contents/Resources"
                agents = bundle / "Contents/Library/LaunchAgents"
                resources.mkdir(parents=True)
                agents.mkdir(parents=True)
                (resources / "spike.json").write_text(json.dumps({"root": str(root), "uid": os.getuid()}))
                (bundle / "Contents/Info.plist").write_bytes(plistlib.dumps({"CFBundleIdentifier": spike.LABEL + ".app"}))
                (agents / (spike.LABEL + ".plist")).write_bytes(plistlib.dumps({"Label": spike.LABEL, "BundleProgram": "Contents/Helpers/PlocRuntimeSpikeService", "MachServices": {spike.LABEL: True}}))
                def call(operation, **kwargs):
                    return {"operation": operation, "ok": True, "detail": "notRegistered"}
                with ExitStack() as stack:
                    for name, value in [("BUNDLE", bundle), ("BUILD", build), ("EVIDENCE", base / "evidence.json"), ("REPORT", [])]:
                        stack.enter_context(patch.object(spike, name, value))
                    stack.enter_context(patch.object(spike, "label_present", return_value=False))
                    stack.enter_context(patch.object(spike.time, "sleep"))
                    stack.enter_context(patch.object(spike, "command", return_value=subprocess.CompletedProcess([], 0, "", "")))
                    calls = stack.enter_context(patch.object(spike, "call", side_effect=call))
                    stack.enter_context(patch("builtins.print"))
                    yield root, bundle, build, calls
        finally:
            if root.exists():
                shutil.rmtree(root)

    def test_each_partial_removal_can_resume_without_service_calls(self):
        original = shutil.rmtree
        for target in range(3):
            with self.subTest(target=target), self.artifacts() as (root, bundle, build, calls):
                paths = [root, bundle, build]
                def remove(path, *args, **kwargs):
                    if path == paths[target]:
                        raise PermissionError("synthetic removal denied")
                    return original(path, *args, **kwargs)
                with patch.object(spike.shutil, "rmtree", side_effect=remove):
                    with self.assertRaises(BaseException):
                        spike.cleanup()
                self.assertTrue(paths[target].exists())
                calls.reset_mock()
                spike.cleanup()
                calls.assert_not_called()
                self.assertFalse(any(p.exists() for p in paths))
                self.assertFalse(spike.cleanup_manifest_path().exists())

    def test_replaced_artifact_and_live_label_block_resumed_removal(self):
        original = shutil.rmtree
        for mode in ["replacement", "label"]:
            with self.subTest(mode=mode), self.artifacts() as (root, bundle, build, calls):
                def remove(path, *args, **kwargs):
                    if path == bundle:
                        raise PermissionError("synthetic removal denied")
                    return original(path, *args, **kwargs)
                with patch.object(spike.shutil, "rmtree", side_effect=remove), self.assertRaises(BaseException):
                    spike.cleanup()
                if mode == "replacement":
                    bundle.rename(bundle.with_name("original.app"))
                    bundle.mkdir()
                with patch.object(spike, "label_present", return_value=mode == "label"), \
                     self.assertRaises(BaseException):
                    spike.cleanup()
                self.assertTrue(bundle.exists())

    def test_replacement_during_absence_check_is_not_removed(self):
        with self.artifacts() as (root, bundle, build, calls):
            original = spike.verify_absence
            def verify(pids=None):
                if pids is not None:
                    bundle.rename(bundle.with_name("original.app"))
                    bundle.mkdir()
                return original(pids)
            with patch.object(spike, "verify_absence", side_effect=verify), self.assertRaises(BaseException):
                spike.cleanup()
            self.assertTrue(bundle.exists())

    def test_replacement_before_checkpoint_never_becomes_owned_artifact(self):
        for target in ["root", "bundle", "build"]:
            with self.subTest(target=target), self.artifacts() as (root, bundle, build, calls):
                path = {"root": root, "bundle": bundle, "build": build}[target]
                previous = path.with_name(path.name + "-previous")
                original_verify = spike.verify_absence
                def verify(pids=None):
                    result = original_verify(pids)
                    if pids is None:
                        path.rename(previous)
                        shutil.copytree(previous, path)
                        (path / "replacement-marker").write_text("must survive cleanup")
                    return result
                try:
                    with patch.object(spike, "verify_absence", side_effect=verify):
                        with self.assertRaisesRegex(BaseExceptionGroup, "identity changed"):
                            spike.cleanup()
                    self.assertTrue((path / "replacement-marker").exists())
                    self.assertTrue(all(p.exists() for p in [root, bundle, build]))
                    self.assertFalse(spike.cleanup_manifest_path().exists())
                    self.assertEqual([call.args[0] for call in calls.call_args_list], ["status", "unregister"])
                finally:
                    shutil.rmtree(previous)

    def test_pending_removal_blocks_new_prepare_and_run_before_preflight(self):
        with self.artifacts() as (_, _, build, _):
            original = shutil.rmtree
            def remove(path, *args, **kwargs):
                if path == build:
                    raise PermissionError("synthetic removal denied")
                return original(path, *args, **kwargs)
            with patch.object(spike.shutil, "rmtree", side_effect=remove), self.assertRaises(BaseException):
                spike.cleanup()
            with patch.object(spike, "select_signing_identity", side_effect=RuntimeError("preflight reached")) as signing:
                for action in [spike.prepare, spike.run]:
                    with self.assertRaisesRegex(RuntimeError, "Pending artifact removal"):
                        action()
                signing.assert_not_called()

    def test_checkpoint_failure_preserves_all_artifacts(self):
        with self.artifacts() as (root, bundle, build, _):
            with patch.object(spike, "persist_removal_manifest", side_effect=OSError("checkpoint full")), \
                 self.assertRaisesRegex(BaseExceptionGroup, "checkpoint full"):
                spike.cleanup()
            self.assertTrue(all(p.exists() for p in [root, bundle, build]))

    def test_unsafe_build_identity_still_unregisters_but_preserves_artifacts(self):
        with self.artifacts() as (root, bundle, build, calls):
            build.chmod(0o777)
            with self.assertRaisesRegex(BaseExceptionGroup, "Unsafe spike directory"):
                spike.cleanup()
            self.assertEqual([call.args[0] for call in calls.call_args_list], ["status", "unregister"])
            self.assertTrue(all(p.exists() for p in [root, bundle, build]))
            self.assertFalse(spike.cleanup_manifest_path().exists())

    def test_untrusted_manifest_or_bundle_label_never_mutates_service(self):
        with self.artifacts() as (_, bundle, _, calls):
            plist = bundle / "Contents/Library/LaunchAgents" / (spike.LABEL + ".plist")
            plist.write_bytes(plistlib.dumps({"Label": "other"}))
            with self.assertRaises(RuntimeError):
                spike.cleanup()
            calls.assert_not_called()
        with self.artifacts() as (_, bundle, _, calls):
            spike.cleanup_manifest_path().write_text('{"root":"/private/tmp"}')
            with self.assertRaises((RuntimeError, ValueError)):
                spike.cleanup()
            calls.assert_not_called()
            self.assertTrue(bundle.exists())


class RuntimeSpikeResponseTests(unittest.TestCase):
    def reply(self, response, code=0):
        return patch.object(spike, "command", return_value=subprocess.CompletedProcess([], code, json.dumps(response), ""))

    def test_general_response_rejects_nonobjects_truthy_ok_and_wrong_operation(self):
        for response in [[], None, "ok", 1, {"ok": "false", "operation": "error"},
                         {"ok": 1, "operation": "status", "detail": "enabled"},
                         {"ok": True, "operation": "unregister", "detail": "enabled"},
                         {"ok": True, "operation": "status"}]:
            with self.subTest(response=response), self.reply(response), patch.object(spike, "record"), \
                 self.assertRaisesRegex(RuntimeError, "response"):
                spike.call("status")

    def test_probe_requires_positive_integer_pid_uid_and_current_lifetime(self):
        base = {"ok": True, "operation": "handshake", "detail": "bootstrapOnly-v1",
                "pid": 12345, "uid": os.getuid(), "helperLifetime": str(uuid.uuid4())}
        for changes in [{"pid": None}, {"pid": True}, {"pid": 0}, {"pid": -1}, {"pid": "12345"},
                        {"uid": None}, {"uid": False}, {"uid": -1}, {"helperLifetime": "old"}]:
            with self.subTest(changes=changes), self.reply({**base, **changes}), patch.object(spike, "record"), \
                 self.assertRaisesRegex(RuntimeError, "response"):
                spike.call("probe")
        with self.reply(base), patch.object(spike, "record"):
            self.assertEqual(spike.call("probe"), base)

    def test_register_exit_mismatch_never_succeeds_even_when_check_is_false(self):
        with self.reply({"ok": True, "operation": "register", "detail": "enabled"}, code=1), \
             patch.object(spike, "record"), self.assertRaisesRegex(RuntimeError, "exit"):
            spike.call("register", check=False)
        pending = {"ok": False, "operation": "register", "detail": "requiresApproval;synthetic:1"}
        with self.reply(pending, code=1), patch.object(spike, "record"):
            self.assertEqual(spike.call("register", check=False), pending)

    def test_environment_and_child_fields_are_strictly_typed(self):
        lifetime = str(uuid.uuid4())
        environment = {"ok": True, "operation": "environment", "detail": "toolsAvailable", "helperLifetime": lifetime,
                       "tools": {"git": True, "rg": True, "node": True, "ploc-missing-synthetic-tool": False}}
        child = {"ok": True, "operation": "run-true", "helperLifetime": lifetime, "childPID": 12345,
                 "childStart": {"startSeconds": 1, "startMicroseconds": 0}}
        for operation, response in [("environment", {**environment, "tools": {**environment["tools"], "rg": 1}}),
                                    ("run-true", {**child, "childPID": False}), ("run-true", {**child, "childStart": {}})]:
            with self.subTest(operation=operation), self.reply(response), patch.object(spike, "record"), \
                 self.assertRaisesRegex(RuntimeError, "response"):
                spike.call(operation)
        for operation, response in [("environment", environment), ("run-true", child)]:
            with self.reply(response), patch.object(spike, "record"):
                self.assertEqual(spike.call(operation), response)

    def test_ready_and_controller_sequence_require_matching_identity(self):
        lifetime = str(uuid.uuid4())
        ready = {"ok": True, "operation": "controller-ready", "pid": 123, "helperLifetime": lifetime}
        hold = {"ok": True, "operation": "hold-true", "childPID": 124, "helperLifetime": lifetime,
                "childStart": {"startSeconds": 1, "startMicroseconds": 0}}
        drain = {"ok": True, "operation": "drain", "detail": "drained-no-owned-child", "helperLifetime": lifetime}
        spike.validate_controller_responses([hold, drain], ready)
        for responses in [[drain], [hold, drain, drain], [drain, hold],
                          [hold, {**drain, "helperLifetime": str(uuid.uuid4())}]]:
            with self.assertRaises(RuntimeError):
                spike.validate_controller_responses(responses, ready)


if __name__ == "__main__":
    unittest.main()
