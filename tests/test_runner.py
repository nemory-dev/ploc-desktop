import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.codex_probe.runner import sandbox_profile, isolated_environment, run_probe
from tools.codex_probe.snapshot import stage_sample
from test_snapshot import rollout
from test_probe import thread


class RunnerTests(unittest.TestCase):
    def test_environment_does_not_inherit_tokens_or_proxy(self):
        with patch.dict('os.environ', {'OPENAI_API_KEY': 'SECRET', 'HTTPS_PROXY': 'SECRET'}):
            env = isolated_environment(Path('/tmp/isolated'))
        self.assertNotIn('SECRET', json.dumps(env))
        self.assertEqual(env['CODEX_HOME'], '/tmp/isolated/codex')
        self.assertEqual(env['HOME'], '/tmp/isolated/home')

    def test_sandbox_profile_blocks_network_and_original_profile(self):
        profile = sandbox_profile(Path('/tmp/isolated'), [Path('/tmp/source.jsonl')])
        self.assertIn('(deny network*)', profile)
        self.assertIn('(deny file-write*', profile)
        self.assertIn(f'(literal "{Path("/tmp/source.jsonl").resolve()}")', profile)
        self.assertIn('.codex', profile)

    def test_probe_uses_selected_ids_and_reports_only_counts(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            source = root / 'sample.jsonl'
            source.write_bytes(rollout())
            sample = stage_sample(source, root / 'profile')
            calls = []
            def request(method, params):
                calls.append((method, params))
                if method == 'thread/list':
                    return {'data': [{'id': sample.thread_id}], 'nextCursor': None}
                value = thread()
                value['id'] = sample.thread_id
                return {'thread': value}
            report = run_probe(request, [sample])
            self.assertEqual(report['samples'][0]['repeat_read_identical'], True)
            self.assertEqual(report['p1_acceptance'], 'pending_original_ui_comparison')
            self.assertNotIn(sample.thread_id, json.dumps(report))
            self.assertNotIn('SENSITIVE', json.dumps(report))
            self.assertEqual(calls[0][1]['useStateDbOnly'], True)
            self.assertTrue(any(p.get('archived') is True for m, p in calls if m == 'thread/list'))

    def test_read_failure_becomes_partial_result(self):
        from tools.codex_probe.snapshot import ProbeError
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            source = root / 'sample.jsonl'
            source.write_bytes(rollout())
            sample = stage_sample(source, root / 'profile')
            def request(method, params):
                if method == 'thread/list':
                    return {'data': [], 'nextCursor': None}
                raise ProbeError('rpc_error')
            report = run_probe(request, [sample])
            self.assertEqual(report['samples'][0]['error'], 'rpc_error')
            self.assertEqual(report['status'], 'partial')

    def test_inventory_does_not_follow_helper_symlinks(self):
        from tools.codex_probe.__main__ import file_hash, inventory
        from tools.codex_probe.snapshot import ProbeError
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            isolated = root / 'isolated'
            isolated.mkdir()
            outside = root / 'synthetic-private'
            outside.write_text('synthetic secret')
            (isolated / 'link').symlink_to(outside)
            (isolated / 'ordinary').write_text('ordinary')
            self.assertEqual(set(inventory(isolated)), {Path('ordinary')})
            with self.assertRaisesRegex(ProbeError, '^unsafe_snapshot_file$'):
                file_hash(isolated / 'link')
