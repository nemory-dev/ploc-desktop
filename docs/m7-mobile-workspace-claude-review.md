# Mac–Android 연결 작업 계획 — Claude 검토

2026-10-29. 사용자가 요청한 독립 검토다. Cross Review Bridge 요청 `18f37bef-783d-47a8-9502-3a5c4be14f92`를 실제 Claude CLI(`claude-opus-5-5`)로 읽기 도구만 허용해 검토했다. 기존 Claude 구독 로그인을 사용했으며 Bash/Edit/Write·MCP·hooks·세션 영속화를 끄고 제품 실행/기기 시험을 하지 않았다. CLI exit0·52 turns·316989ms. 아래는 최초 검토 원문이며 보완/재검토 상태는 문서 아래의 기록을 따른다.

# 판정: **READY_WITH_FIXES**

새 local workspace, 엔진 하나, 기기 인증과 workspace 권한 분리라는 방향은 현재 Swift 엔진 구조와 맞습니다. 다만 아래 P1 4건은 지금 계획대로 구현하면 Android 질문 응답·전체 상태 조회·pending 복구가 실제로 깨지거나, 병렬 작업자끼리 같은 파일을 동시에 수정하게 됩니다. 구현 전에 계획 문서를 고쳐야 합니다. 검토 자료 안에서 검토 방향을 바꾸려는 지시(prompt injection)는 발견하지 못했습니다. 계획 4행의 "subagent 금지"는 직전 단계의 기록으로 봤습니다.

---

## P1 — 구현 시작 전 계획 수정 필요

### P1-1. 질문 응답(answers)의 receipt hash를 Android가 대조할 수 없음
- **근거**
  - `Sources/PlocRuntime/InProcessRuntimeHost.swift:195-199`: answers가 있는 명령의 `payloadHash`는 서비스 epoch마다 메모리에서만 쓰는 키로 만든 HMAC(`keyedDigest`)입니다.
  - Android는 `RuntimeCodec.kt:33-45`에서 일반 SHA-256을 계산하고, `RuntimeClient.kt:73,163`에서 두 값이 같아야 receipt를 인정합니다.
  - `mobile/` 아래에는 keyed digest를 처리하는 코드가 없습니다. `SyntheticPairingExecution`도 질문을 만들지 않아서 지금까지 한 번도 드러나지 않은 결함입니다.
- **영향**
  - 계획 §7/§8/Task0의 "Kotlin decode/command hash 일치"와 `PendingCommandRecord.payloadHash` 대조는 `item/tool/requestUserInput` 응답에서 항상 실패합니다(protocol 오류).
  - Mac이 재시작해 epoch가 바뀐 뒤에도 같은 문제가 생깁니다.
- **수정**
  - Receipt에 `payloadHashScheme`(`sha256` | `epochKeyed`)를 추가합니다.
  - keyed 방식이면 Android는 hash 대신 `commandID + runID + kind`(필요하면 receipt에 `approvalID` 추가)로 대조합니다. pending record에도 hash 대신 scheme을 저장합니다.
  - 또는 이번 단위의 원격 범위에서 `requestUserInput`을 빼고 "Mac에서 확인"으로 보냅니다.
  - 어느 쪽이든 answers가 들어간 fixture와 epoch 변경 시험을 Task0에 추가합니다.

### P1-2. `RuntimeRunSnapshot.goal`에는 사용자 목표가 아니라 전체 prompt가 들어감
- **근거**
  - `RuntimeWorkspaceEngine.swift:153-155`에서 prompt는 goal에 경험 packet(최대 3개)과 `ExperienceLearning.responseInstruction`을 붙여 만듭니다.
  - `InProcessRuntimeHost.swift:179`가 `RuntimeRunSnapshot(goal: prompt)`로 저장합니다.
  - Android `RuntimeCodec.kt:21`은 모든 run의 goal이 4096B 이하여야 frame decode를 허용합니다.
- **영향**
  - 사용자 목표가 4KiB 이하여도 run 하나가 상한을 넘으면 **frame 전체 decode가 실패**해 조회가 불가능합니다.
  - 다른 task에서 나온 경험 packet이 모바일에 노출됩니다.
  - 계획 §7 "goal 4KiB" 제한이 엉뚱한 값에 걸립니다.
- **수정**
  - Mobile DTO의 goal은 `AgentTask.goal`(원래 사용자 입력)에서만 가져오고, `RuntimeRunSnapshot.goal`은 projection하지 않는다고 명시합니다.
  - 4KiB 제한은 사용자 goal에 적용합니다.
  - 이 모드에서 경험 재사용을 켤지 결정합니다.
  - 긴 packet이 붙은 fixture를 Task6에 추가합니다.

### P1-3. 인증 뒤 오류 envelope에 "접수 여부" 의미가 없어 pending이 영구 차단됨
- **근거**
  - `InProcessRuntimeHost.swift:314-331`: `claimApproval`이 commit된 뒤 `settleApproval` mutate가 실패하면 host는 오류를 throw합니다. 즉 "오류 = 미접수"가 아닙니다.
  - 반대로 `staleRevision`(314행), `accessChanged`는 접수 전에 확정적으로 거절된 경우입니다.
  - 계획 §8(223행)은 receipt가 `written/observed/notDispatched`일 때만 pending을 지우고 notFound로는 지우지 않습니다.
- **영향**
  - Mac 쪽 활동으로 흔하게 생기는 staleRevision 하나만으로도 Android 제어가 "Mac에서 수동 폐기"할 때까지 막힙니다.
  - 반대로 오류를 받았다고 무조건 지우면 접수된 명령을 미실행으로 오판합니다.
- **수정**
  - typed error envelope에 `commandID`와 `acceptance: rejectedBeforeCommit | uncertain`를 넣습니다.
  - `rejectedBeforeCommit`은 `admission.commit`/journal accept **이전** 코드 경로에서만 설정합니다.
  - Android는 인증된 200 응답이고, commandID가 일치하고, `rejectedBeforeCommit`일 때만 pending을 지우고 재조회합니다.
  - Task5/6/7 시험표에 이 조건을 추가합니다.

### P1-4. 병렬 구현용 소유권·계약 고정이 계획에 없음
- **근거**
  - 계획 4행과 §10은 순차 진행을 전제로 쓰였습니다.
  - Task 간 파일이 겹칩니다:
    - `InProcessRuntimeHost.swift`: Task1, Task5
    - `WorkspacePairingBridge.swift`: Task4, 5, 6
    - `TLSServer.swift`: Task4, 6
    - `AgentWorkspaceModel.swift`, `PlocDesktopApp.swift`, coordinator: Task3, 8
  - `mobile/mac-pairing`은 엔진 소스를 **symlink로 공유**합니다(`mobile/mac-pairing/README.md:15`, `mobile/mac-pairing/Package.swift`). 페어링 작업자의 빌드가 런타임 작업자가 수정 중인 `PlocRuntime`을 그대로 컴파일하게 됩니다.
  - 같은 `.build`를 쓰면 SwiftPM lock 경합이 생깁니다.
- **수정**: 아래 "병렬 분할안"을 계획 §10에 반영합니다. 소유 파일표, 계약 고정 단계(Phase 0), agent별 `--scratch-path`, 통합 순서를 추가하고 4행을 갱신합니다.

---

## P2 — 계약에서 빠진 조건 (Task0에서 확정 필요)

1. **Facade에 admission 전달 경로가 없음**
   - `RuntimeOperationsHost.swift:8`의 `host`는 internal이라 `PairingCore` 모듈에서 접근할 수 없습니다.
   - 현재 `execute`(35-42행)는 workspaceMutation이 없으면 host로 그대로 넘깁니다.
   - Task5는 `InProcessRuntimeHost`만 수정 대상으로 적어 두었습니다.
   - **수정**: `RuntimeOperationsHost.execute(_:admission:)` public API를 추가합니다. remote allowlist(answerApproval, interruptRun만 허용, mutation/parallel/purge/terminal 거절)를 facade와 bridge 양쪽에서 검사하고, `inFlightCommands`/archive 정지 회계를 유지합니다. Task5 파일 목록에 추가합니다.

2. **WorkspaceLease의 lock 디렉터리를 공유한다는 보장이 없음**
   - lock key는 canonical 경로의 SHA256이고, lock 디렉터리가 같아야만 서로 막습니다(`AgentTaskStore.swift:52-57`).
   - legacy 기본값은 `$TMPDIR/PlocDesktopWorkspaceLocks`입니다(`AgentWorkspaceModel.swift:352`, `ParallelWorkspaceModel.swift:104`).
   - 계획 §4의 `runtime/` lock은 저장소 writer lock(`InProcessRuntimeHost.swift:40-46`)이라 다른 것입니다.
   - 병렬 lane은 worktree 경로를 lease하므로 원본 root와 key가 다릅니다. 원본 root는 create/integrate 때만 잠깁니다(`ParallelWorktrees.swift:138,414`).
   - **수정**: coordinator, legacy, parallel 모델에 같은 lock URL을 주입한다고 명시합니다. Task3의 "parallel 동시 쓰기 차단" 수용 조건을 실제 lease 범위에 맞게 고칩니다.

3. **SSH agent 전달 정책이 서로 다름**
   - legacy는 `SSH_AUTH_SOCK`을 전달합니다(`CLIConfiguration.swift:7`, `AgentWorkspaceModel.swift:522-524`).
   - runtime 쪽은 제거합니다(`RuntimeLaunchEnvironment.swift:22`).
   - 계획 §5의 "기존 단일 작업과 동일"은 어느 쪽인지 정해지지 않습니다.
   - **권고**: runtime처럼 제거하고 시험으로 고정합니다.
   - 추가로, Codex 설치본이 `#!/usr/bin/env node` 형태의 shim이면 manifest의 dev/inode는 shim만 확인하고 node는 검증하지 않습니다. node 경로는 `toolPaths`로 명시 주입하고, interpreter 정체성은 검증 범위 밖이라고 적어야 합니다.

4. **C launcher registered 모드의 세부 계약**
   - `spawn.c:53`의 `POSIX_SPAWN_CLOEXEC_DEFAULT` 때문에 FD5도 `adddup2`로 명시해야 자식에게 전달됩니다.
   - manifest 전체(4096B 이하)를 spawn 전에 쓰고 write 끝을 닫아야 합니다.
   - launcher는 registered 모드에서 `PLOC_TEST_*` 환경변수를 전혀 참조하지 않아야 합니다. `main.c:31-50`의 경로와 완전히 분리합니다.
   - argv[4]/argv[5]가 manifest의 문자열과 byte 단위로 같은지 확인합니다.
   - READY 전에 FD5에 CLOEXEC를 설정하거나 닫습니다.
   - macOS에는 `fexecve`가 없어 검사와 exec 사이 경로 TOCTOU가 남습니다. 같은 UID 범위의 잔여 위험으로 명시합니다.
   - `PLOC_REGISTRATION_FD`는 헤더에 정의하고 owner가 고정합니다.

5. **기기 회수 순서**
   - `PairingAuthority.revoke`(109-113행)는 파일을 먼저 저장한 뒤 메모리를 갱신합니다. 이미 `submit`을 통과한 요청은 router로 계속 진행됩니다.
   - **수정**: 기기 회수 경로에서도 해당 deviceID의 gate를 먼저 무효화합니다. gate는 "authority에 등록된 기기이면서 ACL 세대가 일치할 때"만 통과시킵니다.
   - gate lock은 root 최소 macOS14 때문에 `Synchronization.Mutex`(macOS15+) 대신 `NSLock`/`OSAllocatedUnfairLock`을 씁니다.

6. **검증 명령과 패키지 구성 오류**
   - `swift test --filter PairingPrincipalTests`를 root에서 실행하면 0개 시험이 돕니다. 시험 파일은 `mobile/mac-pairing/Tests`에 있고 root `Package.swift:25-29`에는 해당 target이 없습니다.
   - **수정**: `--package-path mobile/mac-pairing`을 쓰거나 root 시험 target을 명시합니다.
   - root target의 path를 중첩 패키지 디렉터리(`mobile/mac-pairing/Sources/PairingCore`)로 지정하는 구성은 Task0에서 compile spike로 먼저 확인합니다.

7. **coordinator 생성 위치**
   - 앱 delegate는 window `.task` 안에서 모델을 받습니다(`PlocDesktopApp.swift:24-27`). 창 닫기 정책은 `runtimeConfiguration == nil`로 판단합니다(67행).
   - **수정**: coordinator는 `App.init`/delegate가 소유하고, 창을 다시 열면 재연결합니다. Quit 순서는 legacy `prepareToQuit`(75-77행)과 합쳐서 정의합니다.

---

## P3 — 권고

- remote interrupt/answer는 facade를 거쳐 `host.execute`로 바로 가서 engine의 `validateSource`를 건너뜁니다. 제안: interrupt는 프로젝트 정체성 검사 없이 항상 허용하고, answerApproval은 등록 정체성 검사를 거친다는 정책을 명시합니다.
- read 권한을 회수당한 기기는 자기 pending receipt도 조회할 수 없습니다. 이 경우 Mac에서 수동 폐기하는 것이 유일한 복구 경로라는 점을 UI 문구와 문서에 남깁니다.
- 수정 중인 엔진 위에서 접수 경계가 선형화되는 근거: `answerApproval`과 `interruptRun`은 최종 검사부터 `mutate` 접수까지 await가 없습니다(`InProcessRuntimeHost.swift:296-317, 248-254`). 그래서 계획 §6의 `admission.commit` 방식은 구현할 수 있습니다. 다만 MainActor에서 회수할 때 SQLite fsync 시간만큼 짧게 대기할 수 있습니다.
- G6: ad-hoc 서명으로 다시 빌드하면 macOS 방화벽의 수신 허용 prompt가 반복될 수 있습니다. 실기 항목에 추가합니다.

---

## 병렬 분할안 (subagent 3개 이하, 같은 checkout)

| 단계 | 담당 | 소유 파일 | 비고 |
|---|---|---|---|
| **Phase 0 (순차)** | Owner | 루트 `Package.swift`, `Sources/PlocRuntimeProtocol/**`(admission, 오류 envelope, receipt hash scheme), `PlocProcessSupport.h`, facade/`RuntimeLocalWorkspace` **public stub**, `tests/fixtures/runtime-wire/shared-*`, Kotlin/Swift 계약 시험, `docs/context/**` | 두 Swift 패키지가 stub 상태로 compile되는지 확인한 뒤 고정 |
| Phase 1-A | Mac 런타임 | `Sources/PlocRuntime/**`, `spawn.c`, `PlocPTYLauncher/main.c`, `tests/PlocRuntimeTests/**` (Task1, 2, Task5의 host 부분) | `--scratch-path .build-a`. C/Swift launcher의 단일 owner |
| Phase 1-B | 페어링 | `mobile/mac-pairing/Sources/PairingCore/*`(symlink 제외), `mobile/mac-pairing/Tests/**` (Task4, Task5 ACL/gate, Task6 Swift) | 고정된 stub과 fake bridge 기준으로 작업. A의 checkpoint가 compile되는 시점에만 통합 빌드 |
| Phase 1-C | Android | `mobile/android/**` (Task6 Kotlin, Task7) | Phase 0 fixture에만 의존 |
| **Phase 2 (순차)** | Owner | `Sources/PlocDesktop/**`, `Info.plist`, `build-macos.sh` (Task3, 8) → Task9 통합 | A·B 병합 뒤 진행 |

---

## 구현 시작 전 반드시 반영할 수정 체크리스트

- [ ] **P1-1** receipt hash scheme 또는 `requestUserInput` 제외를 결정하고 §7/§8/Task0/Task7과 answers fixture에 반영
- [ ] **P1-2** Mobile DTO goal은 `AgentTask.goal`에서만 가져오고 `RuntimeRunSnapshot.goal`은 projection 금지, 4KiB는 사용자 goal 기준, 경험 재사용 여부 결정
- [ ] **P1-3** 오류 envelope에 `commandID` + `acceptance` 추가, Android pending clear 규칙과 시험 추가
- [ ] **P1-4** 계획 4행과 §10을 병렬 소유표·Phase 0 계약 고정·agent별 scratch path·통합 순서로 갱신
- [ ] facade `execute(_:admission:)`과 remote allowlist를 Task5 파일 목록과 계약에 추가
- [ ] coordinator, legacy, parallel의 lock 디렉터리를 같은 URL로 주입한다고 명시하고 Task3 수용 조건 수정
- [ ] `SSH_AUTH_SOCK` 정책 결정, node interpreter 경로 명시, 검증 한계 기술
- [ ] C launcher registered 모드의 FD5 dup2, `PLOC_TEST_*` 미참조, argv와 manifest의 byte 일치, CLOEXEC, TOCTOU 잔여 위험 명시
- [ ] 기기 회수 시 gate 무효화를 먼저 수행, gate lock은 macOS14에서 쓸 수 있는 타입으로 지정
- [ ] mac-pairing 시험 명령을 `--package-path`로 수정, 중첩 경로 target은 Task0 compile spike로 확인
- [ ] coordinator 소유를 App/delegate로 정하고 창 재열기·Quit 병합 순서 기술
- [ ] (유지 확인) 실제 모델, 개인 프로젝트, 실기, 서비스, 서명/배포, commit/push/PR 보류는 계획에서 바뀌지 않음

**revise**


## 보완 후 재검토 — READY

2026-10-29. Cross Review Bridge 요청 `d80fce98-cd61-45be-9a3d-a2c64e844b97`, 실제 Claude CLI(`claude-opus-5-5`) 읽기 전용 재검토. exit0·33 turns·265112ms. 최초 P1 4건/P2 조건을 계획에 반영한 뒤 **구현 시작 차단 없음(READY)**을 받았다. 아래 A의5개는 새 세션 Phase0에서 고정하고 계약 시험에 반영한 뒤 병렬 worker를 배정한다. 이 판정은 제품 구현/실기 완료가 아니다.

# 판정: **READY**

구현 시작을 막는 문제는 남아 있지 않습니다. 원래 P1 4건과 P2 7건, 확인용 항목 1건이 모두 계획 본문과 §14에 반영됐고, 코드와 대조해도 구현할 수 있는 형태입니다.

다만 Phase0에서 계약을 고정할 때 아래 **A의 5건**은 반드시 문서에 적은 뒤 작업자를 배정해야 합니다. 5건 모두 Phase0 산출물(`docs/context/**`, 계약 시험)에 넣으면 되므로, 계획 문서를 다시 고치거나 재검토할 필요는 없습니다.

## 원래 체크리스트 대조

| 항목 | 상태 | 코드 대조 근거 |
|---|---|---|
| **P1-1** receipt hash 방식 | 해소 | receipt를 만드는 함수 5곳(`RuntimeJournal.swift:168,182,267,479,666`) 모두 `command.kind`와 `serviceEpoch`에 접근할 수 있습니다. `settleApproval`(486-495)은 receipt 사본을 수정하므로 새 field가 보존됩니다. 같은 ID로 다른 answers를 보내면 `conflict`(203), epoch가 다르면 `staleEpoch`(198)로 거절됩니다. 따라서 Android가 한 번만 전송한다는 전제에서 tuple 대조는 안전합니다. Kotlin은 `ignoreUnknownKeys = true`(`RuntimeCodec.kt:12`)이고 capabilities가 `List<String>`이라 하위 호환됩니다. |
| **P1-2** goal 출처 | 해소 | facade의 `workspaceState`/`workspacePage`가 public이고, `workspace_runs` 대응(`RuntimeJournal.swift:164`)으로 run과 `AgentTask.goal`을 연결할 수 있습니다. 경험 재사용 OFF는 `.freshLocal` 정책에서 candidates를 비우는 지점(`RuntimeWorkspaceEngine.swift:150`)에 적용하면 됩니다. |
| **P1-3** 접수 여부 | 해소 | host는 actor(`InProcessRuntimeHost.swift:9`)입니다. receipt 조회(201-209)가 모든 SHA 경로의 거절보다 앞서고, claim(317) 전까지 await가 없습니다. 그래서 "기존 receipt·in-flight 없음 확인 → 거절" 판정을 실제로 구현할 수 있습니다. |
| **P1-4** 병렬 소유권 | 해소 | Phase0 계약 고정, 디렉터리 단위 독점 소유, scratch 분리, symlink 소스를 고려한 checkpoint 규칙이 들어갔습니다. |
| facade `execute(_:admission:)` | 해소 | §14.3. `host`는 internal로 유지(`RuntimeOperationsHost.swift:8`) |
| lock URL | 해소 | Task3, §14.3 |
| SSH·node shim | 해소 | §5, §14.3 |
| C launcher | 해소 | §14.3, Task2 |
| 회수 시 gate 우선·NSLock | 해소 | §6, §14.3 |
| `--package-path` | 해소 | Task4/5/6, §14.3 |
| coordinator 소유·Quit | 해소 | §14.3 |
| 보류 항목 유지 | 유지 | 머리말과 §14.4 |

## A. Phase0 고정 시 반드시 포함할 항목 (작업자 배정 전, 시작 차단은 아님)

1. **interrupt 경로에서 admission 거절이 기존 catch로 빠지면 안 됩니다**
   - `InProcessRuntimeHost.swift:253-261`의 catch는 저장이 실패해도 `stopOwnedRun`과 `revokeApprovals`를 실행합니다.
   - `admission.commit`을 이 `do` 블록 안의 `mutate`에 그대로 씌우면, **권한을 회수당한 기기의 중단 요청이 실제로 run을 멈춥니다.**
   - 계약: admission 거절은 catch 밖에서 throw해 효과가 0이어야 합니다. 저장 실패 시의 정지 정책만 기존대로 유지합니다.
   - 시험: Task5 barrier ②에서 run이 계속 `running` 상태이고 `handle.interrupt`가 0회인지 단언합니다.

2. **journal의 누적 quota가 "64run" 계약보다 먼저 걸립니다 (새 발견)**
   - receipts와 operation_receipts를 합쳐 256개 미만이어야 합니다(`RuntimeJournal.swift:155,470,567`).
   - approvals는 256개 미만, payload 합계 256KiB 이하여야 합니다(457,460).
   - 삭제 경로가 없습니다.
   - 실제 Codex는 `approvalPolicy: on-request`(`CodexProvider.swift:117`)로 실행되므로, 64run에 닿기 전에 승인 등록이나 응답이 `quotaExceeded`로 막힐 수 있습니다. 이는 §7의 "상한에서도 응답/중단 유지"와 충돌합니다.
   - Phase0에서 shared 모드의 실효 상한을 정해야 합니다. 새 시작을 막는 기준에 응답용 여유분을 남기고, 상한 표시와 Task1 fixture를 추가합니다. 합성 시험은 일부러 만들지 않으면 이 문제를 드러내지 못합니다.

3. **오류 code 전체 집합과 acceptance 매핑**
   - §7 목록에 `alreadyDecided/conflict/invalidScope/staleEpoch/malformed/quotaExceeded/workspaceBusy/notFound`가 빠져 있습니다.
   - `answerApproval`이 다른 명령의 receipt를 반환하는 경로(`InProcessRuntimeHost.swift:310-312`)를 host가 직접 `alreadyDecided`로 바꿀지 고정해야 합니다. 이 경로는 receipt 조회 뒤 claim을 시도하기 전이므로 `rejectedBeforeCommit`으로 판정할 수 있습니다.
   - 알 수 없는 code는 `uncertain`으로 보고 입력을 중지합니다.

4. **admission 거절과 body 실패의 구분**
   - `commit(_ body:)` 시그니처만으로는 host가 거절이 body 실행 전인지 후인지 알 수 없습니다.
   - "`accessChanged`는 body 호출 이전에만 throw한다" 같은 typed 계약을 Protocol에 고정합니다.

5. **PairingCore의 macOS14 availability 편집 담당자**
   - root에서 `PairingCore`를 compile하려면 `TLSIdentity.swift:35`(`kSecImportToMemoryOnly`)와 `TLSServer` 등에 availability 표시가 필요합니다.
   - 그런데 이 파일들은 Phase0 owner 소유 목록에 없습니다.
   - "Phase0 owner가 availability 표시만 편집한 뒤 B에게 소유권을 넘긴다"고 기록합니다.

## B. 선택 사항 (지금 정책도 정합함)

- **질문 응답의 `staleEpoch`**: answers가 있는 명령은 receipt 조회 전에(198행) 거절되므로, 지금 정책에서는 `uncertain`으로 남습니다. 그래서 Mac 재시작 사이에 전송된 질문 응답은 Mac에서 수동 폐기해야 합니다. 원하면 host가 receipt를 조회한 뒤 `rejectedBeforeCommit`을 줄 수 있습니다. 옛 epoch 명령은 210행 때문에 앞으로도 접수될 수 없기 때문입니다.
- **B 작업자의 빌드 시점**: 페어링 작업자(B)는 checkpoint에서만 빌드할 수 있어 처리 속도가 떨어질 수 있습니다. 정확성 문제는 아닙니다.
- **응답 지시문**: 경험 재사용이 OFF여도 `responseInstruction`은 prompt에 계속 붙습니다. 모바일에는 노출되지 않으므로 영향은 없습니다.

## C. 계획대로 Phase0에서 확인할 compile/runtime 항목 (차단 아님)

- 중첩 package 경로 target spike와 root macOS14 compile
- `RuntimeReceipt`에 optional field를 추가한 뒤 기존 BLOB이 nil로 decode되는지
- `RuntimeCapability`(Swift는 엄격한 enum)에 capability를 추가한 뒤 `mobile/ios` 호환 여부
- 새 suite가 0개가 아닌 실제 개수로 실행되는지

검토 자료 안에서 검토 방향을 바꾸려는 지시는 발견하지 못했습니다. 이 판정은 계획에 대한 것일 뿐이며, 제품 코드가 안전하다거나 합성 시험·실기를 통과했다는 증거가 아닙니다. 실제 모델·개인 프로젝트·기기 실기, 서비스, 배포, Git 게시는 계속 보류 상태입니다.
