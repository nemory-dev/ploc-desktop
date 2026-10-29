"""Opt in with PLOC_RUN_INTEGRATION=1 on macOS outside a nested sandbox."""

import argparse
import json
import os
from pathlib import Path
import platform
import subprocess
import sys
import tempfile
import unittest

from process_guard import allow_command, live_probe
from tools.codex_probe.__main__ import SUPPORTED_CLI_VERSIONS, execute
from tools.codex_probe.runner import isolated_environment, sandbox_profile


@unittest.skipUnless(os.environ.get('PLOC_RUN_INTEGRATION') == '1' and platform.system() == 'Darwin',
                     'macOS opt-in integration: PLOC_RUN_INTEGRATION=1')
class IntegrationTests(unittest.TestCase):
    def test_os_policy_denies_network_original_read_and_outside_write(self):
        with tempfile.TemporaryDirectory() as temporary:
            parent = Path(temporary).resolve()
            isolated = parent / 'isolated'
            isolated.mkdir()
            source = parent / 'original.jsonl'
            source.write_text('synthetic original')
            outside = parent / 'outside.txt'
            script = '''
import json, pathlib, socket, sys
result = {}
try:
 socket.socket().bind(('127.0.0.1', 0))
 result['network_denied'] = False
except PermissionError:
 result['network_denied'] = True
for label, path, mode in [('read_denied', sys.argv[1], 'r'), ('write_denied', sys.argv[2], 'w')]:
 try:
  with open(path, mode): pass
  result[label] = False
 except PermissionError:
  result[label] = True
pathlib.Path(sys.argv[3]).write_text('allowed')
print(json.dumps(result))
'''
            command = ['/usr/bin/sandbox-exec', '-p', sandbox_profile(isolated, [source]),
                       sys.executable, '-c', script, str(source), str(outside), str(isolated / 'allowed')]
            with allow_command(command):
                result = subprocess.run(command, env=isolated_environment(isolated), cwd=isolated,
                                        capture_output=True, text=True, timeout=10)
            self.assertEqual(result.returncode, 0, 'OS isolation execution failed')
            self.assertEqual(json.loads(result.stdout), {'network_denied': True, 'read_denied': True, 'write_denied': True})
            self.assertFalse(outside.exists())
            self.assertEqual((isolated / 'allowed').read_text(), 'allowed')

    def test_real_codex_active_and_archived_synthetic_records(self):
        fixture = Path(__file__).parent / 'fixtures/completed.jsonl'
        with tempfile.TemporaryDirectory() as temporary:
            archived = Path(temporary) / 'archived.jsonl'
            text = fixture.read_text().replace('01990000-0000-7000-8000-000000000001',
                                               '01990000-0000-7000-8000-000000000002')
            archived.write_text(text)
            review_dir = Path(temporary) / 'review'
            with live_probe():
                report = execute(argparse.Namespace(sample=[str(fixture)], archived_sample=[str(archived)],
                                                    codex='codex', timeout=15, review_dir=str(review_dir)))
            self.assertEqual(report['review_files_written'], 2)
            evidence = json.loads((review_dir / 'sample-1.json').read_text())
            for pointer in evidence['locators']:
                value = evidence
                for part in pointer.split('/')[1:]:
                    value = value[int(part)] if isinstance(value, list) else value[part]
                self.assertIn(value['type'], ('userMessage', 'agentMessage'))
            self.assertEqual(len(evidence['locators']), 4)
        self.assertEqual(report['status'], 'observed')
        self.assertIn(report['cli_version'], SUPPORTED_CLI_VERSIONS)
        self.assertEqual(report['p1_acceptance'], 'pending_original_ui_comparison')
        self.assertTrue(report['source_files_unchanged'])
        self.assertTrue(report['copied_rollouts_unchanged'])
        self.assertTrue(report['helper_exit_confirmed'])
        self.assertTrue(report['temporary_profile_removed'])
        self.assertEqual(report['lists']['explicit_sources_archived']['selected_found'], 1)
        for row in report['samples']:
            self.assertEqual(row['item_kinds'], {'agentMessage': 2, 'userMessage': 2})
            self.assertTrue(row['repeat_read_identical'])
            self.assertEqual(row['outcome'], 'undetermined')
