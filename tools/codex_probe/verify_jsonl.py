"""Validate selected paginated JSONL copies; no helper, network, or persistence."""

import argparse
import json
from pathlib import Path
import tempfile

from .jsonl import MAX_RECORD_BYTES, inspect_jsonl, summarize, verify_evidence
from .snapshot import ProbeError, stage_sample, verify_source


def validate_files(paths):
    if not 1 <= len(paths) <= 10:
        raise ProbeError('select_1_to_10_samples')
    report = {'status': 'observed', 'route': 'experimental_paginated_jsonl',
              'p1_acceptance': 'pending_original_ui_comparison', 'samples': []}
    copied_bytes = 0
    with tempfile.TemporaryDirectory(prefix='ploc-jsonl-validation-') as temporary:
        root = Path(temporary)
        for index, path in enumerate(paths, 1):
            row = {'sample_number': index}
            try:
                remaining = 256 * 1024 * 1024 - copied_bytes
                if remaining <= 0:
                    raise ProbeError('total_sample_limit')
                # A bad or duplicate input cannot invalidate another sample's report.
                sample = stage_sample(path, root / str(index), max_line_bytes=MAX_RECORD_BYTES,
                                      max_bytes=min(64 * 1024 * 1024, remaining))
                copied_bytes += sample.size
                first = inspect_jsonl(sample.destination)
                second = inspect_jsonl(sample.destination)
                row.update(summarize(first))
                row['input_bytes'] = sample.size
                row['repeat_read_identical'] = first == second
                row['all_evidence_verified'] = all(verify_evidence(sample.destination, event) for event in first.events)
                row['source_unchanged'] = verify_source(sample)
                row['snapshot_hash_matches'] = first.input_digest == sample.digest
                row['minimum_messages_present'] = all(row['capabilities'][field] == 'available'
                    for field in ('request_text', 'response_text'))
                if (first.limitations or not row['repeat_read_identical'] or not row['all_evidence_verified']
                        or not row['source_unchanged'] or not row['snapshot_hash_matches']
                        or not row['minimum_messages_present']):
                    report['status'] = 'partial'
            except ProbeError as error:
                row.update({'error': str(error), 'coverage': 'partial'})
                report['status'] = 'partial'
            except OSError:
                row.update({'error': 'local_io_error', 'coverage': 'partial'})
                report['status'] = 'partial'
            report['samples'].append(row)
    report['temporary_snapshots_removed'] = not root.exists()
    return report


def main():
    parser = argparse.ArgumentParser(description='선택한 paginated Codex JSONL의 원문 근거를 로컬 검증합니다.')
    parser.add_argument('--sample', action='append', required=True, metavar='FILE')
    args = parser.parse_args()
    try:
        report = validate_files(args.sample)
    except ProbeError as error:
        report = {'status': 'failed', 'error': str(error)}
    except KeyboardInterrupt:
        report = {'status': 'cancelled'}
    except OSError:
        report = {'status': 'failed', 'error': 'local_io_error'}
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0 if report['status'] == 'observed' else 2


if __name__ == '__main__':
    raise SystemExit(main())
