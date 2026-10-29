import argparse
from contextlib import contextmanager
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import process_guard  # Install the guard even when this module is run alone.
from tools.codex_probe import __main__ as cli
from tools.codex_probe.snapshot import ProbeError


class CLIVersionTests(unittest.TestCase):
    @contextmanager
    def version_result(self, output, *, returncode=0):
        original_exists = Path.exists

        def exists(path):
            return path == Path('/usr/bin/sandbox-exec') or original_exists(path)

        with tempfile.TemporaryDirectory() as temporary:
            source = Path(temporary) / 'sample.jsonl'
            source.write_bytes((Path(__file__).parent / 'fixtures/completed.jsonl').read_bytes())
            args = argparse.Namespace(sample=[str(source)], archived_sample=[], codex='codex',
                                      timeout=15, review_dir=None)
            result = subprocess.CompletedProcess([], returncode, stdout=output)
            with patch.object(cli.platform, 'system', return_value='Darwin'), \
                 patch.object(Path, 'exists', exists), \
                 patch.object(cli.shutil, 'which', return_value='/synthetic/codex'), \
                 patch.object(cli.subprocess, 'run', return_value=result), \
                 patch.object(cli, 'RPCClient') as helper, \
                 patch.object(cli, 'run_probe', return_value={'status': 'observed'}):
                helper.return_value.__enter__.return_value.process.poll.return_value = 0
                yield args, helper

    def test_verified_versions_run_and_report_the_actual_version(self):
        for version in ('0.155.1', '0.160.0'):
            with self.subTest(version=version), self.version_result(f'codex-cli {version}\n'.encode()) as (args, helper):
                try:
                    report = cli.execute(args)
                except ProbeError as error:
                    self.fail(f'verified CLI {version} was rejected: {error}')
                self.assertEqual(report['cli_version'], version)
                self.assertEqual(report['status'], 'observed')
                helper.assert_called_once()

    def test_unverified_versions_are_rejected_before_helper_start(self):
        for version in ('0.155.0', '0.155.2', '0.159.0', '0.160.1', '1.0.0',
                        '0.155.0-alpha.9.2', '0.158.0-alpha.2'):
            with self.subTest(version=version), self.version_result(f'codex-cli {version}\n'.encode()) as (args, helper):
                with self.assertRaisesRegex(ProbeError, '^unsupported_cli_version$'):
                    cli.execute(args)
                helper.assert_not_called()

    def test_prefix_suffix_and_trailing_output_are_rejected(self):
        for output in (b'', b'0.160.0\n', b'codex-cli v0.160.0\n',
                       b'codex-cli 0.160.0-alpha.1\n', b'codex-cli 0.160.00\n',
                       b'prefix codex-cli 0.155.1\n', b'codex-cli 0.155.1\nextra\n',
                       b'codex-cli 0.160.0\nextra\n', b'codex-cli 0.160.0;extra\n',
                       b'codex-cli 0.155.1\ncodex-cli 0.160.0\n',
                       b'codex-cli 0.160.0\xff\n'):
            with self.subTest(output=output), self.version_result(output) as (args, helper):
                with self.assertRaisesRegex(ProbeError, '^unsupported_cli_version$'):
                    cli.execute(args)
                helper.assert_not_called()

    def test_trailing_whitespace_keeps_existing_version_output_contract(self):
        with self.version_result(b'codex-cli 0.155.1 \r\n\t') as (args, _):
            self.assertEqual(cli.execute(args)['cli_version'], '0.155.1')

    def test_failed_version_command_does_not_start_helper(self):
        with self.version_result(b'codex-cli 0.155.1\n', returncode=1) as (args, helper):
            with self.assertRaisesRegex(ProbeError, '^sandbox_or_version_check_failed$'):
                cli.execute(args)
            helper.assert_not_called()
