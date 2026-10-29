import importlib.util
import io
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("local_workspace_driver", Path(__file__).resolve().parents[1] / "verify-local-workspace.py")
driver = importlib.util.module_from_spec(spec)
spec.loader.exec_module(driver)


class FakeProcess:
    def __init__(self, waits=None):
        self.stdin = io.StringIO()
        self.stdout = []
        self.returncode = None
        self.waits = list(waits or [0])
        self.terminated = False
        self.killed = False
        self.wait_calls = 0

    def poll(self):
        return self.returncode

    def wait(self, timeout):
        self.wait_calls += 1
        result = self.waits.pop(0)
        if isinstance(result, BaseException):
            raise result
        self.returncode = result
        return result

    def terminate(self):
        self.terminated = True

    def kill(self):
        self.killed = True


class LocalWorkspaceDriverTests(unittest.TestCase):
    def test_initialization_failure_reaps_process_before_host_is_registered(self):
        process = FakeProcess()
        with patch.object(driver.subprocess, "Popen", return_value=process), patch.object(
                driver.Host, "until", side_effect=["READY_OFF", "READY https://unrelated.invalid:1"]):
            with self.assertRaisesRegex(RuntimeError, "non-loopback"):
                driver.Host(Path("/private/tmp/PairingHost"), Path("/unused"))
        self.assertEqual(process.wait_calls, 1)
        self.assertEqual(process.returncode, 0)
        self.assertIn("quit\n", process.stdin.getvalue())

    def test_forced_cleanup_reaps_child_and_reports_failure(self):
        process = FakeProcess([subprocess.TimeoutExpired("owned fixture", 20), subprocess.TimeoutExpired("owned fixture", 5), 0])
        host = driver.Host.__new__(driver.Host)
        host.process = process
        with self.assertRaisesRegex(RuntimeError, "forced cleanup"):
            host.close(strict=True)
        self.assertTrue(process.terminated)
        self.assertTrue(process.killed)
        self.assertEqual(process.wait_calls, 3)
        self.assertEqual(process.returncode, 0)


if __name__ == "__main__":
    unittest.main()
