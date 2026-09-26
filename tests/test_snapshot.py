import json
import tempfile
import unittest
from pathlib import Path

from tools.codex_probe.snapshot import ProbeError, stage_sample, verify_source


SESSION = '01990000-0000-7000-8000-000000000001'


def rollout(*lines):
    meta = {'type': 'session_meta', 'payload': {
        'id': SESSION, 'timestamp': '2026-09-01T00:00:00Z', 'cli_version': '0.155.1',
        'source': 'vscode', 'originator': 'Codex Desktop'}}
    return (json.dumps(meta) + '\n' + '\n'.join(lines)).encode()


class SnapshotTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.source = self.root / 'input.jsonl'
        self.target = self.root / 'isolated'

    def test_copies_only_explicit_sample_and_preserves_bytes(self):
        content = rollout('{"type":"event_msg","payload":{}}\n')
        self.source.write_bytes(content)
        sample = stage_sample(self.source, self.target)
        self.assertEqual(sample.thread_id, SESSION)
        self.assertEqual(sample.destination.read_bytes(), content)
        self.assertEqual(sample.records, 2)
        self.assertEqual(sample.errors, 0)
        self.assertTrue(verify_source(sample))
        self.assertEqual(sample.destination.stat().st_mode & 0o777, 0o600)

    def test_reports_corrupt_middle_and_incomplete_tail_separately(self):
        self.source.write_bytes(rollout('broken', '{"type":"event_msg"}', '{"type":'))
        sample = stage_sample(self.source, self.target)
        self.assertEqual((sample.records, sample.errors, sample.incomplete), (4, 1, 1))

    def test_valid_last_record_does_not_require_newline(self):
        self.source.write_bytes(rollout('{"type":"event_msg"}'))
        self.assertEqual(stage_sample(self.source, self.target).incomplete, 0)

    def test_rejects_symlink(self):
        self.source.write_bytes(rollout())
        link = self.root / 'link.jsonl'
        link.symlink_to(self.source)
        with self.assertRaisesRegex(ProbeError, '^unsafe_sample$'):
            stage_sample(link, self.target)

    def test_rejects_non_rollout_without_copying_credentials(self):
        self.source.write_text('{"secret":"private-value"}\n')
        with self.assertRaisesRegex(ProbeError, '^invalid_session_metadata$'):
            stage_sample(self.source, self.target)
        self.assertFalse(list(self.target.rglob('*.jsonl')))

    def test_rejects_file_and_line_over_limits(self):
        self.source.write_bytes(rollout())
        with self.assertRaisesRegex(ProbeError, '^sample_too_large$'):
            stage_sample(self.source, self.target, max_bytes=2)
        with self.assertRaisesRegex(ProbeError, '^record_too_large$'):
            stage_sample(self.source, self.target, max_line_bytes=2)

    def test_rejects_duplicate_thread_before_overwriting(self):
        self.source.write_bytes(rollout())
        sample = stage_sample(self.source, self.target)
        with self.assertRaisesRegex(ProbeError, '^duplicate_thread$'):
            stage_sample(self.source, self.target)
        self.assertTrue(sample.destination.exists())

    def test_detects_source_change(self):
        self.source.write_bytes(rollout())
        sample = stage_sample(self.source, self.target)
        self.source.write_bytes(rollout('{"type":"event_msg"}'))
        self.assertFalse(verify_source(sample))

    def test_archive_is_explicit(self):
        self.source.write_bytes(rollout())
        sample = stage_sample(self.source, self.target, archived=True)
        self.assertEqual(sample.destination.parent.name, 'archived_sessions')

    def test_deep_json_is_counted_as_error(self):
        deep=b'['*2000+b'0'+b']'*2000+b'\n'
        self.source.write_bytes(rollout()+deep)
        result=stage_sample(self.source,self.target)
        self.assertEqual(result.errors,1)
