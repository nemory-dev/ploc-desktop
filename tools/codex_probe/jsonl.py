"""Experimental reader for observed paginated Codex rollout formats.

Only persisted completed items are evidence. Model-context response_items are a
separate representation and must never be counted again as user interactions.
"""

from dataclasses import dataclass, replace
import hashlib
import json
import os
import stat
import uuid

from .snapshot import ProbeError


SUPPORTED_VERSIONS = frozenset({'0.155.0-alpha.9.2', '0.158.0-alpha.2'})
MAX_RECORD_BYTES = 16 * 1024 * 1024
MAX_FILE_BYTES = 64 * 1024 * 1024
ITEM_KINDS = {
    'UserMessage': 'user_message', 'AgentMessage': 'agent_message',
    'CommandExecution': 'command_execution', 'FileChange': 'file_change',
    'McpToolCall': 'mcp_tool_call', 'FunctionCallOutput': 'function_call_output',
    'Reasoning': 'reasoning', 'SubAgentActivity': 'subagent_activity',
    'CollabAgentToolCall': 'collaboration', 'ImageView': 'image_view',
    'ContextCompaction': 'context_compaction',
}
IGNORED_RECORDS = frozenset({'response_item', 'turn_context', 'world_state',
                            'token_usage_record', 'inter_agent_communication_metadata'})
IGNORED_EVENTS = frozenset({'token_count', 'thread_settings_applied'})


@dataclass(frozen=True)
class Locator:
    line: int
    offset: int
    length: int
    digest: str


@dataclass(frozen=True)
class Event:
    key: str
    thread_id: str
    turn_id: str
    item_id: str
    kind: str
    text_parts: tuple[str, ...]
    occurred_at_ms: int | None
    payload: dict
    locator: Locator
    inherited: bool
    supersedes: str | None


@dataclass(frozen=True)
class Inspection:
    source_version: str
    thread_id: str
    session_id: str | None
    input_digest: str
    events: tuple[Event, ...]
    counts: dict[str, int]
    limitations: tuple[str, ...]


def _open_regular(path):
    try:
        descriptor = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        stream = os.fdopen(descriptor, 'rb')
        if not stat.S_ISREG(os.fstat(stream.fileno()).st_mode):
            stream.close()
            raise ProbeError('unsafe_sample')
        return stream
    except OSError:
        raise ProbeError('unsafe_sample') from None


def _metadata(record):
    try:
        if record['type'] != 'session_meta':
            raise ValueError()
        meta = record['payload']
        uuid.UUID(meta['id'])
        if meta.get('cli_version') not in SUPPORTED_VERSIONS:
            raise ProbeError('unsupported_source_version')
        if meta.get('history_mode') != 'paginated':
            raise ProbeError('unsupported_history_mode')
        return meta
    except (KeyError, TypeError, ValueError, AttributeError):
        raise ProbeError('invalid_session_metadata') from None


def _signature(payload):
    item = payload['item']
    semantic = {'identity': (payload['thread_id'], payload['turn_id'], item['id']),
                'item': item, 'completed_at_ms': payload.get('completed_at_ms'),
                'started_at_ms': payload.get('started_at_ms')}
    return hashlib.sha256(json.dumps(semantic, ensure_ascii=False, sort_keys=True).encode()).hexdigest()


def _event_key(signature, supersedes):
    return hashlib.sha256(json.dumps([signature, supersedes]).encode()).hexdigest()


def _completed(payload, locator, thread_id, previous, limitations):
    item = payload.get('item')
    if not isinstance(item, dict):
        raise ValueError()
    identity = (payload.get('thread_id'), payload.get('turn_id'), item.get('id'))
    if any(not isinstance(value, str) or not value for value in identity) or not isinstance(item.get('type'), str):
        raise ValueError()
    stamp = payload.get('completed_at_ms')
    if stamp is not None and (type(stamp) is not int or stamp < 0):
        raise ValueError()
    kind = ITEM_KINDS.get(item['type'], 'unsupported')
    text = []
    if kind in ('user_message', 'agent_message'):
        if not isinstance(item.get('content'), list):
            raise ValueError()
        for part in item['content']:
            if not isinstance(part, dict) or not isinstance(part.get('type'), str):
                raise ValueError()
            if part['type'] in ('text', 'Text'):
                if not isinstance(part.get('text'), str):
                    raise ValueError()
                text.append(part['text'])
            else:
                limitations.add('non_text_content')
    signature = _signature(payload)
    latest = previous.get(identity)
    if latest is not None and latest[0] == signature:
        return None
    supersedes = latest[1] if latest is not None else None
    key = _event_key(signature, supersedes)
    if supersedes is not None:
        limitations.add('event_revisions')
    inherited = identity[0] != thread_id
    if inherited:
        limitations.add('inherited_history')
    if kind == 'context_compaction':
        limitations.add('compacted_history')
    event = Event(key, *identity, kind, tuple(text), stamp, item, locator, inherited, supersedes)
    previous[identity] = (signature, key)
    return event


def inspect_jsonl(path, *, max_record_bytes=MAX_RECORD_BYTES, cancelled=lambda: False):
    counts = dict.fromkeys(('events', 'duplicates', 'ignored', 'unsupported', 'errors', 'incomplete'), 0)
    events, limitations, previous, active = [], set(), {}, set()
    digest = hashlib.sha256()
    meta = None
    offset = line_number = 0
    with _open_regular(path) as stream:
        before = os.fstat(stream.fileno())
        if before.st_size > MAX_FILE_BYTES:
            raise ProbeError('sample_too_large')
        while True:
            if cancelled():
                raise ProbeError('cancelled')
            line = stream.readline(max_record_bytes + 1)
            if not line:
                break
            if len(line) > max_record_bytes:
                raise ProbeError('record_too_large')
            line_number += 1
            locator = Locator(line_number, offset, len(line), hashlib.sha256(line).hexdigest())
            offset += len(line)
            if offset > MAX_FILE_BYTES:
                raise ProbeError('sample_too_large')
            digest.update(line)
            try:
                record = json.loads(line)
                if not isinstance(record, dict):
                    raise ValueError()
            except (ValueError, UnicodeError, RecursionError):
                if line_number == 1:
                    raise ProbeError('invalid_session_metadata') from None
                counts['errors' if line.endswith(b'\n') else 'incomplete'] += 1
                continue
            if line_number == 1:
                meta = _metadata(record)
                counts['ignored'] += 1
                continue
            kind, payload = record.get('type'), record.get('payload')
            if not isinstance(kind, str):
                counts['errors'] += 1
                continue
            if kind == 'compacted':
                limitations.add('compacted_history')
                counts['ignored'] += 1
            elif kind in IGNORED_RECORDS:
                counts['ignored'] += 1
            elif kind == 'event_msg' and isinstance(payload, dict):
                subkind = payload.get('type')
                if not isinstance(subkind, str):
                    counts['errors'] += 1
                    continue
                if subkind == 'item_completed':
                    try:
                        event = _completed(payload, locator, meta['id'], previous, limitations)
                    except (ValueError, TypeError, RecursionError):
                        counts['errors'] += 1
                        continue
                    if event is None:
                        counts['duplicates'] += 1
                    else:
                        events.append(event)
                        counts['unsupported' if event.kind == 'unsupported' else 'events'] += 1
                elif subkind in ('task_started', 'task_complete', 'turn_aborted'):
                    turn_id = payload.get('turn_id')
                    if not isinstance(turn_id, str) or not turn_id:
                        counts['errors'] += 1
                    else:
                        if subkind == 'task_started':
                            active.add(turn_id)
                        else:
                            active.discard(turn_id)
                        counts['ignored'] += 1
                elif subkind in IGNORED_EVENTS:
                    counts['ignored'] += 1
                else:
                    counts['unsupported'] += 1
            else:
                counts['unsupported'] += 1
        after = os.fstat(stream.fileno())
        if (before.st_size, before.st_mtime_ns) != (after.st_size, after.st_mtime_ns):
            raise ProbeError('source_changed_during_read')
    if meta is None:
        raise ProbeError('invalid_session_metadata')
    if active:
        limitations.add('in_progress_turn')
    for key, warning in [('errors', 'malformed_records'), ('incomplete', 'incomplete_tail'), ('unsupported', 'unsupported_records')]:
        if counts[key]:
            limitations.add(warning)
    return Inspection(meta['cli_version'], meta['id'], meta.get('session_id'), digest.hexdigest(),
                      tuple(events), counts, tuple(sorted(limitations)))


def verify_evidence(path, event):
    locator = event.locator
    if locator.offset < 0 or not 0 < locator.length <= MAX_RECORD_BYTES:
        return False
    try:
        with _open_regular(path) as stream:
            first = stream.readline(MAX_RECORD_BYTES + 1)
            if len(first) > MAX_RECORD_BYTES or locator.offset < len(first):
                return False
            metadata = _metadata(json.loads(first))
            remaining = locator.offset - len(first)
            line_number = 1 + first.count(b'\n')
            while remaining:
                block = stream.read(min(1024 * 1024, remaining))
                if not block:
                    return False
                line_number += block.count(b'\n')
                remaining -= len(block)
            if line_number != locator.line:
                return False
            raw = stream.read(locator.length)
        if hashlib.sha256(raw).hexdigest() != locator.digest:
            return False
        record = json.loads(raw)
        payload = record['payload']
        if record['type'] != 'event_msg' or payload['type'] != 'item_completed':
            return False
        expected = _completed(payload, locator, metadata['id'], {}, set())
        # The revision chain participates in the key; the raw locator binds its content.
        expected = replace(expected, supersedes=event.supersedes,
                           key=_event_key(_signature(payload), event.supersedes))
        return expected == event
    except (OSError, ProbeError, ValueError, KeyError, TypeError, RecursionError):
        return False


def summarize(result):
    def capability(values):
        if not values or not any(values):
            return 'unavailable'
        return 'available' if all(values) else 'partial'
    users = [e for e in result.events if e.kind == 'user_message']
    agents = [e for e in result.events if e.kind == 'agent_message']
    commands = [e for e in result.events if e.kind == 'command_execution']
    return {'source_version': result.source_version, 'raw_records': sum(result.counts.values()),
            'counts': result.counts, 'event_count': len(result.events),
            'user_messages': len(users), 'agent_messages': len(agents), 'commands': len(commands),
            'inherited_events': sum(e.inherited for e in result.events),
            'coverage': 'partial' if result.limitations else 'supported_records_read',
            'limitations': result.limitations, 'outcome': 'undetermined',
            'independent_case_count': 'not_assessed',
            'capabilities': {
                'request_text': capability([bool(e.text_parts) and any(e.text_parts) for e in users]),
                'response_text': capability([bool(e.text_parts) and any(e.text_parts) for e in agents]),
                'command_output': capability([e.payload.get('aggregated_output') is not None for e in commands]),
                'exit_codes': capability([type(e.payload.get('exit_code')) is int for e in commands]),
                'item_timestamps': capability([e.occurred_at_ms is not None for e in result.events]),
                'source_completeness': 'unverified', 'original_ui_comparison': 'pending'}}
