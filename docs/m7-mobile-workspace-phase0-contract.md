# 연결 작업 공간 Phase0 고정 계약

2026-10-29. [계획 §14](m7-mobile-workspace-implementation-plan.md#14-claude-검토-보완과-병렬-구현-계약)의 owner 계약. 실제 제품 검증은 후속 G1~G5 결과로 분리한다.

- 같은 checkout / 기존 변경 보존 / worker runtime·pairing·Android의 독점 파일 소유권을 따른다. Protocol·C header·shared fixture는 owner만 수정한다.
- scratch root: `/private/tmp/ploc-connected.n6hDDd` (0700). 모든 Swift 명령은 `--scratch-path`를 명시한다. owner/runtime/pairing/ios 경로를 나눴다. 공통 모듈 캐시는 `clang/`이고 `CLANG_MODULE_CACHE_PATH`·`SWIFTPM_MODULECACHE_OVERRIDE`로 지정한다. 기존 의존성 checkout/repository만 scratch에 복사했다. 작업 로그와 최초 파일 hash는 이 임시 root에만 있다.
- Android는 `GRADLE_USER_HOME=/private/tmp/ploc-android-gradle-cache`, 기존 JBR/SDK, `--offline --no-daemon`을 쓴다. Gradle 내부 로컬 socket은 sandbox 밖 실행이 필요하다. Android/ADB/AVD는 시작하지 않는다.

## API·DTO

- `RuntimeCommandAdmission.commit`은 동기 body를 정확히 한 번 또는 0번 호출한다. `RuntimeAdmissionDenied.accessChanged`는 **body 호출 이전에만** 쓰며 body/transaction 실패를 이 형식으로 감싸지 않는다. interrupt 저장 실패 catch는 이 타입을 먼저 밖으로 전파한다. 실제 저장 실패의 owned stop/revoke 정책은 유지한다. worker A의 `RemoteAdmissionTests`는 run running/handle.interrupt0까지 확인한다.
- `RuntimeOperationsHost.execute(_:admission:)` public entry는 answerApproval/interruptRun만 허용한다. host는 internal 유지, archive/inFlight 회계를 보존한다. Phase0 stub은 unsupported/uncertain으로 닫혀 있고 A가 완성한다.
- `RuntimeLocalWorkspace` public init은 storageDirectory/repository/launcher/codex/lockDirectory를 받는다. `open()`은 Phase0에서 unsupported이며 A가 fresh local policy로 교체한다. 합성 factory injection은 로컬 전용 API로 추가할 수 있다.
- `RuntimeReceipt` optional `payloadHashScheme`, `commandKind`, `acceptedServiceEpoch`를 추가했다. 과거 BLOB decode는 nil, SQL schema6 유지. **모든 신규 journal receipt**는 command의 실제 scheme/kind/epoch를 기록한다. answers 또는 terminal bytes는 epochKeyed, 그 외 sha256이다.
- `RuntimeReceiptExpectation.matches`는 인증된 동일 host/storage/workspace를 전제로 commandID/runID/kind/approvalID/accepted epoch/scheme을 대조한다. SHA만 hash 동등성을 대조하고 epochKeyed는 opaque64hex + payloadHash nil을 요구한다. 현재 epoch가 바뀌어도 기대 accepted epoch는 전송 당시 그대로다.
- 새 capability: `receiptHashSchemesV1`, `sharedWorkspace`. major1/schema6과 기존 fixture는 유지했다. RuntimeHandshake에 maxPayload 인자를 추가해 mobile65000을 표시한다.
- `RuntimeMobileFrame`·`RuntimeMobileSnapshot`·`RuntimeMobileRun`·`RuntimeWorkspaceAccess`는 명시적 allowlist DTO다. goal은 AgentTask.goal만 사용한다. outputStatus 포함, process/provider/raw task 없음. `RuntimeSharedExecuteRequest`의 accessGeneration은 바깥 서명 body에만 있다.
- Kotlin 최소 DTO에 WorkspaceAccess/SharedExecuteRequest/receipt3field+approvalID/RuntimeErrorEnvelope를 선언했다. C가 client/store/codec/UI를 완성한다. knownCodes17개·알 수 없는 code/acceptance의 uncertain은 고정이다.
- PairingCore `TLSIdentity`와 `TLSServer`의 타입에 macOS15 availability만 추가했다. root 최소14 유지. 두 파일의 수정 소유권은 Phase0 후 B에게 넘긴다. macOS14 실제 실행은 미검증이다.

## 누적 quota 결정표

224/32 검토 기본안을 그대로 채택한다. 삭제·quota 확대·자동 새 저장소는 없다. 값은 `RuntimeSharedWorkspaceLimits`에 고정한다.

| 자원 | 새 시작 허용 | 기존 hard quota | 여유/한계 |
|---|---|---|---|
| run | 현재 <64 | 64 | 65번째 거절 |
| 일반+operation receipt 누적 | 현재 <224 | 256 | 32개 여유(시작 자체도 receipt 소비) |
| 승인 누적 | 현재 <224 | 256 | 32개 여유 |
| 승인 encoded payload+행당512B | 현재 <224KiB | 256KiB | 32KiB 여유, 승인 개별 크기로 더 빨리 소진 가능 |
| owned interrupt/purge receipt 합계 | 새 시작 조건과 별도 | 512 | 기존 제어 여유 유지 |
| 사용자 goal | <=4096B | 공유 모드만 | 기존 legacy128KiB 유지 |

하나의 run이 무제한 질문할 수 있다는 보장은 없다. threshold 도달은 새 시작만 차단하며 이미 생긴 질문은 기존 hard quota까지 응답한다. hard quota의 quotaExceeded는 Mac 복구 안내로 연결하고 무시하지 않는다. 기존 output/disk reserve도 계속 적용한다. `shared-workspace-quota.json`에서 경계 직전/경계/초과를 시험한다. A는 실제 journal quota와 응답/중단 여유를 추가 시험한다.

## 오류와 acceptance

code는 notReady/unsupported/versionMismatch/payloadTooLarge/malformed/handshakeRequired/connectionLost/invalidScope/staleEpoch/staleRevision/conflict/workspaceBusy/notFound/storageBlocked/quotaExceeded/accessChanged/alreadyDecided의17개다. 코드 자체로 미접수를 추정하지 않는다.

| throw 위치 | acceptance |
|---|---|
| host가 현재 commandID의 receipt 없음·in-flight 없음 확인 후, 첫 accept/claim 시도 전 scope/revision/지원/형식/상태/quota 거절 | rejectedBeforeCommit (typed proof만) |
| 위 확인 뒤 gate가 body 호출 전 RuntimeAdmissionDenied 발생 | rejectedBeforeCommit, effect0 |
| 다른 command가 이미 결정했고 현재 ID receipt/in-flight가 없음·claim 전임을 확인한 alreadyDecided | rejectedBeforeCommit |
| 기존 receipt ID/hash 충돌·이전 접수 존재 | uncertain |
| answers의 오래된 epoch가 receipt 조회보다 먼저 거절됨 | uncertain (수동 확인 경로 유지) |
| accept/claim transaction **시도부터**, settle·storage·응답 유실·timeout | uncertain |
| facade/bridge 단독 검사·ACL 조회 금지·commandID 미확인·read 오류 | uncertain |
| 알 수 없는 code/누락·알 수 없는 acceptance | uncertain |

인증 전403 유지. 인증 후200 typed envelope여도 pendingID와 동일 host/store 및 authoritative 판정을 확인해야만 pending을 해제한다. notFound만으로 해제하지 않는다. 다른 승인 command의 receipt를 현재 command 성공으로 반환하지 않는다.

## C manifest v1

`PlocProcessSupport.h`에 FD5, version1, 최대4096B, `ploc_registration_manifest`, `ploc_spawn_registered`를 고정했다. 기존 `ploc_spawn` ABI는 유지한다. 같은 Mac의 native layout 구조체이며 Swift는 zero-init, version/length/uid와 cwd/executable/launcher의 dev/inode를 채운다.4개 NUL종결 UTF8 문자열은 directory/executable/launcher 각1024B(내용 최대1023B), mode32B다. mode는 `--stdio-registered`로 고정한다. 전체 구조체만 pipe에 쓴 뒤 writer를 닫고 FD5를 dup2/CLOEXEC한다. manifest path와 argv를 byte 단위로 대조한다. registered 분기는 PLOC_TEST_*를 읽지 않는다. GO 전후 재검사와 exec 사이 동일UID TOCTOU, shim interpreter/의존 파일 검증 한계는 남는다.

## 실제 Phase0 검증

- RED: Swift3개 중2개 실패(누락 receipt3field·오류2code), Kotlin2개 모두 assertion 실패(access/receipt 유실). 환경·컴파일 오류와 구분했다.
- GREEN: Swift `RemoteWorkspaceContractTests`8개 통과(0개 XCTest 줄이 아닌 Swift Testing의 실제8개).
- 루트 Package의 중첩 PairingCore target(macOS14 deployment 포함) 컴파일·링크 성공, standalone `swift build --package-path mobile/mac-pairing --scratch-path .../pairing` 성공.
- Kotlin `SharedWorkspaceContractTest` XML 실제3개, 실패0/오류0/skip0.
- 위는 Phase0 당시의 계약 검증이다. 이후 journal/권한 경합·영속 pending·Mac owner를 구현했고 [최종 구현/실제 결과](m7-mobile-workspace-implementation.md)를 따른다. Phase0의 stub 통과만으로 제품 완료를 판정하지 않았다.
