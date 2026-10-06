# Claude Code 단일 JSONL 수집 계약

D1b, 2026-10-07. 사용자가 선택한 파일만 읽는 구조 기반 실험 어댑터다.
공식 SDK가 사용하는 로컬 transcript 구조를 참고했으며 모든 Claude Code 버전의 안정 형식을 보장하지 않는다.
Claude Chat 계정·Cloud/SSH 환경의 기록을 자동 조회하지 않는다. 별도 SDK/CLI 설치·API 키는 필요 없다.

## 범위와 근거

[공식 SDK의 sessions reader](https://github.com/anthropics/claude-agent-sdk-python/blob/main/src/claude_agent_sdk/_internal/sessions.py)는
`user/assistant/progress/system/attachment` 행의 `uuid/parentUuid`를 연결하고 마지막 main chain을 고른다.
Ploc은 선택 파일의 행 순서와 원문을 보존하고 분기·누락·compaction을 경고한다.
SDK의 화면 투영을 파일 전체 원문이나 독립 작업 수로 해석하지 않는다.
[공식 SDK 테스트](https://github.com/anthropics/claude-agent-sdk-python/blob/main/tests/test_sessions.py)의
문자열/블록 content와 tool-result 제외 사례를 참고해 합성 표본을 직접 작성했다.
[SubagentStop 문서](https://code.claude.com/docs/en/hooks#subagentstop)는 별도 하위 에이전트 transcript 경로를 설명한다.
이번 한 파일 가져오기는 그 경로를 탐색하거나 자동 수집하지 않는다. 완료 상태도 확정하지 않는다.

| 항목 | 처리 |
|---|---|
| 출처 | `claudeCode`, 어댑터 `swift-claude-jsonl-v1`; Codex와 UUID가 같아도 다른 대화 key |
| 세션 | 메시지의 `sessionId` UUID; 서로 다른 세션이 한 파일에 있으면 거부 |
| 이벤트 | `uuid`와 원문 내용으로 안정 ID; 같은 UUID·내용은 중복, 변경 내용은 별도 리비전 |
| 사용자 요청 | `type=user`, `message.role=user`의 일반 text; tool-only·meta·sidechain·team·compaction summary 제외 |
| 응답 | `type=assistant`, `message.role=assistant`의 일반 text; 텍스트와 도구가 섞이면 텍스트 필드만 검색 |
| 근거 | 전체 파일/레코드 SHA256, 행·바이트 locator, 원래 content 인덱스의 JSON Pointer, decoded text UTF-8 범위 |
| 시간 | ISO8601 문자열; 없거나 검증할 수 없으면 nil과 경고. 가져온 시각으로 대체하지 않음 |
| 누락 | 항상 실험 형식·선택 파일 범위·완료 미확인. 분기/parent 누락/cycle/compaction/손상/미지원은 추가 표시 |
| 버전 | 파일의 version 메타데이터가 있으면 관찰값; 없으면 unknown. 합성 fixture의 2.1.0은 실제 버전 검증을 뜻하지 않음 |
| 크기 | 파일 64MiB, 레코드 16MiB. 기존 무변경 읽기·심볼릭 링크 거부·변경 감지·취소 유지 |

도구의 input/output·thinking·이미지·unknown block은 자동 실행하거나 텍스트 검색에 넣지 않는다.
각 행은 지원+중복+제외+미지원+오류+미완료 중 하나로 집계하고 원문 BLOB을 보존한다.
발췌 위치를 증명하지 못하면 전체 레코드와 `발췌 위치 확인 필요`를 표시한다.

## 검증 방법과 한계

`tests/fixtures/claude-session.jsonl`은 개인 기록을 사용하지 않은 합성 데이터다.
`swift test`로 역할·도구 결과·parent 그래프·리비전·손상·시간·원문 anchor·기존 Codex 호환·소스 분리를 확인한다.
앱은 [README의 임시 저장소 절차](../README.md#macos-앱-실행)로 이 fixture를 가져와 `잠금`을 검색할 수 있다.

실제 Claude Code 원본 UI와의 대조, 설치된 버전별 실제 transcript 검증,
분리된 subagent 파일 전체 coverage와 대규모 메모리 한도 검증은 남아 있다.

## D1b 실제 자동 검증 결과

- 최종 `swift test`: 119개 통과(화면 모델 7개 포함). Codex 기존 69개에서 Claude·출처/저장·anchor·화면 회귀를 추가했다.
- `bash scripts/build-macos.sh`: release 빌드·ad-hoc 앱 번들 생성 통과. ctx 문법/상태 및 diff 검사 통과.
- `PLOC_RUN_INTEGRATION=1 python3 -m unittest discover -s tests -q`: 65개 통과, 실제 OS/helper 통합 포함.
- 원문 ID·anchor ID 고정, 기존 sourceKind 없는 v1/v2 summary, 재색인/재시작/삭제, 같은 UUID의 서로 다른 소스와 active 선택을 검증했다.
- 독립 리뷰에서 64bit 색인 좌표 잘림·출처가 다른 active pointer·일반 JSON의 잘못된 파일 감지를 재현해 수정하고 회귀 테스트를 추가했다.
- Foundation이 잘못된 날짜·timestamp suffix를 보정/수용하는 문제를 재현해 lexical·달력 범위를 검증한다.
- Codex/Claude 혼합 필드를 가진 원문도 anchor의 실제 source envelope를 검증하고 다른 출처로 변경된 근거는 전체 레코드로 fallback한다.
- Claude 네이티브 화면 확인은 Mac 잠금으로 실행하지 못했다. 자동 화면 모델은 검색→검증 원문→복귀→재시작을 통과했다.
  잠금 해제 후 README의 임시 저장소로 합성 fixture를 가져와 `잠금` 검색→원문 확인→검색 복귀를 확인한다.
