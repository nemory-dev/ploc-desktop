"""Isolation policy and source contract experiment orchestration."""

import json
from pathlib import Path

from .probe import SOURCE_KINDS, collect_pages, fingerprint, read_thread, summarize_thread
from .snapshot import ProbeError


def isolated_environment(root):
    # These standard variables are set only for the isolated child, never the caller.
    return {'HOME': str(root / 'home'), 'CODEX_HOME': str(root / 'codex'),
            'TMPDIR': str(root / 'tmp'), 'PATH': '/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin',
            'LANG': 'en_US.UTF-8', 'RUST_LOG': 'off'}


def sandbox_profile(root, source_paths):
    quote = lambda value: json.dumps(str(value))
    home = Path.home()
    blocked = [f'(subpath {quote(home / ".codex")})',
               f'(subpath {quote(home / ".agents")})',
               f'(subpath {quote(home / "Library/Keychains")})']
    blocked += [f'(literal {quote(path.resolve())})' for path in source_paths]
    return '\n'.join([
        '(version 1)', '(allow default)', '(deny network*)',
        f'(deny file-write* (require-all (require-not (subpath {quote(root.resolve())})) '
        '(require-not (literal "/dev/null"))))',
        '(deny file-read* ' + ' '.join(blocked) + ')'])


def run_probe(request, samples, *, review_writer=None):
    selected = {sample.thread_id for sample in samples}
    report = {'status': 'observed', 'p1_acceptance': 'pending_original_ui_comparison',
              'lists': {}, 'samples': []}
    for label, params in [
        ('db_only_active_before_repair', {'useStateDbOnly': True, 'sourceKinds': SOURCE_KINDS, 'archived': False}),
        ('db_only_archived_before_repair', {'useStateDbOnly': True, 'sourceKinds': SOURCE_KINDS, 'archived': True}),
        ('default_sources_active', {'useStateDbOnly': False, 'archived': False}),
        ('explicit_sources_active', {'useStateDbOnly': False, 'sourceKinds': SOURCE_KINDS, 'archived': False}),
        ('explicit_sources_archived', {'useStateDbOnly': False, 'sourceKinds': SOURCE_KINDS, 'archived': True}),
        ('db_only_active_after_repair', {'useStateDbOnly': True, 'sourceKinds': SOURCE_KINDS, 'archived': False}),
    ]:
        try:
            pages = collect_pages(request, 'thread/list', {**params, 'limit': 2})
            rows = [row for page in pages for row in page['data']]
            if any(not isinstance(row, dict) or not isinstance(row.get('id'), str) for row in rows):
                raise ProbeError('invalid_list_entry')
            ids = {row['id'] for row in rows}
            report['lists'][label] = {'pages': len(pages), 'returned': len(rows),
                                      'selected_found': len(ids & selected),
                                      'unexpected_threads': len(ids - selected),
                                      'duplicate_entries': len(rows) - len(ids), 'pagination': 'complete'}
            if ids - selected or len(rows) != len(ids):
                report['status'] = 'partial'
        except ProbeError as error:
            report['status'] = 'partial'
            report['lists'][label] = {'error': str(error), 'pagination': 'partial'}
    for index, sample in enumerate(samples, 1):
        row = {'sample_number': index, 'archived': sample.archived, 'input_bytes': sample.size,
               'raw_records': sample.records, 'malformed_records': sample.errors,
               'incomplete_records': sample.incomplete}
        try:
            first = read_thread(request, sample.thread_id)
            second = read_thread(request, sample.thread_id)
            row.update(summarize_thread(first))
            row['repeat_read_identical'] = fingerprint(first) == fingerprint(second)
            row['minimum_messages_present'] = all(
                row['capabilities'][kind] == 'available' for kind in ('user_messages', 'agent_messages'))
            if review_writer is not None:
                review_writer.write(index, first)
            if (first['coverage'] != 'api_complete' or second['coverage'] != 'api_complete'
                    or not row['repeat_read_identical'] or sample.errors or sample.incomplete
                    or row['unknown_items'] or not row['minimum_messages_present']):
                report['status'] = 'partial'
        except ProbeError as error:
            row.update({'coverage': 'partial', 'error': str(error)})
            report['status'] = 'partial'
        report['samples'].append(row)
    return report
