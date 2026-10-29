"""Fail-closed subprocess boundary for unittest, including accidentally unmocked probes.

Imported by every subprocess-capable test module, so filtered runs are guarded too.
Grants contain the complete synthetic command and are local to the current context.
"""
from contextlib import contextmanager
from contextvars import ContextVar
import os
import sys

_allowed = ContextVar('ploc_test_commands', default=())
_live = ContextVar('ploc_live_probe', default=False)


def _audit(event, args):
    if _live.get():
        return
    if event == 'subprocess.Popen':
        executable, command, _, _ = args
        if isinstance(command, (list, tuple)):
            signature = tuple(os.fsdecode(part) for part in command)
            if (os.fsdecode(executable), signature) in _allowed.get():
                return
        raise RuntimeError('test_process_not_allowed')
    if event in ('os.system', 'os.exec', 'os.posix_spawn', 'os.spawn'):
        raise RuntimeError('test_process_not_allowed')


sys.addaudithook(_audit)


@contextmanager
def allow_command(command):
    signature = tuple(os.fsdecode(part) for part in command)
    token = _allowed.set((*_allowed.get(), (signature[0], signature)))
    try:
        yield
    finally:
        _allowed.reset(token)


@contextmanager
def live_probe():
    if os.environ.get('PLOC_RUN_INTEGRATION') != '1':
        raise RuntimeError('live_probe_requires_explicit_opt_in')
    token = _live.set(True)
    try:
        yield
    finally:
        _live.reset(token)
