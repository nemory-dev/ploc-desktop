"""Bounded, explicit rollout copies. No profile, auth, or database discovery."""

from dataclasses import dataclass
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import stat
import uuid


class ProbeError(Exception):
    """A fixed diagnostic code, never source content or an underlying exception."""


@dataclass(frozen=True)
class Sample:
    source: Path
    destination: Path
    thread_id: str
    digest: str
    size: int
    records: int
    errors: int
    incomplete: int
    archived: bool


def stage_sample(source, profile, *, archived=False, max_bytes=64 * 1024 * 1024,
                 max_line_bytes=4 * 1024 * 1024):
    source, profile = Path(source).absolute(), Path(profile)
    destination = None
    created = False
    try:
        descriptor = os.open(source, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        with os.fdopen(descriptor, 'rb') as incoming:
            before = os.fstat(incoming.fileno())
            if not stat.S_ISREG(before.st_mode):
                raise ProbeError('unsafe_sample')
            if before.st_size > max_bytes:
                raise ProbeError('sample_too_large')
            first = incoming.readline(max_line_bytes + 1)
            if len(first) > max_line_bytes:
                raise ProbeError('record_too_large')
            try:
                meta = json.loads(first)
                if meta.get('type') != 'session_meta':
                    raise ValueError()
                thread_id = str(uuid.UUID(meta['payload']['id']))
                timestamp = datetime.fromisoformat(meta['payload']['timestamp'].replace('Z', '+00:00'))
            except (ValueError, KeyError, TypeError, AttributeError, RecursionError):
                raise ProbeError('invalid_session_metadata') from None
            folder = profile / ('archived_sessions' if archived else timestamp.strftime('sessions/%Y/%m/%d'))
            destination = folder / f'rollout-{timestamp:%Y-%m-%dT%H-%M-%S}-{thread_id}.jsonl'
            if list(profile.glob(f'**/rollout-*-{thread_id}.jsonl')):
                raise ProbeError('duplicate_thread')
            folder.mkdir(mode=0o700, parents=True, exist_ok=True)
            output_fd = os.open(destination, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            created = True
            digest = hashlib.sha256()
            records = errors = incomplete = size = 0
            with os.fdopen(output_fd, 'wb') as outgoing:
                line = first
                while line:
                    size += len(line)
                    if size > max_bytes:
                        raise ProbeError('sample_too_large')
                    if len(line) > max_line_bytes:
                        raise ProbeError('record_too_large')
                    records += 1
                    try:
                        record = json.loads(line)
                        if not isinstance(record, dict):
                            errors += 1
                    except (ValueError, UnicodeError, RecursionError):
                        if line.endswith(b'\n'):
                            errors += 1
                        else:
                            incomplete += 1
                    digest.update(line)
                    outgoing.write(line)
                    line = incoming.readline(max_line_bytes + 1)
            after = os.fstat(incoming.fileno())
            if (before.st_size, before.st_mtime_ns) != (after.st_size, after.st_mtime_ns):
                raise ProbeError('source_changed_during_copy')
            return Sample(source, destination, thread_id, digest.hexdigest(), size,
                          records, errors, incomplete, archived)
    except OSError:
        if created:
            destination.unlink(missing_ok=True)
        raise ProbeError('unsafe_sample') from None
    except ProbeError:
        if created:
            destination.unlink(missing_ok=True)
        raise


def verify_source(sample):
    """Hash source again without printing it or following a substituted symlink."""
    try:
        descriptor = os.open(sample.source, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        with os.fdopen(descriptor, 'rb') as stream:
            current = os.fstat(stream.fileno())
            if not stat.S_ISREG(current.st_mode) or current.st_size != sample.size:
                return False
            digest = hashlib.sha256()
            remaining = sample.size
            while remaining:
                block = stream.read(min(1024 * 1024, remaining))
                if not block:
                    return False
                remaining -= len(block)
                digest.update(block)
            return not stream.read(1) and digest.hexdigest() == sample.digest
    except OSError:
        return False
