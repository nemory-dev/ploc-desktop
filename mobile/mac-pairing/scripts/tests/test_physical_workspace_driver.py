import importlib.util
import contextlib
import io
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("physical_workspace_driver", Path(__file__).resolve().parents[1] / "verify-physical-workspace.py")
driver = importlib.util.module_from_spec(spec)
spec.loader.exec_module(driver)


class PhysicalWorkspaceDriverTests(unittest.TestCase):
    def test_only_rfc1918_addresses_are_allowed(self):
        for address in ("10.1.2.3", "172.16.0.2", "172.31.255.254", "192.168.1.80"):
            self.assertTrue(driver.private_lan(address))
        for address in ("127.0.0.1", "127.0.0.2", "0.0.0.0", "169.254.1.2", "172.32.0.1", "8.8.8.8"):
            self.assertFalse(driver.private_lan(address))

    def test_missing_opt_in_and_emulator_are_rejected_before_any_adb(self):
        base = ["verify-physical-workspace.py", "--serial", "physical-test", "--lan-ip", "192.168.1.2", "--host", "/not-opened"]
        for argv in (base, [*base, "--approval-scenario", "foreground"],
                     [*base[:2], "emulator-5584", *base[3:], "--allow-physical-synthetic"],
                     [*base[:2], "emulator-5584", *base[3:], "--allow-physical-synthetic", "--approval-scenario", "background"]):
            with patch.object(sys, "argv", argv), patch.object(driver.subprocess, "run") as run, contextlib.redirect_stderr(io.StringIO()):
                with self.assertRaises(SystemExit) as result:
                    driver.main()
                self.assertEqual(result.exception.code, 2)
                run.assert_not_called()

    def test_unknown_approval_scenario_is_rejected_before_any_adb(self):
        argv = ["verify-physical-workspace.py", "--serial", "physical-test", "--lan-ip", "192.168.1.2",
                "--host", "/not-opened", "--allow-physical-synthetic", "--approval-scenario", "unknown"]
        with patch.object(sys, "argv", argv), patch.object(driver.subprocess, "run") as run, contextlib.redirect_stderr(io.StringIO()):
            with self.assertRaises(SystemExit) as result:
                driver.main()
            self.assertEqual(result.exception.code, 2)
            run.assert_not_called()


if __name__ == "__main__":
    unittest.main()
