#!/usr/bin/python3
"""Local acknowledgement for the P1-1 desktop study. Install copies as codex and claude."""

import json
from pathlib import Path
import sys
import uuid


def send(message):
    print(json.dumps(message, ensure_ascii=False), flush=True)


def acknowledgement(resuming):
    action = "재개" if resuming else "시작"
    return f"[P1 합성 접수] {action} · {Path.cwd().parent.name}/{Path.cwd().name}"


def codex():
    thread = None
    resuming = False
    for line in sys.stdin:
        request = json.loads(line)
        if "id" not in request:
            continue
        method = request.get("method")
        reply = {"id": request["id"]}
        if method == "initialize":
            send({**reply, "result": {}})
        elif method == "account/read":
            send({**reply, "result": {"account": {"type": "chatgpt"}}})
        elif method in ("thread/start", "thread/resume"):
            resuming = method == "thread/resume"
            thread = request["params"]["threadId"] if resuming else str(uuid.uuid4())
            send({**reply, "result": {"thread": {"id": thread}}})
        elif method == "turn/start" and thread:
            turn = str(uuid.uuid4())
            send({"method": "turn/started", "params": {"threadId": thread, "turn": {"id": turn}}})
            send({**reply, "result": {"turn": {"id": turn}}})
            send({"method": "item/agentMessage/delta", "params": {
                "threadId": thread, "turnId": turn, "delta": acknowledgement(resuming)
            }})
            send({"method": "turn/completed", "params": {"threadId": thread, "turn": {"id": turn, "status": "completed"}}})
        else:
            send({**reply, "error": {"code": -32601, "message": "P1 fixture supports task start and resume only"}})


def claude(args):
    if args[-3:] == ["auth", "status", "--json"]:
        send({"loggedIn": True, "authMethod": "claude.ai", "apiProvider": "firstParty"})
        return
    options = args[:args.index("--")] if "--" in args else args
    if not ({"--resume", "--session-id"} & set(options)):
        sys.exit("Expected a Ploc session argument")
    print(acknowledgement("--resume" in options), flush=True)
    for _ in sys.stdin:  # Keep the PTY attached until the operator ends the session.
        print("[P1 합성 입력 접수]", flush=True)


if __name__ == "__main__":
    name = Path(sys.argv[0]).name
    if name == "codex":
        codex()
    elif name == "claude":
        claude(sys.argv[1:])
    else:
        sys.exit("Install as codex or claude in the study's temporary bin directory")
