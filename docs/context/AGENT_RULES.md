# Agent Rules — ploc-desktop

이 파일이 프로젝트 공통 규칙의 정본이다. 루트 AGENTS.md·CLAUDE.md와 Cursor 규칙은 이 파일의 상대 심볼릭 링크다.
사용자 지시를 우선하며, 규칙 수정은 이 파일에서만 한다.

## 세션 시작

1. `docs/context/MASTER_PLAN.md`: 현재 구현 상태와 다음 작업.
2. `docs/context/decisions.md`: 확정된 경계와 선택 이유.
3. `docs/context/backlog.md`: 미확정 개선안과 열린 질문.
4. 해당 작업의 문서·코드·테스트를 읽고 `git status --short`로 기존 변경을 확인한다.

진행 안내는 한국어로 짧게 한다. 계획·제안·과거 검증을 현재 구현 완료로 표현하지 않는다.
맥락이 서로 다르면 최신 날짜만으로 덮어쓰지 말고 코드와 검증 결과로 확인한다.

## 사용자와 작업 방식

- macOS Apple Silicon 환경. 사용자는 Android/Kotlin 경험이 있으며 서버·인프라·네트워크·보안은 기초 설명이 필요하다.
- 한국어로 구체적인 변경 의도, 경로, 실행 명령, 검증 결과를 설명한다.
- 조사 → 수정 → 검증 → 정리 순서로 진행하고, 요청을 해결하는 최소 범위만 변경한다.
- 기존 아키텍처·네이밍·스타일·의존성·오류 처리를 따른다. 추측 대신 코드·호출 흐름·공식 문서·테스트를 근거로 판단한다.
- 작은 합리적 가정은 명시하고 진행한다. 필요한 정보만 질문한다.
- 설명·검토·방향 요청은 분석과 제안만 한다. 수정·구현 요청은 직접 변경하고 검증한다.
- 대규모 리팩터링, public API, DB migration, build/CI 변경은 먼저 영향을 설명한다.
- 보안·데이터 삭제·비용 발생·외부 서비스 변경·배포에 영향을 주는 실행은 먼저 확인한다.
- 라이브러리는 명확한 이점이 있을 때만 추가하고 이유와 대안을 설명한다.
- 임시 코드·미사용 import·디버그 로그·불필요한 TODO를 남기지 않는다.
- 동시성·빈 입력·손상 데이터·타임아웃·권한 부족·취소를 고려한다. 실패를 무시하거나 성공으로 표시하지 않는다.
- 작업 결과는 변경 요약 → 수정 파일 → 검증 결과 → 주의점/다음 행동 순서로 정리한다.
- 버그는 원인·수정·재발 방지, 기능은 정상·경계·실패 조건을 설명한다. 실행하지 못한 검증은 이유와 명령을 남긴다.

## 프로젝트 구조와 검증

- `Sources/PlocCore`: JSONL 읽기·모델·SQLite 저장 actor.
- `Sources/PlocDesktop`: SwiftUI 앱·화면·상태. `Sources/CSQLite`: 시스템 SQLite 연결.
- `tools/codex_probe`: Python 표준 라이브러리 기반 수집 검증 도구.
- `tests/PlocCoreTests`, `tests/test_*.py`, `tests/fixtures`: 회귀 테스트와 합성 표본.
- 스택: macOS 14+, Swift 6/SwiftUI, 시스템 SQLite, Python 3.11+. 현재 추가 Swift 패키지 의존성 없음.
- 앱 검증: `swift test`, `bash scripts/build-macos.sh`.
- Python 검증: `python3 -m unittest discover -s tests -v`.
- 맥락 검증: `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check`.
- UI 확인은 README의 임시 `--storage-directory` 방식으로 개인 DB와 분리한다.
- 변경에 맞는 검증만 수행하고 실제 출력으로 완료 여부를 판단한다.

## 데이터·근거·Git 경계

- 선택한 원문을 로컬에 보존하고 원본 파일은 수정하지 않는다. 개인 원문·DB·토큰·키·credential을 저장소에 넣지 않는다.
- 합성 fixture만 공유한다. 원문을 외부 LLM·Ploc에 자동 전송하지 않는다.
- 이벤트·불변 근거 위치·해시·coverage를 보존한다. 지원하지 않는 형식과 부분 수집을 명시한다.
- 관찰, 사용자 확인, 가설, 제안, 검증된 결과를 구분한다. 서로 다른 프로젝트·작업의 원인과 결과를 합쳐 하나의 사건으로 만들지 않는다.
- UI는 현재 동작하는 핵심 기능을 첫 화면에서 쓸 수 있게 한다. 과한 장식·빈 기능 메뉴·의미 없는 카드를 만들지 않는다.
- 사용자 원문/기존 변경은 되돌리지 않는다. 명시적 요청 없이 commit·push·PR·merge·배포하지 않는다.
- ctx-kit `git_sync`와 `auto_log`는 꺼 둔다. `hook install`은 이 기본값을 바꾸고 자동 커밋을 설치하므로 별도 요청 없이 실행하지 않는다.
- 리뷰는 버그·회귀·보안·검증 누락을 먼저 다룬다. PR/커밋 설명에는 목적·변경·검증을 포함한다.

## AI·경험 회상 설계 기준

- 역할·state·tool·workflow·memory·실패 복구·사람 확인 경계를 구분한다.
- RAG는 수집 → 청크/기억 추출 → embedding → retrieval → reranking → prompt 구성 → 평가 → 모니터링을 따로 확인한다.
- LangGraph 제안에는 상태 스키마, node 책임, edge 조건, retry/rollback, 관측값을 명시한다.
- 도구 실패·비용·지연·환각·오래된 정보·권한·개인정보를 고려한다. 최신 API/모델/버전 사실은 공식 근거로 확인한다.
- 경험 검색은 문항 조건과 근거의 대응을 평가한다. 검색 hit 또는 citation 존재만으로 본인 기여·실패·완료를 확정하지 않는다.

## 맥락 기록

- 상태/다음 작업은 MASTER_PLAN, 확정된 선택은 decisions, 제안/열린 질문은 backlog에 간결하게 기록한다.
- 상세 제품·기술 설계는 기존 `docs/*.md`를 링크하고 중복 복사하지 않는다.
- 작업 요약은 필요할 때 `bash scripts/ctx.sh log --summary "요약" --type docs`로 로컬에 기록한다.
- `docs/context`의 규칙·계획·결정·백로그는 공유 가능한 내용만 담는다. generated/work-log/archive는 Git 제외다.
- ctx-kit은 세션 맥락 관리 도구다. Ploc 저장·색인·검색을 자동 수행하지 않는다.
