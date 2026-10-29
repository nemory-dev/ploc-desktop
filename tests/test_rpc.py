import sys
import unittest

from process_guard import allow_command
from tools.codex_probe.rpc import RPCClient
from tools.codex_probe.snapshot import ProbeError


HELPER = '''
import json, sys
for line in sys.stdin:
 request = json.loads(line)
 if 'id' not in request: continue
 print(json.dumps({'method':'notification','params':{}}), flush=True)
 print(json.dumps({'id':request['id'],'result':{'ok':True}}), flush=True)
'''


class RPCTests(unittest.TestCase):
    def client(self, code=HELPER, **kwargs):
        command = [sys.executable, '-u', '-c', code]
        with allow_command(command):
            client = RPCClient(command, **kwargs)
        self.addCleanup(client.close)
        return client

    def test_handshake_request_and_cleanup(self):
        client = self.client()
        client.initialize()
        self.assertEqual(client.request('thread/list', {}), {'ok': True})
        client.close()
        self.assertIsNotNone(client.process.poll())

    def test_write_methods_are_rejected_before_sending(self):
        client = self.client()
        for method in ('thread/start', 'thread/resume', 'turn/start', 'thread/delete', 'command/exec'):
            with self.assertRaisesRegex(ProbeError, '^method_not_allowed$'):
                client.request(method, {})

    def test_timeout(self):
        client = self.client('import time; time.sleep(5)', timeout=0.1)
        with self.assertRaisesRegex(ProbeError, '^rpc_timeout$'):
            client.request('thread/list', {})

    def test_helper_exit(self):
        client = self.client('pass')
        with self.assertRaisesRegex(ProbeError, '^helper_exited$'):
            client.request('thread/list', {})

    def test_response_size_is_bounded(self):
        client = self.client("import sys; sys.stdin.readline(); print('x'*1000, flush=True)", max_response_bytes=100)
        with self.assertRaisesRegex(ProbeError, '^response_too_large$'):
            client.request('thread/list', {})

    def test_remote_error_text_never_leaks(self):
        helper = "import sys; sys.stdin.readline(); print('{\"id\":1,\"error\":{\"code\":-1,\"message\":\"SECRET\"}}',flush=True)"
        client = self.client(helper)
        with self.assertRaisesRegex(ProbeError, '^rpc_error$'):
            client.request('thread/list', {})

    def test_malformed_json_is_sanitized(self):
        client = self.client("import sys; sys.stdin.readline(); print('SECRET malformed',flush=True)")
        with self.assertRaisesRegex(ProbeError, '^invalid_rpc_json$'):
            client.request('thread/list', {})

    def test_stdin_backpressure_obeys_deadline(self):
        import time
        helper = '''
import json, time
for i in range(10000):
 print(json.dumps({'id':i,'method':'approval/request','params':{}}), flush=True)
time.sleep(5)
'''
        client = self.client(helper, timeout=0.1)
        # Keep a watchdog so a regression fails promptly instead of hanging the suite.
        import threading
        watchdog = threading.Timer(1, client.process.kill)
        watchdog.start()
        self.addCleanup(watchdog.cancel)
        started = time.monotonic()
        with self.assertRaisesRegex(ProbeError, '^rpc_timeout$'):
            client.request('thread/list', {})
        self.assertLess(time.monotonic() - started, 0.8)

    def test_stdin_close_failure_does_not_skip_process_cleanup(self):
        client = self.client('import time; time.sleep(5)')
        original = client.process.stdin
        class BrokenClose:
            def close(self):
                original.close()
                raise BrokenPipeError()
        client.process.stdin = BrokenClose()
        client.close()
        self.assertIsNotNone(client.process.poll())
