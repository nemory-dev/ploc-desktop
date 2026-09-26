import json
from pathlib import Path
import tempfile
import unittest

from tools.codex_probe.jsonl import inspect_jsonl, verify_evidence, summarize
from tools.codex_probe.snapshot import ProbeError

THREAD = '01990000-0000-7000-8000-000000000010'


def meta(version='0.158.0-alpha.2'):
    return {'type': 'session_meta', 'payload': {'id': THREAD, 'session_id': THREAD,
            'timestamp': '2026-09-26T00:00:00Z', 'cli_version': version, 'history_mode': 'paginated'}}


def completed(kind='UserMessage', item_id='item-1', text='합성 질문', thread_id=THREAD, **fields):
    content_type = 'Text' if kind == 'AgentMessage' else 'text'
    return {'timestamp': '2026-09-26T00:00:01Z', 'type': 'event_msg', 'payload': {
        'type': 'item_completed', 'thread_id': thread_id, 'turn_id': 'turn-1',
        'started_at_ms': 1000, 'completed_at_ms': 2000,
        'item': {'type': kind, 'id': item_id, 'content': [{'type': content_type, 'text': text}], **fields}}}


class JSONLTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / 'sample.jsonl'

    def write(self, *records, tail=b''):
        self.path.write_bytes(b''.join(json.dumps(r,ensure_ascii=False).encode() + b'\n' for r in records) + tail)
        return self.path

    def test_uses_completed_items_not_duplicate_response_items(self):
        response = {'type':'response_item','payload':{'type':'message','role':'user','content':[{'type':'input_text','text':'injected context'}]}}
        result = inspect_jsonl(self.write(meta(), response, completed(), completed('AgentMessage','item-2','합성 답변')))
        self.assertEqual([e.kind for e in result.events], ['user_message','agent_message'])
        self.assertEqual(result.events[0].text_parts, ('합성 질문',))
        self.assertEqual(result.events[1].text_parts, ('합성 답변',))
        self.assertEqual(sum(result.counts.values()), 4)
        self.assertEqual(result.counts['ignored'], 2)

    def test_byte_locations_preserve_multibyte_text_and_crlf(self):
        self.write(meta(),completed())
        self.path.write_bytes(self.path.read_bytes().replace(b'\n',b'\r\n'))
        result = inspect_jsonl(self.path)
        event = result.events[0]
        self.assertEqual(event.locator.line, 2)
        self.assertEqual(event.locator.offset, len(self.path.read_bytes().splitlines(keepends=True)[0]))
        self.assertTrue(verify_evidence(self.path,event))
        self.path.write_bytes(self.path.read_bytes().replace('질문'.encode(),'변경'.encode()))
        self.assertFalse(verify_evidence(self.path,event))

    def test_duplicate_and_revision_are_distinct(self):
        one=completed(); changed=completed(text='수정된 질문')
        result=inspect_jsonl(self.write(meta(),one,one,changed))
        self.assertEqual(result.counts['duplicates'],1)
        self.assertEqual(len(result.events),2)
        self.assertEqual(result.events[1].supersedes,result.events[0].key)
        self.assertIn('event_revisions', result.limitations)
        self.assertEqual(sum(result.counts.values()),4)

    def test_same_sentence_different_ids_is_not_deduplicated(self):
        result=inspect_jsonl(self.write(meta(),completed(),completed(item_id='other')))
        self.assertEqual(len(result.events),2)
        self.assertEqual(result.counts['duplicates'],0)

    def test_inherited_events_are_not_independent_evidence(self):
        result=inspect_jsonl(self.write(meta(),completed(thread_id='parent-thread')))
        self.assertTrue(result.events[0].inherited)
        self.assertEqual(summarize(result)['independent_case_count'],'not_assessed')
        self.assertIn('inherited_history',result.limitations)

    def test_unknown_and_corrupt_tail_have_accounted_counts(self):
        self.write(meta(),completed('FutureKind'),{'type':'future_record','payload':{}},tail=b'bad json\n{"type":')
        result=inspect_jsonl(self.path)
        self.assertEqual(result.counts['unsupported'],2)
        self.assertEqual(result.counts['errors'],1)
        self.assertEqual(result.counts['incomplete'],1)
        self.assertEqual(result.events[0].kind,'unsupported')
        self.assertEqual(sum(result.counts.values()),5)
        self.assertEqual(summarize(result)['coverage'],'partial')

    def test_command_failure_does_not_set_work_outcome(self):
        command=completed('CommandExecution',exit_code=1,aggregated_output='synthetic failure',status='failed')
        result=inspect_jsonl(self.write(meta(),command))
        self.assertEqual(result.events[0].payload['exit_code'],1)
        self.assertEqual(result.events[0].occurred_at_ms,2000)
        self.assertEqual(summarize(result)['outcome'],'undetermined')

    def test_unknown_time_is_not_invented(self):
        event=completed();event['payload']['completed_at_ms']=None
        result=inspect_jsonl(self.write(meta(),event))
        self.assertIsNone(result.events[0].occurred_at_ms)

    def test_compaction_and_active_turn_are_reported(self):
        result=inspect_jsonl(self.write(meta(),{'type':'compacted','payload':{}},
            {'type':'event_msg','payload':{'type':'task_started','turn_id':'turn-1'}},completed()))
        self.assertIn('compacted_history',result.limitations)
        self.assertIn('in_progress_turn',result.limitations)

    def test_unsupported_version_and_mode_fail_closed(self):
        with self.assertRaisesRegex(ProbeError,'^unsupported_source_version$'):
            inspect_jsonl(self.write(meta('future')))
        record=meta();record['payload']['history_mode']='legacy'
        with self.assertRaisesRegex(ProbeError,'^unsupported_history_mode$'):
            inspect_jsonl(self.write(record))

    def test_size_limit_and_cancel(self):
        self.write(meta(),completed(text='x'*2000))
        with self.assertRaisesRegex(ProbeError,'^record_too_large$'):
            inspect_jsonl(self.path,max_record_bytes=1000)
        with self.assertRaisesRegex(ProbeError,'^cancelled$'):
            inspect_jsonl(self.path,cancelled=lambda:True)

    def test_summary_never_contains_text_ids_or_hashes(self):
        result=inspect_jsonl(self.write(meta(),completed(text='PRIVATE TEXT')))
        report=json.dumps(summarize(result))
        for value in ('PRIVATE TEXT',THREAD,'item-1',result.events[0].key,result.events[0].locator.digest):
            self.assertNotIn(value,report)

    def test_repeated_read_is_stable_and_does_not_mutate_source(self):
        self.write(meta(),completed())
        before=self.path.read_bytes()
        first=inspect_jsonl(self.path);second=inspect_jsonl(self.path)
        self.assertEqual(first,second)
        self.assertEqual(self.path.read_bytes(),before)

    def test_empty_text_and_non_text_attachment_are_not_text_capability(self):
        item=completed();item['payload']['item']['content']=[{'type':'image','url':'synthetic-image'}]
        result=inspect_jsonl(self.write(meta(),item))
        self.assertEqual(result.events[0].text_parts,())
        self.assertEqual(summarize(result)['capabilities']['request_text'],'unavailable')
        self.assertIn('non_text_content',result.limitations)

    def test_invalid_discriminator_types_are_errors_not_crashes(self):
        result=inspect_jsonl(self.write(meta(),{'type':[],'payload':{}},
            {'type':'event_msg','payload':{'type':{}}}))
        self.assertEqual(result.counts['errors'],2)
        self.assertEqual(sum(result.counts.values()),3)

    def test_tampered_normalized_payload_fails_evidence_check(self):
        result=inspect_jsonl(self.write(meta(),completed()))
        result.events[0].payload['content'][0]['text']='changed after normalization'
        self.assertFalse(verify_evidence(self.path,result.events[0]))

    def test_all_normalized_fields_are_checked_against_raw_record(self):
        from dataclasses import replace
        result=inspect_jsonl(self.write(meta(),completed()))
        event=result.events[0]
        for change in ({'text_parts':('wrong',)}, {'occurred_at_ms':99999}, {'item_id':'wrong'},
                       {'kind':'agent_message'}, {'inherited':True}, {'key':'wrong'},
                       {'supersedes':'wrong'}):
            with self.subTest(change=change):
                self.assertFalse(verify_evidence(self.path,replace(event,**change)))

    def test_reversion_is_a_new_revision_not_a_duplicate(self):
        a=completed(text='A'); b=completed(text='B')
        result=inspect_jsonl(self.write(meta(),a,b,a,a))
        self.assertEqual(len(result.events),3)
        self.assertEqual(result.counts['duplicates'],1)
        self.assertEqual(result.events[-1].text_parts,('A',))
        self.assertEqual(result.events[-1].supersedes,result.events[-2].key)
        self.assertEqual(len({event.key for event in result.events}),3)
        self.assertTrue(all(verify_evidence(self.path,event) for event in result.events))
