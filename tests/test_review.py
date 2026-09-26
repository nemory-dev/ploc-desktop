import json
from pathlib import Path
import tempfile
import unittest

from tools.codex_probe.review import ReviewWriter
from tools.codex_probe.snapshot import ProbeError


class ReviewTests(unittest.TestCase):
    def test_writes_private_exclusive_review_file(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp) / 'review'
            writer = ReviewWriter(root)
            writer.write(1, {'responses': [{'text': 'synthetic private'}], 'locators': [], 'coverage': 'api_complete', 'limitations': []})
            path = root / 'sample-1.json'
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)
            self.assertEqual(root.stat().st_mode & 0o777, 0o700)
            self.assertEqual(json.loads(path.read_text())['responses'][0]['text'], 'synthetic private')
            with self.assertRaisesRegex(ProbeError, '^review_write_failed$'):
                writer.write(1, {'responses': [], 'locators': [], 'coverage': 'api_complete', 'limitations': []})

    def test_refuses_existing_directory(self):
        with tempfile.TemporaryDirectory() as temp:
            with self.assertRaisesRegex(ProbeError, '^review_directory_must_be_new$'):
                ReviewWriter(Path(temp))

    def test_refuses_repository_directory(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / '.git').mkdir()
            with self.assertRaisesRegex(ProbeError, '^review_directory_inside_repository$'):
                ReviewWriter(root / 'output')
