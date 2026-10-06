# P1 Codex 수집 계약과 검증 결과

2026-09-26. 개발용 probe 버전 0.1.0. **P1 최종 합격은 아직 아니다.**
실제 기록 사용은 사용자의 다음 작업 진행 요청에 따라 수행했다. 사람의 원본 UI 대조가 남아 있다.

## 실제 표본 대조 후 결정

기존 도구를 `5515b9a`에 커밋한 뒤 최근 완료된 로컬 Codex Desktop 기록 5개를 검증했다.
공식 조회 도구의 JSONL-only 격리 복사본에서는 4개가 목록에 나타나지만 paginated 턴은 모두 0개였다.
`includeTurns=true`도 첫 표본에서 같은 결과였다. 1개는 큰 레코드 때문에 기존 4 MiB 제한에서 거부됐다.
따라서 **현재 격리 복사 계약에서는 공식 조회가 최소 계약에 미달**한다.
원본 DB·다른 helper 버전을 사용하면 동작하는지는 확인하지 않았으므로 공식 API 전반의 한계로 일반화하지 않는다.

대안 검증기는 paginated JSONL의 `item_completed`만 근거로 사용한다. 요청/응답의 중복된 모델 입력을 집계하지 않고,
행·바이트 구간·해시·thread/turn/item ID·텍스트 part·실제 도구 결과를 보존한다.
현재 지원 원본 버전은 `0.155.0-alpha.9.2`, `0.158.0-alpha.2` 두 개다.
앱의 첫 수집 경로는 JSONL 파일 선택을 후보로 삼는다. 아래 API 계약은 비교 실험 도구의 계약이다.

| 표본 | 원시 레코드 | 근거 이벤트 | 사용자 메시지 | 에이전트 응답 | 명령 실행 | 제한 |
|---|---:|---:|---:|---:|---:|---|
| 1 | 317 | 108 | 4 | 15 | 40 | 미지원 확장 13 |
| 2 | 694 | 227 | 5 | 26 | 104 | 미지원 확장 1, 압축 이력 |
| 3 | 115 | 39 | 1 | 5 | 20 | 관찰한 항목 내 추가 제한 없음 |
| 4 | 942 | 291 | 9 | 33 | 122 | 미지원 확장 4, 압축 이력 |
| 5 | 458 | 147 | 6 | 22 | 64 | 약 8MB 도구 레코드: JSONL 경로의 16 MiB 한도에서 검증 |
| 합계 | 2,526 | 812 | 25 | 101 | 350 | 독립 작업 수·성공률로 해석하지 않음 |

812개 이벤트 모두 원문 범위·해시·payload가 일치했다. 같은 자료 재조회와 원본 파일 불변도 5개 모두 확인했다.
구문 오류·미완료 레코드는 0개였다. Extension 18개는 의미를 추측하지 않고 원문 위치와 함께 미지원으로 남긴다.
압축 이력은 원래 모델 맥락의 완전성을 보장할 수 없다는 제한이다.
원본 UI와 사람이 대조하기 전에는 P1 전체 합격으로 처리하지 않는다.
절차·추가 테스트는 [JSONL 검증 계획](p1-jsonl-validation.md)을 참고한다.

## 지원 경계

- 실행 호스트: macOS. 확인 기기 arm64, macOS 15.6.1.
- 조회 helper: Codex CLI **0.155.1**, **0.160.0**만 실행 허용. 원본 JSONL의 지원 버전과 별도이며, 원본 로그를 생성한 모든 버전을 지원한다는 뜻은 아니다.
- 입력: 사용자가 명시한 Codex JSONL 파일 최대 10개. 자동 홈 탐색·인증·설정·DB 복사 없음.
- 임시 프로필에서만 stdio app-server를 실행한다. 외부 통신·원본 쓰기를 허용하지 않는다.
- 허용 요청: initialize, thread/list, thread/read, thread/turns/list, thread/items/list.
  initialized 알림 외에는 요청 allowlist 밖의 동작을 거부한다. 서버가 요구하는 실행·승인은 거부한다.
- 결과는 수집 가능성 관찰이다. 작업 성공·실패 판정은 항상 `undetermined`다.

현재 도구는 JSONL을 앱 데이터로 직접 정규화하는 두 번째 어댑터가 아니다.
파일을 격리 프로필에 복사하기 위해 session_meta와 JSON 구조만 검사하고, 기록 조회는 공식 API를 사용한다.

## 읽기 절차

1. 정규 파일 여부·크기·session_meta의 UUID와 timestamp를 확인한다.
2. 내용을 바꾸지 않고 0600 파일로 복사한다. 행 수, JSON 구문 오류, 불완전 마지막 줄을 센다.
3. 최소 환경과 인증 없는 프로필로 helper를 시작한다. 원래 Codex/Agents/Keychain 경로와 입력 원본 읽기도 차단한다.
4. DB-only 목록, 기본 sourceKinds 목록, 명시 sourceKinds 전체 목록, 아카이브를 비교한다.
   DB-only라도 프로세스 시작 단계에서 이미 메타데이터 초기화가 발생할 수 있다.
5. **선택한 ID만** 읽는다. legacy는 `includeTurns=true`로 읽고, paginated는 턴별 항목을 별도 페이지 조회한다.
6. 배열 순서를 유지하고 각 항목을 응답의 JSON Pointer로 연결한다. 빈/누락 cursor를 임의 종료로 해석하지 않는다.
7. 동일 입력을 다시 조회해 항목과 턴의 안정성을 비교한다. 이것은 DB의 중복 없는 재처리 검증을 대신하지 않는다.
8. helper 프로세스 그룹 종료 → 원본/복사본 무결성 확인 → 임시 프로필 정리 후 개수·상태만 출력한다.

## 데이터 의미

| 값 | 의미와 제한 |
|---|---|
| `api_complete` | 요청한 API 이력의 조회를 끝냄. 원본 도구 로그 전체·첨부·실행 출력이 보존됐다는 의미가 아님. |
| `partial` | 요약 items, 중복 항목 ID, 진행 중 턴, 페이지·조회 실패 등의 제한이 있음. |
| `raw_records` | JSONL 물리 행 수. API 항목 수와 다르며 1:1 대응을 주장하지 않음. |
| `malformed_records` | 중간 JSON 구문 오류 또는 object가 아닌 레코드. |
| `incomplete_records` | 줄바꿈 없이 끝난 마지막 행의 JSON 구문 오류. 유효한 마지막 JSON은 포함됨. |
| `unknown_items` | 현재 probe가 의미를 확인하지 않은 API item 종류. 이름을 로그에 노출하지 않으며 원문 응답에는 남음. |
| `minimum_messages_present` | 요청과 에이전트 응답을 API에서 모두 관찰했는지. 내용·순서의 원본 대조는 별도. |
| `available/partial/unavailable` | API 응답에서 해당 필드가 관찰되는 정도. 없는 값을 0이나 성공으로 변환하지 않음. |
| `source_completeness: unverified` | 원본 파일과 UI의 전체 내용을 대조하기 전 상태. 구문이 유효해도 helper가 미지원 레코드를 생략할 수 있음. |
| `fork_lineage_present` | forkedFromId 존재 여부만 관찰. 독립 작업 수나 복제 과거 제거를 구현한 것이 아님. |

항목 시각이 API에 없으면 만들지 않는다. 턴 상태 completed는 사용자 요청의 성공 판정이 아니다.
helper가 반환한 경로·명령 문자열·본문은 실행하지 않는다.
기본 실행은 원문 응답을 메모리에서만 사용한다. `--review-dir`을 명시하면 저장소 밖 새 폴더에
응답과 JSON Pointer를 저장하므로 사람이 원본 UI와 비교할 수 있다. 저장본은 자동 삭제하지 않는다.

## 한도와 실패

- 파일 64 MiB, 합계 256 MiB, JSONL 행 4 MiB.
- RPC 한 응답 32 MiB, 수신 합계 256 MiB, 목록/턴/항목당 최대 100페이지.
- RPC 기본 15초(설정 최대 60초). 전송이 막히는 경우에도 같은 제한 시간을 사용한다.
- stdout은 개수와 고정 상태 코드만 출력한다. helper stderr·환경 토큰·원시 해시는 출력하지 않는다.
- helper 산출물의 파일 hash 계산은 symlink를 따라가지 않는다. 임시 폴더 정리는 오류·취소에도 수행한다.
- SIGKILL·전원 중단의 잔여 임시 파일 자동 복구는 아직 없다. P3의 저장·크래시 복구 범위에서 별도 구현한다.
- sandbox-exec는 이번 Mac에서 검증한 개발 실험 수단이다. 배포 앱 권한 설계·App Sandbox 검증을 대체하지 않는다.

## 이번 실험 결과

| 실험 | 결과 |
|---|---|
| 설치 스키마 생성 | 성공. 초기화, sourceKinds, useStateDbOnly, historyMode, itemsView 및 페이지 API 확인. |
| 합성 정상 기록 + 실제 helper | 두 턴의 userMessage 2개·agentMessage 2개 조회. 같은 자료 재조회 동일. |
| 합성 활성·아카이브 | 두 파일을 서로 다른 ID로 조회, 아카이브 명시 조회 확인. |
| OS 격리 | socket bind 거부, 입력 원본 읽기 거부, 임시 영역 밖 쓰기 거부, 임시 영역 내부 쓰기 허용 확인. |
| 프로필 쓰기 | helper 실행은 상태 파일 생성·수정을 동반함. 읽기 메서드만 써도 전체 무변경 프로세스는 아님. |
| 원본·복사본 | 합성 입력 바이트 불변 확인. |
| 종료·삭제 | helper 종료, 실행 임시 프로필 삭제 확인. |
| legacy/paginated 오류 경계 | 가짜 API 응답으로 페이지 순회·cursor 순환·summary·알 수 없는 history mode 검증. 실제 paginated 표본 대조는 아직 없음. |
| 출력·종료 회귀 | stdin backpressure 제한 시간, broken pipe 종료, symlink 무결성 검사의 회귀 테스트 추가. |
| 실제 데스크톱 기록 | 후속 실험을 위의 실제 표본 결과에 기록. API-only 수집은 최소 계약 미달. |
| 제품 가치 | 미검증. Swift 앱·DB·작업 묶음·규칙 엔진 미구현. |

### Helper 호환성 재검증 (2026-10-07)

설치 CLI `0.160.0`은 기존 단일 허용 버전 `0.155.1` 검사에서 `unsupported_cli_version`으로 거부됐다.
파일을 수정하기 전 버전 상수만 메모리에서 바꾼 실험에서 실제 helper·OS 격리 통합 테스트 2개가 통과했다.
인증 없는 임시 프로필과 네트워크 차단 아래 `generate-json-schema --experimental`도 성공했고,
초기화와 목록·기록·턴·항목 조회의 기존 요청 필드가 유지됨을 확인했다.

허용 목록에 `0.160.0`을 추가한 뒤 `PLOC_RUN_INTEGRATION=1 python3 -m unittest discover -s tests -q`는
65개 모두 통과했다. 활성·아카이브 합성 기록 각각에서 userMessage 2개·agentMessage 2개,
동일 재조회, 원본·복사본 불변, helper 종료, 임시 프로필 삭제를 확인했다.
버전 검사 회귀 테스트는 두 허용 버전의 실제 버전 보고, 미검증 버전 거부,
prefix·suffix·추가 stdout 거부, 버전 명령 실패 시 helper 실행 차단을 확인한다.

`0.155.1`의 기존 실험 근거를 유지했으며 이번 재검증에서 해당 실행 파일을 다시 실행하지는 않았다.
`0.160.0`의 실제 paginated 표본과 개인 기록은 검증하지 않았다. 합성 legacy 기록 통과를
전체 원본 지원이나 P1 최종 합격으로 해석하지 않는다. 보고서의 `cli_version`은 실제로 검사한 실행 버전이다.

합성 fixture의 잘못된 phase 값(`final`)은 API에서 메시지가 누락됐고, 설치 스키마의
`final_answer`로 맞춘 뒤 응답 2개를 조회했다. 이 결과 때문에 구문상 유효한 입력이나
`api_complete`만으로 원본의 의미적 완전성을 보장하지 않는다.

## 다음 단계의 합격 기준

선정한 실제 데스크톱 기록 5개의 첫 요청·후속 지시·응답은 파일 원문과 자동 대조했다. 사람이 원본 UI와도 대조한다.
실제 source/version, 누락 출력·첨부, 분기 계보, paginated 여부를 기록한다.
JSONL 경로의 지원 범위·제한을 확인하고 P2 SwiftUI·SQLite 최소 실험으로 이동한다.
공식 조회와 JSONL을 두 MVP 경로로 동시에 구현하지 않는다.

근거: [공식 app-server 문서](https://learn.chatgpt.com/docs/app-server), 설치 CLI의
`codex app-server generate-json-schema --out /tmp/ploc-app-server-schema` 출력.
