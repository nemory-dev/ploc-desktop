import argparse
from contextvars import Context
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

from process_guard import allow_command
from tools.codex_probe import __main__ as cli
from tools.codex_probe.rpc import RPCClient


class ProcessBoundaryTests(unittest.TestCase):
    def test_unapproved_direct_and_wrapped_commands_never_start(self):
        with tempfile.TemporaryDirectory() as temporary:
            marker = Path(temporary) / 'launched'
            command = [sys.executable, '-c', f'from pathlib import Path; Path({str(marker)!r}).touch()']
            for argv in (command, ['/usr/bin/env', *command]):
                with self.assertRaisesRegex(RuntimeError, '^test_process_not_allowed$'):
                    subprocess.run(argv, check=True)
            self.assertFalse(marker.exists())

    def test_permission_is_exact_scoped_and_not_shared_with_other_contexts(self):
        command = [sys.executable, '-c', 'pass']
        with allow_command(command):
            subprocess.run(command, check=True)
            with self.assertRaisesRegex(RuntimeError, '^test_process_not_allowed$'):
                subprocess.run([*command, 'extra'], check=True)
            with self.assertRaisesRegex(RuntimeError, '^test_process_not_allowed$'):
                Context().run(subprocess.run, command)
        with self.assertRaisesRegex(RuntimeError, '^test_process_not_allowed$'):
            subprocess.run(command)

    def test_unmocked_probe_version_and_direct_rpc_fail_closed(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            executable = root / 'codex'
            executable.write_text('#!/bin/sh\n/usr/bin/touch launched\n')
            executable.chmod(0o700)
            args = argparse.Namespace(sample=[str(Path(__file__).parent / 'fixtures/completed.jsonl')],
                                      archived_sample=[], codex=str(executable), timeout=1, review_dir=None)
            with patch.object(cli.platform, 'system', return_value='Darwin'), \
                 patch.object(Path, 'exists', return_value=True):
                with self.assertRaisesRegex(RuntimeError, '^test_process_not_allowed$'):
                    cli.execute(args)
            with self.assertRaisesRegex(RuntimeError, '^test_process_not_allowed$'):
                RPCClient([str(executable)], cwd=root)
            self.assertFalse((root / 'launched').exists())
