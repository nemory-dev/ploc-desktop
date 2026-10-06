# D1b: Claude Code 단일 파일

2026-10-07. D1a `fd0ab12`의 전체 검증·커밋 다음 실행 단위다.

목표는 사용자가 고른 Claude Code JSONL 한 개의 텍스트를 기존 로컬 검색·연속 읽기·검증 원문 흐름에 연결하는 것이다.
폴더 자동 수집·하위 에이전트 파일 탐색·네트워크·LLM·Ploc 연동은 후속 범위다.
기존 Codex snapshot ID·원문 BLOB·스키마 v2를 보존한다. 새 출처 필드는 기존 summary JSON에 추가하고,
필드 없는 기존 summary는 Codex로 해석한다. Claude 대화 key는 소스 namespace로 구분해 UUID 충돌을 막는다.

## 조사 → 수정 → 검증 → 정리

- [x] 공식 SDK의 transcript 구조와 parent/sidechain/tool_result 경계 조사.
- [x] 병렬 A: 구조 기반 실험 어댑터·합성 fixture·파서 회귀.
- [x] 병렬 B: string/array content의 정확한 JSON Pointer와 UTF-8 anchor·Codex 회귀.
- [x] 부모: 출처 모델의 기존 데이터 호환·파일 형식 분기·저장/검색·활성 리비전 통합.
- [x] 병렬 C: 소스 표시·도구 결과 역할·검색/대화/원문/재시작 화면 모델 검증.
- [x] Swift 119개/Python 통합 65개 전체·독립 리뷰·문서 갱신.
- [x] 최종 release 빌드 및 로컬 커밋을 위한 전체 검증.
- [ ] 격리 native UI: Mac 잠금으로 확인 중단. 자동 화면 모델 7개는 통과.

모든 선택 파일 행을 보존한다. SDK가 보여주는 최종 main chain만으로 전체 원문을 덮지 않는다.
사용자 text만 요청으로 표시하고 tool-only user·sidechain·meta/team 메시지는 요청으로 검색하지 않는다.
unknown 구조·손상·없는/잘못된 시간·분기·누락 parent·cycle·compaction·선택 파일의 coverage 한계를 표시한다.
실험 어댑터는 모든 Claude 버전의 안정 형식이나 최종 완료를 보장하지 않는다.

검증: 기존 명령 `swift test`, `PLOC_RUN_INTEGRATION=1 python3 -m unittest discover -s tests -q`,
`bash scripts/build-macos.sh`, `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check`.
모든 테스트와 빌드가 통과하기 전 커밋하지 않는다.

공식 구조 근거: [SDK sessions tests](https://github.com/anthropics/claude-agent-sdk-python/blob/main/tests/test_sessions.py),
[SDK sessions reader](https://github.com/anthropics/claude-agent-sdk-python/blob/main/src/claude_agent_sdk/_internal/sessions.py),
[SDK message types](https://github.com/anthropics/claude-agent-sdk-python/blob/main/src/claude_agent_sdk/types.py),
[SubagentStop](https://code.claude.com/docs/en/hooks#subagentstop).
