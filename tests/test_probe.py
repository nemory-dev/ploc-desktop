import copy
import json
import unittest

from tools.codex_probe.probe import collect_pages, read_thread, summarize_thread
from tools.codex_probe.snapshot import ProbeError


def thread(mode='legacy'):
    return {'id': 'thread-a', 'sessionId': 'session-a', 'historyMode': mode,
            'cliVersion': '0.155.1', 'source': 'vscode', 'forkedFromId': None,
            'turns': [{'id': 'turn-a', 'status': 'completed', 'items': [
                {'id': 'user-a', 'type': 'userMessage', 'content': [{'type': 'text', 'text': 'SENSITIVE prompt'}]},
                {'id': 'agent-a', 'type': 'agentMessage', 'text': 'SENSITIVE response'}]}]}


class ReaderTests(unittest.TestCase):
    def test_legacy_read_preserves_order_and_raw_locator(self):
        calls = []
        def request(method, params):
            calls.append((method, params))
            data = thread()
            if not params.get('includeTurns'):
                data['turns'] = []
            return {'thread': data}
        result = read_thread(request, 'thread-a')
        self.assertEqual([i['type'] for i in result['items']], ['userMessage', 'agentMessage'])
        self.assertEqual(result['locators'][1], '/responses/1/thread/turns/0/items/1')
        self.assertTrue(calls[-1][1]['includeTurns'])
        self.assertEqual(result['coverage'], 'api_complete')

    def test_paginated_reads_turns_and_items_to_end(self):
        calls = []
        def request(method, params):
            calls.append((method, params))
            if method == 'thread/read':
                return {'thread': thread('paginated')}
            if method == 'thread/turns/list':
                return {'data': [{'id': 'turn-a', 'status': 'completed', 'itemsView': 'notLoaded', 'items': []}], 'nextCursor': None}
            items = thread()['turns'][0]['items']
            index = 1 if params.get('cursor') else 0
            return {'data': [{'turnId': 'turn-a', 'item': items[index]}], 'nextCursor': None if index else 'next'}
        result = read_thread(request, 'thread-a')
        self.assertEqual(len(result['items']), 2)
        self.assertEqual(result['locators'], ['/responses/2/data/0/item', '/responses/3/data/0/item'])
        self.assertFalse(any(p.get('includeTurns') for m, p in calls))
        self.assertEqual(result['coverage'], 'api_complete')

    def test_cursor_cycle_and_page_limit_are_errors(self):
        request = lambda m, p: {'data': [], 'nextCursor': 'repeat'}
        with self.assertRaisesRegex(ProbeError, '^cursor_cycle$'):
            collect_pages(request, 'thread/list', {})
        with self.assertRaisesRegex(ProbeError, '^page_limit$'):
            collect_pages(request, 'thread/list', {}, max_pages=1)

    def test_missing_cursor_is_not_proof_of_completion(self):
        with self.assertRaisesRegex(ProbeError, '^missing_pagination_marker$'):
            collect_pages(lambda m, p: {'data': []}, 'thread/list', {})

    def test_summary_items_are_not_full_evidence(self):
        value = thread()
        value['turns'][0]['itemsView'] = 'summary'
        result = read_thread(lambda m, p: {'thread': value}, 'thread-a')
        self.assertEqual(result['coverage'], 'partial')
        self.assertIn('summary_items', result['limitations'])

    def test_unknown_history_mode_fails_closed(self):
        with self.assertRaisesRegex(ProbeError, '^unsupported_history_mode$'):
            read_thread(lambda m, p: {'thread': thread('future')}, 'thread-a')

    def test_wrong_thread_response_is_rejected(self):
        with self.assertRaisesRegex(ProbeError, '^thread_identity_mismatch$'):
            read_thread(lambda m, p: {'thread': thread()}, 'different-id')

    def test_summary_does_not_expose_content_ids_or_paths(self):
        result = read_thread(lambda m, p: {'thread': thread()}, 'thread-a')
        summary = summarize_thread(result)
        self.assertEqual(summary['item_count'], 2)
        encoded = json.dumps(summary)
        for private in ('SENSITIVE', 'thread-a', 'session-a', 'turn-a', 'user-a'):
            self.assertNotIn(private, encoded)
        self.assertEqual(summary['outcome'], 'undetermined')
        self.assertEqual(summary['capabilities']['item_timestamps'], 'unavailable')

    def test_unknown_items_and_missing_tool_output_are_reported(self):
        value = thread()
        value['turns'][0]['items'] += [
            {'id': 'unknown', 'type': 'sensitive-new-type'},
            {'id': 'cmd', 'type': 'commandExecution', 'status': 'completed', 'exitCode': None, 'aggregatedOutput': None}]
        result = read_thread(lambda m, p: {'thread': value}, 'thread-a')
        summary = summarize_thread(result)
        self.assertEqual(summary['unknown_items'], 1)
        self.assertEqual(summary['capabilities']['tool_output'], 'unavailable')
        self.assertEqual(summary['capabilities']['exit_codes'], 'unavailable')
        self.assertNotIn('sensitive-new-type', json.dumps(summary))

    def test_duplicate_items_are_not_independent_evidence(self):
        value = thread()
        value['turns'][0]['items'].append(copy.deepcopy(value['turns'][0]['items'][0]))
        result = read_thread(lambda m, p: {'thread': value}, 'thread-a')
        self.assertEqual(result['coverage'], 'partial')
        self.assertIn('duplicate_item_identity', result['limitations'])
