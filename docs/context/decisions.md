# Decisions — ploc-desktop

## CTX-001: 공유 가능한 맥락의 단일 정본

- 상태: 적용 (2026-09-29)
- 선택: 로컬 ctx-kit `28b49d7`, CLI 1.1.0의 ctx.sh를 `scripts/ctx.sh`에 복사한다. D1a 커밋의 whitespace 검사를 위해 빈 문서 템플릿 4행의 끝 공백만 제거했다.
- 공통 규칙은 `docs/context/AGENT_RULES.md`. Codex·Claude·Antigravity·Cursor는 상대 심볼릭 링크로 공유한다.
- 프로젝트 맥락 4개 Markdown은 Git 추적 가능한 공유 문서로 둔다. 복제 후 링크가 깨지지 않도록 규칙 정본도 함께 관리한다.
- 생성 bundle·작업 로그·archive는 Git에서 제외한다. 개인 기록은 이 공유 문서에 넣지 않는다.
- `git_sync.enabled=false`, `auto_log=false`, `init --no-hook --no-backfill`. 사용자 승인 없는 커밋을 막는다.
- 대안: 전체 private context 디렉터리를 ignore하면 팀/새 checkout에서 규칙 정본이 빠진다. 이 프로젝트는 공유 규칙과 로컬 파생 기록을 분리한다.

## 기존 제품 결정의 참조

새 결정으로 재해석하지 않고 아래 원본을 따른다.

- SwiftUI + 시스템 SQLite, Python 검증 도구: [README](../../README.md), [P2 실험](../p2-macos-experiment.md).
- 개인 원문 로컬 보존, 불변 근거, 부분 수집 표시: [architecture](../architecture.md).
- Ploc 기억 정본 + 데스크톱 로컬 원문/북마크 연결: [회고·검색 설계 §2](../ux-memory-design.md#2-역할-분담-이-mac과-ploc).
- D1a 로컬 우선, D3/D4 인증·재시도 계약 후 착수: [plan](../plan.md).

경험 단위 검색과 문항 적합성 평가 방식은 아직 제안이다. 확정 사항으로 올리지 않는다.

## LOCAL-002: 검증된 활성 원문과 파생 검색 색인

- 적용: 2026-10-07 D1a. 기존 원문 BLOB·snapshot ID는 보존하며 로컬 DB v1→v2를 transaction으로 migration한다.
- 동일/append/과거/분기/불완전 입력을 구분한다. 검증된 단일 계열만 자동 활성화하고 모호한 경우 명시 선택한다.
- NFC 파생 텍스트와 선택 가능한 FTS5/trigram을 사용한다. 2음절·특수문자는 같은 의미의 부분 일치로 보완한다.
- 새 색인 세대는 완성 후 공개한다. 실패·취소·동시 작성은 기존 세대를 보존하고 다음 재시도를 허용한다.
- 검색 범위는 추출 텍스트다. 해시·JSON Pointer·UTF-8 범위로 원문을 검증하며 발췌가 불확실하면 전체 레코드로 fallback한다.
- 자세한 지원 범위와 성능 관측은 [실제 결과](../p2-macos-experiment.md#d1a-추가-검증-2026-10-07). 개인 원문과 Ploc 전송은 추가하지 않는다.
