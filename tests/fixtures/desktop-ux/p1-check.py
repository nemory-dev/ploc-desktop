"""Read only the before/after records in a P1-1 synthetic study directory."""

import argparse
import json
from pathlib import Path
from unicodedata import normalize


parser = argparse.ArgumentParser()
parser.add_argument("root", type=Path)
parser.add_argument("task", choices=("N", "R"))
parser.add_argument("provider", choices=("codex", "claude"))
args = parser.parse_args()
root = Path(normalize("NFC", str(args.root.resolve())))
target = root / "봄" / "안내서"


def workspace(task):
    return Path(normalize("NFC", task["workspace"]))


def records(file):
    try:
        values = json.loads(file.read_text(encoding="utf-8"))
        if not isinstance(values, list):
            raise ValueError
        for task in values:
            if not isinstance(task, dict) or not all(isinstance(task.get(key), str) for key in ("id", "workspace", "goal")):
                raise ValueError
            if not isinstance(task.get("runs"), list):
                raise ValueError
            for run in task["runs"]:
                if not isinstance(run, dict) or not all(isinstance(run.get(key), str) for key in ("id", "provider")):
                    raise ValueError
                if run.get("context") is not None and not isinstance(run["context"], dict):
                    raise ValueError
        return values
    except (OSError, TypeError, ValueError):
        parser.error(f"{file.name} 기록을 확인할 수 없습니다. 결과는 미확인으로 남기세요.")


before = records(root / "before.json")
after = records(root / "state" / "AgentTasks" / "tasks.json")
prior_ids = {task["id"] for task in before}
prior_runs = {run["id"] for task in before for run in task["runs"]}
new_tasks = [task for task in after if task["id"] not in prior_ids]
new_runs = [(task, run) for task in after for run in task["runs"] if run["id"] not in prior_runs]
if not prior_ids.issubset(task["id"] for task in after) or not prior_runs.issubset(run["id"] for task in after for run in task["runs"]):
    parser.error("이전 작업·실행 기록이 누락되었습니다. 결과는 미확인으로 남기세요.")
if args.task == "N" and before:
    parser.error("N의 시작 기록은 빈 목록이어야 합니다.")
spring_goal = "운영 시작일을 한 문장으로 알려 주세요."
if args.task == "R":
    expected = [(root / "가을" / "안내서", "가을 안내서 제목을 확인해 주세요."), (target, spring_goal)]
    if len(before) != 2 or any(workspace(task) != folder or task["goal"] != goal or len(task["runs"]) != 1
                               or task["runs"][0]["provider"] != args.provider or not task["runs"][0].get("sessionID")
                               for task, (folder, goal) in zip(before, expected)):
        parser.error("R 시작 상태를 확인하세요. 지정 제공자의 가을·봄 작업과 해당 세션이 하나씩 필요합니다.")
original = before[1] if args.task == "R" else None
in_target = [(task, run) for task, run in new_runs if workspace(task) == target
             and (original is None or task["id"] == original["id"])]
print(f"전체 새 작업 {len(new_tasks)} · 전체 새 실행 {len(new_runs)} · 대상 작업의 새 실행 {len(in_target)}")
if len(new_runs) == 1:
    task, run = new_runs[0]
    context = run.get("context") or {}
    print("프로젝트 일치", workspace(task) == target, "· 제공자 일치", run["provider"] == args.provider)
    if original:
        source = original["runs"][-1]
        print("원래 작업 ID 일치", task["id"] == original["id"], "· 원본 실행 ID 일치", context.get("sourceRunID") == source["id"])
        print("비어 있지 않은 원래 세션 ID·제공자 일치",
              bool(source.get("sessionID")) and run.get("sessionID") == source["sessionID"] and run["provider"] == source["provider"])
        print("후속 요청 일치", context.get("userRequest") == "모임 장소도 한 문장으로 알려 주세요.")
    else:
        print("요청 일치", task["goal"] == spring_goal)
else:
    print("새 실행 하나를 특정할 수 없습니다. 수량과 관찰한 화면을 함께 기록하세요.")
