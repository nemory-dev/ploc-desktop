"""Run from the repository root: python3 -m tools.codex_probe --help."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import stat
import subprocess
import tempfile

from .rpc import RPCClient
from .review import ReviewWriter
from .runner import isolated_environment, run_probe, sandbox_profile
from .snapshot import ProbeError, stage_sample, verify_source


SUPPORTED_CLI_VERSIONS = frozenset({'0.155.1', '0.160.0'})


def file_hash(path):
    try:
        descriptor = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        with os.fdopen(descriptor, 'rb') as stream:
            if not stat.S_ISREG(os.fstat(stream.fileno()).st_mode):
                raise ProbeError('unsafe_snapshot_file')
            return hashlib.file_digest(stream, 'sha256').digest()
    except OSError:
        raise ProbeError('unsafe_snapshot_file') from None


def inventory(root):
    files = {}
    for directory, _, names in os.walk(root, followlinks=False):
        for name in names:
            path = Path(directory) / name
            if stat.S_ISREG(path.lstat().st_mode):
                files[path.relative_to(root)] = file_hash(path)
    return files


def execute(args):
    if platform.system() != 'Darwin' or not Path('/usr/bin/sandbox-exec').exists():
        raise ProbeError('macos_sandbox_required')
    inputs = [(Path(p), False) for p in args.sample] + [(Path(p), True) for p in args.archived_sample]
    if not 1 <= len(inputs) <= 10:
        raise ProbeError('select_1_to_10_samples')
    executable = shutil.which(args.codex)
    if not executable:
        raise ProbeError('codex_not_found')
    review_writer = None
    # Private, auto-cleaned directory outside the repository. No response export by default.
    with tempfile.TemporaryDirectory(prefix='ploc-probe-') as temporary:
        root = Path(temporary).resolve()
        for name in ('home', 'codex', 'tmp'):
            (root / name).mkdir(mode=0o700)
        samples = []
        for source, archived in inputs:
            sample = stage_sample(source, root / 'codex', archived=archived)
            samples.append(sample)
            if sum(item.size for item in samples) > 256 * 1024 * 1024:
                raise ProbeError('total_sample_limit')
        env = isolated_environment(root)
        policy = sandbox_profile(root, [sample.source for sample in samples])
        sandbox = ['/usr/bin/sandbox-exec', '-p', policy]
        config = root / 'codex/config.toml'
        config.write_text('[analytics]\nenabled = false\n[feedback]\nenabled = false\n', encoding='utf-8')
        config.chmod(0o600)
        try:
            version = subprocess.run([*sandbox, executable, '--version'], env=env, cwd=root,
                                     stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=10)
        except (OSError, subprocess.TimeoutExpired):
            raise ProbeError('sandbox_or_version_check_failed') from None
        if version.returncode != 0:
            raise ProbeError('sandbox_or_version_check_failed')
        match = re.fullmatch(rb'codex-cli ([0-9]+\.[0-9]+\.[0-9]+)\s*', version.stdout)
        cli_version = match.group(1).decode('ascii') if match is not None else None
        if cli_version not in SUPPORTED_CLI_VERSIONS:
            raise ProbeError('unsupported_cli_version')
        before = inventory(root)
        if args.review_dir is not None:
            review_writer = ReviewWriter(args.review_dir)
        with RPCClient([*sandbox, executable, 'app-server', '--listen', 'stdio://'],
                       env=env, cwd=root, timeout=args.timeout) as client:
            client.initialize()
            report = run_probe(client.request, samples, review_writer=review_writer)
        after = inventory(root)
        report['helper_exit_confirmed'] = client.process.poll() is not None
        report['cli_version'] = cli_version
        report['isolation'] = {'network': 'denied_by_macos_sandbox', 'credentials_copied': False,
                               'created_files': len(after.keys() - before.keys()),
                               'changed_files': sum(before[p] != after.get(p) for p in before)}
        report['source_files_unchanged'] = all(verify_source(sample) for sample in samples)
        report['copied_rollouts_unchanged'] = all(
            sample.destination.exists() and file_hash(sample.destination).hex() == sample.digest for sample in samples)
        if not report['source_files_unchanged'] or not report['copied_rollouts_unchanged']:
            report['status'] = 'partial'
    report['temporary_profile_removed'] = not root.exists()
    report['review_files_written'] = review_writer.written if review_writer is not None else 0
    return report


def main():
    parser = argparse.ArgumentParser(description='선택한 Codex JSONL 복사본을 격리 조회하는 P1 검증 도구')
    parser.add_argument('--sample', action='append', default=[], metavar='FILE', help='명시한 활성 기록 파일만 사용 (최대 합계 10개)')
    parser.add_argument('--archived-sample', action='append', default=[], metavar='FILE', help='명시한 아카이브 기록 파일만 사용')
    parser.add_argument('--codex', default='codex', help='검증된 Codex CLI 실행 파일')
    parser.add_argument('--review-dir', metavar='NEW_DIRECTORY', help='선택 사항: 원문 API 응답을 저장할 저장소 밖 새 폴더 (자동 삭제 안 함)')
    parser.add_argument('--timeout', type=float, default=15, help='각 RPC 제한 시간(초), 0 초과 60 이하')
    args = parser.parse_args()
    if not 0 < args.timeout <= 60:
        parser.error('--timeout must be > 0 and <= 60')
    try:
        report = execute(args)
    except ProbeError as error:
        report = {'status': 'failed', 'error': str(error), 'p1_acceptance': 'not_verified'}
    except KeyboardInterrupt:
        report = {'status': 'cancelled', 'p1_acceptance': 'not_verified'}
    except OSError:
        # Paths and operating-system messages may contain private input.
        report = {'status': 'failed', 'error': 'local_io_error', 'p1_acceptance': 'not_verified'}
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0 if report['status'] == 'observed' else 2


if __name__ == '__main__':
    raise SystemExit(main())
