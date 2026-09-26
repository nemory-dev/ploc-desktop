"""Synchronous, bounded JSONL transport for a short-lived local helper."""

import json
import os
import selectors
import signal
import subprocess
import time

from .snapshot import ProbeError


READ_METHODS = frozenset({'initialize', 'thread/list', 'thread/read',
                          'thread/turns/list', 'thread/items/list'})


class RPCClient:
    def __init__(self, command, *, env=None, cwd=None, timeout=15,
                 max_response_bytes=32 * 1024 * 1024,
                 max_total_bytes=256 * 1024 * 1024):
        self.timeout = timeout
        self.max_response_bytes = max_response_bytes
        self.max_total_bytes = max_total_bytes
        self.total_bytes = 0
        self.sequence = 0
        self.buffer = bytearray()
        self.closed = False
        self.selector = selectors.DefaultSelector()
        self.writer = selectors.DefaultSelector()
        try:
            self.process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                            stderr=subprocess.DEVNULL, env=env, cwd=cwd,
                                            start_new_session=True, bufsize=0)
        except OSError:
            self.selector.close()
            self.writer.close()
            raise ProbeError('helper_start_failed') from None
        os.set_blocking(self.process.stdin.fileno(), False)
        self.selector.register(self.process.stdout, selectors.EVENT_READ)
        self.writer.register(self.process.stdin, selectors.EVENT_WRITE)

    def initialize(self):
        result = self.request('initialize', {
            'clientInfo': {'name': 'ploc_collection_probe', 'version': '0.1.0'},
            'capabilities': {'experimentalApi': True}})
        self._send({'method': 'initialized', 'params': {}})
        return result

    def _send(self, value, deadline=None):
        payload = json.dumps(value, separators=(',', ':')).encode() + b'\n'
        if len(payload) > 4096:
            raise ProbeError('request_too_large')
        deadline = deadline if deadline is not None else time.monotonic() + self.timeout
        pending = memoryview(payload)
        while pending:
            remaining = deadline - time.monotonic()
            if remaining <= 0 or not self.writer.select(remaining):
                raise ProbeError('rpc_timeout')
            try:
                written = os.write(self.process.stdin.fileno(), pending)
            except BlockingIOError:
                continue
            except (OSError, ValueError):
                raise ProbeError('helper_exited') from None
            pending = pending[written:]

    def request(self, method, params):
        if method not in READ_METHODS:
            raise ProbeError('method_not_allowed')
        self.sequence += 1
        request_id = self.sequence
        deadline = time.monotonic() + self.timeout
        self._send({'id': request_id, 'method': method, 'params': params}, deadline)
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise ProbeError('rpc_timeout')
            newline = self.buffer.find(b'\n')
            if newline < 0:
                if not self.selector.select(remaining):
                    raise ProbeError('rpc_timeout')
                chunk = os.read(self.process.stdout.fileno(), 65536)
                if not chunk:
                    raise ProbeError('helper_exited')
                self.total_bytes += len(chunk)
                if self.total_bytes > self.max_total_bytes:
                    raise ProbeError('total_response_limit')
                self.buffer.extend(chunk)
                newline = self.buffer.find(b'\n')
                if (newline < 0 and len(self.buffer) > self.max_response_bytes) or newline > self.max_response_bytes:
                    raise ProbeError('response_too_large')
                if newline < 0:
                    continue
            line = self.buffer[:newline]
            del self.buffer[:newline + 1]
            if len(line) > self.max_response_bytes:
                raise ProbeError('response_too_large')
            try:
                response = json.loads(line)
            except (ValueError, UnicodeError):
                raise ProbeError('invalid_rpc_json') from None
            if not isinstance(response, dict):
                raise ProbeError('invalid_rpc_response')
            if 'method' in response:
                if 'id' in response:
                    # Decline server-initiated actions. Never execute a tool/approval request.
                    self._send({'id': response['id'], 'error': {
                        'code': -32601, 'message': 'Read-only probe'}}, deadline)
                continue
            if response.get('id') != request_id:
                raise ProbeError('rpc_id_mismatch')
            if 'error' in response:
                raise ProbeError('rpc_error')
            if not isinstance(response.get('result'), dict):
                raise ProbeError('invalid_rpc_response')
            return response['result']

    def close(self):
        if self.closed:
            return
        self.closed = True
        try:
            try:
                self.process.stdin.close()
            except OSError:
                # A broken pipe must not prevent termination and reaping.
                pass
            self.process.poll()
            try:
                os.killpg(self.process.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            try:
                self.process.wait(timeout=2)
            except subprocess.TimeoutExpired:
                pass
            # Also reap descendants if the group leader already exited.
            try:
                os.killpg(self.process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            self.process.wait(timeout=2)
        finally:
            self.process.stdout.close()
            self.selector.close()
            self.writer.close()

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.close()
