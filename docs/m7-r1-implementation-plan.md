# M7-R1 앱 내부 공통 엔진 Implementation Plan

2026-10-25 [client·정확한 paging/status·전체 호환 archive](m7-a3-client-validation.md)를 추가했다. 숨김 단일/병렬 화면 mutation과 로컬 소유 엔진의 Quit drain을 같은 in-process/XPC 회귀로 검증했다. native는 Mac 잠금으로 미확인이고 자동 두 lane 시작의 revision 경합·대형 목록/선택 조회/성능·개인 저장소 활성화는 남으므로 G4 전체를 닫지 않는다.

2026-10-25 [고수준 명령/XPC의 실제 구현·검증](m7-a3-wire-validation.md)을 추가했다. schema 6의 operation receipt·원래 command ID/task/run 바인딩·병렬 durable intent와 재시도 시 재적용 방지를 연결했다. 일반 UI/client 연결·큰 projection paging·전체 rollback gate는 남으며 아래 전체 G4 체크박스를 닫지 않는다.

> **For agentic workers:** 구현 승인 후 `superpowers:executing-plans`를 사용해 아래 task를 순서대로 수행한다. 별도 병렬 agent 실행은 이번 요청에 포함하지 않는다. 체크박스는 구현/검증 완료를 실제 출력으로 확인한 뒤 갱신한다. 명시적 요청 없이 commit/push/PR을 만들지 않는다.

**Goal:** 인증서 없이 앱을 켜둔 상태의 모바일 연결을 위해 실행·저장·승인을 UI에서 분리하고, 같은 엔진의 후속 서비스 이전 경계를 유지한다.

**Architecture:** 앱 내부 RuntimeHost + runtime actor + 별도 SQLite journal, 후속 서비스는 인증된 XPC로 동일 계약을 사용한다. Codex stdio와 Claude PTY를 UI에서 떼어내며 서비스 crash 뒤에는 UNKNOWN/quarantine으로 복구하고 자동 실행을 하지 않는다.

**Tech Stack:** 기존 Swift 6/macOS 14+, Foundation/ServiceManagement/Security, Darwin/작은 C launcher, 시스템 SQLite/CSQLite. SwiftTerm 1.20.0은 데스크톱 표시 전용. 새 외부 라이브러리 없음.

---

작성일: 2026-10-22 KST, 방향 변경/구현: 2026-10-25. **앱 내부 우선 A1을 구현·합성 검증했다.** [현재 실제 결과](m7-a1-inprocess-validation.md)를 따른다. 기존 Task 0(G0)/Task 0.5 시험은 보존하며 G0.5 live는 서비스 경로에서 미통과/보류다. 기존 G1~G6 전체 항목을 A1 완료로 표시하지 않는다.
[G0.5 실제 실패·정리](m7-r1-g05-validation.md)를 우선하며 시험 수행과 gate 통과를 구분한다.
[G0 실제 결과](m7-r1-g0-validation.md)의 구현 범위·실패 이력·검증 수를 따른다. 아래 후속 파일·스키마·명령을 현재 구현으로 해석하지 않는다.
Claude 1차 검토 후 보완했으며 [검토·반영 판단](m7-r1-claude-review.md)에 원문 판정/한계를 기록했다.
상세 상태·데이터 계약은 [R1 설계](m7-r1-runtime-design.md), 근거는 [R0 결과](m7-r0-validation-results.md), 전체 범위는 [원격 설계](remote-access-design.md)를 따른다.
당시 문서/Claude 검토 이후의 G0 구현 요청을 반영했다. 이 계획을 근거로 서비스 설치나 실제 구독 호출을 자동 시작하지 않는다.

## 0. 현재 실행 순서 — 2026-10-25 승인

기존 G0/G0.5 결과는 보존한다. 아래 Task 0.5의 live gate는 후속 **S: 별도 서비스**에만 적용한다. A1~A3 앱 내부 구현은 인증서 없이 진행한다. 서비스 설치·실제 모델·개인 데이터 전환·commit/push는 이번 실행에 포함하지 않는다.

### A1 — 공통 명령/저장/수명 엔진 (이번 첫 단위)

**파일:** `Sources/PlocRuntimeProtocol/RuntimeContracts.swift`, `RuntimeExecutionContracts.swift`, `Sources/PlocRuntime/InProcessRuntimeHost.swift`, `RuntimeJournal.swift`, `SyntheticRuntimeExecution.swift`, `Package.swift`, `tests/PlocRuntimeTests/InProcessRuntimeTests.swift`.

- [x] 실패 시험: `startTask` 동일 ID 재시도·다른 payload 충돌, revision/epoch/storage/workspace 불일치, unsupported 승인/PTY 명령의 receipt 0개를 검사한다.
- [x] `RuntimeCommand`에 명시 scope와 start payload를 추가한다. 실행 파일/임의 argv/env는 명령에 받지 않는다. 기존 G0 호출은 계속 notReady다.
- [x] SQLite transaction에서 receipt/run/revision/event를 저장한다. root 단일 writer, schema/손상/권한/symlink/백업 제외·WAL/FULL pragma를 검사한다. 기존 원문 schema는 바꾸지 않는다.
- [x] `InProcessRuntimeHost`가 주입된 합성 실행기와 준비/GO/수거를 소유한다. dispatch intent commit 전 GO 0, 조회/재접속 spawn 0, 중단/준비 경합에서 GO 0을 검증한다.
- [x] 종료/재시작 미완료 기록을 UNKNOWN으로 표시하고 자동 재실행하지 않는다. 출력은 bounded 합성 수거 결과이며 live PTY replay 완료로 표시하지 않는다.
- [x] `swift test --no-parallel --filter InProcessRuntimeTests`에서 실패→통과를 확인한 뒤 전체 Swift/Python·release 앱 build·context/diff 검사를 실행한다. live opt-in은 해제한다.
- [x] 실제 결과/한계와 A2 다음 단위를 맥락 문서에 기록한다.

핵심 호출/단언:

```swift
let host = try InProcessRuntimeHost(syntheticDirectory: root, execution: execution)
let initial = try await host.snapshot()
let command = RuntimeCommand(kind: .startTask, storageID: initial.storageID,
    serviceEpoch: host.serviceEpoch, workspaceID: initial.workspaceID,
    expectedRevision: initial.revision, startTask: .init(goal: "synthetic"))
let receipt = try await host.execute(command)
let replay = try await host.execute(command)
#expect(receipt.commandID == replay.commandID)
#expect(try await host.events(after: 0).nextSequence > 0)
```

### A2 첫 단위 — 승인 journal/최종 writer와 iOS 합성 클라이언트 (2026-10-25)

- [x] Foundation-only full approval scope/typed wire ID·opaque approvalID·command/receipt/snapshot/event 선택 필드.
- [x] 별도 runtime schema 2의 pending/claim/choice/HMAC·receipt/revision/event transaction, 부분 전달 UNKNOWN·재시작 무효화/재전송 금지, 저장 오류 중 승인 drain.
- [x] 원본 method+params hash/질문·secret projection·동일 connection-turn·deadline·매 flush 재검사를 소유한 승인 전용 actor와 allowlist 합성 child stdin의 1회 전달 시험.
- [x] iOS 전용 디렉터리의 공통 DTO/fixture 참조·상태/SwiftUI UI 라이브러리·합성 transport와 독립 iOS SDK 컴파일. 실제 페어링/연결/앱 설치는 아님.
- [x] 후속 Codex 합성 provider에 RPC·정확한 세션 durable 저장·실제 FD/approval queue·최종 검사 통합, 만료/명시 turn interrupt·item 근거 observed·종료 전 text output journal을 연결했다. [새 실제 검증](m7-a2-codex-validation.md). 기존 앱 경로는 A3 전까지 유지한다.
- [x] Claude engine-owned PTY/live bytes/lease·sequence·연결 회수/resize/정확한 세션·cursor/UNKNOWN과 TerminalView projection을 합성 경로에 구현했다. [실제 범위/검증](m7-a2-claude-validation.md)을 따른다.
- [ ] **남은 A2/A3:** 새 terminal projection의 일반 화면 연결, Codex assistant reset/item metadata/최종 응답 projection, 출력 전체 예산/purge·legacy import/rollback·단일/병렬 UI 이전. 위 항목으로 Task 1~5 전체 gate를 닫지 않는다.

### A3 첫 단위 — 단일 작업의 숨김 합성 UI (2026-10-25)

[실제 범위/검증](m7-a3-workspace-validation.md). 일반 모드/개인 저장소는 유지하며 숨김 모드의 병렬 실행을 차단한다.

- [x] RuntimeWorkspaceEngine이 start/정확한 재개/검토/수정·경험/feedback·diff·workspace lease·종료 정리를 소유하고 AgentWorkspaceModel의 선택/초안은 UI에 둔다.
- [x] 별도 journal schema 3의 task/run binding·receipt/revision/event transaction·전체 assistant 응답을 보존한다. Codex reset/item metadata와 Claude 정확 cursor/전체 응답을 확인한다.
- [x] 단일 tasks.json 불변 import/hash manifest/같은 legacy lock·DB/marker 재조정·새 경로 호환 export/readback을 연결한다. 저장 실패/준비 대기 중 원본 변경에 GO 0을 확인한다.
- [x] 같은 작업 화면에 durable event 기반 bounded 로그/새 터미널 projection/구조화 승인 패널을 연결한다. detach/reconnect 동일 PID·승인 ID·이전 lease callback 폐기/재전송 0을 확인한다.
- [ ] G4a 전체 gate: 고수준 wire command/XPC façade의 첫 구현은 위 새 검증 문서를 따른다. 일반 UI/client·큰 projection·전체 native UI/복구는 더 검증한다.
- [ ] G4b: 병렬 manifest adapter·group/lane/integration 전체 writer/import/hash/호환 rollback과 M5 회귀를 옮긴다.
- [x] 별도 schema 5·출력 purge/tombstone/읽기 lease·64 MiB/1 GiB/16 MiB 예산과 receipt reserve를 합성 경로에 연결했다. 1/4/8 producer의 journal 승인 지연을 측정하며 전체 CLI/UI 지연과 구분한다. [출력 검증](m7-a3-output-validation.md)을 따른다. 두 UI/전체 rollback gate 전 개인 저장소를 자동 활성화하지 않는다.

### A3 후속 — 병렬 정본의 숨김 합성 전환 (2026-10-25)

- [x] `ParallelManifestStore` 주입과 별도 schema 4의 manifest/revision/event transaction, 공통 host/journal의 독립 lane 실행·이전 통합 검토 읽기를 구현했다.
- [x] 전체 legacy group/lane/현재·이전 review import/hash/정렬 lock·DB-marker 재조정, 새 경로의 호환 archive와 기존 decoder readback을 구현했다. 원문/개인 저장소를 전환하지 않았다.
- [x] 숨김 옵션의 병렬 화면을 엔진 projection에 연결했다. 정확한 worktree fixture 상대 경로/hash와 기존 명령/launcher allowlist를 유지한다.
- [x] apply 뒤 저장 오류·재시작 자동 재적용 0·불변 patch의 새 공간 복구, 실제 두 합성 PID·개별 중단/종료 수거·화면 모델의 통합/이전 검토를 검증했다.
- [ ] 고수준 wire/XPC facade 첫 구현은 [새 검증](m7-a3-wire-validation.md)을 따른다. 일반 UI/client·큰 projection·전체 rollback/개인 저장소 전환 gate는 남는다. 위 합성 범위만으로 G4b 전체를 닫지 않는다.
- 새 실패와 최종 검증은 [병렬 정본 검증](m7-a3-parallel-validation.md)을 따른다.

### A2 나머지 → A3 → R2/R3 → S

1. A2: 기존 Task 1의 출력 journal/import/예산, Task 2의 승인/세대/취소/복구, Task 3~4의 Codex/Claude headless 어댑터를 앱 내부 host에 적용한다. 실제 CLI 호출은 별도 승인 전 합성 fixture로 검증한다.
2. A3: Task 5의 단일/병렬 UI를 동일 엔진으로 옮기고 저장/실행/승인 정본을 하나로 전환한다. legacy import/rollback 검증 전 개인 저장소를 전환하지 않는다. 창 닫기는 앱 유지, 명시적 종료는 엔진 drain/종료로 분리한다.
3. R2/R3: 플랫폼·검증된 암호화 구현·기기 grant/회수·중계 운영을 확정하고 자체 모바일 전체 흐름을 구현한다. 앱 실행 중에만 연결된다. 외부 배포/요금/보안 설정은 별도 확인한다.
4. S: Task 0.5/G5의 Apple identity·실제 등록/재등록·양방향 인증/drain ACK와 서비스 부모/TCC 실기를 통과한 뒤 동일 엔진을 별도 프로세스에서 소유한다. 현재 보류된 서비스 실기를 자동 재개하지 않는다.

아래 §1~Task 8은 기존 서비스 전체 계획의 보존본이다. 현재 적용 순서는 위 A1~S가 우선하며 서비스 gate로 A1~A3를 막지 않는다.

## 1. 조사 → 수정 → 검증 → 정리 순서

1. G0에서 패키지·in-process RuntimeHost/익명 XPC·launcher의 무모델 경계를 확인한다. 이어 G0.5의 **별도 승인된 합성 등록 spike**에서 ad-hoc/BTM/launchd 환경을 확인한 뒤 대규모 이전을 시작한다.
2. G1~G3에서 저장/receipt/정체성·Codex·Claude headless 경로를 합성 실행으로 완성한다.
3. G4a 단일 → G4b 병렬로 UI를 옮기고 기존 기능 회귀와 legacy import/rollback을 검증한다. 둘 다 통과하기 전 서비스 전환을 활성화하지 않는다.
4. G0.5의 작은 등록 spike와 G5의 완성 번들 등록/해제는 각각 서비스 설치·OS 허용이 필요하므로 해당 실행 동의를 받는다. 실제 구독/잠금도 G6에서 환경 차이와 예산을 설명한 뒤 진행한다.
5. 각 gate의 실행 명령·통과 수·실패 원인·미실행을 문서에 남긴다. R0/Orca 결과를 새 구현의 PASS로 복사하지 않는다.

## 2. 파일별 책임과 변경 영향

아래 `신규` 경로는 구현 시 만들 파일이다. 현재 파일 링크가 있는 항목은 실제 코드다.

| 파일 | 변경/책임 |
|---|---|
| `Sources/PlocRuntimeProtocol/RuntimeContracts.swift` 신규 | Codable/Sendable command·receipt·snapshot·event·scope·capability DTO |
| `Sources/PlocRuntimeProtocol/RuntimeHost.swift` 신규 | execute/query/snapshot/events/terminal 계약. in-process 테스트 host와 XPC client를 동일하게 호출 |
| `Sources/PlocRuntimeProtocol/RuntimeXPC.swift` 신규 | Data 기반 @objc XPC interface, 허용 payload/버전 |
| `Sources/PlocRuntime/RuntimeStore.swift` 신규 | 별도 SQLite schema 1/transaction·receipt·출력·cursor·import manifest |
| `Sources/PlocRuntime/RuntimeCoordinator.swift` 신규 | workspace queue, 시작/재개/중단·세대·단일 소유권 |
| `Sources/PlocRuntime/ApprovalCoordinator.swift` 신규 | claim, 결정 저장/전달, scope/만료/취소 경합 |
| `Sources/PlocRuntime/RuntimeRecovery.swift` 신규 | 재기동 판별·quarantine·UNKNOWN |
| `Sources/PlocRuntime/LegacyRuntimeImporter.swift` 신규 | 원본 보존 import/marker reconciliation/호환 export |
| `Sources/PlocRuntime/RuntimeOutputJournal.swift` 신규 | byte/resize 순서·budget·coverage·cursor page·명시 purge와 backup 제외 |
| `Sources/PlocRuntime/OwnedProcess.swift` 신규 | gate launcher·PID/boot/PGID·종료 수거·lease |
| `Sources/PlocRuntime/CodexRPCConnection.swift`, `CodexAdapter.swift` 신규/이동 | 기존 transport와 정책 검사, UI 없는 실행/이벤트 |
| `Sources/PlocRuntime/ClaudePTYAdapter.swift` 신규 | headless PTY·입력 lease·response cursor·명시 종료 |
| `Sources/PlocCore/ParallelManifestStore.swift`, `Sources/PlocRuntime/RuntimeParallelManifestStore.swift` 신규 | M5 group load/save 주입 계약·DB transaction adapter. JSON/DB 이중 writer 금지 |
| `Sources/PlocRuntime/RuntimeWorkspaceOperations.swift` 신규 | 기존 M2/M3 단계/경험·M5 명령 조정, Git·저장 검증 |
| `Sources/PlocRuntimeService/main.swift`, `RuntimeXPCListener.swift` 신규 | boot/recovery 순서·서명/UID·XPC 접수·health |
| `Sources/PlocPTYLauncher/main.c` 신규 | 단일 thread child의 setsid/TTY/exec gate·FD 정리 |
| `Sources/PlocDesktop/RuntimeClient.swift` 신규 | 인증 연결·snapshot/event reconcile·receipt 조회, 자동 명령 재전송 없음 |
| `Sources/PlocDesktop/RuntimeServiceRegistration.swift` 신규 | 등록 상태/명시 register·drain·unregister |
| `Sources/PlocDesktop/RuntimeTerminalView.swift` 신규 | TerminalView byte 재생, 사용자 입력과 replay 구분 |
| [AgentWorkspaceModel](../Sources/PlocDesktop/AgentWorkspaceModel.swift), [ParallelWorkspaceModel](../Sources/PlocDesktop/ParallelWorkspaceModel.swift) | UI projection/선택·초안으로 축소. CLI/저장 직접 소유 제거 |
| [CodexSession](../Sources/PlocDesktop/CodexSession.swift), [ClaudeTerminalSession](../Sources/PlocDesktop/ClaudeTerminalSession.swift), [CodexRPCConnection](../Sources/PlocDesktop/CodexRPCConnection.swift) | 테스트를 먼저 이동한 뒤 앱 직접 실행 경로 제거 |
| [TaskWorkspaceView](../Sources/PlocDesktop/TaskWorkspaceView.swift), [ParallelWorkspaceView](../Sources/PlocDesktop/ParallelWorkspaceView.swift), [PlocDesktopApp](../Sources/PlocDesktop/PlocDesktopApp.swift), [WorkspaceGuidance](../Sources/PlocDesktop/WorkspaceGuidance.swift) | reconnect/unknown·실행 유지 종료·등록/해제 상태 표시 |
| [ProcessIdentity](../Sources/PlocCore/ProcessIdentity.swift), [AgentTaskStore](../Sources/PlocCore/AgentTaskStore.swift), [ParallelWorktrees](../Sources/PlocCore/ParallelWorktrees.swift) | 필요한 identity/lock/raw legacy 읽기 API만 추가. 기존 JSON decode/원문 SQLite 유지 |
| [Package](../Package.swift), [build](../scripts/build-macos.sh), `Resources/dev.nemory.ploc-desktop.runtime.plist` 신규 | target/testTarget·helper 번들·서명. build만으로 등록하지 않음 |
| `tests/PlocRuntimeTests/` 신규 | 무모델 서비스/저장/승인/PTY/복구 테스트 |
| `tests/fixtures/runtime/` 신규 | 허용 목록의 가짜 CLI·출력·손상 DB 입력, 합성 데이터만 |
| `scripts/validate-runtime-local.sh` 신규 | 승인된 G5/G6 실행 전용 harness. 기본은 설치/실제 CLI 없이 검사 |
| [README](../README.md), [architecture](architecture.md), [plan](plan.md), `docs/context/` | 서비스 사용/복구/실제 결과 및 남은 경계 연결 |

모듈 의존 방향: `PlocRuntimeProtocol → Foundation`; `PlocRuntime → PlocCore + PlocRuntimeProtocol + CSQLite`; `PlocRuntimeService → PlocRuntime`; `PlocDesktop → PlocCore + PlocRuntimeProtocol + SwiftTerm`.
서비스 target에 SwiftUI/AppKit/SwiftTerm을 링크하지 않는 것이 G0/G3의 검사 항목이다. 공개 IPC는 major 버전 관리가 필요하고, build/저장 형식 변화는 이 표에 한정한다.

## 3. 테스트 실행 원칙

현재 프로젝트의 검증 진입점은 `swift test`, `bash scripts/build-macos.sh`, `python3 -m unittest discover -s tests -v`다.
아래 새 test suite filter는 해당 task에서 추가한 뒤 실행한다. 코드가 없는 지금 실행해 0개 통과를 PASS로 기록하지 않는다.

```bash
# 현재 사용자 Git 설정과 fixture의 충돌을 피하는 기존 검증 방식
# 프로세스/PTY tests는 병렬 실행을 끈 순차 전체 실행을 완료 gate로 사용
 env GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all swift test --no-parallel
 env GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all bash scripts/build-macos.sh
```

기존 [CommandExecutionPolicy](../Sources/PlocCore/CommandExecutionPolicy.swift) 및 [fixture helper](../tests/PlocDesktopTests/CLIFixtureSupport.swift)의 실제 CLI 차단을 유지한다.
서비스 자식 프로세스에도 test 모드/합성 root/허용 실행 파일을 명시 전달한다. XCTest 환경 변수의 우연한 상속에 의존하지 않는다.
실제 CLI로 fallback한 테스트는 실패로 간주한다. suite마다 생성 PID/자식/FD/임시 root를 추적해 teardown에서 종료 확인한다.
과거 전체 병렬 burst timeout 이력이 있으므로 성능 수치와 timeout 원인·재실행 결과를 구분한다.

## 4. Task 0 — 로컬 실행 기반 최소 검증 (G0)

**파일:** Package, RuntimeContracts/RuntimeXPC, RuntimeService main/listener, OwnedProcess, C launcher, `tests/PlocRuntimeTests/RuntimeBootstrapTests.swift`.

- [x] 기존 상태/미커밋 변경·Package/build·CLI 정책·lock 경로를 다시 읽고 구현 전 baseline `swift test --no-parallel` 결과를 기록한다.
- [x] `RuntimeBootstrapTests`에 주입된 UID/서명 정책 거절·protocol major·oversize payload·두 번째 writer 차단과 같은 프로세스의 익명 XPC echo를 추가해 미구현 실패를 확인한다. 실제 다른 프로세스 서명 거절은 G0.5로 구분한다.
- [x] `RuntimeHost` 프로토콜의 execute/queryReceipt/snapshot/events/terminal 메서드를 in-process coordinator로 연결한다. 익명 listener endpoint는 같은 프로세스 안에서 객체로만 전달한다. 외부 프로세스에 pipe로 직렬화하지 않는다. 최소 helper에는 protocol v1 handshake/health를 준비한다.
- [x] `OwnedProcess`에 launcher readiness/GO gate를 연결한다. GO 전 marker 파일 생성 0회, 서비스 종료/timeout 때 exec 0회 테스트를 추가한다.
- [x] 같은 launcher의 stdio `/usr/bin/true` control과 PTY echo child를 실행해 두 모드의 전용 PGID·PID start time·FD 종료를 확인한다. 다중 thread Swift child에서 fork 후 Foundation 호출을 금지한다.
- [x] `swift test --filter RuntimeBootstrapTests`와 `swift build --product PlocRuntimeService`를 실행한다. `otool -L`로 서비스가 AppKit/SwiftUI/SwiftTerm을 직접 링크하지 않는지 확인한다.

2026-10-22 결과: baseline 227개, G0 집중 15개, 최종 순차 전체 242개 통과(실제 구독 2개 skip). 서비스 단독/release 앱·helper 서명 검증 통과.
미구현 단계의 최초 실패는 target 소스 부재로 인한 build 실패이며 assertion 실패와 구분한다. 부모 종료는 실제 합성 부모 helper SIGKILL로 검사했다. 정식 LaunchAgent crash 검증은 아니다.
G0에서는 `RuntimeXPCListener`가 library에 있고 helper는 임시 root의 진단 CLI만 연다. named service/등록·durable journal·기존 앱 전환은 후속이다.

**통과 조건:** 인증 실패 접수 0, 이중 writer 0, GO 이전 CLI 효과 0, 생성 child 잔존 0. 일반 LaunchAgent 설치/모델 호출 0.
**중단 조건:** ad-hoc 테스트와 출시용 서명 계약을 구분하지 못하거나 private API가 필요하면 G1로 넘어가지 않고 경계를 다시 설계한다.

### Task 0.5 — 합성 등록·서명·환경 spike (G0.5, 별도 설치 승인)

**파일:** `tests/fixtures/runtime/spike/SpikeMain.swift`, `scripts/validate-runtime-local.sh`, `tools/runtime_spike.py`의 번들/plist 생성·검증, `tests/PlocRuntimeTests/RuntimeSigningTests.swift`, RuntimeDevelopmentIdentity/RuntimeLaunchEnvironment.

- [x] 개인 데이터가 없는 임시 root·`dev.nemory.ploc-desktop.runtime-spike` label·최소 helper(`/usr/bin/true`만 실행)의 범위와 해제 방법을 사용자에게 제시하고 설치 승인을 받는다. 2026-10-22 후속 요청의 진행 승인을 적용했다.
- [x] 자기 번들의 static code로 런타임 requirement를 계산한다. build-time 상호 cdhash 삽입은 하지 않는다. 맞는 peer와 다른 cdhash/identifier의 합성 client를 구분해 거절을 검증한다. 디스크 변조 보호를 증명한 것으로 보지 않는다.
- [ ] register/status/BTM requiresApproval/handshake/unregister와 재빌드 후 상태·연결 거절을 실제로 기록한다. OS 허용은 사용자 직접 선택이며 우회하지 않는다.
- [x] 자식 환경을 기존 CLIConfiguration 허용 목록·명시 PATH로 구성한다. shell rc 실행 0, API/provider override 전달 0, git/rg/node 탐색 성공/실패를 검사한다. 환경 값 전체 dump는 공유하지 않는다. git/node=true, rg=false로 환경 준비 완료는 아니다.
- [ ] `unregister` 전 drain 순서를 확인하고 시험 후 해당 label/helper만 제거한다. 관련 등록/프로세스가 남으면 실패로 기록한다.
- [x] 실제 2회 모두 unregister `notRegistered`·label/프로세스 잔존 0을 확인하고 시험 root/번들을 제거했다. 1차 drain 내부 기록과 ACK 유실, 2차 OS 기동 실패를 별도로 기록했다.

2026-10-22: 1차의 실제 서명·UID 비교·앱 재빌드 거절은 확인했지만 drain ACK가 실패했다. 수정본의 2차 기동은 OS Launch Constraint Violation으로 차단됐다.
requiresApproval·수정 drain ACK는 미검증이다. [실제 결과](m7-r1-g05-validation.md)에 따라 **전체 G0.5 gate는 열어 둔다**.

2026-10-24 후속: Apple 발급 identity를 쓰는 등록 사전 검사·명시 rg 경로와 누락 실패·controller drain ACK 단언을 추가했다. 로컬 도구 탐색은 확인했으나 유효 identity 0개로 실제 재등록을 시작하지 않았다. [후속 결과와 사용자 준비](m7-r1-g05-validation.md)를 따른다. 인증서 발급/계정 변경은 사용자 조치가 필요하다.

같은 날 최신 요청으로 F1 controller 수거·F2 등록 응답 오류 cleanup을 고정 회귀와 함께 수정하고, 기존 spike drain 코드를 내부 주입점으로 사용하는 실제 익명 XPC 시험을 추가했다. ACK 전 listener invalidation의 부정 대조군은 connectionLost로 실패하며 정상 순서·늦은 reply·오류 조건을 검사한다. 위 실제 등록/LaunchAgent ACK 체크는 계속 미완료다. 제품 RuntimeHost/IPC나 G1 계약은 변경하지 않았다.

**통과 조건:** 이 환경에서 동일한 기존 Apple 발급 identity로 서명한 앱/helper의 등록/재등록/재빌드 거절·프로세스 간 pin·기본 도구 탐색·drain ACK·해제를 확인한다. ad-hoc 성공을 요구하거나 OS 보안 제약을 우회하지 않는다. TCC 보호 경로/실제 CLI 인증·잠금은 이 spike로 증명하지 않고 G6에 남긴다. G0.5를 통과하기 전 G1로 넘어가지 않는다.

## 5. Task 1 — 저장·receipt·출력·legacy 전환 (G1)

**파일:** RuntimeStore/OutputJournal/LegacyRuntimeImporter, `tests/PlocRuntimeTests/RuntimeStoreTests.swift`, `RuntimeImportTests.swift`, `RuntimeOutputTests.swift`.

- [ ] 새 schema 1의 tables/unique key/FK를 migration fixture로 추가한다. 같은 commandID+다른 payload·중간 저장 실패·잘못된 schema를 먼저 실패로 재현한다.
- [ ] `BEGIN IMMEDIATE` transaction 안에서 receipt·작업 revision·event sequence를 함께 변경한다. `accepted`/`dispatching`/`written`/`observed`를 분리한다.
- [ ] output raw bytes/resize와 snapshot+cursor를 구현한다. WAL/FULL/fullfsync/checkpoint_fullfsync 설정 readback·권한·symlink·손상 차단을 검증한다. 단일 writer의 제어 우선 queue와 출력 batching을 구현한다.
- [ ] 기존 JSON을 바꾸지 않는 import와 source hash manifest를 추가한다. group/lane/integration 전체 lock·경로 검증 뒤 한 번에 import한다.
- [ ] DB commit/owner marker 전후 kill point를 두고 재시작한다. 중복 import·부분 활성화 0을 확인한다. immutable original hash는 모든 경로에서 같아야 한다.
- [ ] drain/quiescent일 때만 latest-compatible JSON을 새 export root에 쓰고 legacy decoder로 재읽는다. 새 receipt를 legacy 명령으로 재생하지 않는다.
- [ ] quota/디스크 오류 주입에서 ACK 0·새 입력 0·긴급 중단 가능·coverage unknown을 확인한다. 1/4/8 producer burst 중 승인 commit p50/p95/p99·queue peak를 측정한다. 초기 p99 250ms/8MiB 목표는 실제 관측과 구분한다.
- [ ] secret/terminalInput 원문 비저장·epoch 메모리 HMAC·재기동 후 receipt 조회만 허용을 검증한다. Runtime root/DB/WAL/SHM backup 제외 설정 실패는 차단한다.
- [ ] 종료/프로세스 해소된 run의 명시 purge만 허용한다. 원문·파생 terminal transcript/event payload 삭제와 tombstone·receipt 유지·active reader 해제·WAL checkpoint 결과를 검사한다. APFS/기존 백업의 물리 삭제를 PASS로 주장하지 않는다. 기본 export/진단 raw 제외를 검사한다.
- [ ] `swift test --filter RuntimeStoreTests`, `swift test --filter RuntimeImportTests`, `swift test --filter RuntimeOutputTests`를 실행한다.

**핵심 test 입력/단언:**

```text
same-id/same-payload twice, old expectedRevision -> receipt equal, row count 1, revision +1
same-id/changed-choice    -> conflict, first receipt unchanged
fault before COMMIT      -> no event visible, effect count 0
crash after COMMIT        -> receipt survives, eventSequence never reused
UTF-8 split + ANSI + resize -> replayed bytes/resize order exactly equal
gap/corrupt page          -> coverage partial, never empty-success
legacy live PID or unreadable group -> import inactive, source hashes unchanged
marker missing + DB imported -> reconcile only, start count 0
legacy source hash changed after import -> mutation 0, legacyWriterDetected
secret input echoed by fake CLI -> sensitive output, purge removes journal + projection
epoch HMAC key lost after restart -> redacted receipt query only, resend 0
```

**통과 조건:** receipt/event/projection 원자성, import/rollback 원문 보존, bounded output이 fixture로 확인된다. 기존 원문 SQLite migration은 0개다.

## 6. Task 2 — 실행·승인 상태 기계와 복구 (G2)

**파일:** RuntimeCoordinator/ApprovalCoordinator/RuntimeRecovery/OwnedProcess, ProcessIdentity 최소 확장, `tests/PlocRuntimeTests/RuntimeCommandTests.swift`, `ApprovalCoordinatorTests.swift`, `RuntimeRecoveryTests.swift`.

- [ ] 가짜 adapter의 `writeCount`, `spawnCount`, 실제 합성 side-effect 파일을 독립 관측한다. clock/store/process observer는 주입 가능하게 만든다.
- [ ] 서비스·run·provider connection·client connection 세대와 typed wire ID를 DTO에 추가하고 §7 scope 검사부터 구현한다.
- [ ] 원본 승인 수신 → durable pending → claim → decision transaction → dispatch intent → `await adapter.writeIfCurrent(token, bytes)` → written/notDispatched/unknown receipt 순서를 구현한다. 최종 scope/FD/queue/cancel token은 같은 provider actor가 소유한다.
- [ ] `await store.commit`에서 대기 latch를 열어 두고 cancel/turn complete/connection close를 넣는다. 뒤늦은 write 0회를 확인한다.
- [ ] 동일 ID replay는 인증/읽기 권한 확인 후 과거 revision/epoch 조건보다 먼저 receipt를 반환한다. secret/terminal input은 epoch 메모리 HMAC을 사용하며 재기동 후 과거 mutation을 차단하고 redacted receipt 조회만 허용한다. PTY echo의 민감 원문 보존/삭제 한계를 안내한다.
- [ ] command receipt 조회와 mutation을 분리하고 unknown 상태에서 재전송하지 않는다. 재시작은 query/reconcile만 수행한다.
- [ ] legacy PID/startTime·boot 변경·EPERM·leader 소멸/잔존 group·확인 불가 프로세스에 quarantine을 적용한다. PGID만 저장된 기록으로 kill하지 않는다.
- [ ] stop을 승인 무효화→정확한 interrupt→소유 그룹 확인→종료 기록 순서로 구현한다. 저장 불가 중 emergency stop을 별도 시험한다.
- [ ] `swift test --filter RuntimeCommandTests`, `swift test --filter ApprovalCoordinatorTests`, `swift test --filter RuntimeRecoveryTests`를 실행한다.

아래 항목은 R0 합성 PASS를 옮겨 적는 것이 아니라 새 SQLite+adapter 경계에서 재현할 시험이다.

| case | 단언 |
|---|---|
| 같은 승인에 12개 동시 동일 선택 | decision 1·write 1·side effect 1 |
| 거절 후 허용/서로 다른 payload의 동일 commandID | conflict, 추가 write 0 |
| run/epoch/thread/turn/connection/hash/typedID 불일치 | reject, write 0 |
| 빈 답·알 수 없는 method·만료·invalid revision | reject, write 0 |
| decision 저장 전 실패 | write 0, pending 복구 가능 여부 명시 |
| decision 저장 중 cancel, commit 뒤 generation 변경 | write 0, durable 결정은 보존 |
| dispatching commit 뒤 adapter 진입 전 연결 교체/같은 wire ID | write 0, notDispatched; 기존 결정 보존 |
| 부분 write 뒤 cancel/close | unknown, 잔여 byte flush/재전송 0 |
| dispatch intent 뒤 crash | UNKNOWN, restart write/spawn 0 |
| GO 전 timeout + 미exec/종료 확인 | failed(notStarted), effect 0; GO 경계 불명은 unknown |
| EOF/SIGHUP 무시하는 분리 child + 서비스 crash | quarantine, 자동 kill/spawn 0 |
| write 뒤 receipt 응답 유실 | query로 원래 receipt, 추가 write 0 |
| 이전 incarnation의 exit event | 새 run state 불변 |
| stop과 complete 동시 | 하나의 terminal outcome, cancelRequested 근거 보존 |
| 프로세스 관측 실패 | workspace mutation 0, 자동 kill 0 |

**통과 조건:** 승인/취소 경합과 모든 failpoint에서 중복 effect가 없고, effect가 미확인인 경우 UNKNOWN이 보존된다. 이 결과로 실제 CLI exactly-once를 주장하지 않는다.

## 7. Task 3 — Codex headless adapter 이전 (G3a)

**파일:** 기존 CodexSession/RPCConnection → PlocRuntime의 CodexAdapter/RPCConnection, `tests/PlocRuntimeTests/CodexAdapterTests.swift`; 기존 CodexSessionTests/CLIExecutionBoundaryTests.

- [ ] 기존 transport의 frame·쓰기 budget·timeout·thread 필터·구독·read-only/MCP 설정 검증을 먼저 test 목록으로 고정한다.
- [ ] 기존 fixture를 새 adapter protocol 테스트에 연결해 기존 동작과 차이가 나면 RED로 기록한다.
- [ ] `@Published`/MainActor/UI closure를 Sendable event로 바꾸고 stdio·connection/turn/token·flush queue를 하나의 provider actor에 옮긴다. RPCConnection은 그 actor에 격리된 내부 구현으로 두어 검사 뒤 또 actor hop을 만들지 않는다. `[String: Any]`는 adapter 내부에서만 해석한다.
- [ ] thread/start/resume 응답의 정확한 ID를 durable 저장한 다음 turn/start를 보낸다. 진행 중인 기존 turn에는 새 turn을 보내지 않는다.
- [ ] approve/interrupt를 G2 coordinator 경유로만 허용한다. 원본 numeric ID를 UI 응답 routing key로 쓰지 않는다.
- [ ] partial write/burst·8 MiB frame 초과·request timeout·process exit·잘못된 session·정책 downgrade fixture를 실행한다.
- [ ] `swift test --filter CodexAdapterTests`와 기존 CLI 경계 tests를 실행한다. fake CLI manifest/자식 PID를 확인한다.

**통과 조건:** 기존 구독/읽기 전용 안전 경계 유지, UI 0개 상태에서 합성 시작/정확한 재개/승인/중단 가능. 실제 Codex 호출 0.

## 8. Task 4 — Claude headless PTY와 화면 재접속 (G3b)

**파일:** ClaudePTYAdapter/OwnedProcess/C launcher/RuntimeTerminalView, `tests/PlocRuntimeTests/ClaudePTYTests.swift`, `tests/PlocDesktopTests/RuntimeTerminalTests.swift`.

- [x] fake PTY 프로그램에 alternate screen·UTF-8 split·resize·장치 질의·지연 입력·ignore SIGINT·child 잔존 모드를 만든다. 개인 Claude 기록은 fixture로 쓰지 않는다.
- [x] launcher GO 전 exec 금지와 PTY master 엔진 소유를 합성 경로에 연결했다. auth status·정확한 session UUID·ReviewSandbox·ClaudeResponseReader cursor를 기존과 동일하게 사용한다. 서비스 등록 실기는 아니다.
- [ ] 앱은 `LocalProcessTerminalView` 대신 `TerminalView`를 사용한다. 사용자 키/resize·live 장치 응답·replay 출력 callback을 구분한다.
- [x] 입력 lease 단독 소유·connection change 무효화·input sequence 중복 차단·UNKNOWN 재전송 금지를 구현한다. rehandshake/disconnect·attach 저장 손상 경합을 포함한다.
- [ ] UI 파괴→재생성 후 출력/resize 재생, replay DSR 응답 0·OSC clipboard 0·자동 링크 열기 0을 검증한다. client 0개의 DSR/DA 질의 fixture에서 지원/대기 상태를 구분한다. 응답이 필요한 CLI를 무인 headless 통과로 표시하지 않는다.
- [x] stop 단계별 신호/identity 재검사·waitpid 수거·부모 그룹 신호 0·남은 child의 UNKNOWN 처리를 합성 검증했다.
- [x] projection의 byte gap은 conflict/입력 차단으로 처리한다. 입력권을 자동 복원하지 않는다. 일반 화면의 안내/원문 범위 연결은 A3에 남아 있다.
- [x] `swift test --no-parallel --filter ClaudePTYTests`, `RuntimeTerminalTests`, `RuntimeConnectionLeaseTests`와 전체 회귀를 실행한다. [실제 결과/실패 이력](m7-a2-claude-validation.md)을 따른다.

**통과 조건:** 서비스만으로 PTY 실행, UI detach가 자식을 종료하지 않음, 전체 journal 재생 일치, 재생으로 write 0.
**명시 한계:** 지연 raw 키와 승인 대상의 의미 일치는 증명할 수 없다. `structuredApproval=false`를 유지하며 R3 모바일 안전성으로 승격하지 않는다.

## 9. Task 5 — 단일·병렬 앱 전환과 회귀 (G4a → G4b)

**파일:** RuntimeClient/RuntimeWorkspaceOperations, AgentWorkspaceModel/ParallelWorkspaceModel, TaskWorkspaceView/ParallelWorkspaceView/WorkspaceGuidance/PlocDesktopApp, `tests/PlocDesktopTests/RuntimeClientTests.swift`, 기존 workspace/handoff/experience/parallel/navigation tests.

- [ ] **G4a:** 기존 model에서 UI 상태와 실행 mutation 메서드를 나누고 같은 테스트를 RuntimeHost 기반 in-process/XPC client façade 두 구현에 적용한다. 입력 초안/선택 상태는 MainActor에 남긴다.
- [ ] 단일 start/resume/review/fix/stop, diff 수집, experience 확인/제외/feedback를 service command로 옮긴다. 저장 실패 시 단계 전환 차단을 보존한다.
- [ ] **G4b:** `ParallelManifestStore`를 주입해 service 모드의 group stage/revision/event를 DB transaction에 저장한다. 기존 JSON adapter는 legacy/export에만 사용한다. 적용 intent 뒤/`git apply` 뒤 crash는 자동 재적용 0, 불변 patch로 새 공간 복구를 검증한다.
- [ ] parallel create/confirm/integrate/continue/rebuild/review·이전 통합 읽기를 서비스에 연결한다. lane store를 앱이 별도로 열어 쓰지 못하게 한다.
- [ ] G4a/G4b는 숨김 전환 플래그 뒤에서 각각 검증하고 둘 다 통과해야 일반 전환을 켠다. 앱 재접속은 같은 run을 snapshot+event로 표시하고 provider process count가 변하지 않아야 한다. XPC timeout 시 새 commandID로 자동 재시도하지 않는다.
- [ ] 앱 Quit은 detach만 하게 하고 연결 단절·기록 오류·UNKNOWN·quarantine·서비스 꺼짐의 다음 행동을 구분한다.
- [ ] 과거 응답/당시 diff·PID 차단/재확인·경험 출처 왕복·검토후 코드 변경 차단 등 M6-A/U1/U2를 재검증한다.
- [ ] legacy 모드와 service 모드의 같은 storage 동시 writer를 차단한다. test fixture의 임시 storage를 일반 서비스 root로 연결하지 않는다.
- [ ] `swift test --no-parallel` 전체와 release build를 실행하고 합성 임시 root에서 앱 닫기/재열기·터미널·single/parallel 화면을 확인한다.

**통과 조건:** 기존 정상/실패 회귀가 유지되고 앱 종료 중 fake CLI 계속 실행·재접속 spawn 0. 불완전한 single-only 상태에서는 사용자 전환을 활성화하지 않는다.
**rollback gate:** 실행/통합 0 → 최신 legacy export 재읽기 → 원본 보존 확인. 실패 시 service mode 유지, 자동 downgrade 금지.

## 10. Task 6 — 등록/해제·번들 검증 (G5, 별도 실행 승인)

**파일:** RuntimeServiceRegistration, launch agent plist, Package/build, validate-runtime-local.sh, `tests/PlocDesktopTests/RuntimeRegistrationTests.swift`.

- [ ] OS service 상태 API를 주입한 테스트에서 notRegistered/requiresApproval/enabled/notFound·실패 결과를 먼저 확인한다.
- [ ] helper/launcher를 번들에 복사하고 helper부터 서명한다. 앱 최종 서명 후 각각 `codesign --verify --strict`와 plist 검사에 통과시킨다. build script는 register를 호출하지 않는다.
- [ ] 실제 등록 전 사용자에게 현재 `.app` 위치·정확한 label·백그라운드 실행 영향·해제 절차를 보여 주고 승인받는다. 서비스 설치는 문서 요청의 승인 범위가 아니다.
- [ ] 등록 상태→상호 인증→health ready를 각각 확인한다. requiresApproval에서 OS 허용은 사용자가 한다. 전역 우회/관리자 권한으로 대신 허용하지 않는다.
- [ ] 합성 child를 시작한 뒤 앱 종료/재실행·서비스 재시작·중복 앱 연결을 시험한다. 설치된 다른 개인 실행은 조작하지 않는다.
- [ ] drain 중 새 명령 거절·child 잔존 시 해제 보류·정상 flush 후 unregister·상태 재확인을 검증한다. test 데이터는 자동 삭제하지 않는다.
- [ ] 앱 이동/구버전 protocol·새 helper 교체 실패에 health/복구 안내가 나오고 자동 실행이 없음을 확인한다.

예정 검증 명령(등록/해제는 앱의 명시 UI 경유):

```bash
plutil -lint Resources/dev.nemory.ploc-desktop.runtime.plist
codesign --verify --strict .build/PlocDesktop.app/Contents/MacOS/PlocPTYLauncher
codesign --verify --strict .build/PlocDesktop.app/Contents/MacOS/PlocRuntimeService
codesign --verify --strict .build/PlocDesktop.app
launchctl print "gui/$(id -u)/dev.nemory.ploc-desktop.runtime"
```

**통과 조건:** 실제 사용자 LaunchAgent·서명/연결·앱 독립성과 제거가 확인된다. ad-hoc 성공과 Developer ID 배포 성공을 분리한다.

## 11. Task 7 — 변경된 환경만 실기 확인 (G6, 별도 구독/잠금 승인)

**파일:** validate-runtime-local.sh, README/architecture, R1 설계·계획·결과 기록, context 문서.

- [ ] G0~G5 결과를 먼저 대조하고 실제 원본 CLI로만 확인 가능한 차이를 목록으로 제시한다: 서비스 부모/환경·TCC·Keychain·잠금·auth 갱신·MCP/hooks.
- [ ] 실제 사용 예산은 제공자별 최대 4입력 턴을 제안한다: 잠금 전 1, 잠금 후 cold start 1, 승인 시험 1, 정확한 재개 1. 실제 승인 발생에 추가 턴이 필요하면 멈추고 남은 예산을 확인한다. 인증 preflight/receipt 조회는 모델 턴과 분리한다.
- [ ] 실행마다 CLI 경로·버전·hash·service/서명·권한 조건을 보호된 로컬 manifest에 기록한다. 전역 업데이트 설정/로그인을 바꾸지 않는다.
- [ ] 코드/합성으로 해결되지 않는 서비스 환경 차이만 사용자에게 알리고 Mac 잠금을 요청한다. 휴대폰 조작은 R1의 로컬 서비스 인수에 요구하지 않는다.
- [ ] 앱 종료 중 두 원본 CLI 실행 유지·정확한 ID 재접속/재개·Codex 현재 세대 승인·Claude 수동 PTY·사용자 Mac 확인 필요 상태를 검증한다. 파일 변경은 합성 root 안에서만 일으킨다.
- [ ] 잠금 중 승인에는 기존 인증 정책으로 허용한 **동일 앱 바이너리의 실제 사람 입력 경로**가 필요하다. 두 번째 임시 client를 allowlist에 추가하거나 외부 포트를 열지 않는다. R1만으로 그 경로가 없으면 잠금 중 승인 실기는 NOT_EXERCISED로 남기고 R2/R3 경로 준비 후 진행한다. 잠금 전 입력을 지연 전송하거나 자동 승인하지 않는다.
- [ ] no-client 상태의 원본 Claude 장치 질의 의존성도 확인한다. 대기/오동작이면 terminalClientRequired로 기록하고 무인 headless gate를 열지 않는다.
- [ ] 고의 계정 만료/Keychain 추출/TCC reset·강제 logout/재부팅은 하지 않는다. 자연 발생하지 않은 조건은 미검증으로 남긴다.
- [ ] 사용량·실제 턴·정상 종료·잔존 process·등록 해제 여부를 확인하고 실행별 PASS/FAIL/BLOCKED/NOT_EXERCISED/UNKNOWN을 기록한다.

**통과 조건:** 앱 종료 독립성과 새 서비스 환경의 원본 CLI 동작을 실제 근거로 확인한다. 잠금 중 수동 입력 경로가 미완성이면 R1 구현 자체와 잠금 승인 인수의 미완료를 구분한다. R2/R3 제품 원격 승인 완료로 표현하지 않는다.

## 12. 마지막 검증과 완료 보고

- [ ] 관련 Swift tests 및 전체 순차 tests·release build/서명 결과를 기록한다. Python tool에 변경이 없으면 재실행 생략 이유를 남기고, 변경했다면 `python3 -m unittest discover -s tests -v`를 실행한다.
- [ ] `bash -n scripts/ctx.sh`, `bash scripts/ctx.sh status`, `git diff --check`와 로컬 링크/코드 fence 검사를 실행한다.
- [ ] 테스트가 남긴 CLI/launcher/서비스 process·sleep assertion·임시 등록을 추적해 정리 여부를 기록한다. 개인 기록/원본 JSON을 삭제하지 않는다.
- [ ] MASTER_PLAN은 현재 상태/다음 작업, decisions는 확정된 선택, backlog는 환경/배포/모바일의 남은 한계만 갱신한다.
- [ ] 변경 요약 → 파일 → 실제 검증 → 주의점 순서로 보고한다. 문서 계획 체크를 구현 완료로 바꾸지 않는다.

## 13. 자체 검토 범위

요구사항 대응: in-process 기반 G0, 조기 등록/서명·환경 G0.5, 완성 번들 G5, durable 저장/import G1, 세대·승인·UNKNOWN·취소 G2, Codex/PTY 소유권 G3, MainActor/UI·병렬 전환 G4, 부모/잠금 차이 G6.
서비스 crash 뒤 독립 broker 도입·모바일/relay·암호화/기기키·배포는 R1에 끌어오지 않았다. 크기/timeout 기본값은 합성 검증으로 조정 가능하되 실패를 성공으로 표시하는 변경은 허용하지 않는다.
