# M7 A2 첫 단위 — 승인 journal과 최종 writer

2026-10-25. [승인 범위](context/decisions.md#remote-014-cli승인ui-이전-재개와-선택적-ios-병렬-개발)에 따라 실제 모델 없이 구현했다. **A2 전체 CLI 어댑터 이전이나 A3 앱 전환 완료는 아니다.**

후속으로 [Codex headless provider/실제 합성 stdio](m7-a2-codex-validation.md)를 구현·검증했다. 이 문서의 ‘Codex 미이전’은 승인 첫 단위 당시 상태이며 최신 남은 작업은 후속 문서를 따른다.

## 실제 구현 범위

- [공통 승인 DTO](../Sources/PlocRuntimeProtocol/RuntimeApprovalContracts.swift)는 storage/epoch/workspace/task/run/run generation/provider connection/session/turn/typed wire ID/method/원본 target hash/approval revision을 보존한다. 표시용 ID는 UUID이며 숫자 `0`과 문자열 `"0"`을 구분한다. 기존 command/receipt/snapshot/event에 선택 필드를 추가했다.
- [InProcessRuntimeHost](../Sources/PlocRuntime/InProcessRuntimeHost.swift)는 trusted provider callback의 pending 등록, full scope/현재 run/만료 검사, 중복 결정 방어, durable claim/receipt → dispatching → 최종 writer → 전달 결과 저장을 소유한다. 같은 commandID 재요청은 조회만 하고, 다른 ID의 같은 결정도 기존 receipt를 반환한다. 반대 결정은 conflict다.
- [RuntimeJournal](../Sources/PlocRuntime/RuntimeJournal.swift)은 **별도 runtime sidecar만 schema 1→2**로 이전한다. 원문 SQLite/legacy JSON은 변경하지 않는다. 승인·claim·비밀 없는 허용/거절 metadata·HMAC digest·receipt/event/revision을 transaction으로 기록한다. 프로세스 종료를 승인 `observed`로 잘못 승격하지 않는다.
- [CodexApprovalWriter](../Sources/PlocRuntime/CodexApprovalWriter.swift)는 UI 없는 **승인 전송 전용 actor**다. 원본 method+params canonical JSON의 SHA-256, 질문/secret projection, 단일 provider connection/turn 바인딩을 확인한다. scope/monotonic deadline/현재 등록 상태 검사와 nonblocking sink write 사이에는 await가 없다. would-block 뒤 flush도 재검사한다. 0 byte 뒤 무효화는 notDispatched, 부분 write 뒤 취소/오류는 unknown이며 잔여 byte를 폐기하고 연결을 닫는다. writer는 최대 10분 deadline timer를 갖는다.
- [OwnedProcessApprovalSink](../Sources/PlocRuntime/OwnedProcessApprovalSink.swift)는 기존 임시 root/정확한 launcher·executable allowlist를 유지한 합성 자식의 stdin에 연결한다. 기존 OwnedProcess가 부분 byte 수를 반환하지 못하는 오류는 보수적으로 unknown으로 처리한다. 실제 Codex transport를 연결하거나 실행 허용 범위를 넓히지 않았다.
- 질문 답변은 모두 epoch마다 메모리에만 둔 HMAC key로 command/decision digest를 만든다. answers/plaintext/response frame은 journal/receipt/event에 저장하지 않는다. 재기동 후 답변 mutation replay는 staleEpoch로 차단하며 redacted receipt 조회만 가능하다. PTY가 입력을 echo하는 문제는 이번 구조화 승인 비저장과 별개다.
- 승인 최대 256개·전체 저장 payload 256 KiB(결정 metadata 여유 포함), 출력/기존 run/receipt 한도를 유지한다. 재시작은 dispatching→UNKNOWN·pending 무효화만 하며 자동 전송/spawn이 없다. 종료는 디스크 읽기가 실패해도 메모리에 소유한 writer를 먼저 취소하고 진행 중 승인 저장이 끝날 때까지 기다린다.

## 합성 실패 재현과 검증

새 [계약 시험](../tests/PlocRuntimeTests/RuntimeApprovalContractTests.swift), [최종 writer](../tests/PlocRuntimeTests/CodexApprovalWriterTests.swift), [host/실제 합성 자식](../tests/PlocRuntimeTests/RuntimeApprovalTests.swift), [journal/재시작](../tests/PlocRuntimeTests/RuntimeApprovalJournalTests.swift)을 사용한다. 메모리 sink 관찰과 실제 합성 자식이 쓴 파일을 구분한다.

| 확인한 경계 | 실제 결과 |
|---|---|
| DTO/writer/host 부재 | 초기 RED는 새 타입·메서드 부재의 컴파일 실패였다. assertion RED와 구분한다 |
| 저장 오류 중 shutdown | approvals table 읽기 실패에서 blocked writer가 남는 assertion 실패를 재현했다. 메모리 소유 scope로 먼저 무효화한 뒤 같은 시험 통과 |
| 연결 교체/원본 질문 projection | 다른 connection을 같은 writer에 설치하거나 원본 isSecret과 다른 projection을 수용하는 assertion 2개 실패 → 단일 연결 바인딩/원본 질문 대조 후 통과 |
| aggregate budget | 다섯 번째 60,000 byte 승인 수용 실패를 재현한 뒤 quota를 적용했다. snapshot은 wire 한도 미만 |
| 공통 fixture target hash | placeholder hash 불일치 assertion 실패 → method+전체 params의 실제 canonical hash로 고정 |
| 동시 응답 | 12개 동일 명령에서 durable 결정 1개·frame 1개, 변경 payload/반대 선택 conflict |
| scope | 13개 필드 각각 불일치 거절, 추가 write 0 |
| 실제 합성 자식 | host→journal→writer→allowlist child stdin→결과 파일의 정확한 numeric ID/accept 관찰, spawn 1회·retry 전송 0 |
| 취소/종료/부분 전송 | 0/5 byte 경계의 notDispatched/unknown, 취소 뒤 tail flush 0, 모든 shutdown이 승인 drain 대기 |
| secret | fake sink에는 합성 secret이 전달되지만 DB/WAL/SHM/직렬화 event에는 원문 없음 |
| crash 경계 | durable dispatching seed를 reopen해 UNKNOWN, pending 무효화, 자동 spawn/write 0 |

승인 집중 검증은 **17개 통과, 실패 0**이다(전체 회귀 전 0.603초, 최종 import 정리 후 0.626초). parameterized 값의 개수를 별도 test 함수처럼 합산하지 않는다. 저장 실패는 SQLite trigger/table 오류이며 실제 디스크 full/전원 차단 시험이 아니다.

## 최종 검증

- Swift 전체: **286개 집계, 284개 통과·실제 CLI 2개 skip, 실패 0, 123.695초**. 기존 단일/병렬/검토/경험/인계와 G0/익명 drain을 포함한다. 최종 테스트 import 정리 뒤 승인 집중 17개도 재실행했다. compiler error/warning은 없었다.
- Python: **120개 실행, 118개 통과·2개 skip, 실패 0, 1.196초**. process_guard/실제 CLI 비활성 경계를 유지했다.
- 코디네이터의 독립 iOS host 재검증: **23개 통과, 실패 0, 0.006초**. 별도 scratch path에서 공유 DTO/fixture를 다시 컴파일했다. 목표 4096 byte·.running 승인만·UTF-8 split raw Data 누적 보완을 포함한다.
- 코디네이터 iOS SDK 재검증: **exit 0**. iPhoneSimulator18.1 SDK, `arm64-apple-ios17.0-simulator`의 DTO/client/SwiftUI module과 예제 App 진입점을 컴파일했다. Simulator 부팅/설치/실행은 아니다.
- macOS release: `scripts/build-macos.sh` **exit 0**. 앱 3.38초·runtime helper 7.89초·launcher 0.06초, 기존 로컬 ad-hoc 서명/strict verify 통과. Apple 발급 인증서/서비스 등록 성공은 아니다. helper 직접 UI framework 의존성과 Runtime/Protocol의 AppKit/SwiftUI/SwiftTerm/MainActor 직접 의존성은 0이다.
- 문서/맥락: 6개 문서의 내부 파일 링크 181개·code fence, 직접 변경 소스/테스트·iOS regular file 24개의 공백, shell 구문 3개·ctx status·`git diff --check`를 확인했다.
- 같은 SwiftUI 화면을 macOS native hosting으로 렌더링한 합성 미리보기를 눈으로 확인했다. ImageRenderer의 List 미지원 placeholder는 성공에서 제외했고 iOS 실기라고 표시하지 않는다. 로컬 시각 산출물은 저장소 계약/fixture에 넣지 않는다. 재현은 [iOS README의 Preview](../mobile/ios/README.md#화면-확인)를 따른다.

```sh
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  PLOC_TEST_MODE=1 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all \
  swift test --no-parallel
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  python3 -m unittest discover -s tests -v
CLANG_MODULE_CACHE_PATH=/private/tmp/ploc-ios-clang-cache \
  SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/ploc-ios-module-cache \
  swift test --package-path mobile/ios --scratch-path /private/tmp/ploc-ios-coordinator-build \
  --cache-path /private/tmp/ploc-ios-cache
bash mobile/ios/scripts/verify-ios-sdk.sh /private/tmp/ploc-ios-coordinator-sdk
env -u PLOC_M1_LIVE -u PLOC_RUN_INTEGRATION -u PLOC_ALLOW_LIVE_CLI -u PLOC_UI_EXPORT \
  GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.bareRepository GIT_CONFIG_VALUE_0=all \
  bash scripts/build-macos.sh
bash -n scripts/ctx.sh
bash -n mobile/ios/scripts/verify-ios-sdk.sh
bash scripts/ctx.sh status
git diff --check
```

실행 로그는 `/private/tmp/ploc-a2-*.log`다. Swift cache 접근에는 로컬 실행 권한을 사용했고 실제 CLI opt-in은 모두 해제했다. 서비스 등록/해제·계정/보안 설정·개인 데이터·모델/API 호출·commit/push/PR은 실행하지 않았다.

## 병렬 iOS 개발의 범위

[iOS 패키지](../mobile/ios/README.md)는 Foundation-only 공통 DTO 세 파일과 [공유 JSON fixture](../tests/fixtures/runtime-wire/client-state.json)를 상대 symlink로 참조한다. 루트 package/XPC/macOS UI target을 iOS에서 import하지 않는다. iOS 전용 agent는 `mobile/ios`만 수정하고 coordinator가 공통 계약을 소유했다. Android·Kotlin 우선 선택은 유지한다.

클라이언트 state/SwiftUI 화면/합성 transport·receipt 조회·단절/재접속을 개발했다. **실제 앱 페어링·relay/E2EE/기기 grant·Mac 연결·모델 실행은 없다.** UI 라이브러리/Preview와 실제 기기 설치 가능한 앱은 구분한다. 상세 실제 명령/결과는 iOS README와 최종 검증 기록을 따른다.

## 남은 구현과 인계 경계

1. CodexSession/CodexRPCConnection은 아직 MainActor/기존 앱 경로다. 구독 확인·read-only/MCP·정확한 thread/turn·bounded I/O를 그대로 headless provider actor로 옮겨야 한다. 새 승인 actor를 기존 transport 뒤에 단순 연결하면 검사 뒤 다른 actor hop이 생기므로, 최종 scope/queue/FD 소유를 **같은 provider actor**로 통합해야 한다. 새 writer를 전체 CodexAdapter라고 부르지 않는다. 만료 후 정확한 turn interrupt·provider 근거의 observed, 원본 승인 등록 실패 때 provider 수명 정리도 남았다.
2. 실제 session ID를 durable 저장한 뒤 turn/start, request timeout/8 MiB frame/burst·잘못된 session·정책 downgrade를 기존 fixture로 검증한다. 현재 RuntimeExecution은 여전히 합성 prepare/start/collect 경계이며 Codex prompt/session 엔진이 아니다.
3. ClaudeTerminalSession의 PTY/live 출력/입력 lease/replay/resize·재개/복구는 미이전이다. raw PTY를 모바일의 구조화 승인으로 노출하지 않는다.
4. A3의 AgentWorkspaceModel/ParallelWorkspaceModel 실행·저장·승인 정본/legacy import·rollback·단일 writer, 창 닫기/명시 앱 종료/drain은 미전환이다. 두 UI gate와 원문 보존 검증 전 개인 저장소에 활성화하지 않는다.
5. 실제 모델·API fallback·개인 원문/DB/credential·인증서/키체인·서비스 등록/해제·spike 실기·외부 relay/요금·공개 listener·commit/push/PR 보류는 그대로다. 화면 잠금·잠자기·완전 종료 후 유지도 이번 결과로 보장하지 않는다.
