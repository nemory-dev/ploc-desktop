import json
from pathlib import Path
import tempfile
import unittest

from tools.codex_probe.verify_jsonl import validate_files
from test_jsonl import meta, completed


class ValidationTests(unittest.TestCase):
    def test_invalid_file_does_not_hide_valid_sample(self):
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp); good=root/'good.jsonl'; bad=root/'bad.jsonl'
            good.write_text('\n'.join(json.dumps(r) for r in (meta(),completed(),completed('AgentMessage','agent','reply'))))
            bad.write_text('invalid')
            report=validate_files([bad,good])
            self.assertEqual(report['status'],'partial')
            self.assertEqual(report['samples'][0]['error'],'invalid_session_metadata')
            row=report['samples'][1]
            self.assertTrue(row['all_evidence_verified'])
            self.assertTrue(row['source_unchanged'])
            self.assertTrue(row['repeat_read_identical'])
            self.assertEqual(row['user_messages'],1)
            self.assertNotIn(str(root),json.dumps(report))
            self.assertTrue(report['temporary_snapshots_removed'])

    def test_large_tool_record_within_new_limit(self):
        with tempfile.TemporaryDirectory() as temp:
            source=Path(temp)/'large.jsonl'
            record={'type':'response_item','payload':{'type':'custom_tool_call_output','output':'x'*(5*1024*1024)}}
            source.write_text('\n'.join(json.dumps(r) for r in (meta(),record,completed(),completed('AgentMessage','agent','reply'))))
            result=validate_files([source])
            self.assertEqual(result['status'],'observed')
            self.assertEqual(result['samples'][0]['raw_records'],4)

    def test_rejects_out_of_range_selection(self):
        from tools.codex_probe.snapshot import ProbeError
        for paths in ([], [Path('x')]*11):
            with self.assertRaisesRegex(ProbeError,'^select_1_to_10_samples$'):
                validate_files(paths)
