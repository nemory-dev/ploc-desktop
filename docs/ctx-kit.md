# ctx-kit 사용법

## 목적과 전제

여러 AI 도구가 같은 프로젝트 규칙·진행 상태·결정을 읽게 한다. Ploc 서버 저장/검색과는 독립이다.
macOS의 Bash와 Python 3가 필요하다. 로컬 `~/dev/ctx-kit`의 깨끗한 커밋 `28b49d7`에서 CLI 1.1.0을 복사했다.
실행 파일은 `scripts/ctx.sh`, 경로 설정은 `ctx.config.json`이다.

## 구성

```text
AGENTS.md ──────────────────┐
CLAUDE.md ──────────────────┼─→ docs/context/AGENT_RULES.md
.cursor/rules/context.mdc ──┘
docs/context/MASTER_PLAN.md     현재 상태·다음 행동
docs/context/decisions.md       확정한 선택·이유
docs/context/backlog.md         미확정 제안·질문
```

Antigravity는 Codex와 AGENTS.md 경로를 공유한다.
규칙 정본·계획·결정·백로그는 공유 가능한 파일로 관리한다. generated/work-log/archive는 로컬 파생 기록으로 Git 제외한다.
ctx-kit 기본 private context 구성과 달리 **규칙 정본은 ignore하지 않는다**. 개인 대화·이력서·자격증명은 넣지 않는다.

## 일상 작업

저장소 루트에서 실행한다.

```sh
bash scripts/ctx.sh status
bash scripts/ctx.sh sync
bash scripts/ctx.sh generate project
bash scripts/ctx.sh log --summary "이번 작업의 문제, 선택 이유, 검증 결과" --type work
bash scripts/ctx.sh timeline --limit 10
```

`generate project`는 README·문서·코드·테스트의 지정 패턴만 로컬 bundle로 모은다. 자동 업로드하지 않는다.
`export`는 계획·결정·백로그·타임라인 등을 출력한다. 외부 서비스에 붙이기 전에 내용을 확인한다.

새 checkout에서 링크/초기 파일이 없을 때:

```sh
bash scripts/ctx.sh init --no-hook --no-backfill
bash scripts/ctx.sh status
```

현재 설정은 자동 Git 연동과 자동 로그가 모두 꺼져 있다. `hook install`은 설정을 켜고 자동 커밋 훅을 설치하므로
사용자가 그 동작을 요청하기 전에는 실행하지 않는다. 일반 log/sync는 commit/push하지 않는다.

## 확인과 복구

```sh
bash -n scripts/ctx.sh
python3 -m json.tool ctx.config.json >/dev/null
bash scripts/ctx.sh status
bash scripts/ctx.sh hook status
readlink AGENTS.md
readlink .cursor/rules/context.mdc
git diff --check
```

- 링크가 깨졌으면 정본 존재를 먼저 확인하고 `sync`한다. sync는 등록된 규칙 파일을 링크로 교체하므로 별도 규칙을 만들었다면 먼저 정본에 병합한다.
- `python3`가 없으면 프로젝트에서 사용하는 Python 3 환경을 활성화한다.
- generated bundle이 커지면 `ctx.config.json`의 collect 패턴을 좁힌다. generated 자체는 수집 패턴에 넣지 않는다.
- 새 에이전트는 agent_rules에 경로를 등록한 후 sync한다. Cursor 링크는 중첩 디렉터리이므로 상대 경로가 다르며 정상이다.
- 공유 문서에 남길 수 없는 상세 기록은 Git 제외된 `private/` 등 별도 위치에 두고 export에 섞지 않는다.

## 이번 설치 검증 (2026-09-29)

- 원본 ctx.sh와 byte 단위 일치, Bash 문법·JSON 파싱·4개 agent 연결 확인.
- status/sync/generate/export/log/timeline 실행 성공. 현재 collect 패턴으로 40개 파일 생성 확인.
- 공유 Markdown은 Git 추적 가능, generated/work-log/archive는 Git 제외. 자동 Git 연동·훅 없음.
- `swift test`: 13개 통과. 최초 sandbox 캐시 쓰기 제한 후 권한을 허용해 재실행했다.
- `python3 -m unittest discover -s tests -v`: 60개 중 58개 통과, 조건부 통합 테스트 2개 skip.
- `git diff --check` 통과. 설치 전 기존 파일의 해시를 비교해 의도한 `.gitignore` 추가 외 변경 없음 확인.
- 앱 소스는 변경하지 않았으며 앱 패키징·수동 UI 검증은 이번 설정 작업에서 재실행하지 않았다.

통합 테스트 2개는 실제 Codex helper/OS 격리를 실행하는 opt-in 검사라 기본 실행에서 제외됐다.
필요하면 README의 Codex CLI 전제 조건을 확인한 뒤 `PLOC_RUN_INTEGRATION=1 python3 -m unittest discover -s tests -v`로 실행한다.

2026-10-07: 공유 커밋의 `git diff --check`를 위해 빈 문서 템플릿 4행의 끝 공백만 제거했다. CLI 동작은 유지한다.
