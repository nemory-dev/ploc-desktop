# 아키텍처와 최소 데이터 모델

## 실행 중심 구조 — 2026-10-18 설계 반영

사용자 승인 제품 방향은 [제품 문서](product.md#현재-제품-방향--2026-10-18-사용자-확정), 단계는 [현재 로드맵](plan.md#현재-로드맵--2026-10-18)을 따른다.
M0 뒤 M1의 `AgentTask`/`AgentRun`·제공자별 실행·Git 검토를 구현했다. 아래 전체 구조 중
`ContextRecord`는 2026-10-20 M2에 추가했다. M3는 `ExperienceDraft`와 전달 시점의 `ExperienceUse/ExperiencePacket`을 추가했다.
기존 원문 SQLite migration은 하지 않았다. 작업 JSON의 선택 필드로 구형 기록과 호환한다.

M3는 `실제 assistant 응답 → ExperienceLearning → 미확인 초안 → 사용자 확인/수정 → ExperienceReuse → 새 실행` 흐름이다.
Codex의 마지막 assistant 메시지와 Claude의 해당 실행 동안 추가된 정확한 세션 JSONL만 응답 출처로 쓴다.
도구 출력·다른 세션·기각/미확인 판단을 자동 지침으로 승격하지 않는다. 지원하지 않는 기록은 근거 전용 초안이다.
같은 canonical 프로젝트의 단어 일치 후보 최대 3개와 화면의 제외를 고정한 뒤 정확한 참고 맥락을 저장/전송한다.
조건 불일치 피드백은 이후 단계 참고에서 제외하며, 원래 판단 수정은 버전을 증가시키고 당시 전달 스냅샷을 유지한다.
상세 수집/검색/권한/실패 복구/평가 경계는 [M3 계약](m3-implementation.md)을 따른다. 별도 요약 호출·embedding·서버 동기화는 없다.
M4에서는 자동 전달에 확보된 `assistantResponse`를 우선 사용하고 원시 표시 로그 해시와 선택적 `sourceResponseHash`를 함께 보존한다.
기존 JSON은 새 선택 필드 없이 읽을 수 있다. 응답이 없으면 표시 로그로 대체하며 기존 맥락 길이 제한은 유지한다.
`RunOutputPresentation`은 화면에서만 응답 끝의 완결된 경험 메타데이터를 분리한다. 저장된 원문·해시·전달 근거는 바꾸지 않는다.
실행 기록은 기본으로 접고 미리보기는 24 KiB로 제한한다. 출처 확인 후 복귀는 메모리 내 입력 스냅샷이며 실행/전송을 발생시키지 않는다.
실제 관찰과 사람 사용의 남은 검증은 [M4 파일럿](m4-validation.md)을 따른다.

M5는 `ParallelWorkspaceModel → 공간별 AgentWorkspaceModel → 기존 CLI 연결` 구조다.
Codex·Claude·통합 검토가 각각 작업 JSON/실행 상태/승인/경험을 소유하며, 기존 전역 activeRunID에 병렬 실행을 덧씌우지 않는다.
`ParallelWorktreeManager`는 같은 committed HEAD의 detached worktree와 0600 atomic manifest를 관리한다.
원본/각 공간/공통 Git metadata의 OS lease로 앱 내부 쓰기 경합을 차단하고, 실행·재개 전에 Git 연결·HEAD·경로를 재검증한다.
확인된 응답·task/run·Git 지문에 대응하는 binary patch를 임시 index로 고정하고 새 통합 공간에 3-way 적용한다.
충돌은 수동 편집/stage 후 계속하며, 중단·부분 적용은 journal/patch/이전 경로를 보존하고 새 공간에서 재시도한다.
통합 검토는 여러 출처를 명시한 독립 `.review` 실행이다. 재개는 같은 검토 세션과 고정된 원래 근거를 유지하며 가상의 구현 run으로 연결하지 않는다.
형제 작업 경험의 자동 공유·자동 merge/commit/삭제는 없다. checkout 격리와 OS 보안 sandbox를 구분한다.
[M5 한도·복구·검증](m5-implementation.md)을 따른다. 기존 SQLite migration이나 새 runtime 의존성은 없다.

M2는 `AgentHandoff → ContextRecord → AgentWorkspaceModel → 선택한 CLI` 흐름이다.
목표·사용자 추가 요청·선택한 실행 출력·인증 파일을 제외한 Git 발췌를 제한된 JSON 데이터로 구성하고 저장 후 전송한다.
검토는 새 반대 제공자 세션, 수정은 context가 가리키는 원래 구현 run의 정확한 제공자 세션을 재개한다.
Git 상태 지문과 출처 해시를 보존하며 stale/실패/미확인 검토는 수정으로 연결하지 않는다. Claude는 사람의 응답 확인도 필요하다.
Claude는 `ReviewSandbox`가 프로젝트/Git 메타데이터 쓰기를 차단하고, Codex는 내장 OS read-only sandbox를 사용한다.
제공자 정책과 MCP/hooks 제한을 함께 적용하며 불일치는 실행 전에 거절한다. Codex에는 macOS sandbox를 이중 적용하지 않는다.
검토와 구현·수정의 설정 범위는 [M2 계약](m2-implementation.md)을 따른다. 기존 작업 JSON은 선택적 필드로 호환한다.

M1 흐름: `AgentWorkspaceModel → CodexSession/CodexRPCConnection` 또는 `ClaudeTerminalSession/SwiftTerm → 사용자 CLI`.
`AgentTaskStore`는 기존 원문 DB와 별도의 0600 atomic JSON이다. 저장소 단일 작성자와 OS workspace 잠금을 유지한다.
`RuntimePath`의 realpath 기준으로 macOS 경로 별칭/미생성 디렉터리의 잠금 정체성을 통일한다.
새 제공자 세션 ID는 요청 전 저장하며 EOF/응답 유실은 자동 재실행하지 않는다. Codex 승인은 turn/request에 연결하고
Claude의 승인은 원본 터미널이 소유한다. 종료는 소유 프로세스 그룹까지 확인하며 실패하면 잠금을 유지한다.
`WorkspaceReview`는 시작 전/현재 Git 상태·diff·제한된 새 파일 내용을 읽기 전용으로 수집한다. 소유권을 자동 분류하지 않는다.
M1은 제공자 원시 이벤트 전체 보존이나 검증 명령의 독립 실행기를 구현한 것이 아니다. 표시용 출력과 세션 ID를 보존한다.

- `Project`: 사용자가 허용한 저장소 식별·지침·제공자/맥락 공유 범위. 경로 문자열만으로 프로젝트를 합치지 않는다.
- `Workspace`: checkout 경로·기준 리비전·작업 전 변경과 실행 소유권. MVP는 공간별 실행 하나, M5는 worktree로 격리한다.
- `Task`: 목표·최신 지시·제약·완료 기준·열린 문제. 제공자 세션과 별개이며 여러 순차 실행을 연결한다.
- `Run`: 제공자·네이티브 세션/turn ID·공간·상태·승인 요청·관측된 결과. 제공자별 연결 모듈이 고유 프로토콜을 처리한다.
- `ContextRecord`: 실행에 반영한 목표/지침/작업 상태/경험과 출처·버전·범위·제외 사유. 재개할 때 현재 코드와 대조한다.
- `ExperienceDraft`: 판단·적용 조건·예외·근거·사용자 수정. 검토 상태와 사건 해결 여부를 분리하고 기존 원문 anchor를 재사용한다.

새 ID는 기존 snapshot/anchor ID를 변경하지 않는다. 각 실행은 원래 제공자 이벤트를 보존하고 공통 화면 상태로 투영한다.
공통 상태는 준비/실행/승인 대기/중단 요청/중단/성공/실패/결과 미확인으로 구분한다.
프로세스 종료나 스트림 종료만으로 작업 성공을 판정하지 않는다. 승인 응답은 run/turn/request에 연결하며 만료된 요청에 재사용하지 않는다.
재연결은 조회부터 시작하고 응답 유실·실행 여부 불확실 상태에서 명령/턴을 자동 재실행하지 않는다.
중단은 이미 발생한 파일 변경의 rollback이 아니다. 검토 대상·테스트 결과는 코드 상태에 연결하고 파일 변경 시 재확인한다.
외부/사용자 변경과 에이전트 변경이 섞이면 소유권을 추측하지 않고 표시한다.

맥락 흐름: 현재 요청 → 프로젝트/작업 상태 확인 → 관련 경험 조회 → 충돌/오래된 근거 제외 → 예산 내 구성 → 실행 → 근거/상태 갱신.
현재 코드/최신 지시를 우선 확인하고 과거 원문은 데이터로 취급한다. 맥락 조회/요약 실패 시 원문과 실행 상태를 보존한다.
장기 기억의 서버 정본과 로컬 실행 기록/초안을 구분한다. 동기화/계정 변경/충돌 처리는 D3/D4 후속 범위다.
로컬 관측은 상태 전이·실행/검색/요약 지연·선택/제외 수·사용량과 버전으로 제한하고 개인 본문·비밀값을 진단 로그에 넣지 않는다.

연결 경로·필수 runtime 의존성은 [M0 결과](m0-runtime-validation.md)로 정한다. 먼저 모든 도구의 실행 loop를 새로 만들거나
미래 스키마를 한 번에 migration하지 않는다. 다음 구현 단위에서 기존 원문 보존/복구와 새 사용자 상태 migration을 별도로 검증한다.

## M7 원격 작업 구조 — 앱 내부 공통 엔진 우선 (2026-10-25)

현재 방향은 `데스크톱 UI / Android·Kotlin 모바일(암호화 relay) → 앱 내부 RuntimeHost → 제공자 어댑터 → 로컬 workspace`다.
향후 별도 서비스는 같은 엔진을 소유하고 데스크톱 접속만 XPC로 바꾼다. 인증서/G0.5 서비스 등록은 앱 내부 구현의 선행 조건이 아니다. [원격 설계](remote-access-design.md)와 [현재 계획](m7-r1-implementation-plan.md)의 A1~S가 정본이다.

- `PlocRuntimeProtocol → Foundation`: UI/transport 없는 scope·명령/receipt·run/snapshot/event 계약.
- `PlocRuntime → PlocCore + PlocRuntimeProtocol + PlocProcessSupport + CSQLite`: 새 `InProcessRuntimeHost` actor가 writer/별도 SQLite journal/합성 실행 수명을 소유한다. 현재는 명시한 임시 합성 root만 허용하며 개인 저장소에 활성화하지 않는다.
- `RuntimeJournal`: receipt/run/revision/event를 한 transaction으로 저장한 뒤 GO를 허용한다. 동일 명령은 receipt 조회만 하고 재접속으로 spawn하지 않는다. 재시작 미완료는 UNKNOWN/quarantine이며 자동 실행/kill하지 않는다. 출력은 수거 후 bounded page로 조회하며 live PTY journal은 후속이다.
- `RuntimeExecution`/`PreparedRuntimeExecution`: UI 없이 준비/GO/수거/중단하는 호스트 측 주입 경계. wire 명령에는 실행 파일/argv/env가 없다. 현재 구현은 `SyntheticRuntimeExecution`뿐이며 실제 Codex/Claude는 아직 앱이 소유한다.
- `PlocRuntimeService → PlocRuntime`: 기존 G0 bootstrap/health 전용 동작과 G0.5 peer requirement/UID 검사·등록 보류를 유지한다. 새 엔진을 서비스에서 자동 활성화하지 않는다.
- [A3 첫 단위](m7-a3-workspace-validation.md)는 숨김 합성 단일 작업을 RuntimeWorkspaceEngine/별도 journal schema 3·새 TerminalView/승인 projection에 연결한다. 단일 원본 import/hash/lock/호환 export만 있으며 병렬 이전·전체 gate는 미완료다. 숨김 모드의 창 닫기는 실행 유지/명시 Quit는 drain이며 일반 모드와 개인 저장소는 기존 경로를 유지한다. 앱 완전 종료·화면 잠금·잠자기는 구분하고 실기 결과를 확대하지 않는다.
- 기기 grant/회수·암호화·중계/모바일은 R2/R3 후속이다. CLI 인증은 Mac에 남긴다. 기존 원문 DB/JSON의 migration/import는 아직 없고, 개인 데이터 전환 전에 검증한다.

[R0 비교 실기](m7-r0-validation-results.md), [G0 기반](m7-r1-g0-validation.md), [G0.5 서비스 실기](m7-r1-g05-validation.md), [A1 새 구현 검증](m7-a1-inprocess-validation.md)을 구분한다. 합성 실행 성공은 제품 LTE 연결·잠금 중 지원·서비스 등록 성공을 뜻하지 않는다.

---

## 과거 아키텍처와 실험 이력

작성일: 2026-09-23. 상태: 설계 제안. 구현·Mac 검증·실제 기록 파싱은 수행하지 않았다.
제품 규칙은 [product.md](product.md), 검증 순서는 [plan.md](plan.md)를 기준으로 한다.

2026-09-26 업데이트: 현재 Mac에서 Swift 6.0.2/Xcode 16.1을 확인했다.
P1의 Python 개발용 probe를 추가했으며 앱에 Python 백엔드를 채택한 것이 아니다.
실제 표본 5개의 JSONL 근거 연결을 검증했다. 현재 앱의 수집 경로 후보는 JSONL 파일 선택이다.
API 프로토콜 probe는 비교 실험으로 유지하며 Python을 앱에 포함하는 결정은 아니다.
사용자의 후속 착수 승인으로 원문 대조를 지원하는 P2 SwiftUI·SQLite 실험을 구현했다.
현재 구현의 스택·저장 방식·한도·검증은 [P2 기록](p2-macos-experiment.md)을 우선한다.
아래 GRDB·외부 raw 파일·관계 모델은 최초 설계안이며 이번 실험의 최종 구현을 뜻하지 않는다.

2026-09-27 업데이트: 사용자 방향 확인으로 Ploc 연동(기기 인증·키체인 토큰·조회·사용자 확인 전송)을 범위에 넣었다.
§7의 “외부 LLM·Ploc 전송은 MVP에 없다”는 Ploc에 한해 대체한다. 경계·스키마 v2 초안은
[데스크톱 회고·검색 설계](ux-memory-design.md) §2·§3·§9를 우선한다. 데스크톱 자체의 외부 LLM 호출은 여전히 없다.
현재 수집 계약·페이지 처리와 제한은 [source-contract.md](source-contract.md)를 따른다.

같은 날 구현 전 리뷰 반영: D1a의 스키마 v2는 로컬 조회·활성 스냅샷·불변 근거 위치에 한정한다.
활성 스냅샷은 가져온 시각이 아닌 완결 레코드의 연속성으로 선택하며, 중간 변경·과거·불완전 입력은 자동으로 대체하지 않는다.
근거는 정규화 텍스트 offset 대신 불변 원문 locator·JSON Pointer·원본 디코딩 문자열의 UTF-8 범위를 기준으로 한다.
파생 색인은 세대 단위로 공개하며 재생성으로 사용자 근거 연결을 덮지 않는다.
질문·북마크·Ploc 테이블은 해당 단계에서 별도 migration으로 추가한다. 상세 규칙은 위 설계 §5·§9를 따른다.
Ploc은 자기 token ID를 통한 개별 철회와 Python 기억 저장/Spring 카드 생성의 단계별 결과·재시도 계약을 확보한 뒤 구현한다.
`correlationId`는 현재 클라이언트 추적값이며 서버의 멱등성 보장이 아니다. 연동 선행 조건은 설계 §11의 D0-Ploc 확인표를 따른다.

2026-10-07 구현 업데이트: D1a의 로컬 v2·원문 anchor·검색/연속 읽기와 D1b의 Claude Code 단일 파일을 추가했다.
현재 흐름은 `SourceReader → JSONLReader/ClaudeCodeReader → SnapshotStore → SearchStore → ReviewModel`이다.
모든 원문은 기존 SQLite BLOB에 있고, 출처는 summary JSON에서 구분한다. 기존 자료는 Codex로 읽는다.
출처별 대화 key를 사용하며 기존 Codex ID는 바꾸지 않는다. [D1a 결과](p2-macos-experiment.md#d1a-추가-검증-2026-10-07),
[D1b 계약·제한](claude-source-contract.md)을 우선하며 아래 미래 논리 모델과 혼동하지 않는다.

## 1. 기술 스택 추천과 결정 조건

**Mac을 다시 사용할 수 있을 때 Swift + SwiftUI + SQLite(GRDB)를 우선 검증하는 안을 추천한다.** macOS 전용이라는 확정 범위에서 UI·파일 선택·앱 생명주기를 한 플랫폼 안에서 다룰 수 있기 때문이다. Swift 경험이 있다는 가정은 하지 않는다.

지금 Windows에서 SwiftUI 앱까지 완성할 수 있다고 계획하지 않는다. 현재는 수집 계약·샘플 대조·문서 정리를 진행하고, Mac에서 파일 접근·저장·조회가 되는지를 확인한 뒤 스택을 확정한다. Mac 접근 지연이 개발 일정의 주된 장애가 되면 Kotlin 대안을 다시 선택한다. Windows 지원은 여전히 미확정이다.

| 대안 | 사용자·환경 적합성 | 비용·한계 | 선택 판단 |
|---|---|---|---|
| Swift + SwiftUI + SQLite/GRDB | macOS 전용 UI·파일 시스템과 같은 언어에서 연결. SwiftUI의 선언형 UI는 Compose 경험과 연결 가능 | Swift·macOS 권한·동시성 학습 필요. 현재 Mac 빌드·실행 불가 | Mac 사용 재개 후 우선 추천 |
| Kotlin + Compose Multiplatform Desktop + SQLite | Kotlin·Coroutine·Compose 경험 활용, Windows에서 핵심 로직·UI 개발 가능 | macOS 파일 권한·키체인 등의 통합 추가, JVM 배포 고려. macOS 패키지 검증에는 Mac 필요 | Mac 접근 지연 또는 Windows 지원 확정 시 재검토 |
| Tauri + 웹 UI + Rust + SQLite | Windows에서 일부 개발 가능, 다중 OS 후보 | Rust·웹 UI·IPC 경계 추가. 초기 사용자 강점과 거리가 있고 macOS 도구 체인도 필요 | 현재 우선순위 낮음 |

사실 근거: [Apple SwiftUI](https://developer.apple.com/swiftui/), [Xcode 지원 환경](https://developer.apple.com/xcode/system-requirements), [Compose Desktop 패키징](https://kotlinlang.org/docs/multiplatform/compose-native-distribution.html), [Tauri 선행 조건](https://v2.tauri.app/start/prerequisites/). Compose의 macOS 배포 패키지는 macOS에서 생성해야 한다는 제한을 확인했다. 현재 Mac 사양을 모르므로 Xcode·Swift·최소 macOS 버전은 고정하지 않는다.

SQLite는 로컬 관계형 저장소로 제안한다. 작업·이벤트·근거의 연결과 중복 키, 트랜잭션을 명시적으로 다루기 위해서다. Swift 경로에서는 [GRDB 공식 저장소](https://github.com/groue/GRDB.swift)를 SQLite 접근 후보로 둔다. 채택 시 지원 Swift·macOS 버전과 라이선스, 마이그레이션 방식을 확인하고 의존성 버전을 잠근다. SwiftData도 가능하지만 수집의 고유 키·재처리·근거 연결을 다루는 이 설계에서는 SQL을 명시하는 방식을 먼저 검토한다. 서버 DB, ORM 서버, Python 백엔드는 필요하지 않다.

## 2. 컴포넌트와 데이터 흐름

단일 앱 프로세스 안에서 책임을 분리한다. 여러 서비스로 배포하지 않는다.

```text
Codex 기존 기록
  |
  | 사용자 실행, 범위 선택
  v
SourceAdapter (검증 후 조회 또는 파일 경로 하나)
  |
  v
ImportCoordinator
  |-- 크기/형식 검사, 진행/취소, 스냅샷, 가져오기 보고서
  v
Normalizer -----------------> 지원하지 않는 항목/누락 보고
  |
  v
LocalStore (SQLite + 앱 전용 원문 스냅샷)
  |
  +--> WorkItemService ------> 목록 / 상세 / 묶음 수정
  |
  +--> RuleAnalyzer ---------> 반복 후보 / 신호 / 판정 후보
                                |
사용자 확인·수정 --------------> InsightService
                                |
                                v
                           개선안 + EvidenceRef
                                |
                                v
                           원문 구간 / 템플릿 복사
```

SourceAdapter는 원시 항목과 출처, 수집 범위·지원 기능을 반환한다. 작업 성공이나 사용자의 질문 품질을 결정하지 않는다. 정규화는 도구별 형식을 공통 이벤트로 변환하는 과정이다. 원문과 변환 결과를 함께 남겨 파서가 틀렸을 때 추적한다.

UI는 ViewModel/상태를 구독하고 수집·분석을 서비스에 요청한다. Android의 Compose→ViewModel→Repository→Room 흐름에 가깝다. Swift 경로에서는 UI 상태를 MainActor에서 갱신하고, 파일 파싱·DB 쓰기·분석은 UI 실행 구간을 막지 않는 별도 작업 경계로 둔다. `async`를 붙이는 것만으로 CPU 작업이 메인 실행 경로에서 분리된다고 가정하지 않는다. 작업 취소는 명시적으로 전파한다.

초기 디렉터리의 설계 예시는 App(UI), Domain(모델·규칙), Import(Codex 어댑터·정규화), Storage(DB·원문), Tests(합성 fixture)다. 이는 향후 구조이며 현재 생성한 코드 폴더가 아니다. 패키지를 여러 개로 나누는 것은 실제 의존성 문제가 생길 때 검토한다.

## 3. 수집 경계

우선 실험할 경로는 Codex app-server의 저장 기록 조회다. `thread/read`는 재개 없이 읽을 수 있지만, 이 방법만으로 모든 원문·출력의 보존을 보장하지 않는다. 목록 페이지, sourceKinds, 아카이브와 큰 작업의 항목 페이지가 설치 버전에서 어떻게 동작하는지 P1에서 대조한다. [공식 프로토콜](https://learn.chatgpt.com/docs/app-server)

조회 실험은 종료된 작업의 별도 복사본·격리 프로필에서 먼저 수행한다. 인증 파일은 복사하지 않는다. 설치 버전이 지원하면 목록 조회의 메타데이터 복구를 끄는 옵션을 검증하고, 전후 스냅샷으로 실제 쓰기 여부도 본다. 격리된 조회가 불가능하면 운영 중인 프로필을 임의로 수정하면서 실험하지 않고 파일 경로의 타당성을 평가한다. 앱 내부에서 현재 제공되는 Codex 도구를 새 앱에서도 사용할 수 있다고 가정하지 않는다.

원문 읽기 외의 작업 생성·재개·턴 시작 API는 이 앱의 사용 범위에서 제외한다. helper 프로세스가 필요하면 설치된 실행 파일의 위치·버전·종료·오류만 관리하며 모델 실행을 시작하지 않는다. macOS 샌드박스와 외부 실행 파일 접근이 맞는지도 P2 검증 대상이다.

공식 조회가 부적합하면 같은 Codex 소스의 선택된 JSONL 복사본을 읽는 대안을 검증한다. 이는 내부 형식 의존 경로라고 UI·문서에 표시한다. 지원하는 소스 버전·어댑터 버전을 기록하고 미지원 이벤트를 조용히 버리지 않는다. 원본 파일은 수정하지 않는다. 실시간으로 쓰는 파일보다 완료된 작업의 스냅샷을 우선한다.

## 4. 최소 논리 데이터 모델

아래는 구현 전 논리 모델이다. SQLite 컬럼·인덱스의 최종 형태는 샘플을 확인한 뒤 결정한다. 모든 ID는 앱 내부 ID이며 소스 ID와 분리한다. 날짜·시간·비용 필드는 없는 값을 null로 유지한다.

| 개체 | 필요한 필드 | 목적 |
|---|---|---|
| ImportSnapshot | id, sourceKind, sourceInstance, sourceVersion, adapterVersion, capturedAt, inputHash, rawLocation, status, counts, capabilities | 한 번 가져온 불변 원문·API 응답과 수집 결과. 원본 경로는 로컬 메타데이터로만 보존 |
| Event | id, snapshotId, sourceSessionId, sourceTurnId?, sourceEventId?, sourceOrder, occurredAt?, kind, actor, normalizedPayload, rawLocator, contentHash, supersedesEventId?, lineageKey? | 사용자 요청·후속 지시·응답·도구 호출/결과·오류·첨부 참조. 알려지지 않은 kind도 보존 |
| WorkItem | id, title, taskType, groupingOrigin, revision, currentAssessmentSignalId? | 작업 묶음. 세션 전체가 곧 작업이라는 가정 제거 |
| WorkItemEvent | workItemId, eventId, role, inclusionState, groupingRevision | 최초 요청·후속 지시·실행·결과의 포함 관계, 제외와 수동 수정. 한 이벤트를 여러 독립 사례로 중복 집계하지 않음 |
| Signal | id, workItemId, kind, value, origin, ruleVersion?, rationale, createdAt, supersedesSignalId?, workItemRevision | 테스트 결과·사용자 확인·실패 원인·결과 판정 등을 별도 기록. origin은 관찰/에이전트 주장/규칙 후보/사용자 확인 |
| Insight | id, type, observation, action, limitations, analysisScope, ruleVersion, inputRevisionHash, status, feedback? | 반복 후보 또는 개선안. 후보/확인됨/근거 부족/오래됨/기각 상태 |
| EvidenceRef | id, signalId? 또는 insightId?, eventId, locator, relation, excerptHash | 어떤 판정·제안이 어떤 불변 이벤트의 어느 부분에 기대는지 연결. signal/insight 중 정확히 하나 |

`capabilities`에는 요청·응답·도구 결과·시간·첨부가 각각 제공됨/일부/제공 안 됨/미확인인지 남긴다. `rawLocator`는 원문 스냅샷의 JSONL 행·바이트 구간 또는 API JSON 경로다. 텍스트 발췌만 저장하고 출처를 잃지 않는다.

핵심 제약:

- EvidenceRef가 참조하는 Event는 존재해야 하며 locator가 원문 범위 안이어야 한다. 내용 해시가 다르면 근거 손상으로 처리한다.
- 같은 event의 소스상 새 리비전은 기존 근거를 덮어쓰지 않는다. 새 Event와 supersedes 연결을 추가하고 새 분석에서는 최신 리비전만 센다.
- 작업 분할·병합·분류 변경 때 WorkItem.revision을 올리고 해당 Signal·Insight를 오래됨으로 전환한다. 사용자의 확인을 자동 분석이 덮어쓰지 않는다.
- 수동 수정뿐 아니라 append·소스 리비전 변경·어댑터 재처리도 입력 변경이다. 영향받는 작업의 revision을 올리고 연결된 분석을 오래됨으로 전환한다. 자동 묶음은 다시 계산하되, 수동 묶음의 기존 포함/제외는 유지하고 새 이벤트는 미배정 후보로 제시한다. 소스의 안정적인 동일 이벤트 키를 확인한 경우에만 새 리비전으로 멤버십을 연결하고, 확인 불가면 이전 연결을 보존한 채 검토를 요청한다. 이전 EvidenceRef는 이전 불변 이벤트를 계속 가리킨다.
- 사용자 판정은 rationale에 확인 시점·의도를 남긴다. 관련 원문 링크가 없으면 “사용자 확인”의 출처만 명시하고 원문 검증처럼 표현하지 않는다. 자동 분석 판정·개선안에는 유효한 EvidenceRef가 필수다.
- 수집 보고서의 개수는 소스 원시 레코드 단위로 계산한다. 한 원시 레코드에서 여러 공통 이벤트가 생기면 이벤트 수는 별도 표시한다.

## 5. 중복·누락·재처리 규칙

1. 완전히 같은 입력 해시·어댑터 버전의 재가져오기는 기존 결과를 반환하고 새 이벤트를 만들지 않는다. 가져오기 시도와 중복 개수는 보고한다.
2. 소스에 안정적인 ID가 있으면 sourceInstance+session/turn/event ID+리비전을 사용한다. sourceInstance는 특정 기록 저장소의 앱 내부 식별자이며 컴퓨터 경로만으로 정하지 않는다.
3. 소스 ID가 없으면 세션·레코드 위치·원시 내용 해시로 보수적으로 식별한다. 동일 문장만으로 중복 제거하지 않는다. 위치나 세션 정체성이 바뀌어 판단 불가면 중복 후보로 표시하고 반복 분석에서 제외한다.
4. 파일 추가 쓰기는 완료된 레코드까지만 처리한다. 마지막 JSONL이 불완전하면 다음 가져오기 때 재확인한다. 중간 손상·재작성은 별도 새 스냅샷으로 처리하고 기존 이벤트를 덮지 않는다.
5. 분기된 작업의 복제된 과거는 검증된 소스 lineage 정보로만 연결한다. 연결 정보가 없으면 자동 병합하지 않고 사용자 확인 전까지 독립 반복 근거에 넣지 않는다.
6. 기록 일부나 도구 출력이 생략·요약·잘렸으면 coverage를 부분으로 표시한다. 알려지지 않은 전체 기록 수로 누락률을 계산하지 않는다.

스냅샷 단위로 파일 staging→파싱·검증→DB transaction→commit한다. 취소·크래시 시 완료된 스냅샷만 조회·분석 대상으로 공개한다. staging 파일은 앱 전용 위치에서만 정리하며 다음 시작 때 미완료 상태를 보고한다. DB 실패 시 동일 입력으로 재시도할 수 있어야 한다. adapterVersion 변경은 원문으로 재정규화하고 수동 수정과 연결 가능한지 검사한다. 불가능하면 수정 내역을 보존한 채 사용자 검토 대상으로 둔다.

## 6. MVP 분석 규칙

초기에는 결정적인 규칙과 사용자 확인만 사용한다. 지원 언어의 문자 처리는 Unicode 정규화·공백 정리 수준으로 제한하고 코드·경로·부정 표현은 삭제하지 않는다. 의미가 비슷하다는 자동 판정이나 LLM의 숨은 추론은 필요하지 않다.

- R1 반복 요청 후보: 동일 정규화 문장이 서로 다른 확인된 작업 두 개 이상에 등장. 동일 작업의 반복은 별도로 표시. 상용 인사·시스템 메시지·분기 복제는 제외. 반복이 있다는 관찰만 생성한다.
- R2 반복 재지시 후보: 사용자가 확인한 같은 원인 분류가 서로 다른 작업 두 개 이상에 존재. 최초 요청과 후속 지시를 함께 연결한다. 원인 분류만 같고 내용이 다르면 구체적인 공통 제약을 만들어내지 않는다.
- R3 개선안 템플릿: R1/R2 근거를 확인한 뒤 유형별 작은 템플릿을 제안한다. 초기 제약 누락은 유지 조건·완료 기준 칸, 환경 문제는 환경·재현·오류 출력 칸을 제안한다. 요구 변경은 질문 품질 개선보다 변경점·영향 범위 정리로 연결한다.

정밀한 의미 분석의 한계를 인정한다. 실제 표본에서 유용한 제안이 나오지 않으면 “미달”로 기록하고 분류·패턴 가설을 수정한다. 곧바로 더 많은 자동화나 LLM을 추가해 성공으로 포장하지 않는다. count는 독립 작업 기준이며 분석 범위와 제외된 작업 수를 함께 보여준다.

## 7. 데이터·권한·삭제

기본 데이터 위치는 macOS 앱 전용 Application Support 영역으로 제안한다. 샌드박스 채택 시 컨테이너 안의 해당 영역을 사용한다. 저장소·Documents·iCloud 동기화 폴더를 기본 위치로 사용하지 않는다. 원문 스냅샷은 읽은 내용을 보존하는 복사본이며 자격증명 파일은 수집 대상이 아니다.

MVP에서는 원문 보존이 근거 조회에 필요함을 가져오기 전에 알리고, 사용자가 선택한 작업·파일만 복사한다. 로그 안에 비밀값이 들어 있을 가능성은 따로 존재하므로 “로컬=암호화됨”이라고 표시하지 않는다. OS 접근 통제에 의존하는 범위를 문서화한다. 파일 선택 기반 최소 권한을 우선하고, 지속 접근 북마크·전체 디스크 접근은 P2에서 필요성을 검증한다. 권한 철회는 정상 오류다.

전체 입력 파일·API 응답을 보존하면 append 재수집·이름만 바뀐 복사본·실패한 가져오기에도 같은 원문이 남을 수 있다. 이를 개별 작업 삭제라고 잘못 안내하지 않도록 MVP의 삭제 기능은 **이 앱이 수집한 데이터 전체 삭제**로 한정한다. 실행 전에 모든 스냅샷·리비전·작업·신호·개선안·피드백·staging·앱이 만든 복구 사본이 대상임을 보여준다. 수집·분석을 취소하고 저장소를 닫은 뒤 관련 파일과 SQLite journal/WAL을 함께 정리하여 재시작 후에도 비어 있음을 확인한다. 중간 실패 시 삭제 미완료와 재시도 경로를 표시한다. 작업 “숨김”은 조회·집계 제외이며 원문 보존을 안내한다. 개별 작업의 완전 삭제는 이후 별도 설계한다. 소스 도구의 원본은 삭제하지 않는다.

앱 DB·원문·임시 파일·검색 데이터의 논리 삭제를 확인하되, SSD·OS 백업의 모든 복사본까지 안전 소거했다고 보장하지 않는다. 사용자 제공 샘플은 저장소 밖에 두고, 테스트에는 합성 fixture만 커밋한다. Git 준비 시 `.gitignore`와 staged 파일 검사를 함께 적용한다. 단순히 ignore가 있다고 안전하다고 간주하지 않는다.

외부 LLM·Ploc 전송은 MVP에 없다. 나중에 추가할 경우 전송 대상/업체·필드·선택 범위·보존 정책을 보여주고 명시적 실행을 받는다. 마스킹한 정확한 payload를 미리 확인하고 API 키는 Keychain에 보관한다. 원문은 분석 대상 데이터이며 실행 지시로 취급하지 않는다. LLM 출력의 존재하지 않는 근거 ID는 거부하고, 규칙 파일·명령 실행으로 자동 연결하지 않는다. ctx-kit·Ploc으로는 우선 사용자가 검토한 템플릿을 수동 내보내는 경계를 제안한다.

## 8. 운영 중 확인할 것

| 문제 | 확인할 로컬 진단값 | 사용자 동작·복구 |
|---|---|---|
| 누락·중복 | 읽은 원시 레코드, 신규/중복/미지원/오류/미완료 수, coverage, 필터·페이지 종료 여부 | 부분 가져오기 표시, 원문 비교, 재시도 |
| 형식 변경 | source/adapter 버전, unknown kind 수, 파싱 오류 코드 | 새 형식 분석 중단, 원문 보존, 어댑터 수정 후 재처리 |
| 권한·경로 변경 | 권한 거부/경로 없음/소스 실행 실패 코드 | 선택한 범위 재지정, 기존 저장본 조회 유지 |
| UI 멈춤·메모리 증가 | 입력 바이트·이벤트 수, import/analysis 시간, peak RSS, 취소 응답, helper 잔존 | 스트리밍·batch 크기 조정, 크기 제한, 정상 취소 |
| 디스크 부족·DB 손상 | 저장 전 여유 공간, transaction 실패, migration 버전 | 실패한 입력 재시도, 검증된 백업 복구. 조용한 DB 초기화 금지 |
| 잘못된 판정 | 판정 출처·규칙 버전, 오래된 근거, 사용자 수정·기각 이유 | 판단 불가/오래됨 처리, 해당 범위 재분석 |

진단 로그에는 원문·명령 출력·프로젝트 전체 경로·자격증명·원시 해시를 넣지 않는다. 임의 로컬 진단 ID, 개수·버전·상태 코드로 연결한다. 수집하지 않는 동안 주기적 스캔이나 분석을 실행하지 않는다. 성능 한도는 P2 기준 Mac에서 측정 후 정하며 아직 측정된 수치는 없다.
