# M7-R1 공통 실행 엔진과 후속 서비스 설계

2026-10-25 [client/page/status/전체 호환 archive의 실제 구현](m7-a3-client-validation.md)을 추가했다. 원문 없는 command scope/status와 revision에 고정한 exact byte page·호출별 오류 ID를 사용한다. 숨김 합성 UI만 연결했으며 native/일반 전환·대형 기록 성능 gate는 남는다.

2026-10-25 [고수준 명령/XPC facade](m7-a3-wire-validation.md)를 추가했다. 별도 journal schema 6은 실행 없는 operation receipt·병렬 확인을 보존하고 기존 event sequence를 유지한다. 호출자의 command ID/hash/scope/revision을 task/run 접수까지 전달하며 병렬 Git intent 뒤 재시도는 조회만 한다. 일반 UI 연결·큰 projection paging·전체 rollback/개인 저장소 전환은 남는다. 아래 이전 schema와 wire 미구현 문구는 당시 이력이다.

2026-10-25 [출력 첫 gate](m7-a3-output-validation.md)를 추가했다. 별도 journal은 schema 5이며 명시 purge/tombstone·reader lease·저장 예산/제어 reserve·관련 사본/화면 cache 무효화를 합성 검증한다. 고수준 single/parallel wire facade·일반 UI/전체 rollback·개인 저장소 전환은 남는다. 아래 ‘출력 미구현/schema 4’는 해당 시점 이력이다.

2026-10-25 후속 [병렬 정본과 숨김 합성 UI](m7-a3-parallel-validation.md)를 구현했다. 별도 journal은 schema 4이며 group stage/revision/event와 모든 lane·이전 review의 import/실행을 공통 host가 소유한다. 일반 앱/개인 저장소·고수준 wire/XPC·출력 purge/총 예산은 후속이다. 아래 단일 전환/병렬 미이전 문구는 해당 시점 이력이다.

작성일: 2026-10-22 KST, 방향 변경: 2026-10-25. **앱 내부 공통 엔진 우선으로 변경해 A1을 구현·합성 검증했다.** [현재 실제 결과](m7-a1-inprocess-validation.md)와 아래 §0을 우선한다.

후속 [A2 승인](m7-a2-approval-validation.md)·[Codex provider](m7-a2-codex-validation.md)·[Claude PTY](m7-a2-claude-validation.md)와 [A3 단일 작업 합성 UI](m7-a3-workspace-validation.md)를 구현했다. 일반 앱/개인 저장소·병렬 정본 이전은 아직이며 각 검증 문서가 실제 범위의 정본이다.
기존 Claude 1차 검토 후 보완한 서비스 전체 설계와 [G0 결과](m7-r1-g0-validation.md)는 보존한다. 실제 CLI/UI 이전·모바일·서비스 설치는 A1 완료에 포함되지 않는다.
[실행 계획](m7-r1-implementation-plan.md), [Claude 검토·반영 판단](m7-r1-claude-review.md), [상위 원격 설계](remote-access-design.md), [R0 결과](m7-r0-validation-results.md)를 함께 읽는다.

2026-10-25 [A3 첫 단위](m7-a3-workspace-validation.md)에서 단일 작업의 숨김 합성 UI를 엔진 정본에 연결했다. 앱이 `PlocRuntime`을 직접 소유하며 별도 journal만 schema 3이다. 단일 tasks.json import/hash/lock/호환 export·명시 Quit drain을 검증한다. 고수준 wire façade·병렬 multi-store 이전·출력 purge/총 예산은 남았으며 개인 저장소를 전환하지 않았다. 아래 표의 서비스 구조/전체 gate는 계속 후속이다.

## 0. 2026-10-25 변경 — 앱 내부 host 우선

[REMOTE-013](context/decisions.md#remote-013-인증서-없는-앱-내부-실행과-향후-서비스-분리)에 따라 아래 서비스 전체 목표를 **공통 엔진 → 앱 내부 → 모바일 → 후속 서비스**로 재배치한다. 아래 G0.5 이전/G1 보류 문구는 서비스 경로의 당시 조건이다.

- `RuntimeHost`는 UI/transport 없는 계약, `InProcessRuntimeHost`는 앱 프로세스에 둘 엔진 소유자다. `RuntimeCoordinator`는 기존 G0 서비스 bootstrap으로 유지해 미검증 서비스 capability를 늘리지 않는다.
- 첫 A1은 명시적 합성 root/주입된 실행기만 허용한다. 명령의 storage/epoch/workspace/revision·중복 ID를 확인하고 SQLite에 receipt/run/event를 원자 저장한 뒤 GO를 보낸다. 재연결은 조회이며 spawn을 만들지 않는다. 재시작의 미완료 실행은 UNKNOWN으로 보존하고 자동 실행/kill하지 않는다.
- DB는 합성 root의 `runtime.sqlite` schema 1이다. 기존 원문 DB·AgentTasks JSON·개인 저장소 import/전환은 하지 않는다. 시스템 CSQLite 의존성을 PlocRuntime에서 직접 사용하고 외부 패키지는 추가하지 않는다.
- A1은 bounded 합성 출력/receipt/snapshot/event부터 검증한다. 구조화 승인·실제 CLI 재개·live 출력·PTY 입력·개인 데이터 전환은 A2/A3의 별도 검증이다. 미지원 명령은 성공 receipt를 만들지 않는다.
- 앱 완전 종료 후 실행 유지/자동 로그인 기동은 제공하지 않는다. 창 닫기 정책과 엔진 소유 수명은 A3에서 함께 바꾼다. 잠금/잠자기/덮개 닫힘은 구분하며 잠금 중 지원은 새 구현의 실기 전 보장하지 않는다.
- 후속 S는 동일 엔진을 LaunchAgent/XPC로 옮기며 기존 peer requirement/UID·서명·등록/drain gate를 그대로 적용한다. 앱 내부 경로 때문에 서비스 보안을 끄지 않는다.

## 1. 목표와 범위

데스크톱 앱과 독립된 Mac 사용자 서비스가 CLI·PTY·workspace 잠금·작업 기록을 소유한다.
앱을 닫거나 다시 열어도 같은 살아 있는 실행을 조회하고 조작할 수 있게 한다.
서비스 재시작은 기록 조회와 불확실한 실행 판별까지 복구한다. CLI 부수효과의 exactly-once와 서비스 crash 뒤 PTY 재부착은 보장하지 않는다.

| R1에 포함 | 후속 단계에 남김 |
|---|---|
| 사용자 LaunchAgent, 로컬 XPC, headless Codex/Claude, 등록/해제, 앱 분리 | R2: relay/E2EE/페어링·기기 grant/회수·원격 인증 |
| command receipt, 출력 journal, 세대/승인 정체성, 취소·재시작 판별 | R3: 모바일 UI·PTY 입력 정책·전체 양방향 검토/인계 조작 |
| 기존 M1~M6의 로컬 검토/수정·경험·병렬 동작 보존 | R4: LTE/백그라운드·부하/장기 운영·배포/공증 |
| 앱 종료 중 유지, 서비스 부모/서명에 따른 권한 차이 검증 | 잠자기·덮개 닫힘·로그아웃·첫 로그인 전 실행 보장, GUI 원격 조작 |

아래는 R1 전체 목표 계약이다. G0 실제 구현 범위 외 신규 target/파일/스키마/명령은 **후속 제안**이며 현재 존재하는 API가 아니다.

## 2. 근거의 수준과 설계로 옮길 내용

| 근거 | 실제 확인 | R1의 판단 | 아직 증명하지 못한 것 |
|---|---|---|---|
| R0 1차 실기 | 잠금 뒤 두 CLI 새 프로세스/세션, 실제 거절·1회 허용, 정확한 재개, 모바일 30초 단절 후 출력 각 1회 | 원본 CLI·구독·headless PTY 경로를 유지 | Orca가 없는 LaunchAgent 부모·서명·TCC·독립 유지 |
| R0 후속 합성 13개 | 늦은/중복/상반 결정·scope 불일치·동시 12개·UNKNOWN·raw PTY 거절 | 제품 저장/어댑터 경계에서 같은 불변식을 재현 | 실제 CLI/모바일 방어·crash 내구성 |
| 고정 버전 대조군 | Codex 0.163.0/Claude 2.1.306 각 1턴, 전후 지문 일치/정상 종료 | 실행 manifest에 경로·버전·해시·기능 결과 저장 | 잠금 후 고정 버전 추가 반복. 사용자 제안으로 시작 전 보류 |
| Orca 고정 소스 | commit `fd8b2dc3a7c557be940e635327f461229cef1644`, 관련 소스/테스트 18개 정적 대조 | claim·세대 재확인·receipt·UNKNOWN·attach 분리 참고 | 테스트 실행 PASS, 설치 앱과 소스 동일성, Claude raw 키 안전성 |

Orca 소스 package는 1.4.214, 실기 설치 앱은 1.4.224다. 코드가 있다는 사실과 이번 환경에서 동작했다는 사실을 합치지 않는다.
원시 개인 로그·전체 세션/기기 ID·인증 파일은 설계·리뷰에 넣지 않는다.

### Orca에서 채택할 패턴과 제한

- [prompt claim](https://github.com/stablyai/orca/blob/fd8b2dc3a7c557be940e635327f461229cef1644/src/main/codex/codex-prompt-registry.ts#L171): 최초 결정만 현재 callback을 소유한다. Ploc에서는 메모리 claim만으로 끝내지 않고 durable 결정과 묶는다.
- [저장 전후 현재 세대 확인](https://github.com/stablyai/orca/blob/fd8b2dc3a7c557be940e635327f461229cef1644/src/main/codex/codex-structured-prompt-ownership.ts#L149): actor도 `await` 중 재진입하므로 저장 뒤 다시 검사한다.
- [receipt와 전달 미확인](https://github.com/stablyai/orca/blob/fd8b2dc3a7c557be940e635327f461229cef1644/src/main/native-chat/agent-session-wire/structured-agent-session-turns-prompt.ts#L133): 선택 저장과 CLI 전달/도구 완료를 구분한다. UI에 단일 `success`로 축약하지 않는다.
- [attach-only](https://github.com/stablyai/orca/blob/fd8b2dc3a7c557be940e635327f461229cef1644/src/main/daemon/daemon-pty-spawn-request.ts#L107): 붙기 요청에는 command/env/cwd가 없다. Ploc의 attach는 현재 서비스가 가진 FD에 대한 구독이며 새 프로세스를 만들지 않는다.
- [incarnation 확인](https://github.com/stablyai/orca/blob/fd8b2dc3a7c557be940e635327f461229cef1644/src/main/daemon/daemon-pty-adapter.ts#L153): 과거 프로세스의 늦은 exit로 새 실행을 종료하지 않는다.
- Orca의 장기 PTY daemon/cold restore·SDK·인증·relay 구현 전체를 이식하지 않는다. 서비스 crash 생존 broker는 R1에 추가하지 않는다.

## 3. 현재 코드와 이동 경계

| 현재 파일/동작 | R1 책임 |
|---|---|
| [AgentWorkspaceModel](../Sources/PlocDesktop/AgentWorkspaceModel.swift): 실행·저장·승인·Git 수집·UI 선택을 MainActor에서 조정 | 실행/검증/영속화를 runtime actor로 이동. 입력 초안·선택·경험 출처 왕복은 UI에 유지 |
| [CodexRPCConnection](../Sources/PlocDesktop/CodexRPCConnection.swift), [CodexSession](../Sources/PlocDesktop/CodexSession.swift): MainActor stdio, 8 MiB framer, 요청 timeout, 구독/검토 정책 검증 | UI 없는 adapter actor. 기존 기능 검증·bounded I/O·읽기 전용 제한을 보존 |
| [ClaudeTerminalSession](../Sources/PlocDesktop/ClaudeTerminalSession.swift): `LocalProcessTerminalView`가 CLI/PTY 소유 | 서비스가 PTY 소유. 앱은 `TerminalView`에 byte를 공급하고 사용자 입력/resize만 전송 |
| [AgentTaskStore](../Sources/PlocCore/AgentTaskStore.swift): 64 MiB JSON, fsync 후 rename, active를 load 시 unknown 처리 | 레거시 import/읽기 전용 호환용으로 유지. 새 서비스 저장소는 별도 SQLite actor. 연결 복귀에 legacy load를 호출하지 않음 |
| [AgentTask](../Sources/PlocCore/AgentTask.swift): 1 MiB 출력 tail·선택 세션/PID·시작 시각 | 기존 모델을 projection payload로 재사용. journal 원문/세대/receipt는 별도 타입 |
| [ParallelWorkspaceModel](../Sources/PlocDesktop/ParallelWorkspaceModel.swift), [ParallelWorktrees](../Sources/PlocCore/ParallelWorktrees.swift) | 서비스가 lane/integration 명령·lease·단일 저장 writer 소유. 현재 불변 patch·취소/새 통합 공간 계약 유지 |
| [PlocDesktopApp](../Sources/PlocDesktop/PlocDesktopApp.swift): 앱 종료 시 두 model의 stop/save 기다림 | 서비스 연결만 해제. 명시적 ‘모든 실행 중단’은 별도 동작 |
| [Package](../Package.swift), [build](../scripts/build-macos.sh) | 기존 Swift 6/macOS 14+, CSQLite, SwiftTerm 1.20.0 유지. target/helper/번들 서명 순서 추가 필요 |

`AgentWorkspaceModel`을 그대로 서비스에서 생성하거나 AppKit runloop를 숨겨 띄우지 않는다.
M2 context/검토 sandbox·M3 경험·M5 통합은 서비스 명령에서 같은 검증을 거친다. raw CLI 시작 API로 우회하지 않는다.
원문 수집용 `SQLiteDatabase`와 검색 UI는 서비스 분리 대상이 아니다.

## 4. 프로세스 구조와 로컬 IPC

```mermaid
flowchart TB
    UI[PlocDesktop: MainActor 화면/입력] <-->|인증된 로컬 XPC| Host[PlocRuntimeService: 사용자 LaunchAgent]
    Host --> Runtime[RuntimeCoordinator actor / workspace별 명령 직렬화]
    Runtime --> Journal[RuntimeStore actor: runtime-v1.sqlite]
    Runtime --> Codex[CodexAdapter actor / stdio]
    Runtime --> Claude[ClaudePTYAdapter actor / PTY master]
    Codex --> Child[원본 CLI + 소유 프로세스 그룹]
    Claude --> Child
    Runtime --> Existing[맥락/경험/Git·worktree 기능]
```

### 선택과 대안

- `SMAppService.agent(plistName:)`로 번들 내 사용자 LaunchAgent를 등록하는 경로를 선택한다. root daemon·sudo·로그인 토큰 복제는 없다.
- 로컬 통신은 `NSXPCConnection(machServiceName:)`/`NSXPCListener`를 쓴다. AF_UNIX/localhost HTTP를 동시에 지원하지 않는다. 파일 socket 인증·수명 관리와 웹 노출 표면을 늘리지 않는다.
- 별도 broker 없이 서비스가 프로세스/FD를 소유한다. 앱 crash에는 유지, 서비스 crash에는 실행 유지 보장이 없다. 이 tradeoff를 복구 UI에 명시한다.
- G0는 `RuntimeHost` 계약을 in-process coordinator와 client façade로 시험하고, 익명 XPC는 같은 프로세스 안에서 endpoint 객체를 직접 전달해 DTO/인터페이스만 검사한다. endpoint를 pipe byte로 직렬화해 다른 프로세스로 보내지 않는다. [Apple listener 설명](https://developer.apple.com/documentation/foundation/nsxpclistener)은 endpoint 전달 경로로 기존 연결을 설명한다. 프로세스 간 인증은 구현 이전의 G0.5 합성 등록 spike에서 검증한다. 연결 실패 시 앱 내 CLI 실행으로 fallback하지 않는다.

Apple의 [SMAppService](https://developer.apple.com/documentation/servicemanagement/smappservice)는 macOS 13+의 helper 등록/상태 API다.
[listener 서명 요구](https://developer.apple.com/documentation/foundation/nsxpclistener/setconnectioncodesigningrequirement(_:))와 connection의 `setCodeSigningRequirement`는 로컬 Xcode SDK 헤더에서 macOS 13.0 availability를 확인했다. macOS 14 최소 버전을 올릴 필요는 없다. 실제 번들 등록 성공은 별도 gate다.

### 연결 인증·프로토콜

- listener와 client 모두 `resume` 전 peer code requirement를 설정한다. 출시 경로는 정확한 bundle 식별자와 같은 Team ID, Apple 서명 anchor를 검사한다. UID도 현재 사용자와 같아야 한다. UID나 주장한 client 이름만으로 신뢰하지 않는다.
- 현재 build는 ad-hoc 서명이다. helper 안에 최종 앱 cdhash를 미리 삽입하면 앱 seal과 순환하므로 그렇게 구현하지 않는다. 개발 합성에서는 시작 시 자신의 번들 위치/소유권/symlink를 확인하고 해당 빌드의 peer static code에서 identifier+cdhash requirement를 계산한다. 디스크의 번들 자체가 변조된 경우를 막는 출시용 신뢰점이 아니며 합성 번들/임시 저장소에 한정한다. G0.5에서 올바른/다른 cdhash·재빌드 거절을 검증한다. 출시 경로는 Team ID+identifier 요구를 유지하며 Developer ID 자격/배포는 R4/M0에서 별도로 판단한다. 서명 검증 생략 fallback은 없다.

2026-10-22 [G0.5 실기](m7-r1-g05-validation.md)에서 첫 프로세스 간 개발 pin·다른 client/앱 재빌드 거절은 확인했지만, helper 재빌드 후 재등록은 `enabled` 상태에서도 OS Launch Constraint Violation으로 기동 실패했다. 현재 ad-hoc 경로는 전체 gate를 통과하지 못했다. 서명/재등록 경계를 다시 검토하기 전 G1 이전을 진행하지 않는다. 상태 조회·helper 기동·인증 handshake·drain ACK·해제 완료를 각각 관측해야 한다.
2026-10-24 후속 harness는 기존 Apple 발급 identity로 앱/helper를 함께 서명하고 Apple anchor·같은 team을 검사한 뒤 등록하도록 변경했다. 런타임 개발 pin은 유지한다. 이 Mac의 유효 identity가 0개여서 실제 서명/재등록/ACK 성공은 아직 검증하지 못했다. 신규 인증서 발급/계정 변경은 사용자 준비가 필요하며, ad-hoc fallback이나 보안 설정 우회는 하지 않는다.
이후 사용자 요청으로 spike 내부의 listener/connection·drain 대기/evidence만 주입해 실제 익명 XPC의 접수 중단·child 수거·기존 연결 ACK·후속 거절을 시험한다. named 경로의 양방향 requirement/UID와 launcher/true allowlist는 유지한다. client 취소는 응답 대기를 끝내며 이미 전달된 drain은 수거를 계속하고 자동 재전송하지 않는다. 이 시험은 실제 LaunchAgent 기동/재등록·별도 프로세스 인증을 대체하지 않는다.
- XPC 메서드는 제한된 `Data` DTO만 허용한다. handshake, execute, queryReceipt, snapshot, events, attachTerminal, releaseTerminal로 나눈다. 임의 클래스 역직렬화·shell·env·임의 파일 읽기 메서드는 제공하지 않는다.
- wire `protocolMajor=1`, schema major, capabilities, serviceEpoch, clientConnectionID, maxPayload를 handshake에서 교환한다. major 불일치는 mutation을 차단하고 업그레이드/재연결 안내만 한다.
- command는 최대 1 MiB, 출력 page는 256 KiB, chunk는 최대 64 KiB, per-client 미확인 전송은 1 MiB로 제한한다. 느린 client는 구독만 끊고 마지막 durable cursor부터 조회하게 한다. OS가 XPC Data를 전달하는 비용 자체를 없앤다는 보장은 없다.
- UI가 보내는 경로/실행 파일은 직접 사용하지 않는다. 프로젝트 등록 때 canonical 경로·파일 정체성·Git common dir/worktree를 기록하고 명령 때 다시 확인한다. 설정된 CLI 경로는 서비스가 `CLIConfiguration`/`CommandExecutionPolicy`로 검증한다.
- workspace revision은 실행/승인/경험/통합 등 의미 있는 mutation마다 증가한다. 출력 chunk·cursor ACK·단순 조회는 증가시키지 않는다. terminal byte 순서는 별도 input sequence로 검사한다.
- mutation은 expected workspace revision을 요구한다. 선택 초안/탭 전환은 로컬 상태라 revision을 소비하지 않는다. snapshot과 event cursor는 같은 DB 읽기 transaction에서 반환해 중복/누락을 방지한다.
- R1 권한 주체는 검증된 로컬 앱 연결뿐이다. R2 device principal/grant는 타입 확장 지점만 예약하고 유효한 원격 grant를 생성하지 않는다.

## 5. 식별자와 상태 계약

| 값 | 생성/변경 시점 | 용도 |
|---|---|---|
| storageID / hostID | 서비스 저장소 최초 생성 | 저장소 교체·잘못된 호스트 응답 차단. 기기 인증 키가 아님 |
| serviceEpoch | 서비스 프로세스 시작마다 UUID | crash 전 명령·승인·메모리 claim 무효화 |
| workspaceID + revision | canonical 작업 공간 등록 / durable 변경마다 +1 | 같은 경로 재사용·동시 시작/수정 차단 |
| taskID / runID | 사용자 작업 / 명시적 실행 시도 | 동일 provider session 재개도 새 run. app attach는 새 run 아님 |
| runGeneration | run의 실제 실행 인스턴스 | spawn 전 durable 저장. 과거 callback 차단 |
| providerSessionID / turnID | 제공자 확인 | 정확한 세션 재개·turn 범위. `--last`나 최근 세션 추정 금지 |
| providerConnectionGeneration | stdio/PTY 소유 연결 생성 때 | 동일 wire request ID 재사용 구분. UI 재접속으로 바뀌지 않음 |
| clientConnectionID | XPC handshake 때 | 이전 UI 연결/입력 lease 무효화. providerConnection과 별개 |
| approvalID / revision | 서비스가 원본 승인 수신 때 | UI에 노출할 불투명 ID. raw 숫자 ID와 별개 |
| commandID / payloadHash | 사용자가 동작을 만든 시점 | 재클릭/응답 유실 시 receipt 조회. 다른 payload의 같은 ID는 충돌 |
| eventSequence | DB transaction에서 전역 단조 증가 | snapshot + 이후 이벤트 재생. DB가 같으면 재시작에도 이어짐 |
| ProcessIdentity | spawn 뒤 커널 관측 | boot identity + uid + PID/시작 시각 + PGID. 숫자 PID만으로 kill/복구하지 않음 |

command envelope의 논리 계약(구현 시 `RuntimeContracts.swift`에 Codable/Sendable로 정의):

```text
Command = {protocolMajor, storageID, serviceEpoch, commandID, workspaceID,
           expectedRevision, kind, payload, payloadHash}
kind = startTask | resumeRun | startReview | startFix | confirmExperience |
       dismissExperience | recordFeedback | refreshDiff | parallelOperation |
       answerApproval | interruptRun | terminalInput | terminalResize | purgeRunOutput
Receipt = {commandID, payloadHash, acceptedRevision, runID?,
           decision: accepted|rejected|cancelled,
           delivery: notDispatched|dispatching|written|observed|unknown,
           reasonCode?, eventSequence}
```

`accepted`는 기록된 접수, `written`은 로컬 transport 쓰기, `observed`는 해당 제공자 이벤트 확인이다.
셋 모두 도구 성공/테스트 통과/사용자 목표 완료를 뜻하지 않는다. Codable 새 필드는 legacy `AgentRun`에 무조건 넣지 않고 runtime sidecar로 둔다.

### 실행 상태와 연결 상태를 분리

- 실행: preparing → running/awaitingApproval → stopping → interrupted/needsReview/failed. 불확실한 경계는 unknown.
- 연결: connected/disconnected/reconciling. 앱 단절은 실행 상태를 unknown으로 바꾸지 않는다.
- 서비스가 재시작하면 진행 기록은 reconciling을 거쳐 unknown 또는 **정확한 종료 근거가 있는** 종료 상태로 바뀐다. PID 소멸만으로 completed를 만들지 않는다.
- `needsReview`는 기존 ‘응답 종료·결과 검토 필요’ 의미다. Claude 프로세스 exit와 모델 turn 완료를 합치지 않는다.

## 6. 단일 소유권과 프로세스 수명

1. 서비스 전체 저장 root 단일 writer lock을 먼저 잡고 legacy AgentTasks·모든 parallel lane/integration 저장 lock도 잡는다. 현재 앱과 같은 lockDirectory/canonical key를 사용한다. 하나라도 실패하면 전환/쓰기/CLI 시작을 하지 않는다.
2. 각 workspace mutation은 서비스 직렬 queue에서 접수한다. 쓰기 실행·읽기 전용 검토도 기존 정책처럼 같은 workspace 하나만 허용한다. 별도 M5 worktree는 독립 lease다.
3. 실행 경로/권한/구독/정책·기존 unresolved process·Git 기준을 검사하고 run identity/initial prompt/context를 durable 저장한다.
4. CLI process group을 만든 뒤 PID/start time/boot/PGID를 저장하고 **그 다음에만** 최초 사용자 요청을 전달한다. Claude argv prompt도 이 순서를 우회하지 않는다.
5. 두 제공자 모두 작은 C launcher를 `posix_spawn`한다. Codex는 `--stdio`, Claude는 `--pty` 모드이며 모두 전용 PGID/GO gate를 사용한다. launcher는 단일 thread에서 PTY의 `setsid`/`TIOCSCTTY`/`dup2`/`execve`를 수행한다. Swift의 다중 thread 프로세스에서 fork 뒤 Foundation을 실행하지 않는다.
6. launcher는 준비 pipe로 PID/PTY 준비를 알리고 gate pipe의 GO를 기다린다. 서비스가 identity와 dispatch intent를 commit한 뒤 GO를 보낸다. EOF/5초 timeout이면 CLI를 exec하지 않고 종료한다. pipe/FD는 필요한 것만 상속하며 CLOEXEC를 설정한다. timeout/EOF가 GO 전에 발생해 launcher의 미exec 상태와 종료를 확인하면 `failed(notStarted)`다. GO write 성공 여부 또는 exec 경계를 잃었으면 unknown이다.
7. Codex는 기존 initialize/account/thread 정책을 확인하고 정확한 ID를 저장한 뒤 turn/start한다. Claude는 구독 확인·정확한 UUID·response cursor·검토 sandbox를 보존한다.
8. 출력은 서비스가 읽고 저장한다. UI view를 해제해도 FD/CLI/lease는 유지한다. 앱 종료는 detach만 한다. 서비스 등록 여부와 실제 health는 별개로 표시한다.

ProcessIdentity는 [현재 구현](../Sources/PlocCore/ProcessIdentity.swift)의 PID 시작 시각 비교를 확장한다. `EPERM`/identity 실패/레거시 시작 시각 없음은 보수적으로 차단한다.
전용 그룹/`setsid`로 분리한 자식은 launchd가 기본 정리하는 job의 같은 PGID에 속하지 않을 수 있다. 서비스 crash 시 Codex는 stdin EOF, Claude는 PTY master close에 따른 hangup 영향을 받지만 이를 무시하거나 별도 그룹으로 빠진 도구는 남을 수 있다. 그룹 leader가 사라져도 자식이 남을 수 있으므로 PGID/SID 멤버를 확인한다. 이전 PGID만으로 signal하지 않는다.
crash 뒤 탈출한 자식/확인 불가능한 membership은 workspace quarantine을 유지한다. R1은 악의적으로 daemonize한 CLI 도구의 모든 후손을 완전히 추적하는 OS sandbox가 아니다.

### 자식 환경

서비스는 login shell을 실행하거나 사용자의 shell rc를 source하지 않는다. 기존 `CLIConfiguration.environment`의 HOME/USER/LOGNAME/PATH/SHELL/TMPDIR/LANG/LC_* 허용 목록을 기준으로 구성하고, 부모 agent ID·API key·gateway/provider override·credential home은 전달하지 않는다. TERM/COLORTERM은 PTY에서 명시 설정한다.
PATH는 선택한 CLI의 runtime directory → 사용자가 승인한 실행 도구 directory → `/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin`의 절대 경로를 중복 제거해 구성한다. 빈 항목·상대 경로·현재 directory는 제외한다. `SSH_AUTH_SOCK`은 현재 사용자 소유 socket의 접근 가능성을 확인한 경우에만 현재 프로세스 환경에서 넘기며 저장/복제하지 않는다.
launchd 환경과 CLI에 최종 전달한 변수 **이름 및 비밀 없는 도구 탐색 결과**를 G0.5에서 대조한다. 개인 경로/환경 값 전체 dump는 공유 문서에 남기지 않는다. git/rg/node 의존 도구 탐색 실패는 ‘Mac 실행 환경 확인 필요’로 반환하며 임의 설치/우회하지 않는다.
G0.5 후속은 `PLOC_SPIKE_RG_PATH`의 명시 절대 경로를 signed fixture 설정으로 전달하고 같은 디렉터리를 합성 child PATH에 포함한다. 잘못되거나 없어진 명시 경로는 다른 도구로 대체하지 않는다. 현재 bundled rg의 로컬 탐색만 확인했으며 LaunchAgent 환경의 재확인은 identity 준비 후 수행한다.

### 중단

- 해당 provider actor의 writer에서 approval/input token을 먼저 무효화하고 `stopping`을 durable 저장한 뒤, Codex는 정확한 thread/turn interrupt를 보낸다. 취소와 승인 write의 선후는 같은 writer actor에서 정해진다. 먼저 쓰인 승인을 나중 취소가 없던 일로 만들지는 않는다. Claude는 소유 그룹에 SIGINT → SIGTERM → SIGKILL, 각 0.5/0.7/0.5초 관찰을 기본으로 한다. 모든 신호 직전에 identity/ownership을 다시 검사한다.
- CLI/그룹 종료가 확인되지 않으면 unknown, lease/quarantine 유지. 사용자는 재확인/명시 중단을 선택한다. 임의 PID 강제 해제/자동 새 실행은 없다.
- 완료와 중단 경합은 먼저 확정된 provider terminal event를 기록하고 `cancelRequested`를 따로 보존한다. 이미 완료한 turn에 새 interrupt/start를 보내지 않는다.
- 디스크 장애일 때 새 시작/허용은 차단하지만 소유한 실행의 긴급 중단은 가능해야 한다. 저장 불가 사실을 UI/메모리 health로 표시하고 성공 receipt를 만들지 않는다. 다음 기동에는 이전 미완료 기록을 unknown으로 판정한다.

## 7. 승인·질문·터미널 입력

### Codex 구조화 승인

approval scope는 `storageID/serviceEpoch/workspaceID/taskID/runID/runGeneration/providerConnectionGeneration/providerSessionID/turnID/typedWireRequestID/method/targetHash/approvalRevision`을 포함한다.
숫자 `0`과 문자열 `"0"`을 구분한다. `targetHash`는 method/cwd/command/patch/permissions/questions 등 원본 승인 payload의 canonical JSON에 대한 SHA-256이며 표시용 축약문을 해시하지 않는다.
알 수 없는 method/필수 scope 누락/빈 질문 답/권한 확대는 fail closed한다. R0에서 실제 request ID `0`이 다른 프로세스에서 반복된 관찰을 반영한다.

```text
answer(envelope, authenticatedConnection):
  authenticate current connection and authorize workspace/receipt access
  if commandID exists: same payload -> return receipt; other payload -> conflict
  validate protocol, current epoch/scope, expectedRevision, deadline
  reserve pending approval claim in per-run queue
  transaction: compare approval pending/revision, store decision + command receipt
  after await: recheck epoch/run/connection/turn/claim/cancel + deadline
  transaction: set delivery = dispatching                 # before side effect
  result = await adapter.writeIfCurrent(token, bytes)    # final guard inside writer
  transaction: record written | notDispatched | unknown, append event
  on matching provider evidence: append observed event
  on ambiguous error/crash: delivery = unknown, never resend
```

메모리 claim을 DB await 동안 유지하지만 coordinator의 검사만으로 안전성을 보장하지 않는다. provider actor가 현재 connection/turn/token과 FD·쓰기 queue를 함께 소유한다. 내부 RPC transport는 별도 actor로 나누지 않고 해당 actor에 격리한다.
`writeIfCurrent(token, bytes)`는 **그 actor 안에서** scope 비교→nonblocking write를 await 없이 수행한다. EAGAIN으로 남은 queue에도 token/전송 byte 수를 붙이며 매 flush 전에 검사한다. cancel/close/새 connection도 같은 actor에서 token을 무효화한다.

| writer 결과 | receipt |
|---|---|
| 현재 token, frame 전체 write | written; 도구 성공 아님 |
| staleRejected, 전송 byte 0 | notDispatched + stale/cancelled 이유. durable 결정은 보존 |
| 부분 write 뒤 invalidation/오류 또는 완료 확인 유실 | unknown; 추가 flush/재전송 금지, 연결 종료/상태 확인 |
| process crash로 위 결과 미저장 | dispatching을 unknown으로 복구 |

이 결과 저장도 실패하면 더 강한 성공 상태로 추측하지 않는다. ‘dispatching 저장 뒤 connection 교체/동일 wire ID’ 경합은 별도 회귀 테스트로 고정한다.
결정 만료는 기본 10분, 같은 serviceEpoch에서 monotonic clock으로 검사한다. 만료 시 허용하지 않고 turn 중단을 요청해 새 승인을 받게 한다. 재시작/clock 변화로 과거 허용을 부활시키지 않는다.
같은 commandID의 receipt 조회는 현재 연결의 읽기 권한을 확인한 뒤 과거 expectedRevision/epoch 검사보다 먼저 처리한다. 접수 당시 revision이 이미 증가했어도 응답 유실을 복구할 수 있어야 한다. 다른 commandID의 동일 approval 재클릭은 현재 scope를 검증한 뒤 같은 선택에만 기존 결과를 반환한다. 반대 선택은 conflict다. DB 결정과 CLI 부수효과 사이에 원자성이 없으므로 ‘정확히 한 번 실행’을 약속하지 않는다.
질문 중 secret answer와 모든 terminalInput byte는 commands/events/진단에 평문으로 저장하지 않는다. serviceEpoch마다 메모리에만 만든 32-byte HMAC key로 해당 payload digest를 만들고 평문은 현재 write에만 사용한다. Keychain/인증 파일을 새로 만들거나 수정하지 않는다. 재시작 후에는 그 digest를 재검증할 수 없으므로 같은 secret payload를 제출해 replay하지 않는다. commandID의 redacted receipt 조회만 허용하고 이전 epoch mutation은 거절한다. 일반 비밀 없는 command의 hash replay와 이 예외를 구분한다. key 생성 실패는 입력 차단이며 crash 후 자동 재전송은 없다.

### Claude raw PTY의 별도 계약

- R1 capability는 `structuredApproval=false`, `interactiveTerminal=true`다. 화면 OCR/문자열을 승인 ID나 turn 완료로 해석하지 않는다.
- 입력은 로컬 앱의 한 연결만 `inputLease`를 가진다. lease는 run generation/PTY incarnation/clientConnectionID와 결합하고 연결 종료·중단·재접속 때 폐기한다. 재접속은 출력 조회로 시작하며 사용자가 현재 터미널을 보고 입력권을 다시 얻는다.
- `terminalInput`에는 input sequence와 commandID가 있다. 연결 안에서 순서대로 보내고 UNKNOWN 입력·붙여넣기·resize를 재전송하지 않는다. ACK는 PTY write 결과이지 CLI가 같은 prompt에서 입력을 처리했다는 확인이 아니다.
- 화면 output sequence가 맞아도 CLI가 이미 다음 prompt로 진행했을 수 있다. 따라서 **raw PTY의 지연 키가 같은 승인 대상에만 적용됨을 보장할 수 없다.** R0 합성 raw 키 거절은 제품 PTY 안전성 검증이 아니다.
- R1에서는 live local terminal의 기존 수동 승인 UX를 보존한다. R2에 이 byte API를 그대로 노출하지 않는다. 모바일 구조화 승인/신뢰 가능한 입력 프로토콜은 R3 별도 gate이며 해결 전 자동 승인·offline 입력 queue를 제공하지 않는다.
- PTY 출력 자체는 사용자가 입력한 비밀값을 CLI가 echo할 수 있다. raw 출력 저장은 개인 데이터로 취급하며 완전한 비밀 제거를 보장하지 않는다. 구조화 secret-answer 비저장 정책과 이 한계를 구분해 안내한다.
- TerminalView는 replay 중 DSR/장치 질의 응답·OSC clipboard·링크 자동 열기 등 외부 효과를 발생시키지 않는다. live 장치 응답도 현재 input lease를 통해서만 전달한다. 화면 내용이 사용자 입력 명령을 만들지 못하게 한다.
- headless 동안 장치 질의에 응답할 UI가 없다는 경계를 G3b에 추가한다. 서비스는 임의 cursor position을 추정하거나 과거 DSR 응답을 재생하지 않는다. 최소 R1은 no-client 질의에 의존하지 않는 CLI 동작을 G6에서 확인한 버전만 지원한다. client가 없으면 진행할 수 없는 질의는 `terminalClientRequired`로 표시하고 무인 headless 인수를 미통과로 둔다. 실패하면 service-side VT responder의 추가 설계가 필요하며 R0 성공으로 덮지 않는다.

## 8. durable 기록과 기존 저장소 전환

### 저장 선택

기존 원문 `SQLiteDatabase`를 migration하지 않고 `<storage-root>/Runtime/v1/runtime.sqlite`를 새로 둔다.
시스템 SQLite/CSQLite를 재사용한다. JSON 다중 파일로 receipt·상태·event를 따로 rename하면 crash 경계의 원자성을 만들기 어려워 별도 transactional store를 선택했다.
디렉터리 0700, DB/WAL/SHM 0600, symlink 거부·canonical root 검증을 적용한다. 개인 내용이 있는 로컬 저장소이며 서버/relay에 자동 전송하지 않는다.

| table (schema 1 제안) | 주요 key/내용 |
|---|---|
| metadata | schemaVersion/storageID/hostID/activeOwnerFormat/importManifest |
| workspaces | workspaceID, canonical path·filesystem identity·Git 기준, revision, quarantine |
| tasks / runs | 기존 Codable payload, runGeneration, provider connection, process identity, outcome |
| parallelGroups | 기존 group/snapshot/통합 stage payload·revision. Runtime의 M5 정본 |
| approvals | approvalID, full scope/hash, pending/claimed/settled/expired, decision metadata |
| commands | commandID PK, payloadHash, kind, receipt·dispatch 상태. 임의 command payload는 저장하지 않음 |
| events | sequence INTEGER PRIMARY KEY, workspace/run, kind, payload, occurredAt |
| outputChunks | runID + offset, raw bytes/stream, hash, eventSequence; resize 기록 포함 |
| importSources | 원본 relative path/hash, import 상태/시각. 원문은 별도 보존 |

`journal_mode=WAL`, `synchronous=FULL`, `fullfsync=ON`, `checkpoint_fullfsync=ON`, 외래키/transaction을 사용하고 실제 pragma readback·초기 파일/디렉터리 생성 내구성을 검증한다. [SQLite fullfsync](https://www.sqlite.org/pragma.html#pragma_fullfsync)는 macOS의 F_FULLFSYNC 선택이며 synchronous의 호출 시점 설정과 구분한다.
초기 R1은 단일 DB를 유지하고 모든 commit에 같은 강한 설정을 쓴다. 제어 기록은 즉시 commit, 출력은 **저장 전** 배치/유실 가능성이 있다는 등급 차이를 둔다. RuntimeStore는 유일한 writer이고 제어 작업을 다음 출력 batch보다 우선 처리한다. 여러 writer의 BEGIN 경쟁으로 설계하지 않는다. 긴 출력 transaction을 피하고 disk stall에서는 제어 latency를 보장하지 않는다.
G1에서 1/4/8 producer burst 중 승인 commit p50/p95/p99와 queue 크기를 측정한다. 초기 목표 p99 250ms/메모리 8MiB, 목표 초과 시 batch 조정·producer 제한을 먼저 적용하고 DB 분리는 근거가 있을 때만 다시 설계한다. 기존 JSON fsync/rename도 모든 전원 차단의 무손실 근거로 사용하지 않는다.
SQLite COMMIT이 실패하면 ACK/이벤트를 공개하지 않는다. DB가 손상되면 자동 비우기/재생성하지 않고 쓰기를 차단한다.
원문 DB와 runtime DB에 걸친 atomic transaction은 주장하지 않는다. 저장 매체의 고장·모든 전원 차단에서 무손실 보장도 하지 않는다.

### 출력/retention

- chunk byte offset과 hash로 재생 순서를 검증한다. UTF-8 경계/ANSI escape를 임의 문자열로 잘라 원문을 바꾸지 않는다. terminal size 변경을 같은 순서로 기록한다.
- DB에 commit한 출력만 durable cursor로 공개한다. 최대 50ms/64KiB 배치를 허용하며 crash 직전 읽었으나 미commit한 tail은 보장하지 않는다. live/저장 cursor를 구분하고 복구 시 가능한 tail 유실을 표시한다.
- run당 raw 출력 64 MiB, 저장소 soft limit 1 GiB, 제어 기록 reserve 16 MiB를 초기 기본값으로 둔다. 이는 가설적 운영값이며 합성 부하 gate에서 조정한다. active run 출력을 자동 삭제하지 않는다.
- budget 초과/디스크 부족은 새 입력/실행을 차단하고 해당 producer를 중단한다. drain/중단 중 버린 byte 수·구간을 기록할 수 있을 때 기록하며, 기록 불가면 coverage unknown을 유지한다. 무한 메모리 buffer나 조용한 truncation은 없다.
- 자동 retention 삭제는 없다. 대신 종료·프로세스 해소가 확인된 run에 ‘터미널 원문 삭제’를 제공한다. 사용자 명시 확인과 expectedRevision 뒤 raw chunk/해당 출력 event payload·파생 run.output/terminal transcript를 지우고 coverage=purged와 tombstone을 남긴다. task/receipt/재전송 방지 key는 유지한다. 실행 중/UNKNOWN process·활성 읽기 lease는 먼저 해소한다. 소유권 경계상 이 삭제는 앱에서 사용자가 선택하는 별도 실행이며 이번 문서 작업에서는 데이터를 삭제하지 않는다.
- 삭제 시 SQLite `secure_delete=ON`과 WAL checkpoint/truncate를 시도하고 완료 여부를 표시한다. APFS snapshot·Time Machine/제공자 원문·수동 사본까지 지워진다는 보장은 없다. 참조 중인 검토/인계 근거는 contentUnavailable로 표시하고 새 단계 전환을 차단한다. 기존 불변 출처 해시를 다른 내용으로 바꾸지 않는다.
- raw journal은 민감 로컬 원문으로 분류한다. Runtime root와 새 DB/WAL/SHM에 `isExcludedFromBackup`을 설정/재확인하며 실패하면 보존 정책 미충족으로 raw 기록/실행을 차단한다. [Apple 지침](https://developer.apple.com/documentation/foundation/urlresourcekey/isexcludedfrombackupkey)은 파일 작업 뒤 속성이 재설정될 수 있음을 설명한다. 이 표시는 수동 복사나 외부 백업 전체의 차단 수단이 아니다.
- 진단/기본 rollback export는 raw journal·terminal input·secret answer를 제외한다. DB의 보호된 rollback backup은 journal을 포함할 수 있으므로 별도 명시 선택/동일 보호·백업 제외 속성을 적용한다. 일반 export에는 누락 범위와 출처만 남긴다.
- 정상 journal이 처음부터 남은 run은 초기 size + byte/resize event를 순서대로 재생해 TerminalView를 복원한다. 재생은 UI thread를 작은 batch로 양보한다. 중간 byte gap이면 현재 화면 복원을 보장하지 않으며 transcript/누락 표시만 제공한다. R1에 VT snapshot 엔진은 만들지 않는다.
- app 재접속은 snapshot cursor 이후 event를 읽는다. page 범위 밖/손상/누락은 `coverage=partial`, available range와 이유를 반환하며 빈 성공 응답으로 숨기지 않는다.

### M5 통합 journal의 정본

현재 `ParallelWorktreeManager`는 patch 적용 전후 `nextSnapshotIndex`를 group JSON에 저장한다. 서비스가 기존 JSON writer와 DB group 상태를 동시에 갱신하게 두지 않는다.
`ParallelManifestStore` 경계로 load/save를 주입하고, 서비스 모드의 adapter는 group stage·revision·event를 RuntimeStore transaction에 쓴다. 기존 JSON adapter는 legacy 읽기/호환 export와 기존 테스트에만 남긴다.
patch bytes/통합 worktree는 파일 시스템에 남는다. SQLite와 `git apply` 사이에는 원자성이 없으므로 적용 전 stage를 기록하고 crash 후 자동 재적용하지 않는다. 기존 M5의 불변 patch·새 통합 공간 복구를 유지하며 receipt는 ‘접수/적용 미확인’을 구분한다.
이전 통합 읽기도 DB에 import한 출처 정체성으로 확인한다. M5 저장 adapter 추가는 PlocCore public init의 호환 가능한 주입 인자를 늘리는 최소 변경이며 G4 전에 완료해야 한다.

### legacy import와 rollback

1. 사용자가 서비스 전환을 시작하면 앱은 기존 실행/통합/저장 완료를 기다린다. 생존 PID/권한 미확인·저장 실패가 있으면 전환 중단. 실행을 자동 죽이지 않는다.
2. 서비스가 **같은 기존 lockDirectory**로 루트/AgentTasks/모든 lane·integration 저장 lock을 확보한다. multi-store lock은 canonical key 정렬 순서로 취득한다. 손상 group/외부 경로/알 수 없는 store는 보고하고 전체 전환을 중단한다.
3. `AgentTasks/tasks.json`, M5 group JSON과 lane/integration task 기록을 읽고 해시 manifest·개수·schema를 검사한다. 원본은 수정하지 않고 새 DB에 한 transaction으로 import한다. 부분 import는 활성화하지 않는다.
4. `runtime-owner.json`을 atomic하게 쓰고 부모 디렉터리 동기화까지 완료한 뒤 앱의 mutation 경로를 서비스로 바꾼다. crash 후에는 marker와 DB importManifest를 대조한다. 둘 중 하나만 있으면 reconcile을 끝내기 전 실행 금지.
5. 서비스 시작과 rollback 직전에 legacy 원본 해시를 import manifest와 대조한다. lock 취득 실패 또는 해시 변경이면 `legacyWriterDetected` quarantine으로 mutation을 막고 양쪽 자료를 보존해 사용자 선택을 기다린다. 자동 병합/다시 import는 하지 않는다. 기존 binary는 새 marker를 모르므로 서비스가 legacy store lock을 계속 보유한다. 그러나 서비스가 죽으면 OS lock은 풀린다. **옛 앱을 동시에/다시 실행하는 상황까지 차단된다고 주장하지 않는다.** 승인된 전환 후에는 서비스 지원 앱만 사용하며 구버전 downgrade는 아래 절차를 따른다.
6. rollback은 active/unresolved 실행과 통합이 0개일 때만 한다. service drain → DB checkpoint/backup·원본 hash 검증 → 최신 legacy 호환 JSON을 별도 export 경로에 생성/재읽기 → 사용자가 선택한 데이터로 writer 전환 → 등록 해제 순서다. 기존 JSON 위에 무조건 덮어쓰지 않는다.
7. 원본 legacy를 선택하면 R1 중 새 기록이 포함되지 않는다고 명시한다. R1 journal/receipt는 보존하며 export는 승인/명령 재실행 자료가 아니다. 서비스 비활성화를 데이터 삭제로 해석하지 않는다.

새 runtime DB는 저장 형식 변경이다. 기존 DB migration은 없지만 import/rollback·구버전 writer 경계를 검증하지 않으면 일반 사용자 전환을 열지 않는다.

## 9. crash/재접속·UNKNOWN 판단표

| 실패 지점 | 기록/사용자 표시 | 재시작 동작 |
|---|---|---|
| 접수 commit 이전 | 접수 실패, 부수효과 없음 | 새 명령 가능. 같은 ID 조회는 notFound |
| accepted 이후 dispatch intent 이전 | 접수됐으나 미전달 | 자동 dispatch 안 함. 상태 확인 후 명시 재시도는 새 commandID |
| dispatch intent 이후 write 이전/도중 | 전달 미확인 UNKNOWN | 명령/승인/PTY byte 자동 재전송 금지 |
| write 성공 뒤 receipt 저장 실패 | durable 값은 dispatching → UNKNOWN | 실제 부수효과가 있을 수 있음. 기존 결과/변경 조회 |
| receipt 응답만 UI에서 유실 | 동일 ID/hash로 조회 | 저장된 receipt 반환, CLI write 0회 추가 |
| 앱/XPC만 단절 | 실행은 서비스에 유지 | 새로운 client 연결로 snapshot/events/attach. spawn 0회 |
| GO 전 timeout/EOF, launcher 미exec와 종료 확인 | failed(notStarted), 모델 요청 없음 | 자동 retry 없음. GO/exec 경계 불명은 unknown |
| 서비스 crash, 분리 그룹/하위 도구 잔존 | EOF/hangup만으로 소멸 가정하지 않음 | PGID/SID/identity 관측, 불명확하면 quarantine·자동 kill 0 |
| 서비스 crash, CLI 생존/확인 불가 | unknown + workspace quarantine | 기존 FD 재부착 불가. 상태 재확인/정확한 소유 실행의 명시 중단만 제공 |
| 서비스 crash, CLI/자식 소멸 확인 | unknown + 현재 Git 근거 | 과거 outcome은 보존. 사용자가 정확한 세션을 새 run으로 재개 가능 |
| 재부팅/boot identity 변경 | 이전 process identity 무효, active는 unknown | 자동 resume 없음. 로그인 후 기록 확인부터 |
| 디스크 full/corrupt/권한 오류 | storageBlocked, 성공 ACK 없음 | 원본 보존·조회 가능 범위 제공. 실행 재시도가 아닌 저장 복구 |
| 인증/TCC/Keychain/MCP 대기 | 인증 필요/권한 필요/상태 미확인 구분 | Mac에서 확인. 토큰 추출·권한 자동 확대·API 과금 fallback 없음 |

서비스 시작 순서: writer lock → legacy source hash 대조 → SQLite integrity/schema 검사 → 새 epoch commit → import 상태 조정 → 미완료 receipt unknown 처리 → 프로세스/그룹 재관측 → quarantine 구성 → XPC mutation 허용.
서비스가 살아 있는 앱 재접속에는 이 복구 절차를 다시 실행하지 않는다. `resumeRun`은 종료 확인/세션 ID/현재 Git 기준을 검사하며 attach와 다른 명령이다.
서비스 crash 직전 출력을 잃었더라도 제공자 세션 원문으로 덮어써 연속 journal인 것처럼 꾸미지 않는다. 필요하면 별도 provenance/coverage의 읽기 근거로 제공한다.

## 10. 서비스 등록·해제와 앱 전환

번들 제안:

```text
PlocDesktop.app/Contents/MacOS/PlocDesktop
PlocDesktop.app/Contents/MacOS/PlocRuntimeService
PlocDesktop.app/Contents/MacOS/PlocPTYLauncher
PlocDesktop.app/Contents/Library/LaunchAgents/dev.nemory.ploc-desktop.runtime.plist
```

plist의 `Label`/`MachServices`는 `dev.nemory.ploc-desktop.runtime`, `BundleProgram`은 `Contents/MacOS/PlocRuntimeService`.
`LimitLoadToSessionType=Aqua`, `RunAtLoad=true`, `KeepAlive=true`, `ThrottleInterval=10`을 제안한다. daemonize하지 않으며 서비스 내부의 치명적 저장 오류는 루프 재시작 대신 health만 응답한다. 로그인 이후의 사용자 서비스이며 잠금은 로그아웃과 다르다.
시스템의 자식 정리를 안전 보장으로 가정하지 않고 §6/9 identity 판별을 수행한다. `AbandonProcessGroup`으로 고아 실행 유지를 요청하지 않는다.

- 앱에 ‘백그라운드 실행 사용’과 현재 상태(enabled/requiresApproval/notRegistered/notFound + 연결 health)를 표시한다. build/첫 앱 실행만으로 등록하지 않는다.
- `register()` 성공만으로 실행 가능이라 표시하지 않는다. OS status와 상호 인증 handshake·저장/복구 준비를 확인한다. requiresApproval이면 사용자가 시스템 설정에서 허용한다.
- ‘앱 종료’는 실행 유지와 연결 해제다. ‘모든 실행 중단’·‘백그라운드 실행 해제’를 분리한다. 마지막 창 닫힘은 현재 앱 정책을 유지해 앱이 종료되더라도 서비스 실행은 유지한다.
- 해제는 drain(새 명령 차단) → 사용자 선택에 따른 완료 대기/명시 중단 → 프로세스 0·저장 flush 확인 → `unregister()` → status 확인이다. 확인 실패 시 해제 완료로 표시하지 않는다.
- 서비스 update는 같은 drain gate를 사용한다. 실행 도중 binary 교체/epoch 갱신/자동 resume는 없다. incompatible schema/protocol이면 이전 데이터 보존 후 작업을 차단한다.
- G0 테스트는 같은 프로세스의 RuntimeHost/익명 listener로, G0.5/G5 실제 IPC는 별도 label·전용 합성 번들·임시 storage로 격리한다. 일반 등록 서비스가 임의 `--storage-directory` 요청으로 전역 root를 바꾸게 하지 않는다.
- 원격 대기를 위한 상시 sleep assertion은 R1 기본에 넣지 않는다. 잠금 실기 때만 승인된 임시 조건으로 비교하며 R2/R4에서 전원/사용자 선택과 수명을 정한다.

## 11. 구현 영향과 검증 완료 기준

- **public/internal API:** package 외부 배포 라이브러리는 현재 없지만 PlocCore의 public 타입을 서비스 모듈에서 사용한다. 기존 JSON decode는 유지하고 새 `PlocRuntimeProtocol` 모듈에 IPC 타입을 둔다. 외부 wire는 version 1의 breaking-change 관리 대상이다.
- **저장:** 원문 SQLite 유지, 신규 runtime DB schema 1·legacy import/일시 writer 전환. 개인 DB 대신 합성 저장소로 먼저 검증한다.
- **build:** `PlocRuntimeProtocol`, `PlocRuntime`, `PlocRuntimeService`, C launcher, runtime tests를 Package에 추가한다. SwiftTerm은 앱에만 남긴다. helper 먼저, 앱 마지막 서명·각 바이너리 검증을 build script에 추가한다. CI provider 변경/새 라이브러리는 없다.
- **기능:** single/parallel 모두 서비스 경유로 전환하기 전 일반 기능 플래그를 켜지 않는다. UI에서 기존 runtime으로 자동 fallback하지 않는다.
- **관측:** 본문/질문 답·인증값 없는 command kind/reason·latency·bytes·cursor lag·duplicate/conflict·unknown·disk budget·소유 PID 상태만 계측한다. provider usage 미보고는 미확인이다. 새 요약/model loop 없음.
- **인수:** [실행 계획](m7-r1-implementation-plan.md)의 G0 → G0.5(별도 설치 승인) → G1~G6을 단계별로 통과한다. 자동 합성·서비스 설치 실기·원본 CLI 사용량·사람의 잠금 확인을 분리해 기록한다.

R1 완료는 서비스 분리와 로컬 회귀 통과다. 모바일 출시·실제 성장 가치·제공자 유료 배포 권한 완료로 표현하지 않는다.
