# 일반 Mac 새 작업의 Android LAN 공유 — 구현 계획

> 작성/Claude 검토 보완: 2026-10-29. 구현/합성 검증 갱신: 2026-10-30. 상태: **G0~G5 구현·합성 검증 완료, G6 실기 보류**. 실제 근거는 [구현 기록](m7-mobile-workspace-implementation.md)을 따른다.
> 사용자 후속 요청으로 Claude 검토의 차단 문제를 보완한 뒤 같은 checkout에서 worker3개와 owner가 병렬 구현했다. 같은 checkout의 미커밋 변경을 보존하며 §14의 계약 고정/파일 소유권을 따른다. subagent 병렬 작업은 승인됐고 worktree·commit/push/PR·실제 모델/개인 프로젝트·기기 실기/배포는 계속 보류다.

**Goal:** Mac에서 명시적으로 만든 새 Codex 단일 작업을 공통 엔진이 실행·저장하고, 같은 LAN의 Android가 허용된 출력 조회·승인/질문 응답·중단과 접수 조회 복구를 수행한다.

**Architecture:** 기존 로컬 작업/병렬 기록을 일괄 이전하지 않는다. 사용자가 선택한 한 Git 프로젝트에 별도 연결 작업 저장소를 만들고, 앱 내부 coordinator가 엔진 하나를 소유한다. Mac 화면과 LAN gateway는 같은 host를 사용하며 gateway가 기기별 workspace 권한을 검사한다. 기기 인증과 작업 접근 권한은 분리한다.

**Tech Stack:** 기존 Swift6/SwiftUI·시스템 SQLite·C launcher·Network/Security/CryptoKit, Kotlin/Compose·현재 JVM client·Android Keystore. 새 외부 라이브러리·서버·계정·서비스 등록은 추가하지 않는다.

관련 문서: [출시 검토](../mobile/android/IMPLEMENTATION.md#마켓-출시-준비-검토--2026-10-29), [기존 원격 제품 목표](remote-access-design.md), [공통 client 검증](m7-a3-client-validation.md), [모바일 UX 계약](../mobile/android/UI_UX_IMPLEMENTATION.md), [규칙/보류 경계](context/decisions.md#remote-027-android-실기-보류-중-다음-개발-단위-계획).

## 1. 요청·범위·완료의 의미

사용자는 Android 연결 실기를 보류한 채 계획 작성을 요청했고, 이후 Claude 검토 뒤 문제가 해소되면 새 세션에서 병렬 구현하도록 요청했다. 최초 지적을 보완한 뒤 재검토 READY를 받았다. §14.5의 Phase0 조건을 고정하고 병렬 구현·owner 통합을 수행했다. 아래 설계/명령은 구현 계약이며, 체크 항목의 실제 결과·한계·미실행 G6는 [구현 기록](m7-mobile-workspace-implementation.md)의 근거를 따른다. 최초 계획 작성 이력은 보존한다. 최초 Claude 검토와 재검토는 [검토 기록](m7-mobile-workspace-claude-review.md)을 따른다.

이 계획은 기존 정식 원격 목표 전체를 대체하지 않는 중간 개발 단위다. 기존 목표의 LTE/양방향 제공자 검토·정확한 재개는 [원격 설계 §1](remote-access-design.md#1-목표와-첫-원격-버전의-완료-범위)에 남긴다. LAN 범위로 먼저 마켓에 출시하자는 직전 권고도 아직 최종 출시 범위로 확정된 것은 아니다.

| 이번 단위에 포함 | 이번 단위의 후속 |
|---|---|
| Mac에서 새 연결 작업 공간 1개/프로젝트 1개를 명시 등록 | 여러 프로젝트/연결 공간 전환·기존 task 이전 |
| 새 Codex 단일 실행, Mac/Android의 동일 task/run 상태 | Claude raw PTY 입력·제공자 전환·병렬 통합 |
| 기기별 조회/승인·질문 응답/중단 권한 | 모바일 새 작업·후속 대화·원격 파일/Git 조작 |
| 현재 TLS pin/Keystore·QR·Mac 명시 승인·회수 | LTE/relay/E2EE 중계·푸시·회원가입/결제 |
| 프로세스 종료 후 같은 명령 ID의 접수 조회 | Mac 종료 후 서비스 실행·잠금/잠자기 보장 |
| 합성 provider로 로컬 엔진/프로토콜/JVM 검증 가능한 seam | 실제 모델/개인 프로젝트·폰 연결·배포 서명/AAB/게시 |

개발 완료는 G0~G5의 코드/합성 회귀를 통과한 상태다. 실제 연결 사용 가능 판정은 G6의 별도 실기를 통과해야 한다. 테스트를 할 수 없다는 이유로 실기를 통과 처리하거나 제품 기본값을 실제 실행으로 전환하지 않는다.

## 2. 계획 작성 당시 코드와 먼저 풀어야 했던 제한

| 근거 파일 | 현재 사실 | 계획에 주는 영향 |
|---|---|---|
| `Sources/PlocDesktop/RuntimeSyntheticLaunch.swift`, `AgentWorkspaceModel.swift` | 공통 엔진은 숨김 합성 설정 또는 주입한 client/engine에서만 사용. 일반 실행은 legacy store/session | 새 coordinator/client 주입을 추가하고 기존 개인 기록을 열거나 이전하는 일을 분리 |
| `Sources/PlocRuntime/RuntimeWorkspaceEngine.swift` | storage import·작업 Git root·export에 `validateSyntheticRoot` 사용 | 체크 삭제 대신 storage/workspace 정책을 명시 분리 |
| `Sources/PlocRuntime/InProcessRuntimeHost.swift` | 임시 디렉터리만 받고 runtime journal schema6·단일 writer·receipt/승인을 소유 | 새 local storage 초기화 경로와 기존 합성 경로를 함께 검증 |
| `OwnedProcess.swift`, `CodexRuntimeExecution.swift`, `Sources/PlocPTYLauncher/main.c` | Swift뿐 아니라 C launcher도 합성 root/executable만 허용 | 실제 CLI 실행은 별도 등록 실행 경로가 필요. 환경변수 하나로 기존 방어를 해제하지 않음 |
| `RuntimeOperationsHost.swift` | repository 등록도 임시 root 검사. 고수준 명령은 로컬 등록 UUID만 받음 | 새 등록 workspace를 trusted local에서만 만들고 원격 start/argv/env API는 열지 않음 |
| `mobile/mac-pairing/Sources/PairingCore/PairingRouter.swift` | concrete `InProcessRuntimeHost`를 읽고 합성 start/interrupt/approval 허용 | 실제 host의 sanitized projection과 더 좁은 명령 allowlist를 별도 bridge로 주입 |
| `PairingAuthority.swift` | 기기 인증은 전체 합성 저장소 접근이며 호출자 principal을 router에 반환하지 않음 | 검증된 기기 ID 전달 및 workspace별 권한 추가 |
| `TLSIdentity.swift`, 루트 `Package.swift` | TLS memory-only import는 macOS15+, 루트 앱은14+ | 기존 macOS14 최소 버전을 올리지 않고 모바일 연결 기능만15+ availability로 감쌈 |
| Android `RuntimeClient.kt`, `RuntimeCodec.kt` | pending은 메모리, 전체 run64개/goal4KiB/frame1MiB, 동일 ID/hash receipt 대조 | 수신 범위를 현재 workspace로 제한하고 종료 복구와 capability 기반 입력을 추가 |
| `PlocDesktopApp.swift` | 마지막 창 닫기 정책이 `runtimeConfiguration == nil`로 판단됨 | 실제 coordinator 소유 여부로 수명 판단을 보완 |

## 3. 접근 대안과 선택한 계획 기본값

| 대안 | 장점 | 비용/위험 | 판단 |
|---|---|---|---|
| **새 연결 작업 저장소 + 공통 엔진** | legacy 원문/기존 프로세스를 건드리지 않고 실제 작업의 단일 소유권 검증 가능 | 기존 작업은 바로 공유되지 않음. 새 작업 공간임을 UI에서 표시해야 함 | **이번 계획의 기본값** |
| 전체 단일/병렬 legacy를 공통 엔진으로 이전 | 모든 기록·화면의 통합 | 미완료 import/rollback·대형 기록·Claude/병렬 gate를 한꺼번에 열게 됨 | 별도 후속 계획 |
| 기존 `CodexSession`/ViewModel의 callback을 LAN으로 중계 | 초기 코드가 작아 보임 | 실행·저장·승인 정본이 화면에 남고 재접속/동시 승인/종료가 이중 소유가 됨 | 채택하지 않음 |

기존 기능을 공통 엔진으로 모두 바꿨다고 표시하지 않는다. 사용자는 기존 작업을 계속 쓰거나 **새 연결 작업 공간**을 명시적으로 열 수 있다. 두 화면이 같은 실제 Git root에서 동시에 실행을 시작하면 기존 `WorkspaceLease`가 막아야 한다.

## 4. 소유권·저장·수명 설계

```mermaid
flowchart LR
    Local[기존 로컬/병렬 화면] --> Legacy[기존 store/session]
    Mac[새 연결 작업 화면] --> Client[RuntimeWorkspaceClient]
    Client --> Facade[RuntimeOperationsHost]
    Coordinator[ConnectedWorkspaceCoordinator] --> Engine[RuntimeWorkspaceEngine 1개]
    Facade --> Engine
    Engine --> Host[InProcessRuntimeHost · journal]
    Host --> Provider[Codex provider · owned process]
    Android[Android] --> Gateway[TLS · 기기 principal]
    Gateway --> Access[WorkspaceAccessGate]
    Access --> Bridge[WorkspacePairingBridge]
    Bridge --> Facade
```

- coordinator는 `@MainActor`의 앱 수명 객체다. engine/facade/로컬 repository 등록/네트워크 listener의 owner다. ViewModel은 client/projection만 주입받으며 두 번째 engine을 만들지 않는다.
- 새 저장소는 `AgentWorkspaceModel.storageDirectory()` 기준 `ConnectedWorkspace/v1/` 아래다. `--storage-directory`를 주면 그 격리 root 아래만 사용한다.
- `runtime/`: `runtime.sqlite`와 소유권 marker·lock. `gateway/`: TLS identity·기기 등록. `access.json`: 별도 version1 접근 정책. `workspace.json`: 로컬 프로젝트 canonical root/기기·inode와 공개 별칭·storage/workspace ID 결합.
- 디렉터리0700/정책 파일0600·동일 UID·symlink/hardlink 방어·atomic replace/fsync를 사용한다. **사용자 Git 프로젝트의0755 권한을0700으로 바꾸지 않는다.** 저장소 보호와 프로젝트 실행 허용은 별도 검사다.
- `storageID/workspaceID` 정본은 journal이다. metadata가 없을 때도 이미 비어 있지 않은 journal을 새 공간으로 덮지 않는다. 신규 초기화 intent → journal 생성/ID readback → 일치하는 metadata 완료 marker 순으로 진행하고 중간 실패는 설정 차단 상태로 남긴다. ID가 다르면 기존 파일을 보존하고 입력을 차단한다.
- 이번에는 legacy `tasks.json`을 import하지 않는다. engine의 저장 출처를 `.syntheticImport`/`.freshLocal`/기존 shared lane으로 구분한다. `.freshLocal`에는 import source 검사 대신 등록 프로젝트 정체성 검사를 수행하고, source가 없다는 이유로 `validateSource`를 무조건 성공시키지 않는다.
- 기존 runtime DB schema6/원문 DB는 유지한다. 접근 정책은 별도 version1 sidecar로 도입하되 journal의 명령 receipt 형식은 유지한다. 구현 중 schema 변경이 필요해지면 이 계획을 먼저 보완하고 자동 migration을 실행하지 않는다.
- 공유 OFF는 listener와 remote admission만 닫으며 Mac에서 시작한 작업은 유지한다. 창 닫기는 연결 공간의 엔진이 살아 있을 때 앱을 유지하고 메뉴에서 재열기 가능하게 한다. 명시 Quit는 listener/admission 닫기 → 소유 실행 drain → 저장 확인 → 종료다. 실패하면 앱 종료 성공으로 표시하지 않는다.
- 앱 재시작 시 listener는 OFF, CLI 자동 실행0, 기존 active 기록은 결과 미확인으로 복구한다. 원격 공유는 Mac에서 다시 켠다. PID/PGID/start/boot 식별·현재 소유 프로세스 정책은 유지한다.

## 5. trusted local 실행과 합성 방어

후속 추가 계약의 책임은 다음과 같다. 아래 이름은 새 파일/타입의 구현 기준이다.

```swift
// Sources/PlocRuntime/RuntimeLocalWorkspace.swift
public struct RuntimeLocalWorkspace: Sendable {
    public let storageDirectory: URL
    public let repository: URL
    public let launcher: URL
    public let codex: URL
    public let lockDirectory: URL
    public func open() async throws -> RuntimeWorkspaceEngine
}

// Sources/PlocRuntime/RuntimeStoragePolicy.swift
enum RuntimeStoragePolicy: Sendable {
    case synthetic(root: URL)
    case freshLocal(root: URL, repository: URL)
}
```

- `RuntimeLocalWorkspace`는 Mac의 폴더/CLI 선택 결과에서만 만든다. 생성 시 canonical Git root와 디렉터리 정체성을 저장하고 실행 준비 직전·GO 직전에 재검사한다. 프로젝트 이동/교체/권한 불명은 새 등록을 요구한다.
- CLI/launcher 경로는 Mac 로컬 설정에서 결정한다. `CLIConfiguration`의 구독 인증·환경 allowlist/API fallback 금지를 유지한다. 새 production environment는 test 변수·부모 agent 식별자·API override를 전달하지 않는다. SSH_AUTH_SOCK은 기존 runtime 정책처럼 제거한다. legacy 단일 작업의 전달 정책까지 바꾸지 않는다.
- `OwnedProcess.prepareSynthetic`과 기존 C launcher의 `--stdio`/`--pty`는 그대로 둔다. 별도 `prepareRegistered`와 **`--stdio-registered`** 모드를 추가하고 이번에는 Codex stdio만 지원한다.
- C support에는 기존 `ploc_spawn` ABI를 보존하고 `ploc_spawn_registered`를 추가한다. 준비 단계에 등록 manifest용 read-only pipe를 정해진 FD로 전달한다. manifest는 버전·UID·canonical cwd/executable·양쪽 dev/inode를 담고 C launcher가 길이/정체성/소유권을 검사한다. READY 뒤 gate를 기다리고 GO 이후 정체성을 재검사한 뒤 exec한다. manifest FD는 exec 전에 닫는다. `PLOC_*` flag만으로 registered 모드를 열지 않는다.
- 새로운 경로도 부모 PID/READY/GO timeout·단일 PGID·nonblocking IO·부분 쓰기 UNKNOWN·소유 자식 수거를 그대로 사용한다. 원격 요청이 manifest/argv/env/CLI 경로를 제공하는 API는 없다.
- 실제 실행 어댑터는 기존 `CodexProvider`를 재사용하고 process 준비 경로만 선택한다. 별도의 두 번째 RPC 구현을 만들지 않는다. 테스트에서는 `CommandExecutionPolicy.allowedTestExecutables`에 등록한 합성 executable만 허용하며 환경변수 opt-in으로 설치 CLI를 탐색하지 않는다.
- 이 검증은 앱이 선택한 경로를 다시 확인하는 경계다. 같은 UID의 악성 프로그램이나 CLI가 읽는 프로젝트 전체를 sandbox로 격리한다고 표현하지 않는다.

## 6. 기기 인증과 workspace 접근 권한

QR/TLS pin/Keystore·기존 nonce/body 서명을 유지한다. **기기 등록 완료와 작업 접근 허용을 분리**한다. 새로운 실제 workspace에는 기존 합성 호스트의 기기 파일/권한을 복사하지 않는다.

```swift
// Sources/PlocRuntimeProtocol/RuntimeCommandAdmission.swift
public protocol RuntimeCommandAdmission: Sendable {
    func commit(_ body: () throws -> RuntimeReceipt) throws -> RuntimeReceipt
}

// mobile/mac-pairing/Sources/PairingCore/WorkspaceAccess.swift
public enum WorkspacePermission: String, Codable, Hashable, Sendable {
    case read, respond, interrupt
}
public struct WorkspaceDeviceAccess: Codable, Sendable {
    public let deviceID: String
    public let storageID: UUID
    public let workspaceID: UUID
    public let permissions: Set<WorkspacePermission>
    public let generation: UUID
}
```

- `PairingAuthority`에 `submitVerified`를 추가해 pair/pairStatus 응답 또는 서명 검증을 마친 `deviceID + body`를 반환한다. 기존 `submit`은 호환 래퍼로 두고 같은 nonce를 두 번 검증하지 않는다. router는 자기신고 deviceID를 사용하지 않는다.
- 새 기기의 초기 작업 권한은 비어 있다. Mac에서 “이 연결 작업 공간의 목표·출력·앞으로 만드는 작업도 공유합니다”를 명시하고 `read`를 선택한다. `respond`/`interrupt`는 별도 선택이며 read 없는 제어 권한을 거절한다.
- ACL은 deviceID/storageID/workspaceID에 결합한다. 공개 이름만의 비교, 다른 workspace ID 재사용, 미공유 경로 지정을 거절한다. 알 수 없는 ACL version/손상/저장 실패는 빈 성공으로 처리하지 않고 listener를 설정 오류로 차단한다.
- `WorkspaceAccessGate`는 짧은 동기 lock으로 현재 권한/generation/공유ON을 관리한다. execute의 admission 발급만으로 접수가 확정되지 않는다. engine은 **최종 scope/revision 검사 뒤 receipt/approval claim의 동기 transaction**을 `admission.commit`으로 감싸고, 같은 lock 안에서 generation을 재검사한다. `await`/네트워크 대기/provider 쓰기 동안 lock을 잡지 않는다.
- 뒤의 `CodexProvider`는 기존 최종 connection/turn/scope/expiry 검사를 유지한다. **회수 전에 접수 transaction이 끝난 명령은 회수 뒤 배송될 수 있다.** 회수는 접수된 작용의 취소가 아니다. 회수 완료 뒤 새로 접수되는 명령은0으로 한다.
- 회수/권한 축소/공유OFF는 gate를 먼저 무효화한 뒤 정책 저장과 UI 갱신을 한다. 저장 실패를 성공으로 표시하지 않고 현재 세션의 listener를 중지한다. 재시작 뒤에는 공유OFF에서 Mac으로 저장 상태를 확인한다. Android에 수신된 화면이나 서버가 이미 송신한 bytes의 원격 삭제를 보장하지 않는다.
- 기기 등록만 성공하고 ACL 저장이 실패하면 “등록됨·공유 미설정”이다. 두 파일의 저장을 원자적이라고 주장하지 않는다. 빈 ACL로 실데이터를 반환하지 않는 회귀를 추가한다.

## 7. LAN 계약과 최소 Android 변경

기존 protocol major1·runtime schema6·`/v1/challenge`/`/v1/request`·서명 입력을 유지한다. 기존 command의 canonical hash에 권한 field를 섞지 않고, 서명 대상인 바깥 envelope에 `accessGeneration`을 추가한다. shared workspace는 필수이고 합성 host는 기존처럼 생략을 허용한다.

```kotlin
// RuntimeModels.kt의 기존 UUID serializer 설정을 그대로 사용한다.
@Serializable data class ExecuteRequest(
    val operation: String = "execute",
    val accessGeneration: UUID,
    val command: RuntimeCommand,
)
```

내부 command에는 기존 storage/epoch/workspace/revision/run/approval scope를 모두 유지한다. 바깥 accessGeneration도 기기 서명 대상이므로 값을 바꾸면 서명이 무효화된다.

`ClientFrame`에 다음 optional 메타데이터를 추가한다. 기존 fixture는 바꾸지 않고 shared용 fixture를 새로 만든다.

```kotlin
@Serializable data class WorkspaceAccess(
    val mode: String, // "sharedWorkspace"
    val alias: String,
    val generation: UUID,
    val actions: List<String>, // "read", "respond", "interrupt"
)
// ClientFrame의 마지막 field: val access: WorkspaceAccess? = null
```

| operation/기능 | 검사·응답 |
|---|---|
| state | identity + read. 선택 workspace의 공개용 frame만 반환. storage/workspace/epoch는 동일 engine의 값 |
| events | identity + read. journal이 workspace 전용이므로 다른 workspace를 섞지 않음. 기존 sequence 연속성 유지 |
| receipt | identity + read, receipt.runID가 해당 workspace의 run인지 호스트에서 확인 |
| answerApproval | identity + read/respond + accessGeneration + 기존 모든 scope/기한/원문 target hash. 미지원 method 거절 |
| interruptRun | identity + read/interrupt + accessGeneration + 대상 run 소유/현재 세대 |
| start/resume/review/fix/parallel/purge/terminal/임의 파일 | shared gateway에서 모두 거절. Mac trusted local 동작과 구분 |

- `PairingRouter`가 host concrete형을 직접 공개하는 대신 `PairingRuntimeBridge`에 위임하도록 한다. 기존 standalone host는 `SyntheticPairingBridge`로 기존 기능을 유지하고, 실제 앱은 `WorkspacePairingBridge`를 주입한다.
- 실제 모드 frame은 새로운 mobile DTO로 encode한다. PID/PGID/UID·절대 project/provider log 경로·provider token 설정·raw `AgentTask`/patch를 그대로 encode하지 않는다. 승인 scope의 providerSession/turn 등 정확한 응답에 필요한 field는 유지한다. 공유 출력 본문에 경로나 비밀이 포함될 가능성은 Mac에서 설명하며, 본문의 자동 비밀 판정/완전 제거를 약속하지 않는다.
- 전체 workspace snapshot을 gateway에서 사후 filter하는 구조를 사용하지 않는다. 전용 engine의 조회 결과와 runtime task/run 대응을 검사하고 대응을 증명할 수 없는 run을 공개하지 않는다.
- 기존 server의 모든 예외403 처리는 실제 모드에 부족하다. **미인증은 기존403 유지**, 서명 확인 뒤 runtime 실패는200의 typed error envelope에서 §14.5의 전체 code와 §14.2의 acceptance를 구분한다. Android는 frame보다 먼저 error envelope를 decode한다. 구버전 client가 미지원 error를 받으면 입력을 중지하는 호환 시험을 둔다.
- 실제 모드 capability에 start/terminal을 광고하지 않는다. Android는 frame.access가 없으면 `syntheticExecution` capability가 있는 기존 host에만 종전 합성 동작을 허용한다. 양쪽 모두 불명확하면 입력을 막는다. read-only에서도 목록/출력을 사용할 수 있도록 `canMutate` 하나로 모든 화면을 막지 않는다.
- `canStartTask/canRespond/canInterrupt`를 구분한다. 실제 모드에는 “새 합성 요청”을 표시하지 않고 “새 작업은 Mac에서 시작”을 안내한다. secret 수명/FLAG_SECURE, 전경 polling1개·2/10초·backoff는 유지한다.

### 이번 단위의 명시적 크기 제한

mobile DTO의 goal은 AgentTask.goal(원래 사용자 목표)에서만 가져온다. RuntimeRunSnapshot.goal은 경험/응답 지시가 붙은 내부 prompt이므로 공개하지 않는다. 새 연결 공간에서는 경험 후보 재사용을 OFF로 고정하며 별도 기억 원문을 모바일로 동기화하지 않는다. 새 공유 workspace의 사용자 goal은4KiB, 기록은최대64run으로 제한한다. Mac UI뿐 아니라 engine 정책에서도 검사한다. 실제 새 시작 가능 여부에는 누적 receipt/승인/저장 용량도 적용되므로64run 전에 막힐 수 있다. §14.5의 응답 여유와 hard quota를 구분하고 무제한 응답 가능성을 약속하지 않는다. 조회와 소유 run 중단의 기존 제어 여유를 보존한다. 기존 로컬 작업의128KiB 제한은 바꾸지 않는다.65번째를 조용히 버리거나 다른 저장소를 자동 생성하지 않는다.

frame1MiB/command65,000bytes/출력 run당128KiB·총512KiB를 유지한다. 승인 detail/질문이 표시 상한을 넘으면 잘라낸 대상으로 허용하지 않고 “Mac에서 확인”을 반환한다. output purge/tombstone은 새 Kotlin DTO에 coverage를 추가해 처리하며 해당 cache를 지운다.

첫 실제 작업 연결을 닫기 위한 제한이며 공개 버전의 장기 운영 명세가 아니다. **목록/원문 선택 조회·paging은 마켓 공개 판단 전 후속 작업**으로 남긴다.

## 8. Android 프로세스 종료 복구

remote 제어를 활성화하기 전에 재전송 없는 pending 기록을 도입한다. 완전한 오프라인 송신 queue를 만들지 않는다.

```kotlin
@Serializable data class PendingCommandRecord(
    val version: Int = 1,
    val hostFingerprint: String,
    val storageID: UUID,
    val workspaceID: UUID,
    val commandID: UUID,
    val payloadHashScheme: String,
    val payloadHash: String?,
    val runID: UUID?,
    val kind: String,
    val approvalID: UUID?,
    val serviceEpochAtSend: UUID,
)
interface PendingCommandStore {
    suspend fun load(): PendingCommandRecord?
    suspend fun save(record: PendingCommandRecord)
    suspend fun clear(commandID: UUID)
}
```

- record는 하나다. 원문 goal/답변/secret/body/QR을 저장하지 않는다. SHA-256 방식만 payloadHash를 저장하고 epochKeyed 방식은 null로 둔다. secret 답변의 로컬 SHA를 저장하지 않는다. 나머지 메타데이터도 app-private·backup 제외 파일에 atomic 저장한다.64KiB를 상한으로 두고 손상을 빈 상태로 간주하지 않는다. Keystore 기기 키 저장 방식은 유지한다.
- file 구현은 context.noBackupFilesDir 아래의 전용 파일을 사용한다. 파일 동작은 File과 주입 가능한 I/O 경계로 분리해 JVM 임시 디렉터리에서 시험한다. Android Context/Keystore를 JVM stub으로 실행하지 않는다. 프로세스 종료 복구와 전원 장애 내구성을 구분하며 atomic replace 실패는 pending 저장 실패로 처리한다.
- `RuntimeClient`는 명시 주입한 store를 쓴다. 기존 합성 fixture/테스트에는 같은 interface의 in-memory 구현을 사용하고 실제 Android remote 모드에는 file 구현을 주입한다. 실제 제어의 runID는 필수이며 기존 합성 start의 미확정 runID에만 null을 허용한다.
- ViewModel은 remote client를 만들 때 transport에서 검증한 인증서 SHA-256을 hostFingerprint로 함께 주입한다. runtime의 storageID를 host 인증으로 대체하지 않는다. client factory의 테스트 seam도 store/fingerprint 주입을 받도록 확장하고, 합성 모드는 별도의 in-memory store와 명시 synthetic binding을 사용한다.
- 전송 순서: 기존 최신 scope 검사 → command와 hash 방식/대조 tuple 생성 → pending 저장 완료 → generation 재검사 → POST1회. 저장 실패·취소/ON_STOP이 먼저라면POST0이다.
- 복원 순서: 같은 pin의 host 연결 → storage/workspace 확인 → pending의 동일ID receipt 조회. secret 재입력이나 기존 command 재생성을 하지 않는다. 새 epoch에서 receipt 조회는 가능하지만 옛 scope의 재전송은 불가하다.
- `written/observed/notDispatched`는 §14의 SHA 또는 epochKeyed 대조 규칙을 통과해야 pending을 지운다. `dispatching/unknown`이면 유지하고 새 제어를 막는다. notFound/저장소 교체/인증 거부/손상에서 자동으로 지우지 않는다. `notFound`는 미실행 증거가 아니다.
- 일치하는 commandID에 대해 호스트가 인증된 오류 envelope로 rejectedBeforeCommit을 확정한 경우에도 pending을 지우고 상태를 다시 조회한다. 그 외 오류/타임아웃은 uncertain으로 유지한다. 자동 재POST는 하지 않는다.
- terminal receipt 확인 뒤 clear 실패는 “접수 확인됨·기기 복구 정보 정리 실패”로 구분한다. clear만 재시도하며 다시POST하지 않는다.
- 이전 host의 pending이 있을 때 다른 host 재페어링이나 합성 모드 진입으로 덮어쓰지 않는다. Mac에서 이전 결과를 확인하고 로컬 미확인 기록을 버리는 명시 경로를 제공한다. 폐기는 실행 취소/미실행 판정이 아님을 표시한다.
- ON_STOP에서 송신을 취소해도 기록한 pending은 남긴다. 화면 복귀/프로세스 재생성은 receipt/state/events 읽기만으로 시작한다. 제어 권한을 회수해도 자동 재전송0을 유지한다.

## 9. Mac UI와 OS/빌드 영향

- 기존 화면 상단에 “Android 연결” 진입점을 둔다. 설명만 하는 랜딩 페이지를 만들지 않는다. 설정 sheet에서 새 연결 작업 공간·등록 Git 폴더·Codex CLI·공개 별칭·현재 공유 상태·QR/기기 권한을 다룬다.
- 최초 등록에서 “기존 작업은 옮기지 않습니다. 이 공간에서 새로 시작한 작업만 공유합니다”를 표시한다. 미등록 상태에서 listener/CLI를 켜지 않는다. 새 저장 위치를 만드는 것만으로 모델을 호출하지 않는다.
- 연결 작업 화면은 `TaskWorkspaceView`/`AgentWorkspaceModel`의 client 주입을 재사용한다. 미지원 provider 선택/다른 provider 검토/병렬 동작은 숨기거나 이유와 함께 비활성화한다. 새 goal4KiB/64run 상한은 이 mode에만 적용한다. 이번 Mac 진입의 지원 동작은 새 Codex 시작·조회·승인/질문·중단이다. 기존 재개/검토/경험 메뉴가 자동 활성화되지 않도록 명시적 action 집합을 주입한다.
- 작업 상태·공유ON/OFF·접속/최종 조회·권한의 네 축을 섞지 않는다. 공유OFF에서도 Mac의 실행 결과를 읽을 수 있다. Android가 승인하면 Mac의 같은 요청이 처리 완료 상태가 된다.
- root Package에 기존 `mobile/mac-pairing/Sources/PairingCore`를 `PairingCore` target으로 추가한다. runtime/protocol/core 의존성과 PlocDesktop 의존성만 추가하고 소스를 복사하지 않는다. 테스트 target의 import 의존성도 명시한다.
- `TLSIdentity`/TLS 생성 진입과 해당 Mac 연결 UI에 macOS15 availability를 적용한다. root 최소macOS14·standalone15는 유지한다. macOS14는 연결 기능의 제한 이유를 표시하고 기존 작업을 사용할 수 있다.
- `Resources/Info.plist`에 LAN 용도 설명을 추가한다. `scripts/build-macos.sh`는 새target 앱 링크와 기존 helper 배치/strict 검증을 확인하며 LaunchAgent 등록·배포identity 준비·공증을 추가하지 않는다. Android의 min/targetSdk/의존 버전/CI/서명 설정은 바꾸지 않는다.
- IP/30일certificate 변경에서 자동 trust 갱신을 하지 않는다. 공유OFF → 실행 유지 → 연결identity 재생성 명시 확인 → 새QR → 기기 등록/공유 권한 재확인 순서다. 이전 gateway identity는 listener를 멈춘 뒤 소유 파일만 처리하며 journal을 삭제하지 않는다. 인증서 자동 갱신은 후속 개선이다.

## 10. 실행 순서와 파일별 작업

모든 구현 체크박스는 아직 미실행이다. 논리적인 Task0~9는 아래에 두고 실제 병렬 배치는 §14의 Phase0~2를 우선한다. 각 task는 **합성 실패 사례 작성 → assertion 실패 확인 → 해당 최소 구현 → 같은 사례 통과 → 영향 회귀/작업 경계 확인** 순서로 진행한다. 기존 미커밋 변경을 보존하고 자동 commit을 하지 않는다. 실제 CLI/provider 실행을 성공시키는 것이 아니라 합성 대역으로 해당 분기의 책임을 검증한다.

### Task 0 — 계약·표본·시험 공통 준비 (G0)

파일:
- 신규 `tests/fixtures/runtime-wire/shared-workspace-state.json`, `shared-workspace-error.json`, `shared-workspace-command.json`.
- 신규 `tests/PlocRuntimeTests/RemoteWorkspaceContractTests.swift`.
- 신규 `mobile/android/client/src/test/kotlin/dev/nemory/ploc/client/SharedWorkspaceContractTest.kt`.
- 신규 `tests/PlocRuntimeTests/ConnectedWorkspaceFixture.swift`: 기존 `RuntimeFixture`의 임시0700 root·합성 executable grant를 재사용하는 테스트 공통 객체.

- [x] 테스트 fixture를 storage/project/gateway 세 디렉터리와 파일 접근 spy로 구성한다. project는 일반0755여도 허용되어야 한다. 저장소 생성·listener·spawn·provider send·최종 결정 효과의 횟수를 각각 기록한다. 임시 Git 저장소만 만들고 사용자 HOME/실제CLI 탐색은 spy가 실패시킨다.
- [x] 고정 시계·고정 UUID/문자열 wireID/질문secret·한글/이모지/슬래시가 있는 Swift mobile DTO 표본을 만든다. 승인 만료는 시험의 주입 시계로만 판단한다. 기존 `client-state.json`은 그대로 둔다.
- [x] 신규 field/오류 decode·권한 누락의 차단에 대한 compiling stub과 assertion을 먼저 작성한다. 새로운 suite가 실제1개 이상 실행되는지 확인한다. import 오류/0개 시험을 RED로 세지 않는다.
- [x] Swift Codable 결과와 Kotlin decode가 일치하고 SHA 방식의 command hash만 서로 대조하도록 표본을 확정한다. epochKeyed는 ID/run/kind/approval/접수 epoch tuple 검사를 별도로 시험한다. 공유권한 envelope 변경 전후 **내부command hash는 동일**, 외부device 서명 body hash는 달라지는 것을 단언한다.
- [x] 실행: `swift test --filter RemoteWorkspaceContractTests`, Android `:client:test --tests dev.nemory.ploc.client.SharedWorkspaceContractTest`. 기대: 기존fixture와 신규fixture 모두 decode하며 권한 없는 제어가 허용되지 않는다.

### Task 1 — 새 local 저장소와 프로젝트 등록 (G1-a)

파일:
- 신규 `Sources/PlocRuntime/RuntimeStoragePolicy.swift`, `RuntimeLocalWorkspace.swift`.
- 수정 `RuntimeWorkspaceEngine.swift`, `InProcessRuntimeHost.swift`, `RuntimeOperationsHost.swift`.
- 신규 `tests/PlocRuntimeTests/RuntimeLocalWorkspaceTests.swift`.

- [x] `RuntimeLocalWorkspaceTests`에 기존tasks 파일을 접근하면 실패하는 spy를 두고 새 저장소 초기화를 시험한다. synthetic path를 기존 그대로 거절하는 회귀도 추가한다.
- [x] §4/§5 계약에 맞는 초기화 상태와 등록 검사를 구현한다. 실제 저장 root0700과 일반 Git root0755를 별도 검증한다. JSON metadata/journal 완료 marker의 실패 지점을 주입한다.
- [x] engine의 `.freshLocal`은 빈 새 정본에서 시작한다. 기존 import/parallel source 검사와 export 경로는 건드리지 않는다. `registerRepository`는 해당local policy에 등록된 **한 root**만 허용한다.
- [x] fake `RuntimeExecution`으로 신규run이 journal·task·receipt에 일치하게 저장되고 engine 재열기에도 같은ID가 유지되는지 확인한다.64번째는 조회 가능,65번째 시작/4KiB+1 goal은 부작용0으로 거절한다.
- [x] 실행: `swift test --filter RuntimeLocalWorkspaceTests`, `swift test --filter RuntimeWorkspaceTests`, `swift test --filter RuntimeOperationsTests`. 기대: 기존 원문 hash/mtime 유지, second writer 거절, 잘못된 metadata/디렉터리 교체에서 fail-closed.

### Task 2 — 등록된 Codex 실행 경로 (G1-b)

파일:
- 수정 `Sources/PlocRuntime/OwnedProcess.swift`, `CodexRuntimeExecution.swift`, `RuntimeLaunchEnvironment.swift`.
- 수정 `Sources/PlocProcessSupport/spawn.c`, `include/PlocProcessSupport.h`, `Sources/PlocPTYLauncher/main.c`.
- 신규 `tests/PlocRuntimeTests/RegisteredProcessTests.swift`, 수정 `CodexAdapterTests.swift`.

- [x] 기존synthetic 준비에 temp 밖 CLI/임의 executable/flag-only 등록을 넣어 계속 거절되는 시험을 먼저 작성한다. fake executable만 TaskLocal grant에 넣고 설치CLI 발견은0으로 검사한다.
- [x] 등록 manifest의 binary 계약을 version1/fixed maximum4096bytes로 구현한다. FD5=`PLOC_REGISTRATION_FD`, 부모가 만든read-only pipe, 4개 문자열/UID/dev/inode의 경계·NUL·canonical 검사를 정의한다. 기존FD3 READY/FD4 GO와 `ploc_spawn` ABI는 유지한다.
- [x] `ploc_spawn_registered`가 `--stdio-registered`와 manifest를 전달하고 C launcher가 READY 이전/GO 이후 정체성을 검사하도록 구현한다. 잘못된manifest/parent종료/timeout은 exec0이다. manifest는 원격입력이 아닌 로컬설정으로만 만든다.
- [x] `CodexRuntimeExecution`에 준비 정책을 주입해 동일 `CodexProvider`를 사용한다. 환경은 `CLIConfiguration`을 기반으로 구성하고 API override/test/부모 agent 설정을 제거한다. Node/git/rg가 필요하면 로컬에서 확인한 경로만 사용하며 설치/로그인/shell rc 실행을 하지 않는다.
- [x] 실행: `swift test --filter RegisteredProcessTests`, `swift test --filter CodexAdapterTests`, `swift test --filter CodexApprovalWriterTests`, `python3 -m unittest discover -s tests -p test_process_guard.py -v`. 기대: 합성RPC 자식만1회 시작, journal commit 전 GO0, 부분 쓰기UNKNOWN·재전송0, 기존STDIO/PTY 회귀 유지.

### Task 3 — 앱 수명의 단일 엔진 소유 (G1-c)

파일:
- 신규 `Sources/PlocDesktop/ConnectedWorkspaceCoordinator.swift`.
- 수정 `PlocDesktopApp.swift`, `AgentWorkspaceModel.swift`.
- 신규 `tests/PlocDesktopTests/ConnectedWorkspaceTests.swift`.

```swift
// coordinator의 앱 내부 책임 계약. 사용자 설정/상태는 ObservableObject로 투영한다.
@MainActor final class ConnectedWorkspaceCoordinator: ObservableObject {
    func register(repository: URL, codex: URL) async throws
    func client() throws -> RuntimeWorkspaceClient
    func stopSharing() async
    func prepareToQuit() async -> Bool
}
```

- [x] engine factory/CLI/listener spy를 주입하고 등록만으로spawn0·새viewclient2개라도engine 생성1회인 회귀를 먼저 만든다.
- [x] coordinator가 새 local engine/facade/repository ID를 소유하고 Mac의 `AgentWorkspaceModel`에는 client/repositoryID만 전달한다. `loadRuntime`이 두번째facade/engine을 만들지 않도록 injected 경로를 검증한다.
- [x] owner와projection의 Quit 책임을 분리한다. injected ViewModel의detach가 소유engine을 종료하지 않으며 appdelegate가 coordinator를 한 번 drain한다. 기존legacy 종료 동작은 유지한다.
- [x] coordinator/legacy/parallel에 같은 정규 lock URL을 주입한다(기존 기본값은 TMPDIR/PlocDesktopWorkspaceLocks). 같은 canonical Git 경로의 동시 writer는 차단한다. parallel lane은 별도 worktree 경로를 lease하므로 원본 root의 실행과 항상 충돌한다고 주장하지 않는다. 원본 root를 바꾸는 create/integrate의 실제 lease 구간을 별도로 시험한다. runtime 저장소 writer lock과 프로젝트 실행 lease를 혼동하지 않는다.
- [x] 실행: `swift test --filter ConnectedWorkspaceTests`, `swift test --filter RuntimeWorkspaceProjectionTests`. 기대: Mac/두projection 동일run·승인·receipt, 창닫기=유지, 명시Quit=수거, drain실패=종료미확인.

### Task 4 — 기존 페어링 모듈의 앱 연결 (G2-a)

파일:
- 수정 root `Package.swift`, `mobile/mac-pairing/Sources/PairingCore/PairingAuthority.swift`, `PairingRouter.swift`, `TLSIdentity.swift`, `TLSServer.swift`.
- 신규 같은 디렉터리의 `PairingRuntimeBridge.swift`, `WorkspacePairingBridge.swift`.
- 신규 `mobile/mac-pairing/Tests/PairingCoreTests/PairingPrincipalTests.swift`, root 테스트 의존성 추가.

```swift
public enum PairingSubmission: Sendable {
    case pairing(Data)
    case authenticated(deviceID: String, body: Data)
}
public protocol PairingRuntimeBridge: Sendable {
    func handle(_ body: Data, deviceID: String) async throws -> Data
}
```

- [x] `submitVerified`에 wrong-key/body변조/nonce재사용/자기신고ID변조 시험을 작성한다. 기존 `submit` 호환경로가 nonce를 한번만 소비함을 확인한다.
- [x] concrete host를 기존 `SyntheticPairingBridge`로 감싸고 신규shared bridge를 주입한다. standalone `PairingHost/HostMain.swift`는 기존합성실행 그대로다. 실제앱에서 `SyntheticPairingExecution`을 만들지 않는다.
- [x] root Package target과 필요한테스트 의존성을 추가하고 macOS15 API availability를 적용한다. root 최소14를 올리지 않는다. 실제listener는 아직공유OFF다.
- [x] 메모리bridge/router 시험으로 인증 전 실작업접근0·wrongstore/commandmethod거절을 확인한다. 이 단계에는 ACL이없으므로 shared bridge는 모든실데이터/제어를 차단하는 compiling stub에서 시작한다.
- [x] 실행: `swift test --package-path mobile/mac-pairing --filter PairingPrincipalTests`, `swift test --package-path mobile/mac-pairing`. 기대: 기존pairing/QR회귀 유지·등록기기principal일치·TLS프로토콜변경0. 기존root/macOS14 컴파일 검사는Task9에 포함한다.

### Task 5 — 접근 정책과 최종 접수 경계 (G2-b)

파일:
- 신규 `mobile/mac-pairing/Sources/PairingCore/WorkspaceAccess.swift`.
- 신규 `Sources/PlocRuntimeProtocol/RuntimeCommandAdmission.swift`.
- 수정 `Sources/PlocRuntime/RuntimeOperationsHost.swift`: public execute(_:admission:) 전달과 remote allowlist/inFlightCommands/archive 정지 회계 유지.
- 수정 `InProcessRuntimeHost.swift`, `WorkspacePairingBridge.swift`.
- 신규 `tests/PlocRuntimeTests/RemoteAdmissionTests.swift`, `mobile/mac-pairing/Tests/PairingCoreTests/WorkspaceAccessTests.swift`.

- [x] permission 없음/read-only/read+respond/read+interrupt의권한표를 시험한다. scope대체·generation누락·일치하지않는기기·다른workspace의조회/receipt/실행 모두실데이터0/제어0이다.
- [x] policy파일의 version/상한16기기·workspace결합·중복key·손상·atomic저장/실패를 구현한다. 기존기기승인을workspace권한으로자동승격하지않는다.
- [x] `InProcessRuntimeHost.execute`에 admission을 받는 overload를 추가한다. 기존 `RuntimeHost.execute`/trusted local호출의계약은유지한다. remote answer/interrupt의receipt접수transaction직전gate검사를구현한다.
- [x] 결정적barrier로①입장ticket발급후회수②접수commit직전회수③접수commit후회수④Mac/Android동시응답을교차시킨다. lock안await가없음을코드로검토한다. 마지막provider writer의scope검사를건너뛰지않는다.
- [x] 실행: `swift test --filter RemoteAdmissionTests`, `swift test --package-path mobile/mac-pairing --filter WorkspaceAccessTests`, `swift test --filter RuntimeApprovalTests`. 기대: 회수완료후새접수0, 접수후회수는기존receipt조회, 같은승인효과최대1, ACL저장실패는공유중지/성공표시0.

### Task 6 — 공개용 frame·오류·출력 coverage (G3-a)

파일:
- 신규 `mobile/mac-pairing/Sources/PairingCore/MobileWorkspaceProjection.swift`.
- 수정 `mobile/mac-pairing/Sources/PairingCore/WorkspacePairingBridge.swift`, `mobile/mac-pairing/Sources/PairingCore/TLSServer.swift`.
- 신규 `mobile/mac-pairing/Tests/PairingCoreTests/MobileProjectionTests.swift`.
- 수정 `mobile/android/client/src/main/kotlin/dev/nemory/ploc/client/RuntimeModels.kt`, `RuntimeCodec.kt`, `AuthenticatedRuntimeTransport.kt`.
- 수정 `mobile/android/client/src/test/kotlin/dev/nemory/ploc/client/SharedWorkspaceContractTest.kt`, `RuntimeClientTest.kt`.

- [x] 내부 run에 개인 경로/provider 설정/token을 대신하는 합성 sentinel을 넣고, 허용 DTO 이외의 값이 frame에 나오면 실패하는 시험을 작성한다. 출력 본문은 사용자가 공유한 내용으로 구분하며 자동 비밀 제거를 수용 조건으로 두지 않는다.
- [x] 같은 workspace의 task/run 대응에서 필요한 field만 구성한다. 승인 scope/대상 설명/typed wireID/Swift Date를 유지하고 schema/capability/mode/accessGeneration을 대조한다.
- [x] 오류 envelope를 추가해 미인증403과 인증 뒤 runtime 실패를 구분한다. staleRevision은 재조회, storageBlocked는 입력 차단, accessChanged는 권한 재조회, unsupported는 Mac 확인으로 연결한다. 모든 경우 자동 execute는0이다.
- [x] Kotlin 모델에 access/coverage를 추가하고 purged 갱신에서 output cache를 지운다. frame/승인 상한을 넘으면 일부 대상만 표시해 허용하지 않는다. state/events/receipt마다 read 권한을 확인한다.
- [x] 실행: `swift test --package-path mobile/mac-pairing --filter MobileProjectionTests`, Android `:client:test --tests dev.nemory.ploc.client.SharedWorkspaceContractTest`와 `RuntimeClientTest`. 기대: 기존 합성 호환, 미지원 mode 차단, 원문 scope 유지, purge 뒤 cache0.

### Task 7 — 영속 pending과 기능별 입력 (G3-b)

파일:
- 신규 `mobile/android/client/src/main/kotlin/dev/nemory/ploc/client/PendingCommandStore.kt`.
- 신규 `mobile/android/app/src/main/kotlin/dev/nemory/ploc/android/FilePendingCommandStore.kt`.
- 수정 client의 `RuntimeClient.kt`, app의 `WorkspaceViewModel.kt`, `WorkspacePresentation.kt`, `WorkspaceScreen.kt`, `AndroidDeviceIdentity.kt`(store 주입 연결만).
- 신규 `mobile/android/client/src/test/kotlin/dev/nemory/ploc/client/PendingRecoveryTest.kt`.
- 신규 `mobile/android/app/src/test/kotlin/dev/nemory/ploc/android/SharedWorkspacePresentationTest.kt`, `FilePendingCommandStoreTest.kt`.
- 수정 같은 app 테스트 디렉터리의 `WorkspaceRefreshTest.kt`, `ConnectionLifecycleTest.kt`.

- [x] in-memory store에 save/clear 실패와 재생성을 주입하고, POST 직후 응답 유실 → client 재생성 → 같은ID 조회 시험을 작성한다. 본문/secret이 파일에 저장되면 sentinel 검사로 실패시킨다.
- [x] §8의 저장 순서·파일 상한·atomic replace/readback을 구현한다. pending이 있을 때 mode/pairing으로 덮지 않는다. runID/commandID/hash/host/store 불일치에서 입력을 차단한다.
- [x] `canStartTask/canRespond/canInterrupt`를 구현하고 read-only에서도 목록·출력·재조회를 쓸 수 있게 한다. 실제 모드는 합성 start를 보내지 않으며 오프라인 합성 체험의 start는 유지한다.
- [x] ON_STOP/저장 중 취소·동시 두번 누르기·clear 실패·notFound·403·host 교체·secret 화면 제거를 회귀로 고정한다. polling의 단일Job/2·10초/backoff를 유지한다.
- [x] 실행: Android `:client:test :app:testDebugUnitTest`. 기대: 기존/신규 JVM 회귀가 실제 실행되며 복구 후 POST 증가0·결정 효과1이하·secret 저장0. 건수는 실제 XML에서 세며 과거49개를 이번 결과로 재사용하지 않는다.

### Task 8 — Mac 등록·공유·회수 UI (G4)

파일:
- 신규 `Sources/PlocDesktop/MobileConnectionView.swift`.
- 수정 `Sources/PlocDesktop/ConnectedWorkspaceCoordinator.swift`, `PlocDesktopApp.swift`, `TaskWorkspaceView.swift`, `AgentWorkspaceModel.swift`, `Resources/Info.plist`.
- 신규 `tests/PlocDesktopTests/MobileConnectionTests.swift`, 수정 `tests/PlocDesktopTests/ConnectedWorkspaceTests.swift`.

- [x] 미등록/등록됨·공유OFF/QR 표시/기기 등록만/read-only/control/저장 실패/회수됨/OS 미지원 상태의 projection 시험을 작성한다. 지원 action을 Mac 화면에도 주입한다.
- [x] 등록과 실제 작업 시작, 기기 등록과 workspace 공유, 공유OFF와 실행 중단을 다른 동작과 명시적 문구로 구현한다. 새 작업은 Mac에서 시작하고 기존 legacy 화면을 자동 전환하지 않는다.
- [x] read/respond/interrupt 편집은 저장 완료 뒤 확정 상태로 표시하고 처리 중 중복 조작을 막는다. 전체 회수와 공유OFF는 gate부터 닫는다. secret/QR 로그나 SavedState 저장을 추가하지 않는다.
- [x] Quit/drain 실패·창 재열기·IP/identity 변경 안내를 구현한다. GUI를 볼 수 없는 환경에서는 model 시험까지만 수행하고 native 배치/직접 조작은 G6에 남긴다.
- [x] 실행: `swift test --filter MobileConnectionTests`, `swift test --filter ConnectedWorkspaceTests`. 기대: view 재구성으로 engine/listener 증가0, 공유OFF 뒤 로컬run 유지, 양쪽 같은approval ID, 미지원OS에서 기존 작업 사용 가능.

### Task 9 — 합성 통합·빌드·문서 (G5)

파일:
- 신규 `tests/PlocDesktopTests/ConnectedWorkspaceIntegrationTests.swift`.
- 신규 `mobile/mac-pairing/scripts/verify-local-workspace.py`: loopback 전용 Python 표준 라이브러리 검증 driver.
- 수정 `README.md`, `mobile/android/README.md`, `mobile/android/IMPLEMENTATION.md`, `mobile/mac-pairing/README.md`, `docs/context/MASTER_PLAN.md`, `docs/context/decisions.md`, `docs/context/backlog.md`.
- `scripts/build-macos.sh`는 Phase0의 기존 root compile/link 확인 뒤, 검증 cache 분리를 위한 선택 scratch 옵션만 추가했다. bundle/helper/로컬 ad-hoc strict 서명 순서는 유지하고 최종 release로 확인했다. 초기 계획의 별도 사전 release 대신 이 최종 검증으로 한정한다.

- [x] 앱 coordinator를 합성 execution으로 만들고 별도 새 fake client가 router에 state/events/receipt/허용 응답을 보내는 통합 시험을 추가한다. UI callback 복사 대신 양쪽 client가 동일 task/run/receipt를 보게 한다.
- [x] 새 loopback driver는127.0.0.1·새0700temp·명시 합성 executable만 받고 개인HOME/실제CLI/외부bind/기존 저장소를 거절한다. TLS/nonce/서명을 통과해 응답 유실 → receipt 조회만 복구·read-only·회수·호스트 재시작을 검사한다. AVD/ADB/휴대폰은 사용하지 않는다.
- [x] §11 집중/전체 검증을 순차 실행한다. 이번 fixture가 소유한 프로세스/키/QR만 정리하고 잔존0을 기록한다. 기존 AVD/SDK/개인 기록은 보존한다.
- [x] 미실행 실기/실제CLI/native UI를 구분해 IMPLEMENTATION에 기록한다. “실제 작업용 구현”과 “실제 모델 검증 완료”를 구분한다. 마켓 AAB/키/계정/공증은 실행하지 않는다.
- [x] `git diff --check`·로컬 링크/ctx·기존 변경 보존·비밀값 미포함을 확인해 G5를 닫는다. G6 미실행이면 공개 배포/일반 개인 저장소 자동 이전을 활성화하지 않는다.

### 구현 증거 대응 — 2026-10-30

Task0는 `RemoteWorkspaceContractTests`/JVM `SharedWorkspaceContractTest`·Phase0 문서, Task1~2는 `RuntimeLocalWorkspaceTests`/`RuntimeSharedQuotaTests`/`RegisteredProcessTests`/`RegisteredManifestTests`, Task3은 `ConnectedWorkspaceTests`와 기존 projection/lease 회귀, Task4~6은 standalone34개·`RemoteAdmissionTests`·mobile projection/bridge, Task7은 Android client62+app20 XML, Task8은 owner/model/통합12개, Task9는 전체 회귀·TLS loopback·release·ctx/공백/보존 audit를 근거로 한다. 50개 체크는 해당 구현·합성 범위를 뜻하며 native 배치·macOS14 실제 실행·Keystore/폰/실LAN·설치CLI는 G6에 남긴다. 상태·건수 정본은 [실제 기록](m7-mobile-workspace-implementation.md)이다.

## 11. 검증 명령과 단계별 완료 기준

아래는 계획의 검증 명령이다. 실제 최종 실행은 scratch를 분리하고 루트 전체에 `--no-parallel`을 명시했다. 조건별 결과·최초 병렬 실패·최종 집중 재검증은 [실제 기록](m7-mobile-workspace-implementation.md#실제-검증)을 따른다. 새 suite는 구현되어 실제 실행됐다.

```bash
swift test --filter RuntimeLocalWorkspaceTests
swift test --filter RegisteredProcessTests
swift test --filter ConnectedWorkspaceTests
swift test --filter RemoteAdmissionTests
swift test --filter ConnectedWorkspaceIntegrationTests
swift test --package-path mobile/mac-pairing
```

Android JVM/build는 현재 README의 환경을 사용한다. 휴대폰·에뮬레이터를 켤 필요가 없다.

```bash
export JAVA_HOME='/Applications/Android Studio.app/Contents/jbr/Contents/Home'
export ANDROID_HOME="$HOME/Library/Android/sdk"
./mobile/android/gradlew --no-daemon -p mobile/android \
  :client:test :app:testDebugUnitTest :app:verifySyntheticApk :app:lintDebug
```

마지막에 영향 범위의 전체 회귀와 release build를 한 번 수행한다.

```bash
swift test
python3 -m unittest discover -s tests -v
bash scripts/build-macos.sh
python3 mobile/mac-pairing/scripts/verify-local-workspace.py
bash -n scripts/ctx.sh
bash scripts/ctx.sh status
git diff --check
```

root의 macOS14 deployment 설정으로 compile/link가 유지되는지 확인한다. 실행 host가15뿐이라면 **macOS14 실행 미검증**을 남긴다. 공통 Swift DTO가 추가되므로 `swift test --package-path mobile/ios`로 iOS 호환도 확인하되 모바일 제어/PTY를 확장하지 않는다. 캐시/SDK/네트워크 문제로 못한 검증은 원인과 명령을 기록하며 과거 결과로 채우지 않는다.

| 단계 | 완료 조건 | 실기 필요 여부 |
|---|---|---|
| G0 | 신구 계약/hash/권한 fixture 일치 | 불필요 |
| G1 | local 저장소·등록 process·단일 owner·기존 legacy 회귀 | 불필요, 합성 provider 사용 |
| G2 | 인증/권한 분리·회수/동시 접수 경합 | 불필요, barrier/실패 주입 |
| G3 | mode별 입력·영속 pending의 재송신 없는 복구 | 불필요, JVM/파일 시험 |
| G4 | Mac UI/model·창/Quit 책임 분리 | model은 불필요, 직접 조작은 G6 |
| G5 | 같은 engine의 TLS loopback 합성 통합·build/lint/회귀 | 불필요. Keystore/실LAN의 대체 증거가 아님 |
| G6 | 사용자 재개 후 새 Mac UI·Android/Keystore/LAN·허용한 실제CLI | 필요, 현재 보류 |

## 12. 실패 사례와 수용 조건

| 조건/주입 지점 | 필수 결과 | 시험 |
|---|---|---|
| 등록만/프로세스 재시작 | CLI0·공유OFF·runtime 식별자 유지 | RuntimeLocalWorkspace/ConnectedWorkspace |
| 미등록 경로/디렉터리 교체/symlink/UID 불명 | 기존 기록 유지·GO0 | RuntimeLocalWorkspace/RegisteredProcess |
| legacy 기록/같은Git root의 다른writer | 이전tasks 불변·중복 시작0 | RuntimeLocalWorkspace/ConnectedWorkspace |
| ACL 손상/저장 실패/미지원version | 실데이터 공개0 또는listener 중지·성공 표시0 | WorkspaceAccess/MobileConnection |
| 기기등록만/read-only | 목표/출력 비공개 또는조회만 허용·제어0 | WorkspaceAccess/MobileProjection |
| 기기A의 B-ID 주장/다른workspace run 지정 | 검증된principal과scope로 거절 | PairingPrincipal/RemoteAdmission |
| 회수와commit 전후/공유OFF 중 지연POST | 회수 완료 후 새접수0·접수된receipt 사실 유지 | RemoteAdmission |
| Mac/Android 동시 승인 | 결정 효과 최대1·패자는 재조회/기존receipt | RuntimeApproval/Integration |
| pending 저장 실패/저장 중STOP | POST0·secret 수명 유지 | PendingRecovery/ConnectionLifecycle |
| POST 뒤 응답 유실/Android 재생성 | 같은ID/hash/run 조회·자동 재송신0 | PendingRecovery/Integration |
| receipt 불일치/notFound/clear 실패 | 새 제어 차단·복구 사실 구분 | PendingRecovery |
| 4KiB+1 goal/65run/1MiB 초과frame | 명시 거절·기존조회 유지·무표시 잘라내기0 | LocalWorkspace/Contract |
| 출력purge/tombstone/대형승인 | cache 삭제/누락 표시·일부 대상의 허용0 | MobileProjection/RuntimeClient |
| 기기회수/작업중단/창닫기/Quit | 동작별 의미 구분·공유 중지는 실행 유지·Quit는drain | ConnectedWorkspace/MobileConnection |
| API인증/로그인 불명/CLI 부재 | 명시 실패·과금API/다른provider 자동전환0 | CodexAdapter/RegisteredProcess |

관측값은 engine 수/prepare/GO/POST/receipt 조회/승인 효과/회수 후 접수와 단계별 시간이다. 원문goal/답변/QR/endpoint/비밀값 로그는 추가하지 않는다. 새 원격analytics/크래시SDK/모델 호출은 필요하지 않다.

## 13. 실기를 재개할 때의 최소 확인 (G6)

지금 실행하지 않는다. 사용자 재개 요청 시 대상 기기/프로젝트/모델 사용과 비용 경계를 확인한다. 휴대폰 화면·카메라 영상·ADB UI 읽기 거부도 유지한다.

1. 새 합성root/모델 없이 Mac의 신규 설정·read-only/control 권한·회수·공유OFF를 직접 확인한다. Android는 사용자 직접 조작/결과 확인 또는 별도 허용한 방법을 쓴다.
2. Android 프로세스 종료 후 receipt 복구·LAN 단절/복귀·Mac 재시작 후 공유OFF·IP/인증서 변경의 재페어링을 확인한다. 재시도 효과 증가0을 Mac의 비밀값 없는 메타데이터로 대조한다.
3. 명시 허용 후 새 일회용 Git 프로젝트·기존 본인 로그인으로 Codex를1회 실행한다. Mac 시작 → Android 출력 → 질문/승인1회 → Mac 동일run 반영 → 종료를 확인한다. 실제 비용/개인 프로젝트를 합성 시험의 연장으로 자동 사용하지 않는다.
4. QR 속도·초점 A/B·TalkBack·다른 기기는 별도 보류 검증이다. G6 기본 기능 성공을 성능 개선 증거로 쓰지 않는다.

G6 뒤에도 공개용 기록 paging·Mac 배포/서명 공증·Android release/AAB/서명·개인정보/심사 접근·계정별 테스트 조건은 [출시 준비 검토](../mobile/android/IMPLEMENTATION.md#마켓-출시-준비-검토--2026-10-29)의 후속이다.

## 14. Claude 검토 보완과 병렬 구현 계약

최초 Claude 판정은 READY_WITH_FIXES였고 P1 4건/P2 조건을 반영한 뒤 **재검토 READY**를 받았다. [검토 원문](m7-mobile-workspace-claude-review.md)의 추가 Phase0 조건5개도 §14.5에 반영한다. 이 절은 이전 절의 요약보다 구체적인 구현 기준이며 제품 코드는 아직 바꾸지 않았다. 계획 검토 통과와 제품 검증 통과를 구분한다.

### 14.1 receipt 해시 방식과 질문 응답

현재 호스트의 answers 포함 command는 epoch 메모리 키의 HMAC을 사용한다. 그 키를 Android에 전달하거나 secret 명령을 일반 SHA로 바꾸지 않는다. host-only decision digest도 그대로 유지한다.

새 `RuntimeReceipt`에는 다음 optional Codable field를 추가한다. 새 receipt는 반드시 값을 채우고 기존 JSON receipt는 누락을 nil로 읽는다. SQLite payload BLOB 안의 Codable 확장이므로 SQL schema6은 바꾸지 않는다. 누락된 과거 값을 추측해 backfill하지 않는다.

```swift
public enum RuntimePayloadHashScheme: String, Codable, Sendable {
    case sha256, epochKeyed
}
// RuntimeReceipt에 추가할 field
// payloadHashScheme: RuntimePayloadHashScheme?
// commandKind: RuntimeCommand.Kind?
// acceptedServiceEpoch: UUID?
// 기존 approvalID는 질문/승인 결합에 재사용한다.
```

모바일 receipt DTO에도 세 field와 기존 `approvalID`를 추가한다. 새 shared 모드는 `receiptHashSchemesV1` capability를 요구한다. 질문 응답이 있는 구형 remote host에 이 capability가 없으면 질문 응답을 막고 Mac/host 업데이트를 안내한다. 기존 오프라인 합성 체험의 SHA 계약은 별도 mode로 유지한다.

| command | 호스트 저장 hash | Android 대조와 pending |
|---|---|---|
| interrupt·answers 없는 승인/거절 | sha256 | canonical SHA + commandID/runID/kind/접수 epoch, 승인일 때 approvalID도 대조 |
| answers가 있는 질문 응답 | epochKeyed | hash는 호스트의 opaque64자리 값이다. commandID/runID/kind/approvalID/acceptedServiceEpoch를 전송 전 tuple과 대조하고 인증한 동일 host/storage/workspace의 응답만 수용. hash 자체의 동일성을 검증했다고 표현하지 않음 |

epochKeyed의 pending에는 scheme과 tuple만 저장하고 payloadHash는 null이다. secret/answers/인코딩한 body/secret의 unkeyed hash를 저장하지 않는다. 재시작 뒤 다른 현재 epoch에서 과거 receipt를 조회해도 acceptedServiceEpoch는 원래 값이어야 한다. 같은 ID/서로 다른 answers의 dedup 충돌과 결정 효과1회는 호스트 HMAC 회귀로 검증한다. client가 임의로 HMAC을 계산하거나 새 command를 재송신하지 않는다.

receipt를 만드는 `RuntimeJournal.accept/claimApproval` 및 operation 경로마다 실제 hash 방식/command kind/접수 epoch를 정확히 전달한다. approval 동시 경합에서 다른 commandID의 기존 receipt가 반환되면 현재 command의 성공으로 수용하지 않는다. `alreadyDecided` 오류로 상태 재조회를 안내하되 14.2의 authoritative 접수 판정을 따라 pending을 처리한다.

수용 시험: 빈/비어 있지 않은 answers, secret 질문, 다른 commandID/run/approval/epoch, 같은 ID의 다른 answers, POST 응답 유실 뒤 host/client 재생성, 구형 scheme 누락, 오프라인 합성 호환을 Swift golden/JVM/호스트 경계에서 각각 확인한다.

### 14.2 오류의 접수 여부와 pending 해제

인증된 오류 envelope의 최소 계약은 다음과 같다. read 오류는 commandID가 없으며 mutation의 pending 해제 근거로 쓰지 않는다.

```json
{
  "error": {
    "code": "staleRevision",
    "commandID": "11111111-1111-4111-8111-111111111111",
    "acceptance": "rejectedBeforeCommit"
  }
}
```

- acceptance는 `rejectedBeforeCommit | uncertain`이다. 기본값은 uncertain이다. 단순히 오류 code 이름이나 HTTP200/403을 보고 미접수를 추정하지 않는다.
- rejectedBeforeCommit은 **같은 journal/commandID의 기존 receipt가 없고 이전 in-flight 접수도 없음을 host가 확인한 뒤**, 첫 accept/claim transaction 시도 전에 거절한 경로만 만든다. 재송신/중복 ID에 이미 receipt가 있거나 조회가 실패하면 이 판정을 내리지 않는다. 같은 command ID의 과거 접수까지 미실행으로 오판하지 않기 위한 조건이다.
- staleRevision/형식/미지원 동작/accessGeneration 오류라도 bridge 단독 검사로 원래 commandID의 미접수를 증명하지 못하면 uncertain이다. facade/host가 검증한 typed failure만 authoritative 판정으로 전달한다. ACL 권한이 없어 조회 자체가 금지된 경우에도 기본은 uncertain이다.
- transaction 시작/commit/claim 뒤 settle 실패, SQLite 오류, 응답 유실, timeout은 uncertain이다. claim 뒤 오류를 미접수로 표시하지 않는다.
- Android는 인증된 같은 host/store의 응답이고 commandID가 pending과 일치하며 authoritative rejectedBeforeCommit인 경우에만 pending을 지우고 재조회한다. 일반 실패에서 notFound만으로 지우지 않는 기존 규칙을 유지한다. 새 command 전송은 사용자의 새 행동이며 자동 재POST0이다.
- clear 실패는 기존 terminal receipt와 같은 보수적 정리 실패 상태로 남긴다. read 권한 회수로 자기 receipt를 조회할 수 없으면 Mac에서 확인한 뒤 로컬 기록을 명시적으로 버리는 경로만 제공한다.

수용 시험: 접수 전 staleRevision → pending 해제/재조회, claim 후 저장 오류 → pending 유지/효과 재송신0, 같은 ID의 이전 receipt 뒤 늦은 거절 → 미접수 판정 금지, 틀린 commandID/다른host 오류 → pending 유지, Mac/Android 동시 승인 패자 → 현재 command의 성공으로 둔갑0.

### 14.3 facade·등록·수명 보완

- `RuntimeOperationsHost.execute(_:admission:)`를 public으로 추가해 모듈 밖 PairingCore가 사용한다. `host`의 internal 접근 수준을 넓혀 우회시키지 않는다. facade와 bridge에서 answerApproval/interruptRun만 허용하고 workspace/parallel mutation·purge·terminal을 거절한다. inFlightCommands/archiveSuspended 회계를 유지한다.
- answerApproval은 등록 프로젝트 정체성을 재검사한다. interrupt는 이미 소유한 run을 멈추는 복구 동작이므로 프로젝트 이동/교체만으로 막지 않는다. 미인증/권한 없는 기기의 중단은 여전히 거절한다.
- coordinator/legacy/parallel에는 동일 canonical lock URL을 주입한다. 원본 root와 독립 worktree의 lease는 다른 자원이다. 동일 경로 충돌만 배타성을 주장하고, create/integrate가 원본 root를 잡는 구간은 별도 회귀로 확인한다.
- coordinator는 `App.init`/app delegate 수명의 단일 owner다. window.task에서 만들지 않는다. 재열기는 client 재연결이며 새 engine 생성이 아니다. Quit는 gate/listener 닫기 → 기존 legacy/parallel의 prepareToQuit와 연결 engine drain을 각 owner에 한 번씩 요청 → 전체 저장/수거 결과를 합쳐 종료 판정한다.
- 실제 모드 environment는 SSH_AUTH_SOCK과 PLOC_TEST_*를 제거한다. node shim은 로컬 toolPaths로 확인한 node 경로를 PATH에 명시한다. manifest dev/inode는 지정한 CLI/shim의 검사이며 interpreter/의존 파일 전체 검증을 주장하지 않는다.
- C manifest는 spawn 전에 최대4096bytes를 pipe에 모두 쓰고 writer를 닫는다. FD5를 posix_spawn adddup2로 전달하고 registered 모드는 PLOC_TEST_*를 전혀 참조하지 않는다. argv cwd/executable과 manifest 문자열을 byte 단위로 대조한다. READY 전 FD5에 CLOEXEC를 설정하고 GO 뒤 검사를 마친 뒤 exec 전 닫는다. 경로 검사와 exec 사이의 동일 UID 교체 경합은 잔여 한계로 남긴다.
- PairingAuthority.revoke를 호출하기 전에 deviceID의 gate를 먼저 무효화한다. gate는 identity 등록 유효성+ACL generation+공유ON을 모두 확인한다. macOS14에서 사용 가능한 NSLock을 쓰며 provider await를 lock 안에 두지 않는다. 동기 commit/fsync 동안 회수가 잠시 대기할 수 있음을 UI/시간 측정에서 구분한다.
- 중첩 package 경로 target과 macOS14 availability는 Phase0에서 최소 compile spike로 먼저 확인한다. 실패하면 병렬 구현을 dispatch하지 않고 owner가 경계를 수정한다. PairingCoreTests는 standalone package에서 실행하며 root filter의0개 시험을 통과로 세지 않는다.
- 실제 기능 검증 G6에는 ad-hoc 재빌드에 따른 방화벽 허용 dialog도 포함한다. 자동 방화벽/OS 보안 설정 변경은 하지 않는다.

### 14.4 같은 checkout의 병렬 작업 소유권

새 세션과 subagent의 추론 강도는 모두 xhigh다. 새 세션은 프로젝트의 local checkout으로 만들고 전체 대화 fork는 하지 않는다. subagent는 `fork_turns: none`에 문서 경로·고정 계약·소유 파일·검증/보류 조건만 전달한다. 별도 채팅을 여러 개 만들어 병렬 수정하지 않는다.

| 단계/담당 | 독점 수정 파일 | 작업/합류 조건 |
|---|---|---|
| Phase0 / 새 세션 owner, 순차 | root Package.swift, Sources/PlocRuntimeProtocol/**, PlocProcessSupport.h, runtime facade/RuntimeLocalWorkspace public 계약 stub, shared-* fixture, Swift/Kotlin 계약 시험·Kotlin DTO 최소 선언, PairingCore TLSIdentity.swift/TLSServer.swift의 availability 표시만, docs/context/** | Task0 + receipt/error/admission/C manifest와 §14.5 고정. 임시 compiler stub은 unsupported로 차단하고 최종 구현 전 제거. root/standalone이 compile되고 계약 시험이 실행되는지 확인 후 worker dispatch |
| Phase1-A / runtime agent | Sources/PlocRuntime/**, Sources/PlocProcessSupport/spawn.c, Sources/PlocPTYLauncher/main.c, tests/PlocRuntimeTests/**(고정 계약 시험 제외) | Task1/2와 Task5 host/facade. C/Swift launcher 단일 owner. Protocol/헤더 변경 필요 시 직접 고치지 않고 owner에게 요청 |
| Phase1-B / pairing agent | mobile/mac-pairing/Sources/PairingCore/**, mobile/mac-pairing/Tests/**, 해당 package의 새 검증 script | Task4/5 ACL/gate/Task6 Swift. symlink Sources/PlocRuntime·Protocol/Core에는 쓰지 않음. 고정 계약/fake bridge 기준으로 작업 |
| Phase1-C / Android agent | mobile/android/**(Phase0 고정 계약 fixture/시험의 변경은 협의) | Task6 Kotlin/Task7. root Swift/공유 fixture/문서에는 쓰지 않음 |
| Phase2 / owner, 순차 | Sources/PlocDesktop/**, Resources/Info.plist, build-macos.sh, 통합 시험/문서 | A·B·C 결과 검토 → Task3/8 UI/owner → Task9 통합/전체 회귀. 마지막 native/실기 한계 기록 |

- Phase0가 끝나면 runtime public stub 파일의 수정 소유권을 A에게 넘긴다. owner와 A가 같은 파일을 수정하지 않는다. Swift 공통 계약을 바꿔야 하면 B/C를 경계에서 멈추고 계약을 갱신한 뒤 재개한다.
- build cache는 owner가 만든 별도0700 임시 root 아래 owner/runtime/pairing 경로로 나눈다. 각 `swift test/build`에 `--scratch-path <담당경로>`를 지정하고 로그에 실제 경로를 기록한다. 이를 worktree라고 부르지 않는다.
- scratch 분리는 cache/lock 충돌만 막는다. standalone package가 공통 엔진 소스를 symlink로 읽는 사실은 바뀌지 않으므로 **A가 소스를 수정 중일 때 B의 공통 엔진 포함 빌드를 돌리지 않는다.** owner가 선언한 compile 가능한 checkpoint에서 A 편집을 멈추고 B 시험을 실행한다. Android JVM 시험은 이 자원과 독립적으로 실행 가능하다.
- root 전체 Swift/build 검증은 owner만 수행한다. worker는 소유 범위의 실패 회귀/집중 시험 결과·남은 오류·실행하지 않은 검증을 보고한다. 다른 worker의 수정을 되돌리거나 고치지 않는다.
- Phase2에서 파일별 diff/실제 시험 출력을 검토하고 합류한다. Claude의 계획 판정은 제품 코드가 안전하거나 합성/실기를 통과했다는 증명이 아니다. G6/실제 모델/개인 프로젝트/서비스/외부 비용/배포/Git 보류를 그대로 유지한다.

### 14.5 재검토의 Phase0 필수 고정 조건

Claude 재검토 A의5개는 구현 시작 차단 문제가 아니라 **worker 배정 전 owner가 고정·검증할 계약**이다. Phase0 결과에 API/정책/시험 이름과 실제 실행 개수를 기록한다.

1. **중단 권한 거절의 효과0.** 기존 interrupt의 journal 저장 실패 catch는 소유 run을 중단한다. admission 거절을 이 catch로 흘리지 않는다. body 실행 전 거절은 밖에서 전파하고, 실제 저장 실패 때만 기존 stop/revoke 복구를 수행한다. 회수 barrier 시험은 run이 계속 running이고 `handle.interrupt` 호출0임을 단언한다.
2. **누적 quota와 응답 여유.** 현 journal은 일반 입력 receipt+operation receipt 합계256, 승인256개/인코딩 payload+행당512bytes 합계256KiB, 소유 중단/삭제 receipt 총512, 실행64개의 별도 hard limit을 가진다. 삭제·상한 확대 없이 shared 모드의 새 시작 차단 threshold와 표시를 Phase0에서 결정표/fixture로 고정한다. 기본 검토안은 일반 receipt224개·승인224개·승인 합계224KiB에서 새 시작을 막아 각32단위 여유를 남기는 것이다. 실제 채택값과 경계 시험을 기록한 뒤 worker를 배정한다. 이 여유는 한 run의 무제한 질문을 보장하지 않는다. hard limit에서 `quotaExceeded`와 Mac 복구 안내를 표시하며 기록을 지우거나 새 저장소를 자동 만들지 않는다. Task1 시험은 run수64 이전의 각 quota, threshold 직전/직후, 남은 응답 허용과 hard quota 거절, 소유 중단 여유를 확인한다. 기존 출력/디스크 여유 검사는 그대로 적용한다.
3. **오류 집합과 접수 판정.** 현재 `RuntimeFailure`의 `notReady/unsupported/versionMismatch/payloadTooLarge/malformed/handshakeRequired/connectionLost/invalidScope/staleEpoch/staleRevision/conflict/workspaceBusy/notFound/storageBlocked/quotaExceeded` 전부와 새 `accessChanged/alreadyDecided`를 Swift/Kotlin golden에 포함한다. 코드와 acceptance는 독립이다. 각 throw 지점의 §14.2 증명 여부를 표로 고정하고, 알 수 없는 code/누락된 acceptance는 uncertain으로 입력을 막는다. host가 다른 command의 approval receipt를 발견하면 현재 command의 성공 receipt로 반환하지 않고 `alreadyDecided`를 만든다. 현재 commandID의 기존 receipt·in-flight 없음과 claim 전임을 확인한 경우에만 rejectedBeforeCommit이다.
4. **typed admission 거절.** `commit(_ body:)`의 body 호출 이전만을 나타내는 전용 오류를 Protocol에 고정한다. `accessChanged` admission 거절은 body 실행 전만 발생하며 body/transaction/commit 오류를 이 형식으로 바꾸지 않는다. host가 두 실패를 확실히 분기할 수 있어야 하며 body 호출0/1, commit 실패, interrupt 복구의 별도 시험을 고정한다.
5. **availability 편집 인계.** Phase0 owner는 PairingCore `TLSIdentity.swift`·`TLSServer.swift`의 macOS availability 표시만 먼저 수정해 root macOS14 compile/standalone compile을 확인한다. 이후 두 파일의 전체 수정 소유권을 B에게 넘기고 owner는 Phase1 동안 편집하지 않는다. macOS14에서 실제 실행하지 못하면 compile 통과와 구분해 미검증으로 남긴다.
