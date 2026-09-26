"""Explicit opt-in API evidence export for manual local comparison."""

import json
import os
from pathlib import Path

from .snapshot import ProbeError


class ReviewWriter:
    def __init__(self, directory):
        self.directory = Path(directory).expanduser().resolve()
        repository = Path(__file__).resolve().parents[2]
        if self.directory.is_relative_to(repository) or any(
                (parent / '.git').exists() for parent in (self.directory, *self.directory.parents)):
            raise ProbeError('review_directory_inside_repository')
        if self.directory.exists():
            raise ProbeError('review_directory_must_be_new')
        try:
            self.directory.mkdir(mode=0o700, parents=False)
        except OSError:
            raise ProbeError('review_directory_unavailable') from None
        self.written = 0

    def write(self, number, result):
        # JSON Pointers resolve against this exact saved response array.
        evidence = {key: result[key] for key in ('responses', 'locators', 'coverage', 'limitations')}
        path = self.directory / f'sample-{number}.json'
        try:
            descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
            with os.fdopen(descriptor, 'w', encoding='utf-8') as output:
                json.dump(evidence, output, ensure_ascii=False)
                output.write('\n')
        except OSError:
            raise ProbeError('review_write_failed') from None
        self.written += 1
