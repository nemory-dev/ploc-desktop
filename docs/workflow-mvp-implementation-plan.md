# 다중 프로젝트 Workflow MVP 단계별 구현 계획

> 작성: 2026-12-06 · 상태: Claude 문서 검토 반영 후 P0부터 정적/합성 진행 승인. 단계별 실제 결과는 validation에 기록한다.
> **For agentic workers:** 구현 요청 후 `superpowers:executing-plans`로 단일 agent가 단계별 실행한다. 별도 위임 요청 없이 subagent를 생성하지 않는다. 체크 항목은 실제 결과가 있을 때만 완료 표시한다. commit/push/PR은 별도 사용자 요청이 있어야 한다.

**Goal:** Codex 병렬 작업과 Claude 계획/변경 검토를 연결하고, 확인할 일·진행 상황·회고·성과를 통해 사람의 개입과 결과를 관리한다.

**Architecture:** 기존 runtime의 소유 프로세스·승인·receipt를 재사용하되 업무 그래프와 저장소는 독립시킨다. 역할과 제공자를 분리하고, workflow intent와 runtime receipt를 같은 명령 ID로 연결한다. 기존 일반/병렬/모바일/비교/원문 기능의 저장 형식과 접근 정책은 유지한다.

**Tech Stack:** 현재 Swift 6, SwiftUI, Foundation/CryptoKit, 시스템 SQLite, 기존 process launcher와 SwiftTerm. 새 외부 라이브러리·서버·LangGraph·SwiftPM target·build/CI 변경은 기본 계획에 없다. 현재 `Package.swift`의 SwiftTerm 1.20.0을 기준으로 한다.

정본: [MVP 설계](workflow-mvp-design.md) · [측정 계약](workflow-mvp-evaluation.md) · [Claude 검토/반영](workflow-mvp-claude-review.md). 아래 파일 경로는 저장소 루트 기준이다.

## 1. 착수 전 경계와 영향

- 기존 미커밋 `docs/context/MASTER_PLAN.md`, `decisions.md`, `backlog.md`, `docs/m7-a3-output-validation.md`를 보존한다. 이번 문서 변경을 기존 지연 조사 수정으로 오해하지 않는다.
- [기존 승인 지연/동시 시험 조사](m7-a3-output-validation.md)의 미해결을 유지한다. 새 구현에서는 관련 회귀를 다시 실행하고 재현 실패를 기준 완화로 닫지 않는다.
- 새 workflow DB의 schema는 별도 `Workflows/v1/workflow.sqlite`에만 적용한다. 기존 source SQLite·runtime schema 6·task JSON의 migration은 하지 않는다. 이 새 저장 계약과 파일 소유권 변경이 첫 영향 범위다.
- 기존 연결 workspace의 `Codex 새 implementation만 허용` 정책을 지우는 방식으로 확장하지 않는다. 새 workflow 전용 등록/host 경로에서 허용 역할과 실행 capability를 검증한다.
- 2026-12-06 추가 요청으로 문서 3개의 Claude 리뷰/반영과 P0부터 정적·합성 진행은 승인됐다. 그 밖의 실제 모델 smoke·추가 개인 자료 전송·기기/서비스/계정·대상 브랜치 반영/게시 경계는 유지한다. 제품 실제 gate는 문서 리뷰 성공으로 열지 않는다.
- 첫 제품 UI는 명시적으로 연 새 workflow 공간에 연결한다. 기존 기본 작업/데이터를 자동 전환하지 않는다. 새 목표의 시작 화면을 `확인할 일`로 하되 기존 도구는 접근 가능한 진입점을 보존한다.

## 2. 코드 대조: 재사용 / 보완 / 신규

정적 확인 결과이며 이번 작업에서 제품 테스트를 재실행한 결과는 아니다.

| 부분·현재 근거 | 재사용 범위 | 필요한 변화/한계 |
| --- | --- | --- |
| `Sources/PlocCore/AgentTask.swift` | provider·task/run 식별·종료와 목표 완료 구분 | 새 Workflow/Step/Attempt 도메인 추가. 기존 Task를 임의 DAG로 재해석하지 않음 |
| `Sources/PlocCore/AgentTaskStore.swift`, `ProcessIdentity.swift` | WorkspaceLease·프로세스 식별·저장 실패 처리 패턴 | 같은 lock directory를 사용해 legacy/새 경로 충돌 방지 |
| `Sources/PlocRuntime/OwnedProcess.swift`, `Sources/PlocProcessSupport/spawn.c`, `Sources/PlocPTYLauncher/main.c` | 소유 자식 READY/GO·종료·PID/PGID 검증 | 새 등록 실행의 role/path/argv 검증. 합성 제한/소유권 확인을 삭제하지 않음 |
| `Sources/PlocRuntime/InProcessRuntimeHost.swift`, `RuntimeJournal.swift` | 실행/승인/receipt 정본, 동일 command ID 처리 | 업무 정본은 별도 저장. 두 저장소 사이 intent/receipt 복구 구현 |
| `Sources/PlocRuntime/CodexProvider.swift`, `CodexRuntimeExecution.swift` | app-server 실행·세션·승인·출력 | local 등록 경로의 read-only 계획/후속 실행, usage event 관측 보완 |
| `Sources/PlocRuntime/RuntimeLocalWorkspace.swift`, `RuntimeWorkspaceEngine.swift` | identity/등록·host 조립 패턴 | 현재 로컬은 새 Codex implementation·재개 제한. workflow 전용 host/등록 필요 |
| `Sources/PlocRuntimeProtocol/RuntimeApprovalContracts.swift`, `CodexApprovalRegistry.swift`, `CodexApprovalWriter.swift` | 정확한 요청 scope·세대·기한·응답 전달 | 프로젝트 전체 요청함 projection·업무 승인 추가. provider 승인 정본 복제 금지 |
| `Sources/PlocCore/ParallelWorktrees.swift`, `Sources/PlocRuntime/RuntimeParallelEngine.swift` | clean HEAD·worktree·공통 Git metadata lock·불변 patch·복구 패턴 | 현재 Codex/Claude 두 lane 고정. 임의 Step ID·선행 artifact 계보를 갖는 새 관리기 필요 |
| `Sources/PlocCore/WorkspaceReview.swift`, `ReviewSandbox.swift` | Git 현황·diff 표시·지정 source/Git 쓰기 차단 | rootPath 포함 fingerprint를 worktree 간 내용 동일성으로 쓰지 않음. commit/tree/digest 계약 신규 |
| `Sources/PlocCore/AgentHandoff.swift`, `ParallelIntegrationReview.swift` | 출처를 묶는 입력·오래된 근거 차단·명시 생략 | 두 제공자 교대/두 lane 가정을 workflow ContextManifest로 대체. 기존 경로는 유지 |
| `Sources/PlocRuntime/ClaudeRuntimeExecution.swift`, `ClaudePTYAdapter.swift`, `Sources/PlocDesktop/ClaudeTerminalSession.swift` | 프로세스·원래 세션·로그 경계/중단 패턴 | PTY 종료는 구조화 review 완료 아님. 실제 비대화형 reviewer adapter 신규 |
| `Sources/PlocRuntime/ComparisonClaudeExecution.swift`, `ComparisonCodexExecution.swift` | 제한된 구조화 응답 검증·명시 failure 패턴 참고 | 합성 비교 계약/도구 0개 입력은 workflow 코드 리뷰와 다름. 실제 실행 경로로 바로 사용하지 않음 |
| `Sources/PlocCore/ExperienceDraft.swift`, `ExperienceReuse.swift` | 근거/초안/확인/조건/버전 분리 | 작업 전체 회고·독립 목록·workflow 개선 제안은 신규 |
| `Sources/PlocDesktop/PlocDesktopApp.swift`, `WorkspaceActions.swift`, `RunOutputView.swift`, `ReviewView.swift` | 앱 수명·기존 출력/diff presentation의 적합 부분 | workflow navigation/coordinator·요청함·그래프·성과 화면 신규. 기존 모델의 단일 activeRun 가정 미재사용 |
| `Sources/PlocRuntime/CodexProvider.swift`의 receive | 실행 출력·완료 event 처리 | 일반 실행의 tokenUsage 정규화·영속 KPI 수집은 신규. 비교 전용 usage 구조와 혼동 금지 |
| `Sources/PlocCore/SQLiteDatabase.swift`, `RuntimeStoragePolicy.swift` | 시스템 SQLite 및 private 저장 검사 패턴 | Core 내부 함수의 가시성 변경 없이 새 store 작성. 기존 상한·보호 정책을 전역 확대하지 않음 |

## 3. 모듈과 계약

기존 target 내 `Workflow/` 하위 폴더를 추가한다. SwiftPM의 기존 소스 탐색을 사용하므로 이 계획만을 위해 Package/CI를 바꾸지 않는다. 공개 remote DTO·Android/iOS의 동작은 넓히지 않는다.

| 위치 | 새 파일과 책임 |
| --- | --- |
| `Sources/PlocCore/Workflow/` | `WorkflowModels.swift` 식별/상태/버전, `WorkflowGraph.swift` DAG/준비 단계, `WorkflowPolicy.swift` 한도/권한, `WorkflowContext.swift` 지침/근거 manifest |
| 같은 Core 폴더 | `WorkflowReview.swift` 구조화 검토/지적, `WorkflowRetrospective.swift` 회고/개선안, `WorkflowMeasurement.swift` study/trial/usage/평가 및 순수 집계 |
| `Sources/PlocRuntime/Workflow/` | `WorkflowStore.swift` 별도 DB/intent/event, `WorkflowCoordinator.swift` 업무 명령·복구, `WorkflowScheduler.swift` 자원 배정 |
| 같은 Runtime 폴더 | `WorkflowRuntimeBinding.swift` runtime 연결/receipt, `WorkflowRegistration.swift` 로컬 role/path 승인, `WorkflowProviderAdapter.swift` 제공자 capability 계약 |
| 같은 Runtime 폴더 | `WorkflowCodexAdapter.swift`, `WorkflowClaudeReviewer.swift`, `WorkflowUsageCollector.swift` 실행/리뷰/사용량 수집 |
| 같은 Runtime 폴더 | `WorkflowArtifacts.swift` 단계 공간/계보/불변 산출물, `WorkflowValidationRunner.swift` 고정 명령 검증, `WorkflowIntegration.swift` 후보/반영/복구 |
| 같은 Runtime 폴더 | `WorkflowRequestRouter.swift` 업무/provider 요청 연결, `WorkflowRetrospectiveService.swift` 생성/보관, `WorkflowMeasurementExport.swift` 익명 export |
| `Sources/PlocDesktop/Workflow/` | `WorkflowAppModel.swift` 읽기 projection/명령, `WorkflowRootView.swift` 탐색, `WorkflowProjectView.swift` 프로젝트/새 작업, `WorkflowPlanView.swift` 계획 |
| 같은 Desktop 폴더 | `WorkflowInboxView.swift` 확인할 일, `WorkflowProgressView.swift` 그래프/목록, `WorkflowChangesView.swift` diff/검토/반영, `WorkflowRetrospectiveView.swift` 회고, `WorkflowMetricsView.swift` 성과/타이머/설문 |

Core는 provider process/SwiftUI를 참조하지 않는다. Runtime은 Core와 기존 실행 primitives를 사용한다. Desktop은 저장소를 직접 수정하지 않고 Coordinator 명령을 호출한다.

### 3.1 새 업무 저장과 runtime의 관계

업무 DB는 projects/workflows/plan_versions/steps/attempts/artifacts/reviews/requests/context_manifests/retrospectives/improvements/commands/events/studies/trials/usage_observations/human_intervals/evaluations를 소유한다. plan·artifact·context는 불변 버전으로 저장하며 command/event/source-usage key에는 uniqueness를 둔다. DB 초기화·WAL·원자 저장·writer lease·schema version·읽기 오류는 기존 보호 방식과 같은 수준으로 검증한다.

provider approval 본문/답변은 runtime 정본을 참조한다. Workflow Request에는 정확한 workspace/run/approval 식별자와 projection 상태만 둔다. 업무 계획/합치기 승인은 WorkflowStore에서 plan/candidate/base digest와 함께 소유한다.

의도 저장 → runtime 제출 → receipt 확인 → 업무 상태 반영을 각 checkpoint에서 재시작 시험한다. runtime 상태가 불확실하면 새 command ID를 만들지 않는다. 두 DB에 걸친 exactly-once 보장을 주장하지 않고 중복 방지·관측·미확인 차단 범위를 명시한다.

복구 5값·receipt 보존·미확인 슬롯/사람 행동은 [설계 §6.1](workflow-mvp-design.md#61-미확인-실행과-슬롯-복구), artifact 형식/계보·stale 전파는 [§7.1](workflow-mvp-design.md#71-artifact-계보와-재시도), 반영 checkpoint는 [§7.2](workflow-mvp-design.md#72-로컬-반영과-중단-후-판정), 검토 binding/coverage/최종 수정 재검토는 [§8.1](workflow-mvp-design.md#81-검토-gate의-정확한-조건)을 단일 계약으로 사용한다. 단순 `notFound`/exit 0/모델의 accept 문장을 완료 조건으로 쓰지 않는다.

### 3.2 제공자와 역할

adapter는 `start`, events, `answer`(지원할 때), `interrupt`, `resume`(검증된 경우), `capabilities`를 제공한다. capability는 계획/구현/검토, 구조화 결과, 승인, 질문, 정확 재개, usage 각각을 명시한다. 미지원은 typed failure이며 암묵적인 다른 모델 호출로 대체하지 않는다.

첫 단계/수정 시도는 새 Attempt로 기록한다. 검증된 정확 세션 재개가 없으면 새 세션에 불변 작업 맥락을 제공하는 명시적 새 시도를 사용한다. 이를 원래 세션 재개라고 표시하지 않는다. 새 시도의 제한/사용량도 동일 workflow에 귀속한다.

## 4. 구현 순서와 단계별 결과

```mermaid
flowchart LR
    P0[호환성·계약 확인] --> P1[모델·저장·계측]
    P1 --> P2[그래프·스케줄러]
    P2 --> P3[제공자·산출물 연결]
    P3 --> P4[계획·Claude 검토]
    P4 --> P5[확인할 일·진행 화면]
    P5 --> P6[통합·검토·반영·E2E]
    P6 --> P7[회고·보관]
    P7 --> P8[성과·파일럿]
```

각 P 단계는 좁은 합성 실행 결과와 검증 기록을 남기는 개발 단위다. 실제 CLI gate가 열리지 않아도 합성 저장/화면은 개발할 수 있지만 실제 제품 완료로 표시하지 않는다. 시간 견적은 현 시점에 근거가 없어 고정하지 않는다.

### P0. 재사용 경계와 제공자 호환성 고정

**결과:** 설치 환경·새 실행 정책·검토/usage의 확인된 기능과 미지원 범위를 기록한다.

**읽기:** 위 재사용 표의 파일, `Package.swift`, `README.md`, `docs/m7-a3-client-validation.md`, `docs/m7-a3-output-validation.md`, `tests/PlocRuntimeTests/CodexAdapterTests.swift`, `RuntimeLocalWorkspaceTests.swift`.

**생성:** `docs/workflow-mvp-validation.md`, `tests/fixtures/workflow/`의 비밀값 없는 합성 프로토콜 입력. 실제 transcript를 fixture로 복사하지 않는다.

- [x] 현재 HEAD/status와 미커밋 경계를 기록한다. 기존 남은 실패와 새 실패를 구분할 기준을 만든다.
- [x] 기존의 `swift test --filter 'CodexAdapterTests|RuntimeApprovalTests|RuntimeLocalWorkspaceTests'`와 `swift test --filter parallelWorktree`를 합성 환경에서 실행해 새 baseline을 남긴다. 기존 미해결이 나타나면 별도 기록하고 원인 없이 무시하지 않는다.
- [x] Codex 계획 read-only·구현 workspace-write·정확 요청/중단·usage를 담당할 로컬 전용 등록 계약을 고정한다. 기존 mobile/local 정책 guard를 제거하지 않는 변경 지점을 지정한다.
- [x] Claude 비대화형 읽기 전용 review의 설정·도구/hook/MCP·구독 auth·최종 결과·usage schema를 설치 버전의 공개 help/schema와 대조한다. 키/credential 본문을 출력하거나 새 인증/설치를 실행하지 않는다.
- [x] 합성 프로토콜은 provider 원본 모양과 내부 normalized 계약을 구분하고 출처 버전·가정·예상 판정·미검증 의미를 기록한다. 실제 transcript를 복사하거나 합성 파서 성공으로 실효 권한/usage 완전성을 확정하지 않는다.
- [ ] 실제 실행 허용 후에만 일회용 저장소에서 정상 검토, 쓰기 시도 차단, 중단/불완전 결과, 한도/인증 실패를 좁게 확인한다. 실기 미허용이면 `미검증`으로 남기고 합성 후속을 진행한다.

**Gate:** actual read-only Claude review와 자동 지침/hooks/MCP/관리 설정 배제가 미검증이면 실제 MVP의 두 리뷰 gate는 차단한다. P0 정적/합성 완료와 실제 gate를 별도 기록한다. usage 미지원은 기능 사용 자체를 막지 않지만 전체 context 절감 주장을 막는다. CLI print 옵션·문서 리뷰 성공만으로 제품 실효 권한/구독 경계를 판정하지 않는다.

### P1. 업무 모델·저장·계측의 최소 기반

**생성:** Core `WorkflowModels.swift`, `WorkflowPolicy.swift`, `WorkflowMeasurement.swift`; Runtime `WorkflowStore.swift`; `tests/PlocCoreTests/WorkflowModelTests.swift`, `WorkflowMeasurementTests.swift`, `tests/PlocRuntimeTests/WorkflowStoreTests.swift`.

- [x] 실패 회귀를 먼저 작성한다: `workflowRejectsInvalidReferences`, `workflowStoreRejectsSecondWriter`, `workflowCommandDeduplicatesPayload`, `workflowRestorePreservesUnknownIntent`, `workflowMetricsRetainFailedTrialEffort`.
- [x] Project/Workflow/PlanVersion/Step/Attempt와 immutable IDs/version/digest를 구현한다. 상태 변화는 기대 revision과 허용 transition을 검사한다.
- [x] 후속 단계가 참조할 Request·복구 판정·validation evidence 값 계약도 이 단계에서 정의한다. 접수·미dispatch(`acceptedNotDispatched`)와 요청/측정 event의 unknown을 schema 1에 포함한다.
- [x] 새 sidecar schema 1과 artifact 소유 디렉터리를 만든다. 알 수 없는 schema·손상·symlink/교체 경로·디스크 부족은 쓰기와 실행을 차단한다. 기존 DB를 열어 migration하지 않는다.
- [x] 파일럿 전 개발 sidecar의 schema가 바뀌면 기존 파일을 보존하고 새 버전 경로/명시한 새 합성 storage에서 시작한다. 자동 폐기/마이그레이션은 하지 않는다. 첫 비합성 프로젝트 등록 또는 study/trial 생성 중 먼저 일어난 시점을 영속 표지로 남기고, 그 이후의 schema 변경은 별도 migration 설계·검증을 먼저 한다.
- [x] 업무 command intent, event sequence, metric schema/source/coverage를 같은 저장 경계에 연결한다. UTC와 process clock epoch를 구분한다.
- [x] 재시작·중복·부분 transaction·저장 실패를 주입하고 기존 tasks/source/runtime 파일이 변하지 않는지 확인한다.

**검증:** 새 시험 추가 후 `swift test --filter 'WorkflowModelTests|WorkflowStoreTests|WorkflowMeasurementTests'`.

**Gate:** CLI 없이 업무 하나를 저장/복원하고 중복 명령이 하나의 의도로 남는다. 측정값이 아직 없으면 null/coverage 0으로 복원된다. **2026-12-06 충족:** 새 31 + 기존 관련 42 = 73 tests 통과, release 3제품/서명 exit 0. [P1 실제 결과와 한계](workflow-mvp-validation.md#9-p1-모델저장복구측정-기반-2026-12-06)를 따른다. 실제 adapter/전체 성과 측정 완료는 아니다.

### P2. 의존 그래프·스케줄러·중단 상태

**생성:** Core `WorkflowGraph.swift`; Runtime `WorkflowScheduler.swift`, `WorkflowCoordinator.swift`; `tests/PlocCoreTests/WorkflowGraphTests.swift`, `tests/PlocRuntimeTests/WorkflowSchedulerTests.swift`, `WorkflowRecoveryTests.swift`.

- [x] `workflowRejectsCycleAndMissingDependency`, `workflowStartsDiamondJoinOnce`, `workflowHonorsGlobalProviderLimits`, `workflowRotatesProjects`, `workflowDoesNotReplayUnknownAttempt`를 실패 회귀로 만든다.
- [x] 선행 단계 완료뿐 아니라 필수 artifact/검증 존재를 검사해 ready 집합을 계산한다. 실패 후손과 다른 독립 branch를 분리한다.
- [x] Codex 2/Claude 1 한도, 프로젝트당 활성 Workflow 1개, Git 통합 공유 자원 잠금을 적용한다. 사람 응답 대기 실행도 실제 살아 있으면 자원 사용으로 센다.
- [x] 새 단계 시작 멈춤과 소유 실행 중단을 별도 명령/상태로 구현한다. retry budget을 저장 후 소비하고 재시작해도 초기화하지 않는다.
- [x] synthetic adapter로 두 프로젝트의 diamond DAG·중복 완료·순서 역전·실패·취소·복원을 구동한다.
- [x] 미확인 실행의 슬롯 보존/종료 확인 뒤 반환, 후손 stale 차단, Claude 큐 순환 배정·대기 시간의 기한 포함을 시험한다. 이 단계의 검증 evidence는 P1의 typed synthetic 결과이며 실제 명령 실행은 P3에서 연결한다.

**검증:** `swift test --filter 'WorkflowGraphTests|WorkflowSchedulerTests|WorkflowRecoveryTests'`.

**Gate:** synthetic DAG에서 정확한 단계만 시작하고 join이 한 번 실행된다. unknown 선행은 자동 재실행/완료로 처리되지 않는다. **2026-12-06 충족:** P2 새 28 + P1 31 + 기존 관련 42 = 101 tests 통과. [P2 실제 결과와 P3 연결 경계](workflow-mvp-validation.md#10-p2-그래프스케줄러코디네이터-2026-12-06)를 따른다. 실제 Git 작업·CLI·중단 관측·통합 완료는 이 합성 gate의 결과가 아니다.

### P3. 실행 어댑터·worktree·사용량 연결

**2026-12-07 P3-Q 진행:** [복원 조회·사람 확인 화면](workflow-mvp-validation.md#27-p3-q-복원-조회사람-확인-화면과-앱-관측-수명-2026-12-07)을 명시 Workflow 영역에 연결했다. 단일 앱 관측 수명과 명시 상세 조회를 분리하고 code 원래 포기 결정·부분 해제/후보 결정·usage 표시를 연결했다. 관련69개/116.609초/exit0이다. 복원 전용으로 새 계획/승인·provider 제출/답변·event sequence 진행 화면은 후속이며 P3 전체/P4/P5 gate를 완료하지 않는다. 실제 UI 상호작용 도구 실패·정적 렌더·미해결 성능은 validation §27을 따른다.

**2026-12-07 P3-P 진행:** [후보 업무 review 결정·복구·단계 완료](workflow-mvp-validation.md#26-p3-p-업무-review-결정-보존단계-완료와-실패-경계-진단-2026-12-07)를 연결했다. 원래 검토/후보/검증과 source snapshot을 묶고 최초 선택/결정 기록/업무 결과를 분리한다. missing 원본·다른 선택·stale·완료 직전 변경을 거절하며 원래 선택 조회/재개를 제공한다. 최종 관련75개/235.078초/exit0, 새11개와 실제 decision 부모 SIGKILL4경계를 포함한다. 새 fixture 준비/45초 분리와 원래 미해결은 validation §26을 따른다. P3-I 기존 UI 복구·P4/P5 화면/계획 승인/관측 수명/사용량·전체 P3 gate는 남았으며 아래 복합 항목을 일괄 완료하지 않는다.

**2026-12-07 P3-O 진행:** [후보 검증 orchestration·복구](workflow-mvp-validation.md#25-p3-o-후보-검증-선택제출중단-복구-orchestration-2026-12-07)를 연결했다. 최초 후보/입력/runner 등록·run ID 선택을 고정하고 제출 시작 보존→원래 결과 재조회→검토 입력까지 진행한다. code/candidate orchestration 잠금·미해결 차단과 typed 사람 확인/부분 결정 조회·재개를 공유한다. 하위 prepareReview 선택 우회와 GO 기록 누락도 거절한다. 확장82개는68통과·14실패/27 issues이며 최종 집중·release는 validation §25를 따른다. 업무 review/router·review 단계 완료·P3-I 기존 UI 복구·P4/P5 화면/관측 수명/사용량·전체 P3 gate는 남았으며 아래 복합 항목을 일괄 완료 처리하지 않는다.

**2026-12-07 P3-N 진행:** [통합 후보 검증·검토 근거 연결](workflow-mvp-validation.md#24-p3-n-통합-후보-검증검토-근거-연결-2026-12-07)을 구현했다. 후보 전체/원래 review attempt에 묶인 고정 runner·같은 active slot·typed 결과/사람 확인 복구와 필수 validation manifest·현재 검토 blocker를 연결한다. 원래 code 결과 인코딩을 보존하고 실제 후보 부모 SIGKILL7경계를 시험했다. 최종 검증/실패 기록은 validation §24를 따른다. 자동 후보 selection/제출 orchestration·업무 review/router·review 단계 완료·P4/P5 UI/관측 수명/사용량 표시·전체 P3 gate는 남았으며 아래 복합 항목을 일괄 완료 처리하지 않는다.

**2026-12-07 P3-M 진행:** [사용량 조회·측정 연결](workflow-mvp-validation.md#23-p3-m-사용량-조회측정-연결-2026-12-07)을 추가했다. 원래 모든 시도/명령을 제공자별로 집계하고 오류·누락·overflow·변경된 snapshot·취소를 구분한다. workflow 종료/전체 슬롯 반환/usage 정산 전에는 측정 trial을 예비 coverage로 만든다. 신규11개 포함 관련93 tests/11.815초 통과이며 전체 P3 gate/과거 결합 실패 해결은 아니다. UI 수명/report·사람 확인/원래 해제 기록 조회·재개·업무 review/router·통합 candidate validation과 전체 P3 gate는 남았다. 아래 복합 항목은 일괄 완료하지 않는다.

**2026-12-07 P3-L 진행:** [종료 순서 조사·provider 응답 부모 종료](workflow-mvp-validation.md#22-p3-l-종료-순서-조사provider-응답-부모-종료-2026-12-07)를 검증했다. 메모리 writer를 자식 stop보다 먼저 무효화하고 승인/질문의 claim/write/settlement 실제 부모 SIGKILL10경계를 연결했다. 확장 결합321개는 기존3실패/6issues가 남았으며 최종 집중/release·진단은 validation §22를 따른다. 과거40ms/manifest1초 및 새 관측/GO/출력 실패를 후속 통과로 닫지 않는다. UI 관측/report·usage 측정·사람 확인·업무 review/router·통합 candidate validation과 전체 P3 gate는 남았다. 아래 복합 항목을 일괄 완료 처리하지 않는다.

**2026-12-07 P3-K 진행:** [provider 요청 귀속·응답·복원](workflow-mvp-validation.md#21-p3-k-provider-승인질문-귀속과-응답복원-2026-12-07)을 연결했다. 새13개 시험은 두 프로젝트/같은 store·정확 scope·동시/중복 응답·비밀 답변 비저장·복원 unknown·관측 역전/누락·기한/중단을 다룬다. Runtime 정본과 Workflow 참조를 분리하고 기존 schema/wire 경계를 유지한다. 최종 관련 회귀/실패·release는 validation §21을 따른다. 결합의 기존 승인40ms 단언/manifest1초 실패는 별도 미해결이며, 후손 fixture 수명 수정으로 성능 해결을 주장하지 않는다. 새 응답 실제 부모 종료·UI/측정/사람 확인·업무 review/router·통합 candidate validation과 전체 P3 gate는 남았다. 아래 복합 항목을 일괄 완료 처리하지 않는다.

**2026-12-07 P3-J 진행:** [사용량 관측·보존·귀속](workflow-mvp-validation.md#20-p3-j-사용량-관측보존귀속-2026-12-07)을 합성 경계에서 연결했다. 누적/부분/reset/cache/실효 모델 미확인과 두 프로젝트 동일 세션 ID·재열기·손상·실패 비용을 신규16개 시험으로 검증했고 최종 관련281 tests와 release 빌드/서명이 통과했다. provider 승인/질문 귀속·UI 관측/report/측정·사람 확인·review/router·통합 candidate validation과 전체 P3 gate는 남았다. 사용량 complete는 합성 oracle이며 실제 CLI/서브에이전트 범위·과금·성능 증거가 아니다. 아래 복합 항목은 일괄 완료 처리하지 않는다.

**2026-12-07 P3-I 진행:** [runner 부모 종료·명시적 제출 해제](workflow-mvp-validation.md#19-p3-i-runner-부모-종료명시적-제출-해제-2026-12-07)를 구현했다. 실제 runner 부모 SIGKILL7경계와 원래 기록/unknown을 유지하는 사람 확인·해제, 최초 selection을 포기한 finalization의 재실행 차단·부분 해제 재개·명시 retry를 검증했다. 신규12개 포함 최종 관련265 tests가 통과했다. 실제 전원 손실/재부팅·UI 확인/감사 조회·usage/승인·통합 candidate validation과 전체 P3 gate는 남았다. 집중 동시36 tests의 간헐적3초 timeout4개는 원인 미확정이며 후속 통과로 닫지 않는다. 아래 복합 항목을 일괄 완료 처리하지 않는다.

**2026-12-07 P3-H 진행:** [자동 finalize/validation orchestration](workflow-mvp-validation.md#18-p3-h-자동-finalizevalidation-orchestration-2026-12-07)을 구현했다. 현재 종료 producer의 코드 artifact/필수 검증과 문서 전체 응답 계약을 기존 bridge finish에 연결한다. 최초 runner ID 선택/제출 시작/전체 결과 digest를 보존하며 누락·미해결은 다른 attempt 검증도 차단한다. GO 직전/소유 수집 중 현재성 검사와 취소 우선 전달을 검증했다. 신규 11개 포함 관련 253 tests와 release 빌드/서명이 통과했다. runner 자체 부모 종료/미해결 해제·usage/승인/UI·통합 candidate 검증과 전체 P3 gate는 남았으며 아래 복합 항목을 일괄 완료 처리하지 않는다.

**2026-12-07 P3-G 진행:** [문서/혼합 DAG/현재 candidate 검토 연결](workflow-mvp-validation.md#17-p3-g-문서혼합-dag현재-candidate-검토-연결-2026-12-07)을 구현했다. 문서는 원래 전체 runtime 응답·단계별 고정 계약으로 검사하고 inherited code OID/ref를 전달한다. 현재 전체 producer의 원래 completion/runner evidence·필수 입력을 candidate/reviewer에 묶고 GO 직전과 결과 조회 때 재검사한다. 큰 runtime binding은 기존 64 KiB 파일 한도 내 hash 조각으로 저장한다. 신규 12개 포함 관련 242 tests가 통과했다. 자동 orchestration·runner 자체 부모 종료/미해결 해제·usage/승인/UI, review 단계 완료/통합 candidate validation과 전체 P3 gate는 남았다. 아래 복합 항목을 일괄 완료 처리하지 않는다.

**2026-12-07 P3-F 진행:** [코드 산출물/runtime/검증 근거 연결](workflow-mvp-validation.md#16-p3-f-코드-산출물runtime검증-근거-연결-2026-12-07)을 구현했다. `WorkflowArtifactBridge`가 실제 Git export·최초 준비 manifest/지침·runtime 공간, 현재 attempt/선행/기한, 저장된 runner 실행 ID/결과 digest와 단계 판정을 연결한다. GO 직전과 최종 CAS 전 현재성을 확인하며 원래 결과는 교체하지 않는다. 신규 10개 포함 관련 230 tests가 통과했다. 문서 typed artifact/혼합 DAG·current candidate/review binding, 자동 finalize/validation orchestration·runner 부모 종료/미해결 해제, usage/승인/UI와 전체 P3 gate는 남았다. 아래 복합 항목을 일괄 완료 처리하지 않는다.

**2026-12-07 P3-E 진행:** [고정 명령 검증 실행기](workflow-mvp-validation.md#15-p3-e-고정-명령-검증-실행기-2026-12-07)를 합성 전용으로 구현했다. 등록 argv/cwd/환경/timeout·pinned 실행 파일, Git 객체 스냅샷/정확한 artifact digest, READY/GO와 부분 stdout/stderr/exit·취소/timeout·미해결 활성 실행 보존을 연결했다. 신규 15개를 포함한 최종 관련 220 tests가 통과했다. 기존 동시 시작 시험은 제품의 revision/busy 판정을 바꾸지 않고 `running` 상태를 기다리도록 보강했다. 이 결과는 검증 evidence 생성 단위이며 artifact/export/ContextManifest/runtime dispatch·최신 attempt/stale 선택·usage/승인 귀속·전체 P3 gate는 남았다. `.git` 없는 스냅샷·로그 각 16 KiB·runner 자체 부모 SIGKILL/미해결 실행 해제 미검증 범위는 validation §15를 따른다.

**2026-12-07 P3-D 진행:** [합성 Git artifact·계보·allowlist export](workflow-mvp-validation.md#14-p3-d-합성-git-artifact계보allowlist-export-2026-12-07)를 구현했고 기존 166+새 20=186 tests가 통과했다. UUID 공간/common Git identity·WorkspaceLease·불변 commit/ref·diamond/GC/고정 OID·implementation-only code sink·Git 전체 diff/bytes export를 검증했다. 기존 제품 파일은 수정하지 않았다. 고정 runner·validation evidence·artifact/export/runtime dispatch 연결·문서 혼합 DAG·usage/승인 귀속·전체 P3 gate는 남아 있으며 아래 복합 항목을 일괄 완료 처리하지 않는다.

**2026-12-07 P3-C 진행:** [역할별 adapter·입력·검토](workflow-mvp-validation.md#13-p3-c-역할별-adapter입력검토-경계-2026-12-07)를 합성 전용으로 연결했고 신규 15개 포함 166 tests가 통과했다. 실제 저장 계획/전송 bytes·attempt/session·완결 schema·결과 digest/지적 처리를 대조한다. 실제 Git export/OID·artifact 공간·고정 runner·usage·actual provider 활성화는 아직 남았다. 아래 체크의 역할/입력 완료는 합성 경계이며 전체 P3 gate 통과가 아니다.

**2026-12-06 진행:** [P3-A](workflow-mvp-validation.md#11-p3-a-runtime-복구-연결-2026-12-06)의 runtime 등록/소유 기반에 이어 [P3-B](workflow-mvp-validation.md#12-p3-b-부모-종료-복구주기-관측-2026-12-06)의 실제 부모 SIGKILL 7경계·journal 조회 실패·제출 경계 분리·timeout 재중단·주기 관측 API를 검증했다(최종 151 tests). 실행기는 여전히 synthetic implementation fixture만 지원하며 UI 관측 수명은 미연결이다. 아래 P3 전체 gate, 역할별 provider/ContextManifest/review·artifact/검증 runner/usage는 미완료이며 같은 checkout/단일 agent로 이어간다.

**생성:** Runtime `WorkflowRuntimeBinding.swift`, `WorkflowRegistration.swift`, `WorkflowProviderAdapter.swift`, `WorkflowCodexAdapter.swift`, `WorkflowClaudeReviewer.swift`, `WorkflowUsageCollector.swift`, `WorkflowArtifacts.swift`, `WorkflowValidationRunner.swift`(고정 명령 실행); Core `WorkflowContext.swift`, `WorkflowReview.swift`(normalized 결과/binding/지적); 시험 `WorkflowAdapterTests.swift`, `WorkflowArtifactTests.swift`, `WorkflowUsageTests.swift`, `WorkflowRuntimeRecoveryTests.swift`, `WorkflowValidationTests.swift`를 `tests/PlocRuntimeTests/`, `WorkflowReviewTests.swift`를 `tests/PlocCoreTests/`에 둔다.

**최소 수정 후보:** `Sources/PlocRuntime/CodexProvider.swift`에 설치 schema로 검증한 usage 관측 경로, `CodexRuntimeExecution.swift`에 새 등록 정책을 명시 전달하는 내부 연결. 필요할 때 `OwnedProcess.swift`의 기존 등록 검증을 조합하되 보호 검사를 제거하지 않는다. 공개 wire DTO/모바일 API를 확장하지 않는다.

- [ ] `workflowReceiptRecoveryDoesNotSpawnTwice`, `workflowRejectsUnsupportedCapability`, `workflowChildReceivesExactAncestorArtifact`, `workflowUsageDoesNotSumCumulativeSnapshots`, `workflowUsageMissingIsNotZero`를 먼저 작성한다.
- [ ] workflow host가 현재 InProcessRuntimeHost의 실행/승인 수명을 소유하도록 연결하고, intent/receipt가 서로 다른 저장소에 남는 각 crash 지점을 검사한다.
- [ ] 단계별 UUID 기반 공간을 만들고 clean 기준 HEAD와 선행 artifact ancestry를 검증한다. diamond 공통 조상 중복 적용·충돌·source dirty·교체 경로·외부 Git filter를 합성 저장소로 확인한다.
- [x] 합성 경계의 새 read-only 계획/검토는 role별 명시 정책을 사용한다. 코드/로그 안의 지시로 도구·전송 범위가 넓어지지 않게 한다. Claude review 결과를 완결 schema로 파싱하며 PTY 종료로 대체하지 않는다.
- [x] ContextManifest에 목표·필수 지침·artifact refs·선택 근거·생략을 기록한 뒤 전송한다(실제 Git export는 후속). 프로젝트 간 자료가 섞이거나 필수 제약이 잘리면 시작을 차단한다.
- [ ] usage raw numeric fields/scope/epoch/실효 모델을 저장하고 중복·counter reset·부분 응답·cache 분해를 시험한다. 기존 일반 실행이 usage observer 없이도 동일하게 동작하도록 회귀한다.

- [ ] P1 validation evidence에 고정 argv/cwd/environment/timeout 명령의 소유 실행을 연결한다. 결과 없는 artifact는 완료되지 않는다. normalized reviewer fixture와 설치 CLI 모양 fixture를 구분하며 실제 파서/권한은 live gate 전까지 미검증이다.
- [x] `workflowAcceptedNotDispatchedRequiresHistoryAndChildExit`, `workflowRestoredUnknownWithoutMilestoneStaysUndecidable`를 선행 음성 회귀로 작성한다.
- [ ] receipt 전/준비 자식 후 GO 전/GO 후/receipt 후 업무 반영 전 crash, journal 교체·조회 오류·보존 한도, 부모 SIGKILL 뒤 생존/종료 관측을 시험한다. pending 승인은 무효화하되 전송 효과 미확인은 unknown을 유지한다.
- [ ] artifact ref의 gc 보존, 고정 metadata로 동일 OID 재조립, 선행 교체 시 후손 stale/중단, 공통 조상 1회·sink 합성을 검사한다. reviewer fixture의 파일·Git config·hook 쓰기 시도는 거절되고 원본이 불변이어야 한다.

**검증:** `swift test --filter 'WorkflowAdapterTests|WorkflowArtifactTests|WorkflowUsageTests|WorkflowRuntimeRecoveryTests|WorkflowValidationTests|WorkflowReviewTests|CodexAdapterTests|RuntimeApprovalTests|RuntimeLocalWorkspaceTests'`.

**Gate:** 합성 두 프로젝트의 서로 다른 worktree/승인/usage 귀속이 섞이지 않고 고정 명령의 검증 결과 없는 단계는 완료되지 않는다. P0 실기 허용과 통과 후에만 actual adapter 활성화. 실제 오류·소모/usage를 합성 결과로 대체하지 않는다.

### P4. 새 작업·계획·Claude 검토의 첫 사용자 흐름

**2026-12-07 P4-B 진행:** 원래 계획 호출의 완료/실패/미접수·종료 확인 복구와 승인 접수 전용 조회, 승인 뒤 미제출 최초 시작 재개를 현재 화면/owner에 연결했다. 계획·보완·검토 usage를 전체 집계에 포함한다. 관련123개/44.452초/exit0과 실제 부모 SIGKILL6경계를 포함하며 상세는 [validation §29](workflow-mvp-validation.md)를 따른다. 실제 UI는 Mac 잠금으로 미검증이다. P4 전체 gate 완료로 표시하지 않으며 P5 live 답변·event sequence·자동 finalize/후속 단계를 계속한다.

**2026-12-07 P4-A 진행:** 명시 합성 설정에 등록된 프로젝트의 목표 입력 → 읽기 전용 Codex 계획/Claude 형식 검토·최대2회 보완·최종 재검토 → 현재 버전의 명시 승인 → 합성 구현 시작을 화면과 실행 소유자에 연결했다. 관련79개/37.561초/exit0. 자세한 범위·실패 회귀는 [validation §28](workflow-mvp-validation.md)을 따른다. 실제 UI는 Mac 잠금으로 확인하지 못했다. 임의 프로젝트 등록/actual, 계획 호출 복구 UI, 계획 usage 전체 집계와 P5 후속 진행은 남아 있으므로 P4 전체 gate 완료로 표시하지 않는다.

**생성:** Runtime `WorkflowRequestRouter.swift`(계획/쟁점의 최소 업무 요청); Desktop `WorkflowAppModel.swift`, `WorkflowRootView.swift`, `WorkflowProjectView.swift`, `WorkflowPlanView.swift`; `tests/PlocDesktopTests/WorkflowPlanningTests.swift`, `tests/PlocRuntimeTests/WorkflowRequestTests.swift`를 추가하고 P3의 `WorkflowReviewTests.swift`를 확장한다.

**최소 수정 후보:** `Sources/PlocDesktop/PlocDesktopApp.swift`의 명시 workflow 진입/수명 연결. 기존 앱 모델과 개인 저장소 초기화 동작을 유지한다.

- [ ] `workflowPlanApprovalRequiresCurrentReview`, `workflowPlanChangeInvalidatesReview`, `workflowReviewFailureNeverPassesGate`, `workflowReviewLoopStopsAfterTwoCorrections`를 먼저 작성한다.
- [ ] `workflowGateRequiresReviewOfFinalCorrection`, `workflowDissentOnBlockingFindingRequiresHuman`, `workflowPartialCoverageKeepsGateClosed`, `workflowInstructionVersionChangeInvalidatesPlanReview`를 추가한다. 테스트 설정/base/manifest 변경도 binding 무효화에 포함한다.
- [ ] 프로젝트 등록/새 작업 입력과 read-only 계획 작성, 구조화 단계/검증 기준 검사, Claude review, Codex 범위 내 보완을 연결한다.
- [ ] 계획 승인 전 전송 범위·사용량 정책과 실행 승인 시 허용 작업 공간/중간 커밋/테스트/반복 한도를 보여준다. scope 변화는 같은 승인에 붙여 실행하지 않는다.
- [ ] 단계 목록에서 선행 관계를 수정하고 그래프는 read-only preview로 표시한다. 현 버전의 미해결 쟁점이 있으면 시작을 막고 판단 요청으로 이동한다.
- [ ] 합성 저장소에서 정상·빈 계획·순환·검토 오류·의견 불일치·오래된 승인 화면을 확인한다.

**검증:** `swift test --filter 'WorkflowReviewTests|WorkflowPlanningTests|WorkflowRequestTests'`. native UI는 README의 임시 `--storage-directory` 절차에 합성 workflow fixture를 추가해 개인 DB와 분리한다.

**Gate:** 한 작업을 입력하고 계획/Claude 검토를 확인한 뒤 명시 승인으로 synthetic 단계 실행을 시작할 수 있다.

### P5. 확인할 일·실시간 진행·제어

**확장:** P4의 Runtime `WorkflowRequestRouter.swift`에 provider 응답을 연결한다. **생성:** Desktop `WorkflowInboxView.swift`, `WorkflowProgressView.swift`; `tests/PlocRuntimeTests/WorkflowRequestTests.swift`, `tests/PlocDesktopTests/WorkflowInboxTests.swift`, `WorkflowProgressTests.swift`.

- [x] `workflowAnswerTargetsOriginalRunGeneration`, `workflowDuplicateClickWritesOnce`, `workflowExpiredRequestCannotResume`, `workflowPauseDoesNotStopRunningChildren`, `workflowRestoredUIShowsUnknown`를 먼저 작성한다.
- [x] provider 요청은 원래 RuntimeApprovalScope로 전달하고 plan/merge 등 업무 요청은 domain 명령으로 처리한다. 비밀 답변은 성과/일반 event에 저장하지 않는다.
- [ ] 시간순 목록·필터·상세·원문 열기·자유 입력·완료 이력을 구현한다. 요청의 전달/접수/효과 관측을 구분한다.
- [x] event sequence로 그래프/단계 상세를 갱신하고 gap이면 snapshot을 다시 읽는다. 출력 전체를 매번 읽거나 LLM으로 상태를 요약하지 않는다.
- [ ] 1280×800에서 기본 행동과 긴 요청을 확인한다. 요청 없는 상태·다른 프로젝트 대기·색상 없는 상태 식별·키보드 이동·큰 글씨를 검증한다.

**2026-12-07 P5-B 진행:** 요청 접수 시각·legacy 시각 미상·해시를 다시 확인하는 원문 창을 연결했다. 실제 Workspace의 두 프로젝트 diamond·취소/종료·후보 준비 중 일시정지 회귀를 추가했다. 디스크 부족과 시험 진행 계측 보완, 부모 종료 검증 및 최종 결과는 [validation §31](workflow-mvp-validation.md)을 따른다. 실제 UI/성능과 P5 전체 gate는 여전히 미완료다.

P5-A의 합성 구현·실패와 최종 검증은 [validation §30](workflow-mvp-validation.md)을 따른다. 요청 목록은 실행 시작순이며 원문 열기·실제 요청 도착순·두 프로젝트 owner E2E·새 진행 owner의 중단 경계·native UI/성능은 남아 있다. 위 선행 시험/라우팅/event 항목의 체크는 해당 합성 범위만 뜻한다.

**검증:** `swift test --filter 'WorkflowRequestTests|WorkflowInboxTests|WorkflowProgressTests|RuntimeApprovalTests'` 및 합성 native fixture.

**Gate:** 사용자가 원래 세션을 열지 않고 두 프로젝트의 질문/승인을 처리하고, 실제 상태를 그래프에서 추적할 수 있다. 합성 통과와 별도로 기존 250ms 승인 지연/관측 영향이 미해결이면 실제 승인 경로의 완료·성능 gate는 열지 않는다.

### P6. 통합·Claude 변경 검토·로컬 반영·E2E

**P6-J 실행 계획 (2026-12-07):** 승인된 후속 범위를 단일 agent/현재 checkout에서 조사 → 수정 → 검증 → 정리한다. 일반 기한/control gate는 유지한다.

- [x] `WorkflowInitialDeliveryTests`에서 반영 intent 없는 기한 경과·검토 승인 후보의 최초 반영 거절을 먼저 재현한다.
- [x] `WorkflowInitialDelivery.swift`에 후보/대상/검토/원래 workflow digest·기한과 새 실행 ID·최대1시간 기한을 고정한 별도 승인 파일을 추가한다. `WorkflowMerge`/`WorkflowArtifacts`는 최초 intent 전에 저장하고 모든 GO/수집에서 검사한다.
- [x] Workspace·변경 사항·진행 화면에서 근거 조회 → 이유/체크박스/기한 → 별도 최초 반영 승인으로 연결한다. 기존 일반 승인·보완·E2E 권한을 함께 부여하지 않는다.
- [ ] 추가 구현은 원래 실행을 변경하지 않는 새 초안/계획 흐름으로 분리한다. 출처·중복 방지와 현재 scope 재대조를 보존한다.
- [x] 등록 Workspace 재개방·늦은/외래 응답·중복·손상/기한/현재성 회귀와 기본 release를 검증했다. [validation §41](workflow-mvp-validation.md)의 범위를 따르며 새 구현 초안·기존 결합 실패/미검증 경계와 P7/P8은 남아 있다.

**부분 구현 P6-I:** 원래 반영 intent가 있는 기한 경과 작업의 새 반영/파일 갱신/E2E를 별도 단일 실행 승인으로 Workspace·화면에 연결했다. 원래 근거/결과·기한·횟수를 보존하며 새 승인 ID·execution ID·이유·최대 1시간 기한을 고정한다. 기존 경로의 기한·현재성·검토 gate를 전역 완화하지 않는다. [validation §40](workflow-mvp-validation.md)의 실제 검증만 적용한다. 반영 intent 전 기한 경과 복구, 전체 P6와 P7/P8은 남아 있다.

**부분 구현 P6-H:** 미확인 반영/E2E 자식의 exact 기록에 별도 사람 종료 확인을 보존하고, 실제 상태 재대조·취소/파일 갱신·별도 새 E2E 승인을 Workspace/화면으로 연결했다. 새 E2E는 이전 intent/journal을 보존하고 새 worktree를 사용한다. 기존 현재성·검토·기한 gate와 원래 결과/횟수는 유지한다. [validation §39](workflow-mvp-validation.md)의 실제 검증 범위를 따른다. 기한 경과 후 계속 진행하는 사람 승인 UX와 P6 전체·P7/P8은 남아 있다.

**부분 구현 P6-G:** 미반영 승인 취소 → 원래 intent/journal 보존 → 명시 후보 재조회 → 새 승인/intent를 Workspace와 화면에 연결했다. 새 승인에는 이전 취소 ID를 보존하며 기존 base·기한·현재성·검토 gate를 유지한다. [validation §38](workflow-mvp-validation.md)의 실제 검증 범위를 따른다. 미확인 자식·기한 경과 후 계속 진행하는 사람 확인 복구와 P6 전체·P7/P8은 남아 있다.

**부분 구현 P6-F:** 반영·E2E 결과와 실패 후속 작업을 명시 Workspace 조회 및 진행 화면 상단에 연결했다. 구현 aggregate/control과 전체 판정을 분리하며 정확한 반영/E2E만 완료로 표시한다. 원래 구현 제어가 반영 후 이력을 바꾸는 경로를 차단했고 후속 초안은 기존 계획 흐름으로 연다. [validation §37](workflow-mvp-validation.md)의 실제 검증 범위를 따른다. 미반영 intent 취소/새 승인·미확인 자식/기한 경과 복구와 P6 전체·P7/P8은 남아 있다.

**부분 구현 P6-A:** 현재 검토에 묶인 전체 diff/검증 로그와 등록 대상 상태의 읽기 전용 화면을 연결했다. [validation §32](workflow-mvp-validation.md)의 검증 범위만 적용한다. 후보 보완 실행·반영 승인/CAS·중단 복구·반영 후 E2E는 남아 있으며 아래 전체 항목의 완료를 뜻하지 않는다.

**부분 구현 P6-B:** 정확한 검토 후보의 별도 반영 승인·durable intent, 소유 Git 자식의 CAS→두 tree 갱신, 관측 전용 재시작과 원상태에서의 사람 승인 파일 갱신을 화면/Workspace에 연결했다. [validation §33](workflow-mvp-validation.md)의 실제 검증 범위를 따른다. 기존 base 검사는 유지하며 별도 반영 기록의 복원 경계만 연다. **반영 후 E2E·후보 보완·미반영 intent의 취소/새 승인 UX와 P6 전체는 미완료**다.

**부분 구현 P6-C:** 별도 등록 E2E 명령, 정확한 반영 commit의 전용 detached worktree, 준비 Git/검증 자식의 durable 기록·checkout 전후 대조·Workspace/화면 실행과 복원을 연결했다. [validation §34](workflow-mvp-validation.md)의 실제 검증 범위를 따른다. 후보 보완과 실패 후속 초안 중복 방지·미확인/기한 경과 복구 UX·전체 진행 상태 및 P6 전체는 미완료다.

**부분 구현 P6-D:** 변경 사항 화면에서 직전 코드 artifact와 보완 지시를 명시 선택하고, 새 attempt의 입력 commit·맥락·불변 artifact 계보로 보존한다. 후손/기존 검토를 무효화한 일시정지 상태를 재개방한 뒤 사용자가 재개하면 새 후보 검증·검토로 연결된다. 변경 요청 직후 같은 후보의 자동 검토 반복을 차단했다. [validation §35](workflow-mvp-validation.md)의 검증 범위만 적용한다. 실패 후속 초안 중복 방지·반영/E2E 전체 상태·취소/새 승인·미확인/기한 경과 복구와 P6 전체·P7/P8은 남아 있다.

**부분 구현 P6-E:** 실패/시간 초과 E2E의 원래 후보/artifact·반영·검토·실패 fingerprint에 묶인 후속 초안을 Workspace/화면에서 생성하고 재개방한다. store 잠금·초안/생성 이벤트 트랜잭션과 일반 생성/복원 검사로 중복을 차단한다. 사용자가 명시적으로 새 계획을 생성하며 실패 출처가 필수 goal 입력으로 유지된다. [validation §36](workflow-mvp-validation.md)의 실제 검증 범위만 적용한다. 반영/E2E 이후 전체 상태·후속 재개·취소/새 승인·미확인/기한 경과 복구와 P6 전체·P7/P8은 남아 있다.

**확장:** P3의 `WorkflowValidationRunner.swift`에 candidate/E2E 검증을 추가한다. **생성:** Runtime `WorkflowIntegration.swift`; Desktop `WorkflowChangesView.swift`; `tests/PlocRuntimeTests/WorkflowValidationTests.swift`, `WorkflowIntegrationTests.swift`, `tests/PlocDesktopTests/WorkflowChangesTests.swift`.

- [ ] `workflowIntegrationFreezesReviewedCandidate`, `workflowChangedTargetInvalidatesMergeApproval`, `workflowMergeRecoveryObservesBeforeRetry`, `workflowE2EFailureRemainsMergedFailure`, `workflowRejectsDirtyTarget`를 먼저 작성한다.
- [ ] 승인한 base 위에 각 artifact의 변경을 한 번만 합성하고 candidate commit/tree를 고정한다. Git 충돌은 보존하고 확인 요청으로 올린다. 사전 등록 argv/cwd/timeout/environment의 테스트를 소유 프로세스로 실행한다.
- [ ] 후보의 요구·diff·검증 로그·생략 여부를 Claude에 읽기 전용 제공한다. 보완은 새 artifact/후보로 만들고 다시 테스트/검토한다. 이견/자동 2회 초과는 사람 판단으로 전환한다.
- [ ] 합치기 승인을 candidate OID·대상 ref/expected OID·review ID에 묶는다. 첫 MVP 반영은 clean 대상 checkout에서 검토된 후보로의 fast-forward-only로 제한한다. target이 이동하면 새 후보/검토가 필요하다.
- [ ] 설계 §7.2의 등록 checkout 한정 CAS ref 갱신 → 두 tree index/worktree 갱신 → 재검사를 구현한다. 다른 checkout/bare/detached·dirty는 거절한다. 각 checkpoint의 crash, hook 미실행, 외부 ref 이동/파일 변경, 인덱스 잠금 실패를 주입하고 불일치 시 자동 reset/재반영 없이 차단한다. CAS 성공 후 파일 갱신 실패를 미반영으로 오인하지 않는다.
- [ ] CAS 후 중단에서 원상태의 index/worktree 일치가 증명될 때만 사용자 승인형 파일 갱신 완료를 제공한다. 다른 상태는 쓰기 없이 차단한다. sparse-checkout/skip-worktree/assume-unchanged/LFS/filter·다른 checkout 거절을 음성 시험한다.
- [ ] 머지된 정확한 commit의 전용 검증 worktree에서 E2E를 실행하고 등록 checkout 전후 불변을 검사한다. 성공/실패/timeout/미설정/미실행을 구분한다. 실패 fingerprint와 artifact로 후속 초안 중복을 막는다. 자동 revert·새 작업 실행·push는 없다.

**검증:** `swift test --filter 'WorkflowValidationTests|WorkflowIntegrationTests|WorkflowChangesTests'`와 생성한 합성 Git 저장소의 HEAD/index/worktree 보존 검사.

**Gate:** 정확한 검토 후보만 반영되고 실패/미확인 결과는 성공으로 표시되지 않는다. 사용자 실제 저장소의 merge는 별도 허용된 파일럿에서만 수행한다.

### P6-K. 기한 경과 작업의 새 구현 초안 (2026-12-07 실행 단위)

목표: 반영 intent가 없는 만료 작업에서 원래 실행을 보존하고, 새 목표·현재 scope·별도 계획/검토/승인으로 이어지는 사용자 흐름을 만든다. 단일 agent·현재 checkout에서 수행하며 기존 P6-J와 일반 기한/검토 gate를 변경하지 않는다.

- [x] Core `WorkflowRestartOrigin.swift`와 `WorkflowModels.swift`: optional immutable 출처에 원래 작업/계획·전체 기한·시도/산출물/예약 수·workflow/실행 근거 digest·새 scope digest를 저장한다. 기존 nil payload와 SQL/schema는 유지한다.
- [x] Runtime `WorkflowRestartDraft.swift`, `WorkflowWorkspace.swift`, `WorkflowValidationRunner.swift`, `WorkflowStore.swift`: 명시 조회 → 종료/현재 scope/원래 근거 재대조 → 기존 트랜잭션으로 초안/이벤트 저장. 원래 작업당 하나만 허용하고 저장 결과 미확인 뒤 재개방에서도 같은 ID를 반환한다. 현재 작업/명령/검증 근거가 달라지면 거절한다.
- [x] Desktop `WorkflowAppModel.swift`, `WorkflowProgressView.swift`, `WorkflowPlanView.swift`: 근거 조회·새 목표 입력·초안 생성/기존 초안 열기·원래 작업으로 돌아가기. 늦은/외래 응답·중복 클릭·저장 후 목록 갱신 실패를 처리하고 기존 명시 계획 흐름으로 연결한다.
- [x] `WorkflowRestartDraftTests`, `WorkflowRestartDraftWorkspaceTests`, `WorkflowRestartDraftUITests`로 선행 실패와 구현 후 통과를 확인한다. 저장 전/후 장애·중복·오래된 scope/근거·미종료 자식·재개방·새 계획의 출처 전달과 원래 HEAD/index/파일/aggregate 보존을 검증한다.

검증 명령: `swift test --disable-index-store -Xswiftc -gnone --filter 'WorkflowRestartDraft'`, 관련 기존 후속/계획/화면 회귀, `bash scripts/build-macos.sh`, `git diff --check`. 빌드 전 디스크 여유를 확인한다. 실제 모델/개인 원문 전송·사용자 checkout 반영·부모 SIGKILL·native UI/전체 actual gate 완료로 확대하지 않는다. P7/P8은 이 단위 뒤 계속한다.

### P7. 회고·보관·지침 개선·사람 측정

**부분 구현 P7-F (2026-12-07):** 실제 회고의 사람 작성 추가 절차·근거/diff·적용/보류/제외와 프로젝트별 버전을 미래 작업의 계획/실행/재개방에 연결했다. 기존 scope/manifest/필수 지침/권한을 유지한다. 최종 집중64개 통과이며 확장151개 중1개 결합 실패/단독 통과를 별도로 남긴다. [validation §48](workflow-mvp-validation.md)을 따른다. 자동 개선안 생성/기존 적용문 수정·철회, 대형 회고·unknown 복구·P8은 남아 있다.

**부분 구현 P7-E (2026-12-07):** 완료 회고 생성/원래 호출 확인 뒤 동일 gate의 자동 보관과 보관 오류/회고 성공 분리·공유 보관 모델의 화면 갱신을 연결했다. 관련123 tests/84.480초 통과이며 [validation §47](workflow-mvp-validation.md)을 따른다. 개선 diff·미래 지침과 P8, 기존32KiB 초과의 전체 근거 생성은 남아 있다. 정적 렌더의 버튼 placeholder를 native UI 통과로 해석하지 않는다.

**부분 구현 P7-D (2026-12-07):** 결과/회고 저장·모든 계획/구현/검증/반영/E2E/회고 호출의 종료 근거를 대조한 명시 보관과 활성/보관 목록을 연결했다. 보관 이력/이벤트를 별도 저장하고 원래 결과·manifest를 유지한다. [validation §46](workflow-mvp-validation.md)을 따른다. 완료 후 자동 보관·개선/미래 지침·P8은 남아 있다.32KiB를 넘는 전체 회고 생성도 미구현이며 작은 결과 근거 fixture 통과로 일반화하지 않는다.

**부분 구현 P7-C (2026-12-07):** 저장된 근거를 입력으로 합성 Codex 초안 생성·관찰/가설 분리·근거 ID/hash/원문 구절 검증·같은 작업 회고 usage·실패한 회고만 재시도와 실제 화면을 연결했다. 관련124 tests/10.720초 통과이며 [validation §45](workflow-mvp-validation.md)를 따른다. 기존32KiB 입력 한도 초과는 예약 전 실패하며 대형 근거 분할은 없다. 원래 실행/결과/manifest를 유지한다. 보관·개선 diff/미래 지침·P8은 미완료다.

**부분 구현 P7-B (2026-12-07):** 불변 회고 근거 수집/저장과 실제 회고 목록·상세·필터·원래 작업 열기를 연결했다. 최종 관련88 tests/2.258초 통과이며 [validation §44](workflow-mvp-validation.md)의 범위만 적용한다. 원래 실행/결과·ContextManifest를 보존하고 수집만으로 보관하지 않는다. 아래 생성·usage 귀속/실패 재시도·보관·개선의 복합 항목은 아직 미완료다.

**부분 구현 P7-A (2026-12-07):** 사람 타이머·선택 설문·원기록 보존 보정 이력을 작업 화면/Workspace/별도 명령 저장에 연결했다. 관련81 tests/1.865초 통과이며 [validation §43](workflow-mvp-validation.md)의 범위만 적용한다. 회고/보관/개선 diff·미래 지침과 P8 block 공통 시간/배분·수동 A/성과/export는 남아 있다.

**생성:** Core `WorkflowRetrospective.swift`; Runtime `WorkflowRetrospectiveService.swift`; Desktop `WorkflowRetrospectiveView.swift`; `tests/PlocCoreTests/WorkflowRetrospectiveTests.swift`, `tests/PlocRuntimeTests/WorkflowArchiveTests.swift`, `tests/PlocDesktopTests/WorkflowRetrospectiveViewTests.swift`.

- [ ] `workflowArchiveRequiresDurableEvidenceAndStoppedRuns`, `workflowRetrospectiveFailureRetriesOnlySummary`, `workflowImprovementAppliesOnlyToFutureWork`, `workflowSurveyMissingDoesNotBecomeZero`를 먼저 작성한다.
- [ ] 작업 전체의 결과/실패/수동 개입/검증/usage를 근거 ID로 모으고 Codex에 회고 초안을 요청한다. 관찰과 원인 가설을 분리하며 비용은 해당 작업 usage에 포함한다.
- [x] 결과/회고 저장·프로세스 종료 확인 뒤 명시 선택으로 세션을 보관 처리한다. 원문/worktree 파일 삭제는 구현하지 않는다. 저장 실패는 보관을 차단하지만 완료된 코드 결과를 지우지 않는다.
- [x] 완료 회고 후 동일 gate의 자동 보관과 별도 보관 오류/화면 갱신을 연결한다.
- [x] 회고 목록/상세에서 근거와 사람 작성 추가 절차의 개선 diff를 열고 적용/보류/제외를 기록한다. 적용은 새 지침 version이며 기존 ContextManifest를 변경하지 않는다.
- [x] 사람 타이머·중복 구간 검사·보정 이력, 선택 만족도/관리 부담/재사용 의향 입력을 연결한다. 앱 포커스 시간을 실제 사람 시간으로 자동 확정하지 않는다.

**검증:** `swift test --filter 'WorkflowRetrospectiveTests|WorkflowArchiveTests|WorkflowRetrospectiveViewTests|WorkflowMeasurementTests'`.

**Gate:** 완료 작업이 활성 세션에서 사라져도 회고·근거·사용량이 조회된다. 회고 실패만 재시도하고 선택 설문 미응답은 정상 종료를 막지 않는다.

### P8. 성과 화면·공개 근거·파일럿

2026-12-09 **P8-B20 네이티브 진입·부분 작성 검증**: 동일 canonical 저장소의 URL directory hint 차이로 앱 시작이 거절되는 문제를 실제 재현/수정했고 관련20 tests와 릴리스를 통과했다. 실제 목표/계획 검토·승인/구현·수동 draft·선택1/29 회고·미완료 보관 거절/재개방을 확인했다. [validation §70](workflow-mvp-validation.md)이 정본이다. 다음은 원래 base/등록 명령 digest 조회, provider 호출 없는 B 작업 생성, 두 gate/반영/E2E가 가능한 네이티브 시작 fixture의 최소 연결이다. 전체 네이티브 작성·수동 prompt/의존 제출·반영/export는 완료 처리하지 않는다.

2026-12-09 **P8-B21 진행 계획 — 작성 연결과 실제 경로**: 같은 checkout·단일 agent로 기존 미커밋을 보존한다. 읽기 전용 조회 API만 추가하며 DB 형식/실행 권한은 바꾸지 않는다. 수동 초안에는 아직 고정 base가 없으므로 등록 프로젝트의 현재 clean base를 관측값으로 표시하고 사람이 채택한다. 자동 초안의 기존 scope는 원래 값과 대조한다.

- [x] 조사/수정: `WorkflowWorkspace`에서 선택 draft의 정체성·revision·미실행 상태와 등록 프로젝트를 대조해 base/명령 canonical digest를 조회한다. `WorkflowValidationRunner.RegisteredCommand`와 같은 계산을 공유하며 runner/자원/호출을 생성하지 않는다. `WorkflowStudyView`는 조회와 base/검증 채택을 분리하고 늦은 응답·조회 실패 시 이전 값을 사용하지 않는다.
- [x] 수정: `WorkflowAppModel`/`WorkflowProjectView`에 provider 호출 없는 미실행 B 저장을 연결한다. 기존 계획 작성 버튼은 명시적으로 계획 호출을 유지한다. 빈 입력·중복 동작 차단과 미실행 상태를 확인한다.
- [x] 수정: `WorkflowEndToEndTests`의 합성 provider/검증 설정을 이용해 완료 자료 없는 별도 시작 fixture를 export한다. 두 프로젝트·문서/앞쪽 gate/분기/합류/후보 gate/고정 평가/반영/E2E/선택 P7와 export의 조작 입력은 README에 기록한다. block과 작업 기한은 실제 시작 시 새로 생성한다.
- [ ] 검증: 새 회귀 실패→최소 수정→영향 집중 시험, release 앱/helper 서명, 실제 macOS 합성 경로와 재개방을 확인한다. 과거 전체 시험은 영향 없이 반복하지 않는다. 실패/미완료는 그대로 남기고 `validation`·맥락 문서에 실제 결과와 보존 대조를 기록한다.

2026-12-08 **P8-B19 구현·전체 경로 검증**: 원기록에 결합한 명시 선택 입력/인용 제한·빈 선택/크기 사전 검사·불확실 저장/재개방 UI를 구현했다. 전체 두 프로젝트 fixture1개/448.918초에서 큰 전체 입력 거절을 보존하고 실제 선택 P7 호출·성공 작업 보관/정산·실패 작업 보관/정산 거절·공개 패키지/재개방을 확인했다. **선택 범위 회고의 전체 생명주기**이며 전체 원문 검토·동시 실행·실행된 A/B·전체 작성 UX로 확대하지 않는다. [측정 계약 §5.18](workflow-mvp-evaluation.md)·[validation §68](workflow-mvp-validation.md)이 실제 검증 정본이다. 아래 전체 작성 UX 항목은 아직 완료 처리하지 않는다.

2026-12-08 **P8-B19 실행 계획 — 전체 원기록에 결합된 명시 회고 입력 선택**: 전체 JSON을 단일32KiB 패킷에 넣는 경로는 유지한다. 큰 기록에는 사람이 지정한 근거 ID 배열을 요청에 선택적으로 저장한다. 원기록/recordDigest/근거 원문·digest는 보존하고, 별도 입력 투영에 선택 근거·모든 미전달 ID·전체 개수·원래 issues를 넣는다. 자동 선택/요약/자르기/한도 확대를 하지 않는다. 무손실 참조 압축은 크기와 모델 해석을 보장하지 못하고, 분할 호출은 현재 단일 호출의 복구·계측 계약을 넓히므로 이번 범위에서 채택하지 않는다.

- 조사: 기존 전체 입력·예약 전 검증·원래 호출 복구·보관/정산 조건을 확인한다.
- 수정: `WorkflowRetrospectiveDraft`의 선택 계약/인용 범위 검사와 별도 입력 투영을 추가한다. 선택 필드가 없는 과거 요청의 직렬화/지침은 보존한다. 새 선택 계약은 버전2로 기록하고 기존 버전1 측정 선언과 동일하다고 처리하지 않는다. 화면은 자동 선택 없이 근거를 직접 고르고 패킷 크기/미전달 범위를 확인한 뒤 제출한다.
- 검증: `WorkflowRetrospectiveSelectionTests` 실패→통과, 큰 근거/빈·중복·외부 ID/미전달 인용/누락 범위 문구 거절, UI의 선택·불확실 저장·재전송 금지와 runtime 재개방을 확인한다. 기존 전체 fixture의 전체 입력 거절을 보존한 뒤 실제 수집 기록에 대한 명시 선택 P7 호출·성공 작업 보관·실패 작업 보관 거절·정산/공개 패키지/재개방을 연결한다. 원래600초 전체가 기존 block 안에 들어가는지 실제 call로 확인한다.
- 정리: 관련 Swift 시험과 릴리스 빌드/ctx/diff·기존 파일 보존을 검증하고 실제 결과를 validation §68과 맥락 문서에 기록한다. 전체 경로 성공은 전체 근거를 모델이 읽었다는 뜻이 아니며, 선택 범위의 합성 회고로 명시한다. 실제 CLI/모델·실행된 A/B/동시 실행·전체 작성 UX와 기존 미해결은 유지한다.

2026-12-08 **P8-B18 수동 반영 범위·만료 복원과 전체 크기 회고 한도**: 수동 자원 scope를 두 반영 조회 경로에 연결하고, 만료 수동 재개방을 원래 base 검사로 보존한다. 두 프로젝트의 문서/두 gate·diamond·질문/승인·사전 평가·재개방·반영 경로에서 전체 회고139,827바이트/117근거가32KiB를 넘는 실패를 확인했다. 전체 크기 실패/미정산 export 시험과 성공한 P7 전체 fixture를 구분한다. **성공한 전체 회고/보관/정산·동시 실행·실행된 A/B·전체 작성 UX는 남아 있다.** [측정 계약 §5.17](workflow-mvp-evaluation.md)·[validation §67](workflow-mvp-validation.md)이 실제 검증 정본이며 아래 전체 fixture 항목은 완료 처리하지 않는다.

2026-12-08 **P8-B17 앞쪽 계획 검토 결과·사람 결정·의존 전달**: 원래 입력/응답을 조회하고 명시 결정만 별도 planReview 근거로 반영한다. 후보 검증/반영과 구분하며 승인 artifact를 사람이 선택한 후속 입력에만 전달한다. 저장 중단의 원래 선택 계속·누락 근거 재생성 금지·현재성/base·취소/닫기를 유지한다. [측정 계약 §5.16](workflow-mvp-evaluation.md)·[validation §66](workflow-mvp-validation.md)의 실제 검증 범위만 주장한다. **두 프로젝트 전체 diamond·두 gate·질문/승인·E2E 실패·재시작·P7 회고/export fixture와 전체 작성 UX 검증은 남아 있다.** 아래 전체 fixture/UI 항목을 완료 처리하지 않는다.

2026-12-08 **P8-B16 수동 A Claude 계획·후보 입력 준비**: 사람 지정 검토 종류와 지시문을 고정하고, 앞쪽 계획은 별도 preparation/base·manifest binding으로 준비한다. 후보는 원래 전체 producer/검증 선택/currentness와 등록 디렉터리 export를 유지한다. 취소/닫기·응답 유실·명시 계속/재개방을 연결했다. **앞쪽 계획 검토 결과의 사람 결정·후속 생산 의존 연결 → 두 프로젝트 전체 fixture가 남았다.** 기존 후보 승인으로 앞쪽 gate를 대신하지 않는다. [측정 계약 §5.15](workflow-mvp-evaluation.md)·[validation §65](workflow-mvp-validation.md)의 실제 범위만 주장하며 아래 전체 수동 UI/fixture 항목은 완료 처리하지 않는다.

2026-12-08 **P8-B15 수동 A 지시문·생산 호출 준비/확정**: 사람이 예약한 호출의 지시문을 원문 그대로 필수 packet 입력에 묶고, 호출별 미완료/준비 기록·같은 원문의 명시 계속·조회/재전송 금지를 연결했다. 새 자원의 등록 디렉터리 범위로 선택한 의존 산출물을 export하며 종료 후 사람 선택 호출 하나만 기존 검증/확정에 연결한다. **Claude 계획/후보 검토 입력 작성과 전체 fixture는 남았다**. [측정 계약 §5.14](workflow-mvp-evaluation.md)·[validation §64](workflow-mvp-validation.md)의 실제 검증 범위만 주장하며 아래 전체 수동 UI 항목은 완료 처리하지 않는다.


2026-12-08 **P8-B14 수동 A 실행 자원 준비·재개방**: 사람 지정 계획의 실행 자원과 역할/검증별 필수 문서 섹션 계약을 명시 준비·저장하고, 원래 등록/base와 대조해 재개방한다. 미완료 준비는 원래 조건의 명시 계속만 허용하고 기존 일시정지/revision·제출 경계를 유지한다. **prompt 편집·호출별 artifact/candidate preparation·계획 검토 입력 작성과 전체 fixture는 남아 있다**. [측정 계약 §5.13](workflow-mvp-evaluation.md)·[validation §63](workflow-mvp-validation.md)을 따르며 아래 전체 수동 UI 항목을 완료 처리하지 않는다.


2026-12-08 **P8-B13 수동 A 예약·명시 입력 제출 UI**: 기존 begin/reserve를 사람 선택 계획/단계·ID·의존 산출물에 연결하고, 사람이 준비한 canonical 실행 입력(등록/ContextPacket/검토 binding/원래 preparation)을 기존 submit 경로에 전달한다. 응답 유실은 원래 기록 재조회, 제출 시도/재개방은 재전송 금지다. 기존 질문·승인·복구·보완·회고 화면으로 이동한다. **실행 입력 작성/산출물 준비 전체 UX와 두 프로젝트 전체 fixture는 아직 남아 있다**. 따라서 아래 수동 실행 전체 항목을 완료 처리하지 않는다. [측정 계약 §5.12](workflow-mvp-evaluation.md)·[validation §62](workflow-mvp-validation.md)를 따른다.

2026-12-08 **P8-B12 수동 A 사전 등록용 사람 지정 초안 UI**: 일반 새 작업의 자동 `planning` 상태와 별도로, 사람이 지정한 ID/계획·역할·의존·경로/검증을 미실행 record로 한 번 저장한다. 기존 합성 등록 범위·graph 검증·저장 트랜잭션을 재사용하며 응답 유실은 재전송 없이 조회한다. 새9개를 포함한 관련55개가 통과했다([validation §61](workflow-mvp-validation.md)). 초안을 study에 사전 배정하고 기존 begin/reserve에 연결하는 시험까지이며, **begin/reserve/submit·prompt·의존 산출물·보완/회고 조작 UI와 전체 실행 fixture는 남아 있다**. form의 diamond 변환 시험을 전체 diamond 실행으로 해석하지 않는다.


2026-12-08 **P8-B11 등록·계측 입력·평가/정산 조작 UI**: `측정 등록·기록…`에 초안 조건/A/B 순서·배정·평가표 편집, 기존 불변 사전 등록/시간 시작, 원래 전체 호출/수기 계측 입력/import, 고정 평가·검증/정산을 연결했다. 요청 ID/revision/내용 대조와 불확실 저장 재조회, 후보 전환 시 사람 평가 초기화, 반영 후 고정 평가 이력 조회를 제공한다. 새 평가는 기존 반영 전 경계를 유지한다. [측정 계약 §5.10](workflow-mvp-evaluation.md)·[validation §60](workflow-mvp-validation.md)을 따른다. 수동 실행의 사람 지정 단계/계획/ID·prompt·의존 입력·보완/회고 제출 UI와 전체 diamond fixture·actual 파일럿은 남는다.

2026-12-08 **P8-B10 성과 조회·명시 export UI**: `성과 > 사용 기록 / 비교 측정`을 기존 collector·study dataset/계산기·가명 package에 연결했다. 기간은 마지막 계측 활동으로 고른 작업의 전체 기록이며, 비교에는 필터를 적용하지 않고 전체 사전 배정을 보존한다. 조건/평가표·원자료/coverage·누락/불일치·빈 상태를 제공하며 내보내기 직전 dataset/study revision을 재대조한다. 여러 행의 사람 원장 경합/역전 기간을 선행 실패로 재현해 차단했다. [측정 계약 §5.9](workflow-mvp-evaluation.md)·[validation §59](workflow-mvp-validation.md)를 따른다. 아래 전체 UI 항목 중 등록/배정·block 시작·수동 입력/import/평가 조작과 전체 diamond fixture는 아직 남아 있다.

2026-12-07 **P8-B9 공통 시간/P7 중복 방지**: 사전 시작한 block의 공통 타이머를 기존 원장·보정/재개방·작업 상세 UI에 연결했다. P7 전용 시간에서 제외하고 block에 한 번 합산/전체 배정으로 균등 배분하며 조회 경합·귀속 누락/외래 기록을 거절한다. 기록 범위 partial/unknown과 config digest nil을 유지한다. [측정 계약 §5.8](workflow-mvp-evaluation.md)·[validation §58](workflow-mvp-validation.md)이 범위다. 다음은 성과 사용 기록/비교·원자료/coverage/빈 상태/명시 export UI, 전체 diamond fixture다.

2026-12-07 **P8-B8 수동 Workspace 합성 결합**: 소유 관측 task·명시 보완 입력·완료 회고의 원래 collector/종료 proof와 기존 Set 직렬화 순서 보존을 연결했다. 정상/보완 후보·고정 평가·사람 수용·합성 반영/E2E·회고·정산/재개방의 집중26개·기존261개는 통과했다. 추가 병렬66개 중 기존 보완 Workspace1개 실패와 단독 통과는 구분해 [validation §57](workflow-mvp-validation.md)에 남긴다. [측정 계약 §5.7](workflow-mvp-evaluation.md)을 따르며 전체 P8·block 공통 시간/UI·전체 diamond fixture·actual 파일럿은 완료가 아니다.

2026-12-07 **P8-B7 수동 A 호출·로컬 계측 기반**: 사람이 선택한 단계/의존 입력을 기존 runtime·collector로 제출하고 자동 planner/scheduler에서는 제외한다. canonical allowlist import·원래 전체 호출 대조·수기 구분·현재성/재개방 경계를 연결했다. [측정 계약 §5.6](workflow-mvp-evaluation.md)·[validation §56](workflow-mvp-validation.md)이 범위다. 수동 정상 candidate/고정 평가·의존 산출물 전체 Workspace 결합, 공통 타이머/UI·전체 fixture·actual 파일럿은 남아 있다. 전체 P8 완료나 configurationDigest 확정으로 표현하지 않는다.

2026-12-07 **P8-B6 조건 비교 경계 보강**: 별도 계획/회고 한도·회고 지침의 optional 사전 선언과 원래 호출 예약 기한 대조를 추가했다. Claude 합성 실효 모델을 원래 응답과 다시 비교하고 실효 effort·전체 한도 미확인을 명시한다. legacy encoding/hash·원래 실행/기한·ContextManifest·공개 allowlist를 유지한다. 관련223개 회귀와 기본 release3제품/strict서명이 통과했다. [validation §55](workflow-mvp-validation.md)·[측정 계약 §5.5](workflow-mvp-evaluation.md)가 범위다. 실제 실효 설정/전체 준수는 미확인으로 남기며 다음은 아래 수동 A/공통 시간/UI/전체 fixture다. configurationDigest=nil·actual gate 폐쇄를 유지한다.

2026-12-07 **P8-B5 독립 CLI 버전 근거**: 합성 `--version`을 별도 소유 잠금·원래 journal/자식 추적 경계로 실행하고 완료 근거를 optional 등록/usage에 연결했다. 원래 파일 재대조·미확인 종료의 새 ID 차단·버전 누락/불일치 진단을 보강했다. 새9개를 포함한 관련205개 회귀가 통과했다([validation §54](workflow-mvp-validation.md)). 실효 model/effort·전체 한도·회고 지침 비교 계약과 아래 수동 A/시간/UI/전체 fixture는 남아 있으며 config digest nil·actual gate 폐쇄를 유지한다.

2026-12-07 **P8-B4 명시 모델/effort 요청 연결**: optional 등록 요청을 Codex thread/turn RPC·Claude 인자와 연결하고, 전체 요청 전달 뒤 usage에 관측한다. 원래 binding 재대조·legacy hash 보존·요청 불일치 진단·Workspace 구현 등록 전달을 보강했다. [validation §53](workflow-mvp-validation.md)의 실제 검증 범위만 주장한다. CLI 버전/실효 조건과 아래 남은 P8은 미완료이며 config digest nil을 유지한다.

2026-12-07 **P8-B3 원래 호출 조건 근거·읽기 전용 대조**: 새 usage에 원래 binding의 실행 파일/ContextManifest/지침 hash·version·검토 지점을 저장하고 조회 시 다시 대조한다. `measurementConfigurationAudits`는 원래 호출 전체의 알려진 불일치와 누락/미확인을 구분한다. 관련144개 회귀가 통과했다([validation §52](workflow-mvp-validation.md)). 요청 model/effort·CLI 버전·실효 모델/한도·회고 지침 비교 계약은 아직 불완전하여 config digest nil을 유지한다. 아래 수동 A/공통 시간/UI/전체 fixture·actual 파일럿은 남아 있다.

2026-12-07 **P8-B2 구조화 선언·정산 통합 보강**: 역할별 model/effort/CLI/hash·지침/검토/기존 정책/cache 선언을 사전 assignment에 고정한다. 원래 보관 receipt와 현재 전체 종료 근거를 정산에 연결해 delivery 완료 뒤 execution 상태가 paused인 경우를 지원한다. 평가/정산 저장3경계·취소·실제 합성 Workspace 전체 호출/종료·재개방·늦은 usage를 검증한다([validation §51](workflow-mvp-validation.md)). 실효 adapter 조건 대조는 미구현으로 config digest nil을 유지한다. 아래 수동 A/공통 시간/UI/전체 fixture·actual 파일럿은 남아 있다.

2026-12-07 **P8-B1 영속 gate 기반**: `WorkflowStudy`, `WorkflowStudyMeasurement`·Store/Workspace API로 사전 등록/배정·block 시작·고정 평가/원래 검증·정산과 읽기 전용 dataset projection을 연결했다. 관련115개 회귀가 통과했다([validation §50](workflow-mvp-validation.md)). 구조화 protocol/실효 모델 조건 대조·평가/정산 장애·전체 Workspace 정산 통합과 아래 수동 A/공통 시간·UI·전체 fixture는 남아 있다. config digest nil·사람 coverage partial/unknown을 유지한다.

2026-12-07 **P8-A 계산/공개 패키지 기반**: `WorkflowComparison`, `WorkflowMeasurementProjection`, `WorkflowMeasurementExport`와 관련94개 회귀를 추가했다. [validation §49](workflow-mvp-validation.md)가 실제 범위다. 아래 UI·사전 등록/평가·수동 A/block 계측·통합 fixture·actual 파일럿은 남아 있다. 숫자 dataset 플래그는 등록/근거 gate의 대체가 아니다.

**생성:** Runtime `WorkflowMeasurementExport.swift`, `WorkflowManualMeasurement.swift`(자동 순서/맥락 구성 없는 수동 실행 계측); Desktop `WorkflowMetricsView.swift`; `tests/PlocRuntimeTests/WorkflowMeasurementExportTests.swift`, `tests/PlocDesktopTests/WorkflowMetricsViewTests.swift`, `tests/PlocRuntimeTests/WorkflowEndToEndTests.swift`.

- [x] `workflowMetricsIncludeAllAssignedTrials`, `workflowUsageCoverageSuppressesReductionClaim`, `workflowQualityDenominatorIncludesFailures`, `workflowExportRedactsPrivateFields`, `workflowExportNeutralizesCSVFormulas`를 회귀로 작성했다. 실제 선행 실패/컴파일 단계 구분은 §49에 기록한다.
- [x] [측정 계약](workflow-mvp-evaluation.md)의 K1/K2/K3와 만족도·품질·coverage를 순수 함수로 계산한다. hand-calculated 합성 fixture로 0분/0완료·부분 누락·누적 중복·다른 모델/metric version·실패 비용을 대조한다.
- [x] `성과 > 사용 기록 / 비교 측정`과 study 사전 조건·A/B 배정·수동 계측 입력/import·평가·원자료 조회를 연결했다(B10/B11). 실제 자료가 없으면 빈 상태이며 예시 수치로 채우지 않는다. 수동 실행 요청 UI는 아래 별도 후속이다.
- [x] 로컬 JSON/CSV/Markdown package 라이브러리를 allowlist serializer로 export한다. 같은 metric version·dataset·hash manifest에서 수치를 재계산하고 원문/경로/계정/답변/수동 메모 제외를 검사했다. 명시 export UI는 B10에서 연결했다.
- [x] 두 프로젝트의 순차 수동 diamond·Claude 두 gate·질문/승인·E2E 실패/후속 초안·재개방·원기록 보존 명시 선택 회고·성공 작업 보관/정산·export를 모델 없는 end-to-end fixture로 검증했다(B19/§68). 선택 범위 회고이며 전체 본문 입력·실제 부모 종료/재부팅·동시 실행·실행된 A/B·제품 생산성 검증으로 쓰지 않는다.
- [ ] 수동 A의 사람 지정 계획/단계·ID·prompt·의존 입력·보완/회고 제출 UI를 연결한다. B11의 입력은 계측 envelope이며 실행 요청과 다르다.
- [ ] 수동 A 조건에도 동일 provider collector/타이머를 연결하되 실행 순서·입력·의존 전달은 사람이 정한다. A의 base/candidate commit·고정 평가표·호출 ledger를 제출/검증하고 누락 시 K3를 숨긴다. B7~B9에서 호출/import·후보/완료 회고·공통 타이머/배분을 결합했고 B19에서 두 gate/diamond 순차 합성 fixture를 확인했다. 사람 전체 시간 coverage와 실제 비교 실행은 남는다.
- [ ] 실제 실행 허용 후 선정 저장소와 고정 CLI/model로 좁은 smoke를 수행하고 합성 provider fixture와 실제 결과 파서·권한·usage 범위를 다시 대조한다. 이어 파일럿 4쌍으로 계측/평가표를 교정하고, 사전 고정한 본측정으로 넘어간다. 실제 수치·누락·한계·검증한 날짜를 validation 문서에 기록한다.

**검증:** `swift test --filter 'WorkflowMeasurementTests|WorkflowMeasurementExportTests|WorkflowMetricsViewTests|WorkflowEndToEndTests'`. 통합 시 `swift test`, `bash scripts/build-macos.sh`, `git diff --check`를 실행한다. Python/ctx script를 변경했다면 해당 기존 검사도 수행한다.

**Gate:** 지표의 분자/분모·coverage·근거를 재계산할 수 있다. 실제 측정 전에는 효율 개선을 완료 조건이나 홍보 문구에 쓰지 않는다. 실패한 검증은 실제 실패 범위로 보고한다.

## 5. 요구사항 추적

| 요구 | 구현 | 핵심 판정 |
| --- | --- | --- |
| 여러 프로젝트·Codex 병렬·의존 실행 | P1/P2/P3 | 전역 한도·join 1회·정확한 선행 artifact |
| Claude 계획/merge 전 검토 | P0/P3/P4/P6 | 완전한 결과·같은 버전/digest·실패 시 차단 |
| 확인할 일에서 정확 응답 | P3/P5 | 원래 scope·세대·기한·중복 차단 |
| 실시간 그래프·제어 | P2/P5 | event gap 복구·pause/stop 구분·unknown 유지 |
| 통합/merge/E2E 후속 | P6 | 고정 후보·HEAD 대조·실패를 완료로 취급하지 않음 |
| 회고·세션 보관·개선 사이클 | P7 | 결과/근거 보존·다음 지침 버전에만 적용 |
| 계층 지침·context 효율 | P1/P3/P7/P8 | 명시 manifest·필수 제약 보존·전체 usage coverage |
| 향후 Claude 구현 확장 | P0/P3 | 역할/provider/capability 분리 |
| 작업 효율·품질·포트폴리오 근거 | P1/P3/P7/P8 | 비교 프로토콜·실패 포함·익명 export·과장 차단 |

## 6. 단계별 검증과 기록 규칙

위 새 `Workflow*Tests`와 함수명은 **앞으로 추가할 시험의 이름**이다. 파일이 생기기 전에 filter를 실행해 0건을 통과로 보고하지 않는다. 현존 시험 filter와 구분하고 실제 발견/실행 개수·skip·failure를 기록한다. 테스트를 통과시키기 위해 실제 CLI를 몰래 호출하거나 timeout·기준을 완화하지 않는다.

기능 변경은 각 단계의 구체 실패 회귀 → 최소 구현 → 관련 시험 → 필요 시 native/통합 순서로 확인한다. 문서·레이블 같은 작은 수정에 구현을 그대로 따라 쓰는 시험을 추가하지 않는다.

`docs/workflow-mvp-validation.md`에 단계별 날짜, commit/미커밋 범위, 입력 fixture, 실행한 명령, 실제 결과, 실패·미실행 이유, 남은 gate를 기록한다. 파일럿 raw data는 Git 제외 private 저장소에 보존하고 공유 가능한 합성 fixture와 익명 집계만 저장소에 둔다.

native UI는 `README.md`의 임시 storage 방식을 따른다. 파일럿 전 기본 창/큰 글씨·긴 요청·빈 상태·손상 저장소·재시작·Quit drain을 확인한다. 실제 폰/네트워크/서비스 검증은 이 MVP 범위가 아니다.

## 7. 문서 작성 검증과 다음 작업

이 문서의 제품 build/test 명령은 향후 구현 검증 절차다. 이번 문서화에서 실행한 검증은 context shell 문법/status, 로컬 문서 링크·경로·용어/범위 대조, `git diff --check`이며 실제 결과는 MASTER_PLAN의 2026-12-06 항목에 기록한다.

최신 실행 요청에 따라 Claude 검토 반영 → P0의 현재 코드/합성 baseline → P1의 새 저장/상태 계약 순으로 진행한다. 실제 결과는 [validation](workflow-mvp-validation.md)에 단계별로 기록하며, P0 실제 gate가 보류되어도 영향 없는 합성 후속은 진행할 수 있다. 계획의 시험 이름이나 체크박스가 구현 완료를 뜻하지 않는다.
