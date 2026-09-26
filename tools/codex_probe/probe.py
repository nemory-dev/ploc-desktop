"""API history collection and conservative, content-free capability summaries."""

from collections import Counter
import hashlib
import json

from .snapshot import ProbeError


SOURCE_KINDS = ['cli', 'vscode', 'exec', 'appServer', 'subAgent', 'subAgentReview',
                'subAgentCompact', 'subAgentThreadSpawn', 'subAgentOther', 'unknown']
KNOWN_ITEMS = frozenset({'userMessage', 'agentMessage', 'hookPrompt', 'functionCallOutput',
                         'plan', 'reasoning', 'commandExecution', 'fileChange', 'mcpToolCall',
                         'dynamicToolCall', 'collabAgentToolCall', 'subAgentActivity',
                         'webSearch', 'imageView', 'imageGeneration', 'enteredReviewMode',
                         'exitedReviewMode', 'contextCompaction'})


def collect_pages(request, method, params, *, max_pages=100):
    pages, seen = [], set()
    cursor = None
    for _ in range(max_pages):
        response = request(method, {**params, 'cursor': cursor})
        if not isinstance(response.get('data'), list):
            raise ProbeError('invalid_page')
        pages.append(response)
        # Never mistake an incomplete/malformed response for the last page.
        if 'nextCursor' not in response:
            raise ProbeError('missing_pagination_marker')
        cursor = response['nextCursor']
        if cursor is None:
            return pages
        if not isinstance(cursor, str) or not cursor:
            raise ProbeError('invalid_cursor')
        if cursor in seen:
            raise ProbeError('cursor_cycle')
        seen.add(cursor)
    raise ProbeError('page_limit')


def read_thread(request, thread_id):
    responses = []
    def capture(method, params):
        response = request(method, params)
        responses.append(response)
        return response

    metadata = capture('thread/read', {'threadId': thread_id, 'includeTurns': False}).get('thread')
    if not isinstance(metadata, dict) or metadata.get('id') != thread_id:
        raise ProbeError('thread_identity_mismatch')
    mode = metadata.get('historyMode', 'legacy')
    items, locators, limitations = [], [], []
    turns = []
    if mode == 'legacy':
        payload = capture('thread/read', {'threadId': thread_id, 'includeTurns': True}).get('thread')
        if not isinstance(payload, dict) or payload.get('id') != thread_id:
            raise ProbeError('thread_identity_mismatch')
        turns = payload.get('turns')
        if not isinstance(turns, list):
            raise ProbeError('missing_turns')
        for t_index, turn in enumerate(turns):
            if not isinstance(turn, dict) or not isinstance(turn.get('items'), list):
                raise ProbeError('invalid_turn')
            if turn.get('itemsView', 'full') != 'full':
                limitations.append('summary_items')
            for i_index, item in enumerate(turn['items']):
                items.append(item)
                locators.append(f'/responses/1/thread/turns/{t_index}/items/{i_index}')
    elif mode == 'paginated':
        turn_pages = collect_pages(capture, 'thread/turns/list', {
            'threadId': thread_id, 'itemsView': 'notLoaded', 'sortDirection': 'asc', 'limit': 100})
        turns = [turn for page in turn_pages for turn in page['data']]
        seen_turns = set()
        for turn in turns:
            if not isinstance(turn, dict) or not isinstance(turn.get('id'), str):
                raise ProbeError('invalid_turn')
            if turn['id'] in seen_turns:
                raise ProbeError('duplicate_turn_identity')
            seen_turns.add(turn['id'])
            start = len(responses)
            pages = collect_pages(capture, 'thread/items/list', {
                'threadId': thread_id, 'turnId': turn['id'], 'sortDirection': 'asc', 'limit': 100})
            for page_index, page in enumerate(pages):
                for index, entry in enumerate(page['data']):
                    if not isinstance(entry, dict) or entry.get('turnId') != turn['id'] or 'item' not in entry:
                        raise ProbeError('item_turn_mismatch')
                    items.append(entry['item'])
                    locators.append(f'/responses/{start + page_index}/data/{index}/item')
    else:
        raise ProbeError('unsupported_history_mode')
    identities = set()
    for item in items:
        if not isinstance(item, dict) or not isinstance(item.get('id'), str) or not isinstance(item.get('type'), str):
            raise ProbeError('invalid_item')
        if item['id'] in identities:
            limitations.append('duplicate_item_identity')
        identities.add(item['id'])
    if any(t.get('status') == 'inProgress' for t in turns):
        limitations.append('in_progress_turn')
    return {'metadata': metadata, 'turns': turns, 'items': items, 'responses': responses,
            'locators': locators, 'coverage': 'partial' if limitations else 'api_complete',
            'limitations': sorted(set(limitations))}


def fingerprint(result):
    # Runtime state, absolute staging paths, and preview metadata are not stable evidence.
    evidence = {'items': result['items'], 'turns': [
        {k: t.get(k) for k in ('id', 'status', 'startedAt', 'completedAt', 'itemsView')}
        for t in result['turns']]}
    return hashlib.sha256(json.dumps(evidence, sort_keys=True, ensure_ascii=False).encode()).digest()


def summarize_thread(result):
    items = result['items']
    counts = Counter(item['type'] if item['type'] in KNOWN_ITEMS else 'unknown' for item in items)
    commands = [item for item in items if item['type'] == 'commandExecution']
    tools = [item for item in items if item['type'] in ('commandExecution', 'functionCallOutput', 'mcpToolCall', 'dynamicToolCall')]
    def availability(values):
        if not values or not any(values):
            return 'unavailable'
        return 'available' if all(values) else 'partial'
    def output_available(item):
        field = {'commandExecution': 'aggregatedOutput', 'functionCallOutput': 'output',
                 'mcpToolCall': 'result', 'dynamicToolCall': 'contentItems'}[item['type']]
        return item.get(field) is not None
    return {
        'history_mode': result['metadata'].get('historyMode', 'legacy'),
        'turn_count': len(result['turns']), 'item_count': len(items),
        'item_kinds': dict(sorted(counts.items())), 'unknown_items': counts['unknown'],
        'coverage': result['coverage'], 'limitations': result['limitations'],
        'fork_lineage_present': result['metadata'].get('forkedFromId') is not None,
        'outcome': 'undetermined',
        'capabilities': {
            'user_messages': availability([bool(counts['userMessage'])]),
            'agent_messages': availability([bool(counts['agentMessage'])]),
            'tool_output': availability([output_available(i) for i in tools]),
            'exit_codes': availability([c.get('exitCode') is not None for c in commands]),
            'item_timestamps': 'unavailable',
            'attachments': 'unverified',
            'source_completeness': 'unverified',
            'original_ui_comparison': 'pending'},
    }
